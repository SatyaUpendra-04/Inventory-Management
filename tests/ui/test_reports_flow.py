"""Dashboard and reports driven through the view-models with the real QML loaded."""

from __future__ import annotations

from pathlib import Path

import pytest
from openpyxl import load_workbook
from PySide6.QtCore import QObject, Qt, QUrl

from ims.ui.app import UiContext
from tests.ui.conftest import settle, warnings_of
from tests.ui.test_operations_flow import World, create_project

pytestmark = pytest.mark.ui


@pytest.fixture
def world(ui: UiContext) -> World:
    return World(ui)


def fly_and_return(ui: UiContext, world: World) -> None:
    """Checks the kit out, logs a 45-minute flight (320 images) and a survey, returns it."""
    project = create_project(ui, world)
    ui.deployments.deploy({"projectId": project, "assetIds": world.equipment,
                           "crewIds": [world.pilot, world.surveyor], "gcpQuantity": "20",
                           "gcpSiteId": world.store, "deployedOn": "2026-11-08"})  # fmt: skip
    settle(ui)
    ui.projects.openProject(project)
    settle(ui)
    out = ui.projects.property("detail")["loggable"][0]
    ui.projects.logSortie({"deploymentId": out["deploymentId"], "droneId": world.drone,
                           "pilotId": world.pilot, "flownOn": "2026-11-08", "minutes": "45",
                           "batteryIds": [world.bat], "images": "320"})  # fmt: skip
    settle(ui)
    ui.projects.logSession({"deploymentId": out["deploymentId"], "surveyorId": world.surveyor,
                            "surveyedOn": "2026-11-08", "mode": "ppk", "baseId": world.base,
                            "roverIds": [world.rover], "hours": "3", "area": "40",
                            "points": "300", "fixRate": "96"})  # fmt: skip
    settle(ui)
    assert ui.projects.property("error") == "", ui.projects.property("error")
    ui.deployments.openDeployment(out["deploymentId"])
    settle(ui)
    back = ui.deployments.property("detail")
    lines = [{"assetId": i["assetId"], "condition": "ok"} for i in back["items"]]
    ui.deployments.returnEquipment(back["deploymentId"], back["version"],
                                   {"lines": lines, "gcpIssued": "20", "gcpReturned": "14",
                                    "returnSiteId": world.store})  # fmt: skip
    settle(ui, 300)
    assert ui.deployments.property("error") == "", ui.deployments.property("error")


def test_dashboard_shows_the_fleet(ui: UiContext, world: World) -> None:
    fly_and_return(ui, world)
    ui.shell.navigate("dashboard")
    settle(ui, 500)
    board = ui.reports.property("dashboard")
    assert board["total"] == 6 and board["available"] == 6 and board["availability"] == 100
    assert board["hours30"] == "45 min" and board["projectsActive"] == 1
    assert len(board["months"]) == 12 and board["months"][-1]["hours"] > 0
    assert board["gcpOnHand"] == 114 and board["gcpDays"] > 0
    assert {c["label"] for c in board["categories"]} >= {"Drones", "Batteries"}
    window = ui.engine.rootObjects()[0]
    pies = [
        o for o in window.findChildren(QObject) if o.metaObject().className().startswith("PieChart")
    ]
    assert len(pies) == 3
    status, kinds, _alerts = (p.property("slices").toVariant() for p in pies)
    assert [s["label"] for s in status] == ["Available"] and status[0]["value"] == 6
    assert sum(s["value"] for s in kinds) == 6 and len(kinds) <= 6
    # No system title bar: the app draws its own window buttons.
    assert window.flags() & Qt.WindowType.FramelessWindowHint
    assert any(
        o.metaObject().className().startswith("WindowControls")
        for o in window.findChildren(QObject)
    )
    assert warnings_of(ui) == []


def test_reports_switch_kinds_and_export(
    ui: UiContext, world: World, tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    opened: list[QUrl] = []
    monkeypatch.setattr("ims.ui.viewmodels.reports.QDesktopServices.openUrl", opened.append)
    fly_and_return(ui, world)
    ui.shell.navigate("reports")
    settle(ui, 500)
    assert [k["value"] for k in ui.reports.property("kinds")] == [
        "pilots",
        "surveyors",
        "projects",
        "gcp",
        "predictive",
    ]
    assert ui.reports.property("years")[0]["label"] == "FY 2026-27"
    table = ui.reports.property("table")
    ravi = next(r for r in table["rows"] if r[0] == "Ravi Kumar")
    assert "320" in ravi and len(table["spark"]) == len(table["rows"])
    for kind in ("surveyors", "projects", "gcp", "predictive"):
        ui.reports.setKind(kind)
        settle(ui, 300)
        assert ui.reports.property("error") == "", (kind, ui.reports.property("error"))
        assert ui.reports.property("kind") == kind and ui.reports.property("table")["headers"]
    ui.reports.setKind("nonsense")
    settle(ui)
    assert ui.reports.property("kind") == "pilots"
    ui.reports.setYear("2026-04-01")
    settle(ui)

    workbook = tmp_path / "pilots.xlsx"
    ui.reports.export("xlsx", QUrl.fromLocalFile(str(workbook)).toString())
    settle(ui, 300)
    assert workbook.exists() and opened and opened[-1].toLocalFile().endswith("pilots.xlsx")
    sheet = load_workbook(workbook).worksheets[0]
    assert sheet["A1"].value == "Pilot hours" and sheet["A2"].value.startswith("FY 2026-27")
    pdf = tmp_path / "pilots.pdf"
    ui.reports.export("pdf", QUrl.fromLocalFile(str(pdf)).toString())
    settle(ui, 500)
    assert pdf.read_bytes().startswith(b"%PDF")
    assert warnings_of(ui) == []
