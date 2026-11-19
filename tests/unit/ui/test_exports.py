from __future__ import annotations

from datetime import date
from decimal import Decimal
from pathlib import Path

import pytest
from openpyxl import load_workbook
from PySide6.QtWidgets import QApplication

from ims.ui.exports import Table, write_pdf, write_xlsx

TABLES = [
    Table(
        "Pilots",
        ["Pilot", "Flights", "Hours", "Since"],
        [
            ["Ravi Kumar", 12, Decimal("18.25"), date(2026, 4, 1)],
            ["Anita <Das>", 0, Decimal(0), None],
        ],
        note="FY 2026-27",
        numeric=frozenset({1, 2}),
    ),
    Table("Pilots", ["Empty"], []),  # a second sheet with the same name
]


def test_excel_has_typed_values_and_one_sheet_per_table(tmp_path: Path) -> None:
    written = write_xlsx(tmp_path / "report", "Pilot report", "FY 2026-27", TABLES)
    assert written.suffix == ".xlsx"
    book = load_workbook(written)
    assert book.sheetnames == ["Pilots", "Pilots (2)"]
    sheet = book["Pilots"]
    assert sheet["A1"].value == "Pilot report" and sheet["A2"].value == "FY 2026-27 · FY 2026-27"
    assert [c.value for c in sheet[4]] == ["Pilot", "Flights", "Hours", "Since"]
    assert sheet["B5"].value == 12 and sheet["C5"].value == 18.25
    assert sheet.freeze_panes == "A5"


def test_pdf(qapp: QApplication, tmp_path: Path) -> None:
    written = write_pdf(tmp_path / "report.pdf", "Pilot report", "FY 2026-27", TABLES)
    assert written.read_bytes().startswith(b"%PDF")


def test_nothing_to_export(tmp_path: Path) -> None:
    with pytest.raises(ValueError):
        write_xlsx(tmp_path / "x", "t", "s", [])
    with pytest.raises(ValueError):
        write_pdf(tmp_path / "x", "t", "s", [])
