"""Reconcile the workbook with implemented designer-authored Job item data.

Only the 24 Job item rows and their parameters change. Other designer inputs,
merged non-item abilities, prices and manual ability-Power assessments survive.
"""
import argparse
from datetime import datetime
import json
import math
from pathlib import Path
import re
import shutil
import sys
import tempfile
import xml.etree.ElementTree as ET
from zipfile import ZipFile, ZIP_DEFLATED

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/"tools/catalog"))
from build_workbook import MAIN, Formula, cell, column_name, xml_bytes, invalidate_calculation_chain
from build_balance_workbook import WEIGHTS, parameters, read_previous
from simplify_items_workbook import NS, part_names, text_cell, update_table
from formula_check import Calculator

EXTRA = ("max_hp_percent","HP %")
LABELS = {**{w[0]:w[1] for w in WEIGHTS},"max_hp_percent":"HP %"}
ARTWORK_NOTE = "42 предмета героев и 24 общих предмета Job. Русские описания и подтверждённые уточнения синхронизированы с ресурсами игры. Все 24 предмета Job имеют собственные иконки 128×128; исходники и история генерации сохранены в graphics/generated/runware/source/job_items/."


def expand_shared_formulas(parts):
    """Excel may replace repeated formulas with shared anchors after a save."""
    def coordinate(address):
        letters,row = re.fullmatch(r"([A-Z]+)(\d+)",address).groups()
        col = 0
        for char in letters: col = col*26+ord(char)-64
        return col,int(row)
    def translate(text,dc,dr):
        pattern = re.compile(r"(?<![A-Za-z0-9_.])(?P<ca>\$?)(?P<c>[A-Z]{1,3})(?P<ra>\$?)(?P<r>\d+)(?![A-Za-z0-9_])")
        def shifted(match):
            col,row = coordinate(match["c"]+match["r"])
            return match["ca"]+column_name(col if match["ca"] else col+dc)+match["ra"]+str(row if match["ra"] else row+dr)
        return "".join(piece if index%2 else pattern.sub(shifted,piece) for index,piece in enumerate(re.split(r'("(?:[^"]|"")*")',text)))
    for name in list(parts):
        if not name.startswith("xl/worksheets/") or not name.endswith(".xml"): continue
        root = ET.fromstring(parts[name])
        anchors = {}
        for node in root.iter(f"{{{MAIN}}}c"):
            f = node.find("s:f",NS)
            if f is not None and f.attrib.get("t")=="shared" and f.text:
                anchors[f.attrib["si"]] = (coordinate(node.attrib["r"]),f.text)
        changed = False
        for node in root.iter(f"{{{MAIN}}}c"):
            f = node.find("s:f",NS)
            if f is None or f.attrib.get("t")!="shared": continue
            (base_col,base_row),text = anchors[f.attrib["si"]]
            col,row = coordinate(node.attrib["r"])
            f.text = translate(text,col-base_col,row-base_row)
            f.attrib.clear()
            changed = True
        if changed: parts[name] = xml_bytes(root)


def replace_row(row,values,editable=()):
    for old in list(row): row.remove(old)
    number = row.attrib["r"]
    for index,value in enumerate(values,1): cell(row,f"{column_name(index)}{number}",value,7 if index in editable else 2)


def all_cells(parts,files):
    result = {}
    nodes = {}
    for sheet,path in files.items():
        root = ET.fromstring(parts[path])
        nodes[sheet] = root
        for row in root.findall("s:sheetData/s:row",NS):
            for node in row.findall("s:c",NS):
                value = node.find("s:v",NS)
                if node.attrib.get("t")=="inlineStr": cached = "".join(node.find("s:is",NS).itertext())
                elif value is None: cached = None
                elif node.attrib.get("t")=="str": cached = value.text or ""
                elif node.attrib.get("t")=="b": cached = value.text=="1"
                else: cached = float(value.text)
                f = node.find("s:f",NS)
                result[(sheet,node.attrib["r"])] = Formula(f.text,cached) if f is not None else cached
    return result,nodes


def reconcile(parts,previous,designs,catalog):
    files = part_names(parts)
    by_concept = {i["concept_id"]:i for i in designs}
    by_id = {i["id"]:i for i in designs}
    lookup = {**by_concept,**by_id}
    actual = {i["id"]:i for i in catalog["items"]}
    abilities = {a["id"]:a for a in catalog["abilities"]}
    root = ET.fromstring(parts[files["Power Budget"]])
    rows = root.find("s:sheetData",NS)
    if not any(r["Ключ"]=="max_hp_percent" for r in previous["Power Budget"]):
        number = len(previous["Power Budget"])+2
        row = ET.SubElement(rows,f"{{{MAIN}}}row",r=str(number),ht="64",customHeight="1")
        replace_row(row,["HP %","+1% максимального HP",1,1,Formula(f"IFERROR(D{number}/C{number},0)",1),0,
            "Новая характеристика из авторского описания. Условная стартовая оценка 1 P за 1%; коэффициент можно изменить.","max_hp_percent"],(3,4,6))
        root.find("s:dimension",NS).set("ref",f"A1:H{number}")
        update_table(parts,files["Power Budget"],list(previous["Power Budget"][0]),number)
    weight_end = len(rows)
    parts[files["Power Budget"]] = xml_bytes(root)

    stats_root = ET.fromstring(parts[files["Статы предметов"]])
    stats_rows = stats_root.findall("s:sheetData/s:row",NS)
    adding = "HP %" not in previous["Статы предметов"][0]
    headers = list(previous["Статы предметов"][0])
    if adding: headers.insert(-2,"HP %")
    cols = stats_root.find("s:cols",NS)
    cols.clear()
    for index,width in enumerate([27,15]+[9]*15+[11,25],1):
        ET.SubElement(cols,f"{{{MAIN}}}col",min=str(index),max=str(index),width=str(width),customWidth="1",**({"hidden":"1"} if index==19 else {}))
    for index,row in enumerate(stats_rows):
        row.set("spans","1:19")
        if index==0:
            for old in list(row): row.remove(old)
            for col,header in enumerate(headers,1): text_cell(row,f"{column_name(col)}1",header,1)
            continue
        old = previous["Статы предметов"][index-1]
        number = row.attrib["r"]
        item = lookup.get(old["Ключ"])
        # Preserve the existing Power formula and all non-item balance inputs.
        old_power_col = "Q" if adding else "R"
        old_power = next(c for c in row if c.attrib["r"]==old_power_col+number)
        expression = old_power.find("s:f",NS).text
        expression = re.sub(r"('Power Budget'!\$[HEF]\$2:\$[HEF]\$)\d+",lambda m:m.group(1)+str(weight_end),expression)
        if adding:
            assert expression.startswith("ROUND(") and expression.endswith(",2)")
            expression = "ROUND(("+expression[6:-3]+f')+Q{number}*SUMIF(\'Power Budget\'!$H$2:$H${weight_end},"max_hp_percent",\'Power Budget\'!$E$2:$E${weight_end}),2)'
        values = [old["Предмет"],old["Кому"]]
        for key,heading in [(w[0],w[1]) for w in WEIGHTS]+[EXTRA]:
            values.append(item["stats"].get(key,0) if item else old.get(heading,0))
        values += [Formula(expression,0),item["id"] if item else old["Ключ"]]
        replace_row(row,values,tuple(range(3,18)))
    stats_root.find("s:dimension",NS).set("ref",f"A1:S{len(stats_rows)}")
    for validator in stats_root.findall("s:dataValidations/s:dataValidation",NS):
        if validator.attrib["sqref"].startswith("C2:"): validator.set("sqref",f"C2:Q{len(stats_rows)}")
    parts[files["Статы предметов"]] = xml_bytes(stats_root)
    update_table(parts,files["Статы предметов"],headers,len(stats_rows))

    item_root = ET.fromstring(parts[files["Предметы"]])
    for row,old in zip(item_root.findall("s:sheetData/s:row",NS)[1:],previous["Предметы"]):
        number = row.attrib["r"]
        item = lookup.get(old["Ключ"])
        power = next(c for c in row if c.attrib["r"]=="F"+number)
        if adding:
            power.find("s:f",NS).text = power.find("s:f",NS).text.replace("'Статы предметов'!$R$2:$R$67","'Статы предметов'!$S$2:$S$67").replace("'Статы предметов'!$Q$2:$Q$67","'Статы предметов'!$R$2:$R$67")
        if item is None: continue
        ability = abilities[item["ability_id"]]
        level = ability["levels"][0]
        kind = "Активная" if item["kind"]=="active" else "Пассивная"
        text = item["ability_name"]+" — "+kind
        if item["cooldown"]: text += f"\nКД: {item['cooldown']} с (личный)"
        if level["area"]: text += f" · Радиус: {level['area']:g} px"
        text += "\n"+level["description"]
        updates = {"C":"В игре","D":item["price"],"I":text,"J":item["id"]}
        for col,value in updates.items():
            existing = next(c for c in row if c.attrib["r"]==col+number)
            position = list(row).index(existing)
            row.remove(existing)
            cell(row,col+number,value,5 if col=="C" else 7 if col in ("D","I") else 2)
            created = list(row)[-1]
            row.remove(created)
            row.insert(position,created)
    parts[files["Предметы"]] = xml_bytes(item_root)

    # Drop only obsolete parameters for these exact 24 designs; append actual
    # implemented fields. Hero/enemy/non-item skill data remains untouched.
    param_root = ET.fromstring(parts[files["Параметры навыков"]])
    body = param_root.find("s:sheetData",NS)
    old_rows = list(body)
    kept = [old_rows[0]]
    item_prefixes = tuple([i["concept_id"]+".ability@" for i in designs]+[i["ability_id"]+"@" for i in designs])
    for xml_row,values in zip(old_rows[1:],previous["Параметры навыков"]):
        if not str(values["Ключ"]).startswith(item_prefixes): kept.append(xml_row)
    for row in list(body): body.remove(row)
    for number,row in enumerate(kept,1):
        row.set("r",str(number))
        for node in row: node.set("r",re.match(r"[A-Z]+",node.attrib["r"]).group()+str(number))
        body.append(row)
    for item in designs:
        raw = abilities[item["ability_id"]]["levels"][0]["raw"]["fields"]["effects"]
        for label,value,unit,context,path in parameters(raw):
            number = len(body)+1
            row = ET.SubElement(body,f"{{{MAIN}}}row",r=str(number),ht="42",customHeight="1")
            if path.endswith("max_stacks") and value==0: note = "0 = число стаков не ограничено."
            else: note = "Русское описание и утверждённая спецификация; старые параметры заменены."
            replace_row(row,[item["job_id"].split(".")[1]+": "+item["name"],item["ability_name"],1,label,value,unit,context,note,item["ability_id"]+"@1:"+path],(5,8))
    param_root.find("s:dimension",NS).set("ref",f"A1:I{len(body)}")
    parts[files["Параметры навыков"]] = xml_bytes(param_root)
    update_table(parts,files["Параметры навыков"],list(previous["Параметры навыков"][0]),len(body))

    status_root = ET.fromstring(parts[files["Статусы"]])
    status_body = status_root.find("s:sheetData",NS)
    known_statuses = {str(row["Ключ"]).split("|",1)[0] for row in previous["Статусы"]}
    for status in catalog["statuses"]:
        if not status["id"].startswith("status.job_item_") or status["id"] in known_statuses: continue
        fields = status["raw"].get("fields",{})
        properties = []
        if fields.get("prevents_actions"): properties.append("Оглушение")
        if fields.get("prevents_movement"): properties.append("Обездвиживание")
        if status["max_stacks"]==0: properties.append("Неограниченные стаки")
        if fields.get("independent_stack_durations"): properties.append("Стаки истекают независимо")
        number = len(status_body)+1
        row = ET.SubElement(status_body,f"{{{MAIN}}}row",r=str(number),ht="50",customHeight="1")
        replace_row(row,[status["name"],status["duration"],status["max_stacks"],status["periodic_interval"],status["polarity"],status["description"],", ".join(properties),status["id"]+"|"+status["source"]],(2,3,4,6))
    status_root.find("s:dimension",NS).set("ref",f"A1:H{len(status_body)}")
    parts[files["Статусы"]] = xml_bytes(status_root)
    update_table(parts,files["Статусы"],list(previous["Статусы"][0]),len(status_body))

    guide = ET.fromstring(parts[files["Как работать"]])
    for row,old in zip(guide.findall("s:sheetData/s:row",NS)[1:],previous["Как работать"]):
        if old["Раздел"] not in ("Начать","Данные"): continue
        number = row.attrib["r"]
        for node in list(row)[1:]: row.remove(node)
        if old["Раздел"]=="Начать":
            text_cell(row,"B"+number,"66 предметов в игре")
            text_cell(row,"C"+number,ARTWORK_NOTE)
        else:
            text_cell(row,"B"+number,catalog["generated_at"])
            text_cell(row,"C"+number,"Добавлен бонус HP % и его редактируемая условная стоимость 1 Power за 1%. Статы, цена, тип, КД и параметры 24 предметов приведены к новому русскому тексту; прежние ручные оценки способностей сохранены.")
    parts[files["Как работать"]] = xml_bytes(guide)

    cells,nodes = all_cells(parts,files)
    calc = Calculator(cells)
    for (sheet,address),value in cells.items():
        if not isinstance(value,Formula): continue
        result = calc.get(sheet,address)
        node = next(n for n in nodes[sheet].iter(f"{{{MAIN}}}c") if n.attrib["r"]==address)
        node.find("s:v",NS).text = f"{result:.15g}" if isinstance(result,(int,float)) else result
    for name,root in nodes.items(): parts[files[name]] = xml_bytes(root)


def update_artwork_note(workbook):
    """Change only the guide note; preserve all balance sheets byte-for-byte."""
    previous = read_previous(workbook)
    with ZipFile(workbook) as archive:
        parts = {name:archive.read(name) for name in archive.namelist()}
    guide_path = part_names(parts)["Как работать"]
    guide = ET.fromstring(parts[guide_path])
    for row,old in zip(guide.findall("s:sheetData/s:row",NS)[1:],previous["Как работать"]):
        if old["Раздел"] != "Начать": continue
        node = row.find("s:c[@r='C"+row.attrib["r"]+"']",NS)
        assert node is not None
        for child in list(node): node.remove(child)
        node.set("t","inlineStr")
        ET.SubElement(ET.SubElement(node,f"{{{MAIN}}}is"),f"{{{MAIN}}}t").text = ARTWORK_NOTE
        break
    else: raise ValueError("Guide's Начать row was not found")
    parts[guide_path] = xml_bytes(guide)
    with tempfile.TemporaryDirectory(prefix=".job-art-note-",dir=workbook.parent) as folder:
        temporary = Path(folder)/workbook.name
        with ZipFile(temporary,"w",compression=ZIP_DEFLATED,compresslevel=7) as archive:
            for name,payload in parts.items(): archive.writestr(name,payload)
        with ZipFile(temporary) as archive:
            assert archive.testzip() is None
            for name in archive.namelist(): assert archive.read(name)==parts[name]
        backup = workbook.with_name(workbook.stem+"_before_job_artwork_"+datetime.now().strftime("%Y%m%d_%H%M%S")+".xlsx")
        shutil.copy2(workbook,backup)
        temporary.replace(workbook)
    print(f"Updated artwork guide note only; balance sheets preserved. Backup: {backup}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("workbook",type=Path)
    parser.add_argument("--catalog",type=Path)
    parser.add_argument("--artwork-note-only",action="store_true")
    args = parser.parse_args()
    if args.artwork_note_only:
        update_artwork_note(args.workbook)
        return
    if args.catalog is None: parser.error("--catalog is required unless --artwork-note-only is used")
    designs = json.loads(Path(__file__).with_name("job_items.json").read_text(encoding="utf-8"))["items"]
    catalog = json.loads(args.catalog.read_text(encoding="utf-8"))
    previous = read_previous(args.workbook)
    with ZipFile(args.workbook) as archive: parts = {name:archive.read(name) for name in archive.namelist()}
    expand_shared_formulas(parts)
    reconcile(parts,previous,designs,catalog)
    invalidate_calculation_chain(parts)
    with tempfile.TemporaryDirectory(prefix=".job-items-sync-",dir=args.workbook.parent) as folder:
        temporary = Path(folder)/args.workbook.name
        with ZipFile(temporary,"w",compression=ZIP_DEFLATED,compresslevel=7) as archive:
            for name,payload in parts.items(): archive.writestr(name,payload)
        updated = read_previous(temporary)
        assert len(updated["Предметы"])==66
        assert all(any(row["Ключ"]==item["id"] and row["Статус"]=="В игре" for row in updated["Предметы"]) for item in designs)
        for name in ("Способности","Юниты"): assert updated[name]==previous[name],name
        assert updated["Статусы"][:len(previous["Статусы"])]==previous["Статусы"]
        assert "HP %" in updated["Статы предметов"][0]
        for item in designs:
            row = next(r for r in updated["Статы предметов"] if r["Ключ"]==item["id"])
            for key,heading in LABELS.items(): assert row[heading]==item["stats"].get(key,0),(item["name"],heading)
        cells,_ = all_cells(parts,part_names(parts))
        calc = Calculator(cells)
        for (sheet,address),value in cells.items():
            if isinstance(value,Formula):
                result = calc.get(sheet,address)
                assert math.isclose(result,value.cached,abs_tol=1e-6) if isinstance(value.cached,(int,float)) else result==value.cached,(sheet,address)
        with ZipFile(temporary) as archive:
            assert archive.testzip() is None
            for name in archive.namelist():
                if name.endswith((".xml",".rels")): ET.fromstring(archive.read(name))
        backup = args.workbook.with_name(args.workbook.stem+"_before_job_items_implementation_"+datetime.now().strftime("%Y%m%d_%H%M%S")+".xlsx")
        shutil.copy2(args.workbook,backup)
        temporary.replace(args.workbook)
    print(f"Synced 24 implemented Job items, authoritative stats, cooldowns and effect parameters; added HP% coefficient. Backup: {backup}")


if __name__=="__main__": main()
