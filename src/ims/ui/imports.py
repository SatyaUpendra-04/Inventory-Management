"""Reading an equipment spreadsheet (.xlsx or .csv) into cells, and writing the template.

The rules for what the cells mean live in ``application/equipment_import.py``; this module
only deals with files.
"""

from __future__ import annotations

import csv
import io
from collections.abc import Sequence
from pathlib import Path
from typing import Any

from openpyxl import Workbook, load_workbook
from openpyxl.styles import Alignment, Font, PatternFill
from openpyxl.utils import get_column_letter
from openpyxl.worksheet.datavalidation import DataValidation

from ims.application.equipment_import import COLUMNS, MAX_ROWS, GridRows, ImportFileError

EXCEL = {".xlsx", ".xlsm"}
CSV = {".csv", ".txt"}
DATE_KEYS = {"acquired_on", "warranty_until", "insurance_until", "calibration_until"}
TEXT_KEYS = {"tag", "serial", "uin", "insurance", "calibration"}  # keep leading zeros


def read_grid(path: Path) -> list[list[Any]]:
    """Every row of the equipment sheet as a list of cell values."""
    suffix = path.suffix.lower()
    if suffix in EXCEL:
        return _read_excel(path)
    if suffix in CSV:
        return _read_csv(path)
    if suffix == ".xls":
        raise ImportFileError(
            "Old Excel files (.xls) cannot be read. In Excel use File, Save As, "
            "Excel Workbook (.xlsx), then import that."
        )
    raise ImportFileError("Choose an Excel workbook (.xlsx) or a CSV file (.csv).")


def _read_excel(path: Path) -> list[list[Any]]:
    try:
        book = load_workbook(path, read_only=True, data_only=True)
    except Exception as e:  # openpyxl raises many kinds for a damaged or locked file
        raise ImportFileError(
            f"{path.name} could not be opened as an Excel workbook. If it is open in Excel, "
            f"save and close it, then try again. ({e.__class__.__name__})"
        ) from e
    try:
        sheet = book["Equipment"] if "Equipment" in book.sheetnames else book.worksheets[0]
        grid: list[list[Any]] = []
        for row in sheet.iter_rows(values_only=True):
            grid.append(list(row))
            if len(grid) > MAX_ROWS + 20:
                break
        return grid
    finally:
        book.close()


def _read_csv(path: Path) -> list[list[Any]]:
    raw = path.read_bytes()
    for encoding in ("utf-8-sig", "cp1252"):  # Excel on Windows saves CSV as either
        try:
            text = raw.decode(encoding)
            break
        except UnicodeDecodeError:
            continue
    else:
        raise ImportFileError(f"{path.name} is not a readable text file.")
    try:
        dialect: Any = csv.Sniffer().sniff(text[:4096], delimiters=",;\t")
    except csv.Error:
        dialect = csv.excel
    return [list(row) for row in csv.reader(io.StringIO(text), dialect)]


def write_tags(source: Path, target: Path, grid: GridRows, tags: dict[int, str]) -> Path:
    """A copy of the imported file with the tags it was given written into "Asset tag"
    (added as a new column if the file had none), so importing it again changes nothing."""
    column = grid.columns.get("tag")
    if source.suffix.lower() in EXCEL:
        book = load_workbook(source)
        sheet = book["Equipment"] if "Equipment" in book.sheetnames else book.worksheets[0]
        if column is None:
            column = sheet.max_column + 1
            sheet.cell(row=grid.header_row, column=column, value="Asset tag")
        for row, tag in tags.items():
            cell = sheet.cell(row=row, column=column)
            if not cell.value:
                cell.value = tag
        target = target.with_suffix(source.suffix.lower())
        book.save(target)
        return target
    lines = _read_csv(source)
    if column is None:
        lines[grid.header_row - 1].append("Asset tag")
        column = len(lines[grid.header_row - 1])
    for row, tag in tags.items():
        line = lines[row - 1]
        line.extend([""] * (column - len(line)))
        if not str(line[column - 1]).strip():
            line[column - 1] = tag
    target = target.with_suffix(".csv")
    with target.open("w", newline="", encoding="utf-8-sig") as handle:
        csv.writer(handle).writerows(lines)
    return target


# ------------------------------------------------------------------------- template

_HEAD = PatternFill("solid", fgColor="1F4E79")
_REQUIRED = PatternFill("solid", fgColor="C55A11")
_EXAMPLE = PatternFill("solid", fgColor="EAF1FB")
_WHITE = Font(bold=True, color="FFFFFF")
_WIDTHS = {"kind": 30, "notes": 30, "home_site": 18, "calibration": 26, "insurance": 22}


def write_template(
    path: Path, kinds: Sequence[dict[str, str]], sites: Sequence[tuple[str, str, str]]
) -> Path:
    """The equipment import template: an Equipment sheet to fill in (with drop-downs for
    kind and home site), Instructions, the Kinds and Sites to choose from, and an Example."""
    book = Workbook()
    sheet = book.worksheets[0]
    sheet.title = "Equipment"
    _header(sheet)
    sheet.freeze_panes = "B2"
    rows = MAX_ROWS + 1
    for index, column in enumerate(COLUMNS, start=1):
        letter = get_column_letter(index)
        if column.key in DATE_KEYS:
            for r in range(2, 502):
                sheet[f"{letter}{r}"].number_format = "DD-MM-YYYY"
        if column.key in TEXT_KEYS:
            for r in range(2, 502):
                sheet[f"{letter}{r}"].number_format = "@"
    kind_col = get_column_letter(1)
    site_index = next(i for i, c in enumerate(COLUMNS, 1) if c.key == "home_site")
    site_col = get_column_letter(site_index)
    _drop_down(
        sheet,
        f"{kind_col}2:{kind_col}{rows}",
        f"=Kinds!$A$2:$A${len(kinds) + 1}",
        "Kind of equipment",
        "Pick a kind from the list (see the Kinds sheet).",
    )
    if sites:
        _drop_down(
            sheet,
            f"{site_col}2:{site_col}{rows}",
            f"=Sites!$A$2:$A${len(sites) + 1}",
            "Home site",
            "Pick a site code from the list (see the Sites sheet).",
        )

    # Instructions
    guide = book.create_sheet("Instructions")
    guide.append(["How to fill in the Equipment sheet"])
    guide["A1"].font = Font(bold=True, size=14)
    for line in (
        "One row per item. Do not change the first row (the column names).",
        "Columns marked * must be filled. Leave any other column empty if you do not know it.",
        "Pick 'Kind of equipment' and 'Home site' from the drop-downs.",
        "Write dates day first: 15-03-2025.",
        "Leave 'Asset tag' empty to get the next free tag automatically.",
        "Items already in the app (same tag, or same serial number) are skipped, so the same "
        "file can be imported again safely. Items without a serial number need an asset tag "
        "for this to work.",
        "GCP banners are not imported here: record them on the GCP stock page.",
        "In the app: Equipment, Import…, choose this file, check the preview, then Import.",
    ):
        guide.append([f"•  {line}"])
    guide.append([])
    guide.append(["Column", "Must it be filled?", "What to enter", "Example"])
    head_row = guide.max_row
    for cell in guide[head_row]:
        cell.font, cell.fill = _WHITE, _HEAD
    for column in COLUMNS:
        guide.append([column.header, column.required, column.help, column.example])
    for letter, width in zip("ABCD", (32, 22, 80, 22), strict=True):
        guide.column_dimensions[letter].width = width
    for row in guide.iter_rows(min_row=head_row + 1):
        row[2].alignment = Alignment(wrap_text=True, vertical="top")

    # Kinds and Sites to choose from
    kinds_sheet = book.create_sheet("Kinds")
    kinds_sheet.append(["Kind of equipment", "Tag starts with", "Serial number",
                        "Usage it counts", "Documents it needs"])  # fmt: skip
    for k in kinds:
        kinds_sheet.append([k["kind"], k["prefix"], k["serial"], k["usage"], k["documents"]])
    _style_list(kinds_sheet, (32, 16, 16, 28, 32))
    sites_sheet = book.create_sheet("Sites")
    sites_sheet.append(["Site code", "Name", "Type"])
    for code, name, kind in sites:
        sites_sheet.append([code, name, kind])
    _style_list(sites_sheet, (18, 36, 16))

    # Example (on its own sheet so it is never imported by mistake)
    example = book.create_sheet("Example")
    _header(example)
    samples = (
        {"kind": "Drone airframe", "serial": "1581F5FHD2310", "make": "DJI",
         "model": "Matrice 350 RTK",
         "home_site": "MAIN-STORE", "acquired_on": "15-03-2025", "warranty_until": "14-03-2027",
         "hours": "48.25", "cycles": "130", "landings": "131", "uin": "UA0123456789",
         "insurance": "POL-77812", "insurance_until": "31-03-2026"},
        {"kind": "Drone flight battery", "serial": "TB65-2391", "make": "DJI", "model": "TB65",
         "home_site": "MAIN-STORE", "cycles": "42", "notes": "Pair with TB65-2392"},
        {"kind": "DGPS receiver (base / rover)", "serial": "6034F00123", "make": "Trimble",
         "model": "R12i", "home_site": "MAIN-STORE", "calibration": "CAL-2025-118",
         "calibration_until": "30-06-2026"},
        {"kind": "Tripod", "tag": "TRP-0005", "make": "Leica", "model": "GST120",
         "home_site": "MAIN-STORE"},
    )  # fmt: skip
    for sample in samples:
        example.append([sample.get(c.key, "") for c in COLUMNS])
    for row in example.iter_rows(min_row=2):
        for cell in row:
            cell.fill = _EXAMPLE

    path.parent.mkdir(parents=True, exist_ok=True)
    book.save(path)
    return path


def _drop_down(sheet: Any, cells: str, source: str, title: str, message: str) -> None:
    """A list to pick from; anything else typed in is refused by Excel with ``message``."""
    rule = DataValidation(type="list", formula1=source, allow_blank=True,
                          showErrorMessage=True, errorTitle=title, error=message)  # fmt: skip
    sheet.add_data_validation(rule)
    rule.add(cells)


def _header(sheet: Any) -> None:
    sheet.append([c.header for c in COLUMNS])
    for index, column in enumerate(COLUMNS, start=1):
        cell = sheet.cell(row=1, column=index)
        cell.font = _WHITE
        cell.fill = _REQUIRED if column.required == "yes" else _HEAD
        cell.alignment = Alignment(wrap_text=True, vertical="center")
        sheet.column_dimensions[get_column_letter(index)].width = _WIDTHS.get(column.key, 16)
    sheet.row_dimensions[1].height = 32


def _style_list(sheet: Any, widths: Sequence[int]) -> None:
    for cell in sheet[1]:
        cell.font, cell.fill = _WHITE, _HEAD
    for index, width in enumerate(widths, start=1):
        sheet.column_dimensions[get_column_letter(index)].width = width
    sheet.freeze_panes = "A2"
