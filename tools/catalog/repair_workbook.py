"""Repair lost Excel MC namespace aliases, preserving all worksheet data."""
import argparse
from datetime import datetime
from pathlib import Path
import shutil
import tempfile
import xml.etree.ElementTree as ET
from zipfile import ZipFile, ZIP_DEFLATED

from build_workbook import repair_compatibility_namespaces, validate_compatibility_namespaces, invalidate_calculation_chain


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("workbook", type=Path)
    args = parser.parse_args()
    with ZipFile(args.workbook) as archive:
        assert archive.testzip() is None, "ZIP CRC failure"
        infos = archive.infolist()
        original = {info.filename: archive.read(info) for info in infos}
    repaired = dict(original)
    changed = []
    for name, data in original.items():
        if not name.endswith((".xml", ".rels")): continue
        repaired[name] = repair_compatibility_namespaces(data)
        # Only namespace declarations may change. All elements, attributes,
        # texts, cached values, formulas and styles must remain identical.
        assert ET.tostring(ET.fromstring(data)) == ET.tostring(ET.fromstring(repaired[name])), name
        if data != repaired[name]: changed.append(name)
    chain_removed = invalidate_calculation_chain(repaired)
    if not changed and not chain_removed:
        print("No missing compatibility namespace declarations found.")
        return
    with tempfile.TemporaryDirectory(prefix=".xlsx-repair-", dir=args.workbook.parent) as folder:
        temporary = Path(folder) / args.workbook.name
        with ZipFile(temporary, "w", compression=ZIP_DEFLATED) as archive:
            for info in infos:
                if info.filename in repaired: archive.writestr(info, repaired[info.filename])
        with ZipFile(temporary) as archive:
            assert archive.testzip() is None
            assert set(archive.namelist()) == set(repaired)
            for name in repaired:
                assert archive.read(name) == repaired[name]
                if name.endswith((".xml", ".rels")):
                    validate_compatibility_namespaces(archive.read(name))
        backup = args.workbook.with_name(args.workbook.stem + "_damaged_" + datetime.now().strftime("%Y%m%d_%H%M%S") + ".xlsx")
        if backup.exists(): raise FileExistsError(backup)
        shutil.copy2(args.workbook, backup)
        temporary.replace(args.workbook)
    print(f"Repaired {len(changed)} XML parts; all cell data and formulas preserved.")
    if chain_removed: print("Removed obsolete calculation-chain cache; Excel will rebuild it from the unchanged formulas.")
    print(f"Original retained: {backup}")
    for name in changed: print("  " + name)


if __name__ == "__main__":
    main()
