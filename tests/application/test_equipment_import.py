"""Equipment import: header matching, checking every row, importing, and never duplicating."""

from __future__ import annotations

from datetime import date, datetime
from decimal import Decimal
from typing import Any

import pytest

from ims.application.context import CommandContext
from ims.application.equipment_import import (
    ImportFileError,
    cell_date,
    cell_number,
    cell_text,
    kinds_for_template,
    rows_from_grid,
    summary,
)
from ims.domain.assets.catalogue import Meter
from ims.domain.assets.documents import DocumentKind
from ims.domain.assets.status import Serviceability, replay
from ims.domain.common.errors import PermissionDenied
from ims.domain.sites.site import SiteKind
from tests.application.conftest import App
from tests.application.test_operations import TYPES

HEAD = ["Kind of equipment *", "Asset tag", "Serial number", "Make", "Model", "Home site",
        "Acquired on", "Warranty until", "Flight hours so far", "Cycles so far",
        "Landings so far", "UIN (Digital Sky)", "Insurance policy number",
        "Insurance valid until", "Calibration certificate number", "Calibration valid until",
        "Notes"]  # fmt: skip


def row(**values: Any) -> list[Any]:
    keys = ["kind", "tag", "serial", "make", "model", "site", "acquired", "warranty", "hours",
            "cycles", "landings", "uin", "insurance", "insurance_until", "calibration",
            "calibration_until", "notes"]  # fmt: skip
    return [values.get(k, "") for k in keys]


@pytest.fixture
def store(app: App) -> Any:
    app.catalogue.install_defaults(app.ctx(app.admin))
    site = app.sites.create(app.ctx(app.admin), code="MAIN-STORE", name="Main store",
                            kind=SiteKind.STORE)  # fmt: skip
    return site


def plan_of(app: App, *rows: list[Any], head: list[str] | None = None) -> Any:
    return app.equipment_import.check(app.actor(app.admin), rows_from_grid([head or HEAD, *rows]))


def contexts(app: App) -> Any:
    return lambda: app.ctx(app.admin)


class TestReadingTheSheet:
    def test_headers_are_matched_loosely_and_blank_rows_skipped(self) -> None:
        grid = rows_from_grid([
            ["Stock list"],  # a title row above the headers is fine
            ["TYPE", "S/N", "store", "Colour"],
            ["Tripod", "", "main-store", "red"],
            [None, "  ", None, None],
            ["Drone flight battery", 12345.0, "", ""],
        ])  # fmt: skip
        assert grid.ignored_columns == ["Colour"]
        assert grid.rows == [(3, {"kind": "Tripod", "home_site": "main-store"}),
                             (5, {"kind": "Drone flight battery", "serial": 12345.0})]  # fmt: skip

    def test_a_sheet_without_the_kind_column_is_refused(self) -> None:
        with pytest.raises(ImportFileError, match="Kind of equipment"):
            rows_from_grid([["Serial", "Make"], ["1", "DJI"]])

    def test_cell_values(self) -> None:
        assert cell_text(12345.0) == "12345" and cell_text(None) == "" and cell_text(" a ") == "a"
        assert cell_date(datetime(2025, 3, 15, 0, 0)) == date(2025, 3, 15)  # noqa: DTZ001 (Excel date cells have no time zone)
        for text in ("15-03-2025", "15/03/2025", "2025-03-15", "15 Mar 2025", "15.03.2025"):
            assert cell_date(text) == date(2025, 3, 15), text
        assert cell_date("") is None
        with pytest.raises(ValueError, match="day first"):
            cell_date("March fifteenth")
        assert cell_number("12.50", "Hours", whole=False) == Decimal("12.5")
        assert cell_number("1,200", "Cycles", whole=True) == Decimal(1200)
        assert cell_number("0", "Cycles", whole=True) is None  # nothing used: no opening balance
        for bad, message in (("1.5", "whole number"), ("-2", "negative"), ("abc", "a number")):
            with pytest.raises(ValueError, match=message):
                cell_number(bad, "Cycles", whole=True)
        with pytest.raises(ValueError, match="two decimal places"):
            cell_number("1.234", "Hours", whole=False)


class TestCheckAndImport:
    def test_good_rows_import_with_usage_documents_and_tags(self, app: App, store: Any) -> None:
        plan = plan_of(
            app,
            row(kind="Drone airframe", serial="1581F5", make="DJI", model="M350", site="MAIN-STORE",
                acquired=datetime(2025, 3, 15),  # noqa: DTZ001 (as Excel gives it)
                hours="48.25", cycles="130", landings="131",
                uin="UA0123456789", insurance="POL-77812", insurance_until="31-03-2027"),
            row(kind="drone flight battery", serial="TB65-1", cycles="42", site="Main store"),
            row(kind="DRONE_BATTERY", serial="TB65-2"),
            row(kind="DGPS receiver (base / rover)", serial="6034F", calibration="CAL-118",
                calibration_until="30-06-2027"),
            row(kind="Tripod", tag="trp-0005", notes="Leica GST120"),
        )  # fmt: skip
        assert [r.status for r in plan.rows] == ["ready"] * 5
        assert [r.preview_tag for r in plan.rows] == ["DRN-0001", "BAT-0001", "BAT-0002",
                                                       "GNS-0001", "TRP-0005"]  # fmt: skip
        assert summary(plan) == "5 rows ready to import"
        result = app.equipment_import.run(contexts(app), plan)
        assert [r.imported_tag for r in result.imported] == ["DRN-0001", "BAT-0001", "BAT-0002",
                                                              "GNS-0001", "TRP-0005"]  # fmt: skip
        assert result.failed == [] and result.skipped == 0
        drone = app.storage.assets.find_by_tag("DRN-0001")
        assert drone is not None and drone.make == "DJI" and drone.acquired_on == date(2025, 3, 15)
        assert drone.home_site_id == store
        usage = {e.meter: e.amount for e in app.storage.usage.for_asset(drone.id)}
        assert usage == {Meter.HOURS: Decimal("48.25"), Meter.CYCLES: Decimal(130),
                         Meter.LANDINGS: Decimal(131)}  # fmt: skip
        kinds = {d.kind for d in app.storage.documents.for_asset(drone.id)}
        assert kinds == {DocumentKind.UIN, DocumentKind.INSURANCE}
        receiver = app.storage.assets.find_by_tag("GNS-0001")
        assert receiver is not None
        (cal,) = app.storage.documents.for_asset(receiver.id)
        assert cal.kind is DocumentKind.CALIBRATION and cal.valid_until == date(2027, 6, 30)

    def test_importing_the_same_file_again_changes_nothing(self, app: App, store: Any) -> None:
        rows = (row(kind="Drone flight battery", serial="TB65-1"),
                row(kind="Tripod", tag="TRP-0005"))  # fmt: skip
        app.equipment_import.run(contexts(app), plan_of(app, *rows))
        again = plan_of(app, *rows)
        found = [(r.status, r.existing_tag) for r in again.rows]
        assert found == [("exists", "BAT-0001"), ("exists", "TRP-0005")]
        assert summary(again) == "0 rows ready to import · 2 already in the app"
        result = app.equipment_import.run(contexts(app), again)
        assert result.imported == [] and result.skipped == 2
        assert len(app.storage.assets.list()) == 2

    def test_every_mistake_is_named_and_nothing_is_written(self, app: App, store: Any) -> None:
        plan = plan_of(
            app,
            row(kind="Hovercraft"),
            row(kind="", serial="S-1"),  # a real row with the kind left out
            row(kind="GCP banner"),
            row(kind="Drone flight battery"),  # serial missing
            row(kind="Drone flight battery", serial="X1", hours="2"),  # batteries count cycles
            row(kind="Tripod", cycles="3", site="NOWHERE", acquired="31-02-2025"),
            row(kind="Tripod", tag="BAT-0009"),  # wrong prefix
            row(kind="Drone flight battery", serial="X1"),  # same serial twice in the file
            row(kind="Tripod", uin="UA1", calibration="C1"),  # documents that do not apply
            row(kind="Drone airframe", serial="D1", insurance="POL-1"),  # no valid-until
            row(kind="Drone airframe", serial="D2", insurance_until="31-03-2027"),
        )  # fmt: skip
        problems = [" ".join(r.problems) for r in plan.rows]
        assert all(r.status == "problem" for r in plan.rows), problems
        for index, text in enumerate([
            "'Hovercraft' is not a kind of equipment", "Kind of equipment is empty",
            "counted on the GCP stock page", "serial number", "does not count hours",
            "does not count cycles", "start with TRP-", "also on row 6",
            "UIN is for drone airframes only", "needs Insurance valid until",
            "Insurance valid until is filled but",
        ]):  # fmt: skip
            assert text.lower() in problems[index].lower(), (index, problems[index])
        assert "Home site 'NOWHERE' does not exist" in problems[5]
        assert "Acquired on" in problems[5] and "day first" in problems[5]
        assert "Calibration certificate number is for" in problems[8]
        assert app.equipment_import.run(contexts(app), plan).imported == []
        assert app.storage.assets.list() == []

    def test_a_tag_taken_by_another_item_is_a_problem(self, app: App, store: Any) -> None:
        app.assets.register(app.ctx(app.admin), item_type_id=TYPES["DRONE_BATTERY"].id,
                            asset_tag="BAT-0001", serial_number="OLD")  # fmt: skip
        plan = plan_of(app, row(kind="Drone flight battery", tag="BAT-0001", serial="NEW"),
                       row(kind="Drone flight battery", serial="NEW-2"))  # fmt: skip
        assert "already used by another item (serial OLD)" in plan.rows[0].problems[0]
        assert plan.rows[1].preview_tag == "BAT-0002"  # numbering continues after existing tags

    def test_worn_items_are_grounded_and_only_admins_import(self, app: App, store: Any) -> None:
        app.batteries.install_default_policies(app.ctx(app.admin))
        plan = plan_of(app, row(kind="Drone flight battery", serial="OLD-1", cycles="250"),
                       row(kind="SD card"))  # fmt: skip
        assert "grounded straight away" in plan.rows[0].warnings[0]
        assert "importing this file again would add it again" in plan.rows[1].warnings[0]
        assert plan.rows[0].ready and plan.rows[1].ready  # warnings do not stop the import
        app.equipment_import.run(contexts(app), plan)
        worn = app.storage.assets.find_by_tag("BAT-0001")
        assert worn is not None
        status = replay(app.storage.status_events.for_asset(worn.id))
        assert status.serviceability is Serviceability.UNSERVICEABLE
        with pytest.raises(PermissionDenied):
            app.equipment_import.check(app.actor(app.pilot), rows_from_grid([HEAD]))

    def test_a_row_that_fails_while_importing_does_not_stop_the_rest(
        self, app: App, store: Any
    ) -> None:
        plan = plan_of(app, row(kind="Tripod", tag="TRP-0001"), row(kind="Tripod", tag="TRP-0002"))
        # Someone registers TRP-0001 between the check and the import.
        app.assets.register(app.ctx(app.admin), item_type_id=TYPES["TRIPOD"].id,
                            asset_tag="TRP-0001")  # fmt: skip
        calls: list[CommandContext] = []

        def make() -> CommandContext:
            calls.append(app.ctx(app.admin))
            return calls[-1]

        result = app.equipment_import.run(make, plan)
        assert [r.number for r in result.failed] == [2]
        assert "already in use" in result.failed[0].problems[0]
        assert [r.imported_tag for r in result.imported] == ["TRP-0002"]


def test_the_kinds_sheet_says_what_each_kind_needs(app: App) -> None:
    kinds = {k["kind"]: k for k in kinds_for_template(TYPES.values())}
    assert "GCP banner" not in kinds
    drone = kinds["Drone airframe"]
    assert drone["prefix"] == "DRN-" and drone["serial"] == "Required"
    assert drone["documents"] == "UIN, insurance" and "hours" in drone["usage"]
    assert kinds["Tripod"]["serial"] == "If it has one" and kinds["Tripod"]["usage"] == "None"
    assert "calibration" in kinds["DGPS receiver (base / rover)"]["documents"]


def test_the_templates_own_example_imports_cleanly(app: App, store: Any, tmp_path: Any) -> None:
    from openpyxl import load_workbook

    from ims.ui.imports import read_grid, write_template

    template = write_template(tmp_path / "t.xlsx",
                              kinds_for_template(app.storage.item_types.list()),
                              [("MAIN-STORE", "Main store", "Store")])  # fmt: skip
    book = load_workbook(template)
    example = [[c.value for c in r] for r in book["Example"].iter_rows()]
    plan = app.equipment_import.check(app.actor(app.admin), rows_from_grid(example))
    assert [r.status for r in plan.rows] == ["ready"] * 4, [r.problems for r in plan.rows]
    # The empty template reads as a sheet with no rows (not an error).
    assert rows_from_grid(read_grid(template)).rows == []


def test_csv_files_and_saving_tags_back(app: App, store: Any, tmp_path: Any) -> None:
    from ims.ui.imports import read_grid, write_tags

    source = tmp_path / "list.csv"
    source.write_bytes("Type;Make\nTripod;Leica\nTripod;Manfrotto\n".encode("cp1252"))
    grid = rows_from_grid(read_grid(source))
    plan = app.equipment_import.check(app.actor(app.admin), grid)
    result = app.equipment_import.run(contexts(app), plan)
    tags = {r.number: r.imported_tag for r in result.imported}
    written = write_tags(source, tmp_path / "list-tagged", grid, tags)
    assert written.suffix == ".csv"
    again = rows_from_grid(read_grid(written))
    assert [v["tag"] for _, v in again.rows] == ["TRP-0001", "TRP-0002"]
    assert app.equipment_import.check(app.actor(app.admin), again).count("exists") == 2
