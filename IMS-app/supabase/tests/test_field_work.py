"""Returning, logging flights and survey sessions, defects, battery checks and the reads."""

from __future__ import annotations

import uuid
from datetime import timedelta
from decimal import Decimal
from typing import Any

from psycopg.types.json import Jsonb
from world import DAY, World

from conftest import refused


def out(w: World, *tags: str, gcp: int = 0) -> dict[str, Any]:
    """Checks equipment out with the pilot and surveyor; returns the deployment detail."""
    done = w.call(
        "pilot",
        "check_out",
        p_command_id=uuid.uuid4(),
        p_project_id=w.project,
        p_asset_ids=[w.id(t) for t in tags],
        p_crew_ids=[w.people["pilot"].id, w.people["surveyor"].id],
        p_gcp_quantity=gcp,
        p_gcp_site_id=w.sites["MAIN"] if gcp else None,
    )
    return w.call("pilot", "deployment_detail", p_deployment_id=done["deploymentId"])


def status(w: World, tag: str) -> tuple[str, str]:
    row = w.db.sql(
        "select (ims.asset_status(%s)).serviceability, (ims.asset_status(%s)).custody",
        w.id(tag),
        w.id(tag),
    )[0]
    return row[0], row[1]


def total(w: World, tag: str, meter: str) -> Decimal:
    return w.db.one("select ims.meter_total(%s, %s)", w.id(tag), meter)


class TestReturn:
    def test_conditions_defects_and_banners(self, world: World) -> None:
        w = world
        d = out(w, "DRN-0001", "BAT-0001", "TRP-0001", gcp=20)
        lines = [{"assetId": str(w.id("DRN-0001")), "condition": "ok"},
                 {"assetId": str(w.id("BAT-0001")), "condition": "grounded", "note": "Puffed cell"},
                 {"assetId": str(w.id("TRP-0001")), "condition": "limited", "note": "Leg clamp loose"}]  # fmt: skip
        w.call(
            "surveyor",
            "return_deployment",
            p_command_id=uuid.uuid4(),
            p_deployment_id=d["id"],
            p_expected_version=d["version"],
            p_lines=lines,
            p_gcp_returned=14,
            p_return_site_id=w.sites["MAIN"],
        )
        assert status(w, "DRN-0001") == ("serviceable", "in_store")
        assert status(w, "BAT-0001") == ("unserviceable", "in_maintenance")
        assert status(w, "TRP-0001") == ("limited", "in_store")
        defects = w.db.sql("select number, state, description from ims.defects order by number")
        assert defects == [
            ("DEF-0001", "grounded", "Puffed cell"),
            ("DEF-0002", "reported", "Leg clamp loose"),
        ]
        row = w.db.sql(
            "select state, gcp_returned, gcp_consumed from ims.deployments where id = %s", d["id"]
        )[0]
        assert row == ("returned", 14, 6)
        gtype = w.db.one(
            "select id from ims.item_types where tracking = 'consumable' order by code limit 1"
        )
        assert w.db.one("select ims.on_hand(%s, %s)", gtype, w.sites["MAIN"]) == 44

    def test_every_rule_of_a_return(self, world: World) -> None:
        w = world
        d = out(w, "DRN-0001", "TRP-0001", gcp=10)
        ok = [{"assetId": str(w.id("DRN-0001"))}, {"assetId": str(w.id("TRP-0001"))}]

        def ret(**overrides: Any) -> Any:
            args: dict[str, Any] = {"p_command_id": uuid.uuid4(), "p_deployment_id": d["id"],
                                    "p_expected_version": d["version"], "p_lines": ok,
                                    "p_gcp_returned": 10, "p_return_site_id": w.sites["MAIN"]}  # fmt: skip
            args.update(overrides)
            return w.call("pilot", "return_deployment", **args)

        with refused("IMS01", "Account for every item that went out, once each."):
            ret(p_lines=ok[:1])
        with refused("IMS01", "Account for every item"):
            ret(p_lines=ok + ok[:1])
        with refused("IMS01", "describe the defect or damage"):
            ret(p_lines=[ok[0], {"assetId": str(w.id("TRP-0001")), "condition": "grounded"}])
        with refused("IMS01", "10 GCP banners went out; you cannot bring back 12."):
            ret(p_gcp_returned=12)
        with refused("IMS01", "Choose the store the GCP banners are returned to."):
            ret(p_return_site_id=None)
        with refused("IMS01", "cannot be in the future"):
            ret(p_returned_on=DAY + timedelta(days=1))
        with refused("IMS01", "not valid"):
            ret(p_lines=Jsonb({"not": "a list"}))
        with refused("IMS04", "changed by someone else"):
            ret(p_expected_version=d["version"] + 5)
        ret()
        with refused("IMS04", "changed by someone else"):  # a second return of the same deployment
            ret()


class TestFlights:
    def test_a_flight_counts_on_the_drone_parts_and_batteries(self, world: World) -> None:
        w = world
        d = out(w, "DRN-0001", "BAT-0001", "BAT-0002", "SDC-0001")
        before = {t: total(w, t, "hours") for t in ("DRN-0001", "MOT-0001")}
        w.call(
            "pilot",
            "log_flight",
            p_command_id=uuid.uuid4(),
            p_deployment_id=d["id"],
            p_drone_id=w.id("DRN-0001"),
            p_pilot_id=w.people["pilot"].id,
            p_flown_on=DAY,
            p_hours=Decimal("0.75"),
            p_landings=2,
            p_images=420,
            p_battery_ids=[w.id("BAT-0001"), w.id("BAT-0002")],
            p_media_ids=[w.id("SDC-0001")],
        )
        assert total(w, "DRN-0001", "hours") == before["DRN-0001"] + Decimal("0.75")
        assert total(w, "MOT-0001", "hours") == before["MOT-0001"] + Decimal("0.75")  # fitted part
        assert total(w, "DRN-0001", "landings") == 22
        assert total(w, "BAT-0001", "cycles") == 11 and total(w, "BAT-0002", "cycles") == 13
        flights = w.call("pilot", "project_detail", p_project_id=w.project)["flights"]
        assert flights[0]["images"] == 420 and flights[0]["drone"] == "DRN-0001"

    def test_every_rule_of_a_flight(self, world: World) -> None:
        w = world
        d = out(w, "DRN-0001", "GNS-0001", "SDC-0001")

        def fly(**overrides: Any) -> Any:
            args: dict[str, Any] = {"p_command_id": uuid.uuid4(), "p_deployment_id": d["id"],
                                    "p_drone_id": w.id("DRN-0001"), "p_pilot_id": w.people["pilot"].id,
                                    "p_flown_on": DAY, "p_hours": Decimal("0.5")}  # fmt: skip
            args.update(overrides)
            return w.call("pilot", "log_flight", **args)

        with refused("IMS01", "longer than 8 hours"):
            fly(p_hours=Decimal("9"))
        with refused("IMS01", "two decimal places"):
            fly(p_hours=Decimal("0.333"))
        with refused("IMS01", "cannot be in the future"):
            fly(p_flown_on=DAY + timedelta(days=1))
        with refused("IMS01", "before the equipment went out"):
            fly(p_flown_on=DAY - timedelta(days=3))
        with refused("IMS01", "Only equipment from this deployment"):
            fly(p_battery_ids=[w.id("BAT-0001")])
        with refused("IMS01", "Choose a drone airframe."):
            fly(p_drone_id=w.id("GNS-0001"))
        with refused("IMS01", "Only drone flight batteries"):
            fly(p_battery_ids=[w.id("SDC-0001")])
        with refused("IMS01", "Old Pilot is not in this deployment's crew.", "no valid DGCA"):
            fly(p_pilot_id=w.people["lapsed"].id)
        assert w.db.one("select count(*) from ims.sorties") == 0
        assert w.db.one("select count(*) from ims.usage_entries where source = 'sortie'") == 0

    def test_flights_are_numbered_and_timed_from_the_clock(self, world: World) -> None:
        w = world
        d = out(w, "DRN-0001", "BAT-0001", "SDC-0001")
        base = {"p_deployment_id": d["id"], "p_drone_id": w.id("DRN-0001"),
                "p_pilot_id": w.people["pilot"].id, "p_flown_on": DAY}  # fmt: skip

        def fly(**overrides: Any) -> Any:
            return w.call("pilot", "log_flight", p_command_id=uuid.uuid4(), **{**base, **overrides})

        first = fly(p_hours=Decimal("0.5"))
        timed = fly(p_hours=None, p_mission="  North pit, block A ", p_took_off_at="10:05",
                    p_landed_at="10:38", p_battery_ids=[w.id("BAT-0001")])  # fmt: skip
        assert (first["flightNo"], timed["flightNo"]) == (1, 2)
        assert Decimal(str(timed["hours"])) == Decimal("0.55")
        # a cancelled log keeps its number (cancelling is a desktop job: done directly here)
        w.db.sql("update ims.sorties set voided_at = now(), void_reason = 'x' where id = %s",
                 timed["sortieId"])  # fmt: skip
        assert fly(p_hours=Decimal("0.25"))["flightNo"] == 3
        with refused("IMS01", "Enter both the take-off and the landing time."):
            fly(p_hours=None, p_took_off_at="10:05")
        with refused("IMS01", "landing time must be after the take-off"):
            fly(p_hours=None, p_took_off_at="11:00", p_landed_at="10:00")
        with refused("IMS01", "Mission is too long"):
            fly(p_mission="x" * 81)
        flights = w.call("pilot", "project_detail", p_project_id=w.project)["flights"]
        assert [f["flightNo"] for f in flights] == [3, 2, 1]
        second = flights[1]
        assert (second["mission"], second["tookOffAt"], second["landedAt"]) == (
            "North pit, block A", "10:05", "10:38")  # fmt: skip
        assert second["batteries"] == ["BAT-0001"] and second["batteryIds"] == [
            str(w.id("BAT-0001"))
        ]
        assert second["deploymentId"] == d["id"] and second["void"]

    def test_a_flight_past_a_limit_grounds_the_drone(self, world: World) -> None:
        w = world
        d = out(w, "DRN-0001")
        # 10 h so far, routine inspection every 50 h with 5 h tolerance: fly it to 56 h.
        for _ in range(6):
            w.call(
                "pilot",
                "log_flight",
                p_command_id=uuid.uuid4(),
                p_deployment_id=d["id"],
                p_drone_id=w.id("DRN-0001"),
                p_pilot_id=w.people["pilot"].id,
                p_flown_on=DAY,
                p_hours=Decimal("7.75"),
                p_landings=1,
            )
        assert total(w, "DRN-0001", "hours") == Decimal("56.50")
        assert status(w, "DRN-0001") == ("unserviceable", "deployed")
        reason = w.db.one(
            "select reason from ims.status_events where asset_id = %s order by sequence desc limit 1",
            w.id("DRN-0001"),
        )
        assert reason.startswith(
            "Grounded automatically: Routine inspection overdue (6.5 h over)"
        ), reason


class TestSurveys:
    def test_a_session_counts_on_receivers_and_batteries(self, world: World) -> None:
        w = world
        w.asset("GNSS_BATTERY", "BAT-0005", cycles="3")
        d = out(w, "GNS-0001", "GNS-0002", "BAT-0005")
        w.call(
            "surveyor",
            "log_survey",
            p_command_id=uuid.uuid4(),
            p_deployment_id=d["id"],
            p_surveyor_id=w.people["surveyor"].id,
            p_surveyed_on=DAY,
            p_hours=Decimal("3.5"),
            p_mode="ppk",
            p_base_id=w.id("GNS-0001"),
            p_rover_ids=[w.id("GNS-0002")],
            p_battery_ids=[w.id("BAT-0005")],
            p_area_ha=Decimal("42.5"),
            p_points=380,
            p_fix_rate=Decimal("97.5"),
        )
        assert total(w, "GNS-0001", "hours") == Decimal("3.5") and total(
            w, "GNS-0002", "hours"
        ) == Decimal("3.5")
        assert total(w, "BAT-0005", "cycles") == 4
        session = w.call("surveyor", "project_detail", p_project_id=w.project)["sessions"][0]
        assert session["mode"] == "ppk" and Decimal(str(session["fixRate"])) == Decimal("97.5")

    def test_every_rule_of_a_session(self, world: World) -> None:
        w = world
        d = out(w, "GNS-0001", "DRN-0001")

        def survey(**overrides: Any) -> Any:
            args: dict[str, Any] = {"p_command_id": uuid.uuid4(), "p_deployment_id": d["id"],
                                    "p_surveyor_id": w.people["surveyor"].id, "p_surveyed_on": DAY,
                                    "p_hours": Decimal("2"), "p_base_id": w.id("GNS-0001")}  # fmt: skip
            args.update(overrides)
            return w.call("surveyor", "log_survey", **args)

        with refused("IMS01", "Choose the base or at least one rover."):
            survey(p_base_id=None)
        with refused("IMS01", "base and a rover"):
            survey(p_rover_ids=[w.id("GNS-0001")])
        with refused("IMS01", "Base and rovers must be GNSS receivers."):
            survey(p_base_id=w.id("DRN-0001"))
        with refused("IMS01", "RTK, PPK or static"):
            survey(p_mode="guess")
        with refused("IMS01", "Fix rate must be between 0 and 100"):
            survey(p_fix_rate=Decimal("101"))
        with refused("IMS01", "Left Company is not in this deployment's crew."):
            survey(p_surveyor_id=w.people["gone"].id)


class TestDefectsAndBatteries:
    def test_reporting_numbers_and_unsafe_grounds(self, world: World) -> None:
        w = world
        first = w.call(
            "surveyor",
            "report_defect",
            p_command_id=uuid.uuid4(),
            p_asset_id=w.id("TRP-0001"),
            p_description="  Leg creaks  ",
        )
        second = w.call(
            "surveyor",
            "report_defect",
            p_command_id=uuid.uuid4(),
            p_asset_id=w.id("DRN-0002"),
            p_description="Arm 3 cracked",
            p_unsafe=True,
        )
        assert (first["number"], second["number"]) == ("DEF-0001", "DEF-0002")
        assert status(w, "TRP-0001") == ("serviceable", "in_store")
        assert status(w, "DRN-0002") == ("unserviceable", "in_store")
        assert (
            w.db.one("select description from ims.defects where number = 'DEF-0001'")
            == "Leg creaks"
        )
        with refused("IMS01", "What is wrong is required."):
            w.call(
                "pilot",
                "report_defect",
                p_command_id=uuid.uuid4(),
                p_asset_id=w.id("TRP-0001"),
                p_description="   ",
            )
        detail = w.call("pilot", "asset_detail", p_asset_id=w.id("DRN-0002"))
        assert detail["defects"][0]["state"] == "grounded"
        assert "DEF-0002 grounds it: Arm 3 cracked" in detail["groundingReasons"]

    def test_battery_checks(self, world: World) -> None:
        w = world
        ok = w.call(
            "pilot",
            "record_battery_check",
            p_command_id=uuid.uuid4(),
            p_asset_id=w.id("BAT-0001"),
            p_health_pct=92,
            p_resistance_mohm=Decimal("4.2"),
            p_charge_state="storage",
        )
        assert ok["grounded"] is False
        with refused("IMS01", "Describe the swelling or damage."):
            w.call(
                "pilot",
                "record_battery_check",
                p_command_id=uuid.uuid4(),
                p_asset_id=w.id("BAT-0001"),
                p_swelling=True,
            )
        with refused("IMS02", "not a battery"):
            w.call(
                "pilot",
                "record_battery_check",
                p_command_id=uuid.uuid4(),
                p_asset_id=w.id("TRP-0001"),
            )
        swollen = w.call(
            "pilot",
            "record_battery_check",
            p_command_id=uuid.uuid4(),
            p_asset_id=w.id("BAT-0002"),
            p_swelling=True,
            p_notes="Puffed on one side",
        )
        assert swollen["grounded"] is True
        battery = w.call("pilot", "asset_detail", p_code="IMS:BAT-0002")["battery"]
        assert battery["condition"] == "unsafe" and "swelling found" in battery["reasons"][0]
        low = w.call(
            "pilot",
            "record_battery_check",
            p_command_id=uuid.uuid4(),
            p_asset_id=w.id("BAT-0001"),
            p_health_pct=60,
        )
        assert low["grounded"] is True  # measured health below the 70% limit


class TestReads:
    def test_crew_see_their_projects_admins_see_all(self, world: World) -> None:
        w = world
        other = w.new_project("PRJ-JSP-2612")
        w.db.sql(
            "update ims.projects set chief_pilot_id = null, surveyor_id = null where id = %s", other
        )
        mine = w.call("pilot", "my_projects")
        assert [p["code"] for p in mine] == ["PRJ-KJR-2611"] and mine[0]["roles"] == ["Chief pilot"]
        assert {p["code"] for p in w.call("admin", "my_projects")} == {
            "PRJ-KJR-2611",
            "PRJ-JSP-2612",
        }
        assert w.call("lapsed", "my_projects") == []

    def test_asset_by_label_text(self, world: World) -> None:
        w = world
        detail = w.call("surveyor", "asset_detail", p_code="  ims:drn-0001 ")
        assert detail["tag"] == "DRN-0001" and detail["custody"] == "in_store"
        assert Decimal(str(detail["meters"]["hours"])) == Decimal("10")
        assert detail["fittedParts"][0]["tag"] == "MOT-0001"
        assert detail["canReportDefect"] and not detail["canRecordCheck"]
        maintenance = {m["name"]: m for m in detail["maintenance"]}
        assert all(m["state"] != "ok" for m in maintenance.values())
