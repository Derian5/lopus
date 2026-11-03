"""Add plain item stat descriptions and consolidate non-item abilities by levels.

Preserves existing balance inputs and creates a backup before an in-place update.
"""
from __future__ import annotations

import argparse
from collections import OrderedDict
from datetime import datetime
import json
import math
from pathlib import Path
import re
import shutil
import tempfile
import xml.etree.ElementTree as ET
from zipfile import ZipFile, ZIP_DEFLATED

from build_workbook import MAIN, Formula, cell, column_name, xml_bytes, invalidate_calculation_chain
from build_balance_workbook import WEIGHTS, read_previous
from simplify_items_workbook import NS, part_names, text_cell, update_table
from formula_check import Calculator

STAT_TEXT = {
    "damage":" урона", "armor":" брони", "max_hp":" HP", "attack_speed_percent":"% скорости атаки",
    "crit_chance":"% шанса крита", "attack_range":" px дальности", "movement_speed_percent":"% скорости движения",
    "lifesteal":"% вампиризма", "dodge":"% уклонения", "hp_regen":" HP/с", "cooldown_reduction":"% сокращения КД",
    "damage_taken":"% получаемого урона", "armor_penetration":"% пробития брони",
}
ITEM_HEADERS = ["Предмет","Кому","Статус","Цена G","Все статы","Статы P","Навык P","Power / 1","Способность","Ключ"]
SKILL_HEADERS = ["Владелец","Способность","Уровни","Тип","КД с","Радиус","Дальность","Цена G","Power по уровням","Текст / механика","Статус","Ключ"]


def fmt(value):
    return f"{value:g}" if isinstance(value,(int,float)) else str(value)


def series(values):
    if all(value == values[0] for value in values):
        return values[0]
    return " / ".join("—" if value is None or value=="" else fmt(value) for value in values)


def set_columns(root,widths,hidden):
    cols = root.find("s:cols",NS)
    cols.clear()
    for index,width in enumerate(widths,1):
        ET.SubElement(cols,f"{{{MAIN}}}col",min=str(index),max=str(index),width=str(width),customWidth="1",**({"hidden":"1"} if index==hidden else {}))


def row_height(row,texts,widths):
    count = max(sum(max(1,math.ceil(len(line)/max(8,width-3))) for line in str(text or "").split("\n")) for text,width in zip(texts,widths))
    row.set("ht",str(min(409,max(42,14*count+10))))
    row.set("customHeight","1")


def stat_summary(source):
    descriptions = []
    for weight in WEIGHTS:
        key,heading = weight[:2]
        value = source.get(heading) or 0
        if key == "crit_multiplier":
            display = "Крит ×"+fmt(value)
        else:
            display = ("+" if value>0 else "")+fmt(value)+STAT_TEXT[key]
        if value:
            descriptions.append(display)
    return "\n".join(descriptions) or "Без прямых бонусов к характеристикам."


def revise(parts,previous,data,concepts):
    files = part_names(parts)
    definitions = {a["id"]:a for a in data["abilities"]}
    item_ability_ids = {id_ for item in data["items"] for id_ in item["ability_ids"]}
    item_ability_ids |= {item["id"]+".ability" for item in concepts["items"]}
    original_skills = {row["Ключ"]:row for row in previous["Способности"]}

    def root_id(id_):
        seen = set()
        while id_ in definitions and definitions[id_]["prerequisite"]:
            if id_ in seen: raise ValueError("Cyclic ability upgrade chain")
            seen.add(id_)
            id_ = definitions[id_]["prerequisite"]
        return id_

    def depth(id_):
        count = 0
        while id_ in definitions and definitions[id_]["prerequisite"]:
            count += 1
            id_ = definitions[id_]["prerequisite"]
        return count

    groups = OrderedDict()
    for old in previous["Способности"]:
        id_,_,level = old["Ключ"].rpartition("@")
        if id_ in item_ability_ids:
            continue
        groups.setdefault(root_id(id_),[]).append((id_,int(level),old))

    skill_path = files["Способности"]
    skill_root = ET.fromstring(parts[skill_path])
    body = skill_root.find("s:sheetData",NS)
    body.clear()
    header = ET.SubElement(body,f"{{{MAIN}}}row",r="1",ht="42",customHeight="1")
    for col,title in enumerate(SKILL_HEADERS,1): text_cell(header,f"{column_name(col)}1",title,1)
    merged_rows = []
    for number,(id_,entries) in enumerate(groups.items(),2):
        entries.sort(key=lambda entry:(depth(entry[0]),entry[1]))
        rows = [entry[2] for entry in entries]
        first = rows[0]
        name = first["Способность"]
        if len({entry[0] for entry in entries})>1:
            name = re.sub(r"\s+(?:I|II|III|IV)$","",name)
        descriptions = [row["Текст / механика"] for row in rows]
        one_id = len({entry[0] for entry in entries})==1
        unchanged = one_id and id_ in definitions and all(row["Текст / механика"] == definitions[id_]["levels"][level-1]["description"] for _,level,row in entries)
        if unchanged:
            description = definitions[id_]["description"]
        elif all(value==descriptions[0] for value in descriptions):
            description = descriptions[0]
        else:
            description = "\n\n".join(f"Уровень {index}: {text}" for index,text in enumerate(descriptions,1))
        values = [", ".join(dict.fromkeys(row["Владелец"] for row in rows)),name,
            "1–"+str(len(rows)) if len(rows)>1 else 1,series([row["Тип"] for row in rows])]
        values += [series([row[key] for row in rows]) for key in ["КД с","Радиус","Дальность","Цена G","Power вручную"]]
        values += [description,series([row["Статус"] for row in rows]),id_]
        merged_rows.append(values)
        xml_row = ET.SubElement(body,f"{{{MAIN}}}row",r=str(number))
        for col,value in enumerate(values,1):
            cell(xml_row,f"{column_name(col)}{number}",value,7 if col in (5,6,7,8,9,10) else 2)
        row_height(xml_row,[values[0],values[1],description],[24,28,72])
    set_columns(skill_root,[24,28,9,12,13,13,13,14,17,72,11,25],12)
    skill_root.find("s:dimension",NS).set("ref",f"A1:L{len(merged_rows)+1}")
    for validation in list(skill_root.findall("s:dataValidations",NS)):
        skill_root.remove(validation) # A level series such as 8 / 7 / 6 is text.
    parts[skill_path] = xml_bytes(skill_root)
    update_table(parts,skill_path,SKILL_HEADERS,len(merged_rows)+1)

    # Item ability Power becomes a direct item input, since those abilities are
    # deliberately absent from the consolidated non-item skill sheet.
    links = {item["id"]:[id_+"@1" for id_ in item["ability_ids"]] for item in data["items"]}
    links.update({item["id"]:[item["id"]+".ability@1"] for item in concepts["items"]})
    stats = {row["Ключ"]:row for row in previous["Статы предметов"]}
    item_path = files["Предметы"]
    item_root = ET.fromstring(parts[item_path])
    item_xml_rows = item_root.findall("s:sheetData/s:row",NS)
    point_inputs = {}
    for number,xml_row in enumerate(item_xml_rows,1):
        xml_row.set("spans","1:10")
        old_cells = list(xml_row)
        for old in old_cells: xml_row.remove(old)
        if number==1:
            for col,title in enumerate(ITEM_HEADERS,1): text_cell(xml_row,f"{column_name(col)}1",title,1)
            continue
        item = previous["Предметы"][number-2]
        key = item["Ключ"]
        old_point_cell = next((c for c in old_cells if c.attrib["r"]==f"F{number}"),None)
        manual_points = old_point_cell is not None and old_point_cell.find("s:f",NS) is None and isinstance(item["Навык P"],(int,float))
        for old in old_cells:
            col = re.match(r"[A-Z]+",old.attrib["r"]).group()
            if col=="F": continue
            destination = {"E":"F","G":"H","H":"I","I":"J"}.get(col,col)
            old.set("r",destination+str(number))
            expression = old.find("s:f",NS)
            if expression is not None:
                if col=="E": expression.text = re.sub(r"\$I(?=\d)","$J",expression.text)
                elif col=="G": expression.text = f"ROUND(F{number}+G{number},2)"
            xml_row.append(old)
        summary = stat_summary(stats[key])
        cell(xml_row,f"E{number}",summary,7)
        values = [original_skills[ability].get("Power вручную") for ability in links[key]]
        assessed = [value for value in values if isinstance(value,(int,float))]
        point_value = sum(assessed) if assessed or not values else None
        if manual_points:
            point_value = item["Навык P"]
        point_inputs[key] = point_value
        cell(xml_row,f"G{number}",point_value,7)
        # Preserve the total's numeric cache even if a source cache was stale.
        total = next(c for c in xml_row if c.attrib["r"]==f"H{number}")
        if total.find("s:f",NS) is not None:
            total.find("s:v",NS).text = str(float(item["Статы P"])+(point_value or 0))
        children = sorted(list(xml_row),key=lambda c:c.attrib["r"].rstrip("0123456789"))
        for old in list(xml_row): xml_row.remove(old)
        for old in children: xml_row.append(old)
        row_height(xml_row,[summary,item["Способность"]],[31,68])
    set_columns(item_root,[27,15,11,9,31,10,10,11,68,25],10)
    item_root.find("s:dimension",NS).set("ref",f"A1:J{len(item_xml_rows)}")
    for formatting in item_root.findall("s:conditionalFormatting",NS):
        formatting.set("sqref",formatting.attrib["sqref"].replace("G","H"))
    validations = item_root.find("s:dataValidations",NS)
    new_validation = ET.SubElement(validations,f"{{{MAIN}}}dataValidation",type="decimal",sqref=f"G2:G{len(item_xml_rows)}",operator="between",allowBlank="1",showErrorMessage="1")
    ET.SubElement(new_validation,f"{{{MAIN}}}formula1").text = "-10000"
    ET.SubElement(new_validation,f"{{{MAIN}}}formula2").text = "10000"
    validations.set("count",str(len(validations)))
    parts[item_path] = xml_bytes(item_root)
    update_table(parts,item_path,ITEM_HEADERS,len(item_xml_rows))

    guide_path = files["Как работать"]
    guide = ET.fromstring(parts[guide_path])
    changes = {
        "Характеристики": ("Описание бонусов и числовой баланс", "Столбец «Все статы» — обычное текстовое описание отдельных бонусов, как в подсказке предмета. Он редактируется вручную, не суммирует числа и не содержит формулы. Числовые значения для Power находятся на листе «Статы предметов»."),
        "Power способности": ("Столбец «Навык P» на листе «Предметы»", "Сила встроенной способности предмета задаётся непосредственно у предмета. Ранее введённые оценки сохранены суммой его способностей. Пустая оценка означает, что способность пока не оценена, а не бесплатна."),
        "Способности": ("Одна способность — одна строка", "Все уровни объединены. Значения по уровням идут через / в порядке возрастания. Если значение одинаковое на всех уровнях, оно показано один раз. В этот лист не входят способности предметов — они описаны у самих предметов."),
        "Тексты": ("Способности предметов — на листе «Предметы»", "Полное описание способности предмета сохранено в его строке. Для навыков героев, Job и врагов тексты и уровни находятся на листе «Способности». Подробные параметры по уровням сохранены на листе «Параметры навыков»."),
    }
    for row,values in zip(guide.findall("s:sheetData/s:row",NS)[1:],previous["Как работать"]):
        if values["Раздел"] in changes:
            number = row.attrib["r"]
            for old in list(row)[1:]: row.remove(old)
            for col,text in enumerate(changes[values["Раздел"]],2): text_cell(row,f"{column_name(col)}{number}",text)
    parts[guide_path] = xml_bytes(guide)
    return groups,point_inputs,item_ability_ids


def verify(path,previous,groups,point_inputs,item_ids):
    result = read_previous(path)
    assert len(result["Предметы"]) == len(previous["Предметы"]) == 66
    assert len(result["Способности"]) == len(groups)
    assert all(row["Ключ"] not in item_ids for row in result["Способности"])
    assert len({row["Ключ"] for row in result["Способности"]}) == len(groups)
    for (key,entries),merged in zip(groups.items(),result["Способности"]):
        assert merged["Ключ"] == key
        for field in ("КД с","Радиус","Дальность","Цена G"):
            assert merged[field] == series([entry[2][field] for entry in entries]),(key,field)
        assert merged["Power по уровням"] == series([entry[2]["Power вручную"] for entry in entries])
    for old,new in zip(previous["Предметы"],result["Предметы"]):
        for field in ["Предмет","Кому","Статус","Цена G","Статы P","Способность","Ключ"]:
            assert old[field] == new[field],(old["Предмет"],field)
        assert new["Навык P"] == point_inputs[old["Ключ"]]
        assert new["Все статы"]
    for name in previous:
        if name not in ("Предметы","Способности","Как работать"):
            assert previous[name] == result[name], "Changed existing inputs on "+name
    with ZipFile(path) as archive:
        assert archive.testzip() is None
        parts = {name:archive.read(name) for name in archive.namelist()}
        for name,payload in parts.items():
            if name.endswith((".xml",".rels")): ET.fromstring(payload)
        cells = {}
        for sheet,part in part_names(parts).items():
            for row in ET.fromstring(parts[part]).findall("s:sheetData/s:row",NS):
                for node in row.findall("s:c",NS):
                    value = node.find("s:v",NS)
                    if node.attrib.get("t")=="inlineStr": cached = "".join(node.find("s:is",NS).itertext())
                    elif value is None: cached = None
                    elif node.attrib.get("t")=="str": cached = value.text or ""
                    else: cached = float(value.text)
                    f = node.find("s:f",NS)
                    cells[(sheet,node.attrib["r"])] = Formula(f.text,cached) if f is not None else cached
        calculator = Calculator(cells)
        count = 0
        for (sheet,address),value in cells.items():
            if isinstance(value,Formula):
                actual = calculator.get(sheet,address)
                assert math.isclose(actual,value.cached,abs_tol=1e-6) if isinstance(value.cached,(int,float)) else actual==value.cached,(sheet,address,actual,value.cached)
                count += 1
        # Stat prose is plain, independently editable text; Power remains live.
        key = "concept.militia.harvest_hook_spear"
        row = next(index for index,r in enumerate(result["Предметы"],2) if r["Ключ"]==key)
        stat_row = next(index for index,r in enumerate(result["Статы предметов"],2) if r["Ключ"]==key)
        weight_row = next(index for index,r in enumerate(result["Power Budget"],2) if r["Ключ"]=="damage")
        coefficient = calculator.get("Power Budget",f"E{weight_row}")
        before = calculator.get("Предметы",f"F{row}")
        damage = float(cells[("Статы предметов",f"C{stat_row}")] or 0)+3
        cells[("Статы предметов",f"C{stat_row}")] = damage
        calculator.clear()
        assert not isinstance(cells[("Предметы",f"E{row}")],Formula)
        assert math.isclose(calculator.get("Предметы",f"F{row}"),round(before+3*coefficient,2),abs_tol=1e-6)
        return count


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("workbook",type=Path)
    parser.add_argument("--catalog",type=Path)
    parser.add_argument("--plain-stats",action="store_true",help="Replace item stat formulas with ordinary tooltip-style text")
    parser.add_argument("--out",type=Path)
    args = parser.parse_args()
    target = args.out or args.workbook
    if args.out and target.exists(): raise FileExistsError(target)
    previous = read_previous(args.workbook)
    if args.plain_stats:
        write_plain_stats(args.workbook,target,previous)
        return
    if previous["Предметы"] and "Все статы" in previous["Предметы"][0] and previous["Способности"] and "Уровни" in previous["Способности"][0]:
        print("Workbook already has item stat descriptions and consolidated abilities: "+str(args.workbook))
        return
    if args.catalog is None:
        parser.error("--catalog is required unless --plain-stats is used")
    data = json.loads(args.catalog.read_text(encoding="utf-8"))
    concepts = json.loads(Path(__file__).with_name("job_item_concepts.json").read_text(encoding="utf-8"))
    with ZipFile(args.workbook) as archive:
        parts = {name:archive.read(name) for name in archive.namelist()}
    groups,points,ids = revise(parts,previous,data,concepts)
    invalidate_calculation_chain(parts)
    with tempfile.TemporaryDirectory(prefix=".balance-refine-",dir=target.parent) as folder:
        temporary = Path(folder)/target.name
        with ZipFile(temporary,"w",compression=ZIP_DEFLATED,compresslevel=7) as archive:
            for name,payload in parts.items(): archive.writestr(name,payload)
        count = verify(temporary,previous,groups,points,ids)
        if target==args.workbook:
            backup = target.with_name(target.stem+"_before_ability_merge.xlsx")
            if backup.exists(): backup = target.with_name(target.stem+"_backup_"+datetime.now().strftime("%Y%m%d_%H%M%S")+".xlsx")
            shutil.copy2(target,backup)
            print("Backup: "+str(backup))
        temporary.replace(target)
    print(f"Updated: {target}; 66 items with plain stat descriptions; {len(groups)} non-item abilities, one row per ability; {count} formulas verified. Inputs and item ability Power preserved.")


def write_plain_stats(source,target,previous):
    with ZipFile(source) as archive:
        parts = {name:archive.read(name) for name in archive.namelist()}
    files = part_names(parts)
    root = ET.fromstring(parts[files["Предметы"]])
    stats = {row["Ключ"]:row for row in previous["Статы предметов"]}
    rows = root.findall("s:sheetData/s:row",NS)[1:]
    for row,item in zip(rows,previous["Предметы"]):
        address = "E"+row.attrib["r"]
        old = next(c for c in row if c.attrib["r"]==address)
        position = list(row).index(old)
        row.remove(old)
        node = text_cell(row,address,stat_summary(stats[item["Ключ"]]),7)
        row.remove(node)
        row.insert(position,node)
    parts[files["Предметы"]] = xml_bytes(root)
    guide = ET.fromstring(parts[files["Как работать"]])
    for row,values in zip(guide.findall("s:sheetData/s:row",NS)[1:],previous["Как работать"]):
        if values["Раздел"]=="Характеристики":
            for old in list(row)[1:]: row.remove(old)
            number = row.attrib["r"]
            text_cell(row,"B"+number,"Текстовые бонусы предмета")
            text_cell(row,"C"+number,"В столбце «Все статы» перечислены отдельные бонусы, как в игровой подсказке: +80 HP, +5 брони. Это обычный редактируемый текст, без суммирования и формул. Числа для расчёта Power редактируются отдельно на листе «Статы предметов».")
    parts[files["Как работать"]] = xml_bytes(guide)
    invalidate_calculation_chain(parts)
    with tempfile.TemporaryDirectory(prefix=".plain-stats-",dir=target.parent) as folder:
        temporary = Path(folder)/target.name
        with ZipFile(temporary,"w",compression=ZIP_DEFLATED,compresslevel=7) as archive:
            for name,payload in parts.items(): archive.writestr(name,payload)
        result = read_previous(temporary)
        assert len(result["Предметы"])==len(previous["Предметы"])
        for old,new in zip(previous["Предметы"],result["Предметы"]):
            for heading in old:
                if heading!="Все статы": assert old[heading]==new[heading],heading
            assert new["Все статы"]==stat_summary(stats[new["Ключ"]])
        for name in previous:
            if name not in ("Предметы","Как работать"): assert previous[name]==result[name],name
        with ZipFile(temporary) as archive:
            assert archive.testzip() is None
            for name in archive.namelist():
                if name.endswith((".xml",".rels")): ET.fromstring(archive.read(name))
        assert all(next(c for c in row if c.attrib["r"]=="E"+row.attrib["r"]).find("s:f",NS) is None for row in rows)
        if target==source:
            backup = source.with_name(source.stem+"_before_plain_stats.xlsx")
            if backup.exists(): backup = source.with_name(source.stem+"_backup_"+datetime.now().strftime("%Y%m%d_%H%M%S")+".xlsx")
            shutil.copy2(source,backup)
            print("Backup: "+str(backup))
        temporary.replace(target)
    print(f"Updated: {target}; {len(rows)} plain-text stat descriptions, no formulas or stat aggregation in that column. Other data preserved.")


if __name__ == "__main__":
    main()
