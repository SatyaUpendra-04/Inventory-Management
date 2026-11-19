"""Help, F1, the toolbar search, and opening an item from search or an alert, driven through
the view-models with the real QML loaded."""

from __future__ import annotations

import pytest
from PySide6.QtCore import QMetaObject, QObject

from ims.ui.app import UiContext
from tests.ui.conftest import settle, warnings_of
from tests.ui.test_operations_flow import World

pytestmark = pytest.mark.ui


def of_class(ui: UiContext, prefix: str) -> QObject:
    window = ui.engine.rootObjects()[0]
    return next(
        o for o in window.findChildren(QObject) if o.metaObject().className().startswith(prefix)
    )


@pytest.fixture
def world(ui: UiContext) -> World:
    return World(ui)


def test_help_page_articles_and_f1(ui: UiContext) -> None:
    ui.shell.navigate("help")
    settle(ui, 400)
    assert ui.help.property("current")["id"] == "welcome"
    groups = [g["group"] for g in ui.help.property("groups")]
    assert groups[0] == "Getting started" and "Answers" in groups
    titles = {t["id"] for g in ui.help.property("groups") for t in g["topics"]}
    assert {"people", "first-setup", "reports"} <= titles and "my-work" not in titles  # admin view
    ui.help.open("checkout")
    settle(ui, 300)
    article = ui.help.property("current")
    assert article["title"] == "Checking equipment out"
    assert article["previous"]["id"] == "reservations" and article["next"]["id"] == "log-flight"
    assert any(b["type"] == "steps" for b in article["blocks"])
    ui.help.setQuery("forgot password")
    assert ui.help.property("results")[0]["id"] == "sign-in"
    ui.help.setQuery("")
    # F1 (the toolbar's help button) opens the article for the page you are on.
    ui.shell.navigate("batteries")
    settle(ui, 300)
    QMetaObject.invokeMethod(of_class(ui, "Toolbar"), "openHelp")
    settle(ui, 400)
    assert (
        ui.shell.property("current") == "help" and ui.help.property("current")["id"] == "batteries"
    )
    assert ui.help.contextFor("nowhere") == "welcome"
    assert warnings_of(ui) == []


def test_search_opens_items_and_alerts_open_their_item(ui: UiContext, world: World) -> None:
    t = world.types["Drone flight battery"]
    tag = ui.equipment.suggestTag(t)
    ui.equipment.register({"itemTypeId": t, "tag": tag, "serial": "B-9",
                           "homeSiteId": world.store, "cycles": "201"})  # fmt: skip
    settle(ui)
    worn = ui.equipment.model.find("tag", tag)
    assert worn["serviceLabel"] == "Grounded"  # registered past its limit: grounded at once
    ui.shell.navigate("dashboard")
    settle(ui, 300)
    ui.search.prepare()
    settle(ui, 300)
    ui.search.setQuery("drn")
    results = ui.search.property("results")
    assert results[0]["group"] == "Equipment" and results[0]["title"].startswith("DRN-0001")
    ui.search.setQuery("batt")
    groups = [r["group"] for r in ui.search.property("results")]
    assert groups[0] == "Pages" and "Equipment" in groups and "Help" in groups
    ui.search.setQuery("keonjhar")
    assert any(r["group"] == "Sites" for r in ui.search.property("results"))
    ui.search.setQuery("zzzz-nothing")
    assert ui.search.property("results") == []
    # Choosing equipment opens its sheet on the Equipment page.
    ui.search.setQuery("drn")
    ui.search.choose(0)
    settle(ui, 600)
    assert ui.shell.property("current") == "equipment"
    assert of_class(ui, "AssetSheet").property("opened")
    QMetaObject.invokeMethod(of_class(ui, "AssetSheet"), "close")
    settle(ui, 300)
    # A help result opens that article.
    ui.search.setQuery("return a drone")
    index = next(i for i, r in enumerate(ui.search.property("results")) if r["group"] == "Help")
    ui.search.choose(index)
    settle(ui, 500)
    assert ui.shell.property("current") == "help" and ui.help.property("current")["id"] == "return"
    # The worn battery's alert opens its battery sheet.
    ui.alerts.refresh()
    settle(ui)
    alert = next(a for a in ui.alerts.property("alerts") if a["category"] == "battery")
    assert alert["assetId"] == worn["assetId"]
    ui.shell.open("batteries", alert["assetId"])
    settle(ui, 700)
    assert ui.shell.property("current") == "batteries"
    assert of_class(ui, "BatterySheet").property("opened")
    assert warnings_of(ui) == []


def test_crew_see_their_own_guide(ui: UiContext, world: World) -> None:
    ui.session.signOut()
    settle(ui, 300)
    ui.session.signIn("rkumar", world.passwords["rkumar"])
    settle(ui)
    ui.session.changePassword(
        world.passwords["rkumar"], "Keonjhar-Survey-2026!", "Keonjhar-Survey-2026!"
    )
    settle(ui)
    ids = {t["id"] for g in ui.help.property("groups") for t in g["topics"]}
    assert "my-work" in ids and "checkout" in ids
    assert not ids & {"people", "first-setup", "reports", "projects", "work-orders"}
    assert ui.help.contextFor("projects") == "my-work"
    ui.help.open("people")  # hidden from pilots: shows the first article instead
    assert ui.help.property("current")["id"] == "welcome"
