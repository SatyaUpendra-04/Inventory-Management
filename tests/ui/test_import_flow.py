"""Equipment import through the Equipment page's Import sheet, with the real QML loaded."""

from __future__ import annotations

from pathlib import Path

import pytest
from openpyxl import load_workbook
from PySide6.QtCore import QMetaObject, QObject, QUrl

from ims.ui.app import UiContext
from tests.ui.conftest import settle, warnings_of

pytestmark = pytest.mark.ui


def url(path: Path) -> str:
    return QUrl.fromLocalFile(str(path)).toString()


def test_template_check_import_and_save_with_tags(
    ui: UiContext, tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    opened: list[QUrl] = []
    monkeypatch.setattr(
        "ims.ui.viewmodels.equipment_import.QDesktopServices.openUrl", opened.append
    )
    ui.sites.create(
        {"code": "MAIN-STORE", "name": "Main store", "kind": "store", "status": "active"}
    )
    settle(ui)
    ui.shell.navigate("equipment")
    settle(ui, 400)
    window = ui.engine.rootObjects()[0]
    sheet = next(o for o in window.findChildren(QObject)
                 if o.metaObject().className().startswith("ImportEquipmentSheet"))  # fmt: skip
    QMetaObject.invokeMethod(sheet, "start")
    settle(ui, 300)
    importer = ui.importer
    assert importer.property("stage") == "start" and importer.property("canImport")

    template = tmp_path / "template"  # the .xlsx ending is added
    importer.downloadTemplate(url(template))
    settle(ui, 400)
    book = load_workbook(tmp_path / "template.xlsx")
    assert book.sheetnames == ["Equipment", "Instructions", "Kinds", "Sites", "Example"]
    assert [r[0].value for r in book["Sites"].iter_rows(min_row=2)] == ["MAIN-STORE"]
    assert opened and opened[-1].toLocalFile().endswith("template.xlsx")

    sheet_rows = book["Equipment"]
    for r, values in enumerate((("Tripod", None, None, "Leica"),
                                ("Drone flight battery", None, "TB-1", "DJI"),
                                ("Hovercraft", None, None, None)), start=2):  # fmt: skip
        for c, value in enumerate(values, start=1):
            sheet_rows.cell(row=r, column=c, value=value)
    filled = tmp_path / "filled.xlsx"
    book.save(filled)

    importer.check(url(filled))
    settle(ui, 400)
    assert importer.property("stage") == "preview"
    assert importer.property("counts")["ready"] == 2 and importer.property("counts")["problem"] == 1
    rows = importer.property("rows")
    assert rows[0]["statusKind"] == "danger" and "Hovercraft" in rows[0]["problems"][0]
    assert any(r["warnings"] for r in rows)  # the tripod has no serial or tag
    importer.importReady()
    settle(ui, 500)
    assert importer.property("stage") == "done"
    assert importer.property("summary").startswith("Imported 2 items")
    assert ui.equipment.property("total") == 2
    assert importer.property("canSaveTags")

    tagged = tmp_path / "tagged.xlsx"
    importer.saveWithTags(url(tagged))
    settle(ui, 400)
    tags = [c.value for c in load_workbook(tagged)["Equipment"]["B"][1:4]]
    assert tags == ["TRP-0001", "BAT-0001", None]
    importer.check(url(tagged))
    settle(ui, 400)
    assert importer.property("counts")["ready"] == 0 and importer.property("counts")["exists"] == 2

    importer.check(url(tmp_path / "missing.xls"))
    settle(ui, 300)
    assert ".xls" in importer.property("error") and "Save As" in importer.property("error")
    assert warnings_of(ui) == []
