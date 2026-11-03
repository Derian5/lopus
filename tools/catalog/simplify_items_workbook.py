"""Revise the Items sheet while preserving existing designer inputs and sheets."""
from __future__ import annotations

import argparse
from collections import Counter
from datetime import datetime
import json
import math
from pathlib import Path
import posixpath
import re
import shutil
import tempfile
import xml.etree.ElementTree as ET
from zipfile import ZipFile, ZIP_DEFLATED

from build_workbook import MAIN, REL, Formula, column_name, xml_bytes, invalidate_calculation_chain
from build_balance_workbook import read_previous
from formula_check import Calculator

ET.register_namespace("", MAIN)
ET.register_namespace("r", REL)
NS = {"s": MAIN}
KEEP = {1:1, 2:2, 3:3, 4:4, 5:5, 6:6, 7:7, 14:8, 15:9}
HEADERS = ["Предмет", "Кому", "Статус", "Цена G", "Статы P", "Навык P", "Power / 1", "Способность", "Ключ"]


def part_names(parts):
    rels = {r.attrib["Id"]:r.attrib["Target"] for r in ET.fromstring(parts["xl/_rels/workbook.xml.rels"])}
    return {s.attrib["name"]:posixpath.normpath("xl/"+rels[s.attrib[f"{{{REL}}}id"]])
            for s in ET.fromstring(parts["xl/workbook.xml"]).findall("s:sheets/s:sheet",NS)}


def text_cell(row, address, text, style=2):
    node = ET.SubElement(row, f"{{{MAIN}}}c", r=address, t="inlineStr", s=str(style))
    element = ET.SubElement(ET.SubElement(node, f"{{{MAIN}}}is"), f"{{{MAIN}}}t")
    element.set("{http://www.w3.org/XML/1998/namespace}space", "preserve")
    element.text = text
    return node


def fmt(value):
    return f"{value:g}" if isinstance(value,(int,float)) else str(value)


def descriptions(data, concepts, previous):
    skills = {row["Ключ"]:row for row in previous["Способности"]}
    parameters = {}
    for row in previous["Параметры навыков"]:
        ability_key = str(row["Ключ"]).split(":",1)[0]
        parameters.setdefault(ability_key,[]).append(row)
    ability_defs = {a["id"]:a for a in data["abilities"]}

    def skill_text(key, fallback_name, fallback_description, fallback_kind, fallback_cd):
        row = skills.get(key,{})
        name = row.get("Способность") or fallback_name
        kind = row.get("Тип") or fallback_kind
        body = row.get("Текст / механика") or fallback_description
        cd = row.get("КД с",fallback_cd)
        header = [f"{name} — {kind}"]
        numbers = []
        if cd or kind == "Активная":
            numbers.append(f"КД: {fmt(cd or 0)} с (личный)")
        if row.get("Радиус"):
            numbers.append(f"Радиус: {fmt(row['Радиус'])} px")
        if row.get("Дальность"):
            numbers.append(f"Дальность / поиск цели: {fmt(row['Дальность'])} px")
        if numbers:
            header.append(" · ".join(numbers))
        header.append(body)
        # All editable numeric effect characteristics stay in the same cell.
        entries = parameters.get(key,[])
        counts = Counter(p["Параметр"] for p in entries)
        detail = []
        for parameter in entries:
            label = parameter["Параметр"]
            if counts[label] > 1 and parameter.get("Контекст"):
                label += " (" + parameter["Контекст"] + ")"
            unit = " " + str(parameter["Ед."]) if parameter.get("Ед.") else ""
            detail.append(f"{label}: {fmt(parameter['Значение'])}{unit}")
        if detail:
            header.append("Параметры: " + "; ".join(detail) + ".")
        return "\n".join(header)

    result = {}
    for item in data["items"]:
        blocks = []
        for id_ in item["ability_ids"]:
            ability = ability_defs[id_]
            level = ability["levels"][0]
            blocks.append(skill_text(id_+"@1", ability["name"], level["description"],
                "Активная" if ability["kind"] == "ACTIVE" else "Пассивная", level["cooldown"]))
        result[item["id"]] = "\n\n".join(blocks) or "Дополнительной способности нет. Предмет даёт только характеристики."
    for item in concepts["items"]:
        result[item["id"]] = skill_text(item["id"]+".ability@1",item["ability"],item["description"],item["type"],item["cooldown"])
    return result


def update_table(parts, worksheet_part, headers, last_row):
    relationship = posixpath.join(posixpath.dirname(worksheet_part), "_rels", posixpath.basename(worksheet_part)+".rels")
    for link in ET.fromstring(parts[relationship]):
        if not link.attrib["Type"].endswith("/table"):
            continue
        target = posixpath.normpath(posixpath.join(posixpath.dirname(worksheet_part),link.attrib["Target"]))
        root = ET.fromstring(parts[target])
        ref = f"A1:{column_name(len(headers))}{last_row}"
        root.set("ref",ref)
        filters = root.find("s:autoFilter",NS)
        if filters is not None:
            filters.set("ref",ref)
            for child in list(filters):
                # Old active filters on deleted columns must not survive.
                filters.remove(child)
        columns = root.find("s:tableColumns",NS)
        columns.clear()
        columns.set("count",str(len(headers)))
        for index,header in enumerate(headers,1):
            ET.SubElement(columns,f"{{{MAIN}}}tableColumn",id=str(index),name=header)
        parts[target] = xml_bytes(root)


def revise(parts, source, data, concepts):
    previous = read_previous(source)
    files = part_names(parts)
    path = files["Предметы"]
    root = ET.fromstring(parts[path])
    rows = root.findall("s:sheetData/s:row",NS)
    texts = descriptions(data,concepts,previous)
    item_rows = previous["Предметы"]
    assert len(rows)-1 == len(item_rows) == 66
    cols = root.find("s:cols",NS)
    cols.clear()
    for index,width in enumerate([27,15,11,9,10,10,11,68,25],1):
        ET.SubElement(cols,f"{{{MAIN}}}col",min=str(index),max=str(index),width=str(width),customWidth="1",**({"hidden":"1"} if index==9 else {}))
    for number,row in enumerate(rows,1):
        row.set("spans","1:9")
        if number==1:
            for child in list(row): row.remove(child)
            for col,header in enumerate(HEADERS,1):
                text_cell(row,f"{column_name(col)}1",header,1)
            continue
        old_cells = list(row)
        for child in old_cells: row.remove(child)
        for cell in old_cells:
            letters = re.match(r"[A-Z]+",cell.attrib["r"]).group()
            old_column = 0
            for char in letters: old_column = old_column*26+ord(char)-64
            if old_column not in KEEP or old_column==14:
                continue
            cell.set("r",column_name(KEEP[old_column])+str(number))
            f = cell.find("s:f",NS)
            if f is not None:
                # The only moved dependency of retained formulas is the own-row key.
                f.text = re.sub(r"\$O(?=\d)","$I",f.text)
            row.append(cell)
        key = item_rows[number-2]["Ключ"]
        text = texts[key]
        text_cell(row,f"H{number}",text,7)
        children = sorted(list(row),key=lambda n: (len(re.match(r"[A-Z]+",n.attrib["r"]).group()),re.match(r"[A-Z]+",n.attrib["r"]).group()))
        for child in list(row): row.remove(child)
        for child in children: row.append(child)
        lines = sum(max(1,math.ceil(len(line)/64)) for line in text.split("\n"))
        row.set("ht",str(min(409,max(56,lines*14+10))))
        row.set("customHeight","1")
    root.find("s:dimension",NS).set("ref",f"A1:I{len(rows)}")
    for formatting in list(root.findall("s:conditionalFormatting",NS)):
        if not formatting.attrib.get("sqref","").startswith("G"):
            root.remove(formatting)
    validations = root.find("s:dataValidations",NS)
    if validations is not None:
        for validation in list(validations):
            if not validation.attrib["sqref"].startswith("D"):
                validations.remove(validation)
        validations.set("count",str(len(validations)))
    parts[path] = xml_bytes(root)
    update_table(parts,path,HEADERS,len(rows))

    # Remove instructions for the removed metrics, without touching other inputs.
    guide_path = files["Как работать"]
    guide = ET.fromstring(parts[guide_path])
    body = guide.find("s:sheetData",NS)
    removed = {"Цена и эффективность","Масштабирование Job","Целевой бюджет"}
    replacements = {
        "Пример предмета Job": ("Копьё: 4 АТК + 12% СА = 13.6 P", "Если оценить его способность в 6 P, итог станет 19.6 P на солдата. Это пример ввода оценки, не утверждённая стоимость способности."),
        "Power способности": ("Экспертная оценка на листе «Способности»", "Пустая оценка не означает нулевую силу: итог Power пока учитывает только известную часть. Заполняйте Power вручную в строках навыков; явный 0 — сознательная бесплатная оценка."),
        "Тексты": ("Полная механика предмета — в столбце «Способность»", "На листе «Предметы» полное описание, тип, КД, радиус и числовые параметры собраны в одной ячейке. Отдельных столбцов для характеристик способности здесь нет. Текст редактируется в этой ячейке; после будущих изменений чисел проверяйте формулировку."),
    }
    guide_values = previous["Как работать"]
    kept = [list(body)[0]]
    for xml_row,values in zip(list(body)[1:],guide_values):
        section = values["Раздел"]
        if section in removed: continue
        if section in replacements:
            cells = list(xml_row)
            for cell in cells[1:]: xml_row.remove(cell)
            for col,text in enumerate(replacements[section],2):
                text_cell(xml_row,f"{column_name(col)}0",text)
        kept.append(xml_row)
    for row in list(body): body.remove(row)
    for number,row in enumerate(kept,1):
        row.set("r",str(number))
        for cell in row:
            letters = re.match(r"[A-Z]+",cell.attrib["r"]).group()
            cell.set("r",letters+str(number))
        body.append(row)
    guide.find("s:dimension",NS).set("ref",f"A1:C{len(kept)}")
    parts[guide_path] = xml_bytes(guide)
    update_table(parts,guide_path,["Раздел","Значение / переход","Пояснение"],len(kept))
    workbook = ET.fromstring(parts["xl/workbook.xml"])
    calc = workbook.find("s:calcPr",NS)
    if calc is not None:
        calc.set("calcMode","auto")
        calc.set("fullCalcOnLoad","1")
    parts["xl/workbook.xml"] = xml_bytes(workbook)
    # Calculation chains are disposable; Excel rebuilds them after column changes.
    if "xl/calcChain.xml" in parts:
        del parts["xl/calcChain.xml"]
        for name in ("xl/_rels/workbook.xml.rels","[Content_Types].xml"):
            xml = ET.fromstring(parts[name])
            for entry in list(xml):
                if "calcChain" in str(entry.attrib): xml.remove(entry)
            parts[name] = xml_bytes(xml)


def check(path, original):
    data = read_previous(path)
    assert len(data["Предметы"]) == 66
    assert list(data["Предметы"][0]) == HEADERS
    for old,new in zip(original["Предметы"],data["Предметы"]):
        for column in HEADERS[:7]+["Ключ"]:
            assert old[column] == new[column], (old["Предмет"],column)
        assert len(new["Способность"]) > 40
    for sheet in original:
        if sheet not in ("Предметы","Как работать"):
            assert original[sheet] == data[sheet], "Changed designer inputs on " + sheet
    with ZipFile(path) as archive:
        assert archive.testzip() is None
        parts = {name:archive.read(name) for name in archive.namelist()}
        for name,payload in parts.items():
            if name.endswith((".xml",".rels")): ET.fromstring(payload)
        cells = {}
        for sheet,part in part_names(parts).items():
            for row in ET.fromstring(parts[part]).findall("s:sheetData/s:row",NS):
                for cell in row.findall("s:c",NS):
                    value = cell.find("s:v",NS)
                    if cell.attrib.get("t")=="inlineStr":
                        cached = "".join(cell.find("s:is",NS).itertext())
                    elif value is None: cached = None
                    elif cell.attrib.get("t")=="str": cached = value.text or ""
                    else: cached = float(value.text)
                    f = cell.find("s:f",NS)
                    cells[(sheet,cell.attrib["r"])] = Formula(f.text,cached) if f is not None else cached
        calculator = Calculator(cells)
        count = 0
        for (sheet,address),value in cells.items():
            if isinstance(value,Formula):
                actual = calculator.get(sheet,address)
                assert math.isclose(actual,value.cached,abs_tol=1e-6) if isinstance(value.cached,(int,float)) else actual==value.cached, (sheet,address)
                count += 1
        return count


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("workbook",type=Path)
    parser.add_argument("--catalog",type=Path,required=True)
    parser.add_argument("--out",type=Path)
    args = parser.parse_args()
    target = args.out or args.workbook
    if args.out and target.exists(): raise FileExistsError(target)
    original = read_previous(args.workbook)
    data = json.loads(args.catalog.read_text(encoding="utf-8"))
    concepts = json.loads(Path(__file__).with_name("job_item_concepts.json").read_text(encoding="utf-8"))
    with ZipFile(args.workbook) as archive:
        parts = {name:archive.read(name) for name in archive.namelist()}
    revise(parts,args.workbook,data,concepts)
    invalidate_calculation_chain(parts)
    with tempfile.TemporaryDirectory(prefix=".items-revision-",dir=target.parent) as directory:
        temporary = Path(directory)/target.name
        with ZipFile(temporary,"w",compression=ZIP_DEFLATED,compresslevel=7) as archive:
            for name,payload in parts.items(): archive.writestr(name,payload)
        formulas = check(temporary,original)
        if target == args.workbook:
            backup = target.with_name(target.stem+"_before_items_revision.xlsx")
            if backup.exists(): backup = target.with_name(target.stem+"_backup_"+datetime.now().strftime("%Y%m%d_%H%M%S")+".xlsx")
            shutil.copy2(target,backup)
            print("Backup: " + str(backup))
        temporary.replace(target)
    print(f"Updated: {target}; 66 items, 8 visible columns, {formulas} verified formulas. Other sheets and existing inputs preserved.")


if __name__ == "__main__":
    main()
