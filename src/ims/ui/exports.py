"""Report exports: Excel workbooks (openpyxl) and PDF documents (Qt).

A report is one or more tables. Excel gets one sheet per table with typed numbers, bold
headers, frozen header rows and sensible column widths, so management can filter and
total it. PDF gets a printable A4 landscape document with the same tables.
"""

from __future__ import annotations

import html
from collections.abc import Sequence
from dataclasses import dataclass, field
from datetime import date, datetime
from decimal import Decimal
from pathlib import Path

from openpyxl import Workbook
from openpyxl.styles import Alignment, Font, PatternFill
from openpyxl.utils import get_column_letter
from PySide6.QtCore import QMarginsF, QSizeF
from PySide6.QtGui import QPageLayout, QPageSize, QPdfWriter, QTextDocument

Cell = str | int | float | Decimal | date | None
HEADER_FILL = PatternFill("solid", fgColor="E8EEFB")


@dataclass(frozen=True, slots=True)
class Table:
    title: str
    headers: Sequence[str]
    rows: Sequence[Sequence[Cell]]
    note: str = ""
    numeric: frozenset[int] = field(default_factory=frozenset)  # right-aligned columns


def _excel_value(value: Cell) -> object:
    if isinstance(value, Decimal):
        return float(value)
    return value


def _sheet_name(title: str, used: set[str]) -> str:
    base = "".join(c for c in title if c not in "[]:*?/\\")[:31] or "Sheet"
    name, n = base, 2
    while name in used:
        suffix = f" ({n})"
        name, n = base[: 31 - len(suffix)] + suffix, n + 1
    used.add(name)
    return name


def write_xlsx(path: Path, title: str, subtitle: str, tables: Sequence[Table]) -> Path:
    """Writes the report as an Excel workbook; returns the path written (``.xlsx``)."""
    if not tables:
        raise ValueError("nothing to export")
    path = path if path.suffix.lower() == ".xlsx" else path.with_suffix(".xlsx")
    book = Workbook()
    book.remove(book.active)  # type: ignore[arg-type]
    book.properties.title = title
    book.properties.creator = "Inventory Management"
    used: set[str] = set()
    for table in tables:
        sheet = book.create_sheet(_sheet_name(table.title, used))
        sheet.append([title])
        sheet.append([subtitle + (f" · {table.note}" if table.note else "")])
        sheet["A1"].font = Font(bold=True, size=14)
        sheet["A2"].font = Font(italic=True, color="555555")
        sheet.append([])
        sheet.append(list(table.headers))
        for cell in sheet[4]:
            cell.font = Font(bold=True)
            cell.fill = HEADER_FILL
            cell.alignment = Alignment(vertical="center")
        for row in table.rows:
            sheet.append([_excel_value(v) for v in row])
        sheet.freeze_panes = "A5"
        for index, header in enumerate(table.headers, start=1):
            values = [
                str(header),
                *(str(r[index - 1]) for r in table.rows if r[index - 1] is not None),
            ]
            sheet.column_dimensions[get_column_letter(index)].width = min(
                60, max(10, *map(len, values)) + 2
            )
            if index - 1 in table.numeric:
                for cells in sheet.iter_rows(min_row=5, min_col=index, max_col=index):
                    cells[0].alignment = Alignment(horizontal="right")
    path.parent.mkdir(parents=True, exist_ok=True)
    book.save(path)
    return path


def _html(title: str, subtitle: str, tables: Sequence[Table]) -> str:
    def cell(value: Cell) -> str:
        if value is None:
            return ""
        if isinstance(value, date):
            return value.strftime("%d %b %Y")
        return html.escape(str(value))

    parts = [
        "<html><head><style>",
        "body { font-family: 'Segoe UI', sans-serif; font-size: 9pt; color: #1d2433; }",
        "h1 { font-size: 16pt; margin: 0; } h2 { font-size: 12pt; margin: 14pt 0 4pt 0; }",
        "p.sub { color: #5b6476; margin: 2pt 0 8pt 0; }",
        "table { border-collapse: collapse; width: 100%; }",
        "th { background: #e8eefb; text-align: left; padding: 3pt 5pt;",
        "     border-bottom: 1px solid #b9c4dc; }",
        "td { padding: 3pt 5pt; border-bottom: 1px solid #e3e7ef; }",
        "td.num, th.num { text-align: right; }",
        "</style></head><body>",
        f"<h1>{html.escape(title)}</h1><p class='sub'>{html.escape(subtitle)}</p>",
    ]
    for table in tables:
        parts.append(f"<h2>{html.escape(table.title)}</h2>")
        if table.note:
            parts.append(f"<p class='sub'>{html.escape(table.note)}</p>")
        parts.append("<table><tr>")
        for i, header in enumerate(table.headers):
            cls = " class='num'" if i in table.numeric else ""
            parts.append(f"<th{cls}>{html.escape(header)}</th>")
        parts.append("</tr>")
        for row in table.rows:
            parts.append("<tr>")
            for i, value in enumerate(row):
                cls = " class='num'" if i in table.numeric else ""
                parts.append(f"<td{cls}>{cell(value)}</td>")
            parts.append("</tr>")
        if not table.rows:
            parts.append(f"<tr><td colspan='{len(table.headers)}'>Nothing to show.</td></tr>")
        parts.append("</table>")
    stamp = datetime.now().astimezone().strftime("%d %b %Y %H:%M")
    parts.append(f"<p class='sub'>Generated by Inventory Management on {stamp}.</p>")
    parts.append("</body></html>")
    return "".join(parts)


def write_pdf(path: Path, title: str, subtitle: str, tables: Sequence[Table]) -> Path:
    """Writes the report as an A4 landscape PDF; returns the path written (``.pdf``)."""
    if not tables:
        raise ValueError("nothing to export")
    path = path if path.suffix.lower() == ".pdf" else path.with_suffix(".pdf")
    path.parent.mkdir(parents=True, exist_ok=True)
    writer = QPdfWriter(str(path))
    writer.setPageLayout(
        QPageLayout(
            QPageSize(QPageSize.PageSizeId.A4),
            QPageLayout.Orientation.Landscape,
            QMarginsF(12, 12, 12, 12),
            QPageLayout.Unit.Millimeter,
        )
    )
    writer.setResolution(300)
    writer.setTitle(title)
    writer.setCreator("Inventory Management")
    document = QTextDocument()
    document.setHtml(_html(title, subtitle, tables))
    rect = writer.pageLayout().paintRectPixels(writer.resolution())
    document.setPageSize(QSizeF(rect.width(), rect.height()))
    document.print_(writer)
    return path
