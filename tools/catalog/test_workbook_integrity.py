"""Regression checks for Excel-edited workbooks rewritten with ElementTree."""
import unittest
import xml.etree.ElementTree as ET

from build_workbook import (MAIN, MC, EXCEL_COMPAT_NAMESPACES, xml_bytes,
    repair_compatibility_namespaces, validate_compatibility_namespaces,
    invalidate_calculation_chain)


class WorkbookIntegrityTest(unittest.TestCase):
    def test_roundtrip_keeps_ignorable_namespace_aliases(self):
        declarations = " ".join(f'xmlns:{p}="{uri}"' for p, uri in EXCEL_COMPAT_NAMESPACES.items())
        original = (f'<worksheet xmlns="{MAIN}" xmlns:mc="{MC}" {declarations} '
                    'mc:Ignorable="x14ac xr xr2 xr3" xr:uid="unchanged">'
                    '<sheetData><row r="1"><c r="A1"><f>SUM(B1:C1)</f><v>7</v></c>'
                    '</row></sheetData></worksheet>').encode()
        root = ET.fromstring(original)
        broken = ET.tostring(root)
        with self.assertRaisesRegex(ValueError, "Undeclared"):
            validate_compatibility_namespaces(broken)
        fixed = xml_bytes(root)
        validate_compatibility_namespaces(fixed)
        self.assertEqual(ET.tostring(root), ET.tostring(ET.fromstring(fixed)))
        self.assertEqual(repair_compatibility_namespaces(fixed), fixed)

    def test_unknown_missing_alias_is_not_silently_discarded(self):
        data = f'<worksheet xmlns="{MAIN}" xmlns:mc="{MC}" mc:Ignorable="customUnknown"/>'.encode()
        with self.assertRaisesRegex(ValueError, "Unknown"):
            repair_compatibility_namespaces(data)

    def test_calc_chain_cache_removal_preserves_cells_and_other_relationships(self):
        relationships = "http://schemas.openxmlformats.org/package/2006/relationships"
        parts = {
            "xl/_rels/workbook.xml.rels": (
                f'<Relationships xmlns="{relationships}">'
                '<Relationship Id="rId1" Type="office/worksheet" Target="worksheets/sheet1.xml"/>'
                '<Relationship Id="rId2" Type="office/calcChain" Target="calcChain.xml"/>'
                '</Relationships>').encode(),
            "[Content_Types].xml": (
                '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
                '<Override PartName="/xl/calcChain.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.calcChain+xml"/>'
                '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="worksheet"/>'
                '</Types>').encode(),
            "xl/calcChain.xml": f'<calcChain xmlns="{MAIN}"><c r="A1" i="1"/></calcChain>'.encode(),
            # Formula moved from A1 to B1: old chain must not survive this edit.
            "xl/worksheets/sheet1.xml": f'<worksheet xmlns="{MAIN}"><sheetData><row r="1"><c r="B1"><f>1+2</f><v>3</v></c></row></sheetData></worksheet>'.encode(),
            "xl/styles.xml": b"unchanged-style-data",
        }
        cells = parts["xl/worksheets/sheet1.xml"]
        self.assertTrue(invalidate_calculation_chain(parts))
        self.assertNotIn("xl/calcChain.xml", parts)
        self.assertEqual(parts["xl/worksheets/sheet1.xml"], cells)
        self.assertEqual(parts["xl/styles.xml"], b"unchanged-style-data")
        rels = ET.fromstring(parts["xl/_rels/workbook.xml.rels"])
        self.assertEqual([n.get("Id") for n in rels], ["rId1"])
        types = ET.fromstring(parts["[Content_Types].xml"])
        self.assertEqual([n.get("PartName") for n in types], ["/xl/worksheets/sheet1.xml"])
        self.assertFalse(invalidate_calculation_chain(parts))


if __name__ == "__main__":
    unittest.main()
