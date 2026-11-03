"""Read edited item prose from the workbook without modifying it."""
import argparse
import json
from pathlib import Path
import re

from build_balance_workbook import read_previous


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("workbook",type=Path)
    parser.add_argument("--baseline",type=Path)
    parser.add_argument("--out",type=Path,required=True)
    args = parser.parse_args()
    sheets = read_previous(args.workbook)
    baseline = read_previous(args.baseline) if args.baseline else {}
    previous = {row.get("Ключ"):row for row in baseline.get("Предметы",[])}
    rows = []
    for row in sheets["Предметы"]:
        key = row.get("Ключ")
        old = previous.get(key,{})
        rows.append({"id":key,"name":row.get("Предмет"),"owner":row.get("Кому"),"status":row.get("Статус"),
            "price":row.get("Цена G"),"stats":row.get("Все статы"),"description":row.get("Способность"),
            "description_changed":row.get("Способность")!=old.get("Способность"),
            "contains_russian":bool(re.search("[А-Яа-яЁё]",row.get("Способность") or ""))})
    report = {"workbook":str(args.workbook),"items":rows,"sheets":{name:len(values) for name,values in sheets.items()}}
    args.out.write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding="utf-8")
    changed = [r for r in rows if r["description_changed"]]
    print(f"Read {len(rows)} items; changed descriptions: {len(changed)}; changed Job concepts: {sum(r['id'].startswith('concept.') for r in changed)}.")
    print("Review: "+str(args.out))


if __name__=="__main__":
    main()
