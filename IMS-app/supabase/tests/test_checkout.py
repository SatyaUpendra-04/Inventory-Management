"""Checking equipment out: every rule of the desktop app, atomic, idempotent, race-safe."""

from __future__ import annotations

import threading
import uuid
from datetime import timedelta
from typing import Any

import psycopg
from world import DAY, World

from conftest import refused


def readiness(
    w: World, *tags: str, crew: tuple[str, ...] = ("pilot",), **extra: Any
) -> dict[str, Any]:
    return w.call(
        "pilot",
        "checkout_readiness",
        p_project_id=w.project,
        p_asset_ids=[w.id(t) for t in tags],
        p_crew_ids=[w.people[c].id for c in crew],
        **extra,
    )


def check_out(
    w: World,
    *tags: str,
    crew: tuple[str, ...] = ("pilot", "surveyor"),
    who: str = "pilot",
    command: uuid.UUID | None = None,
    **extra: Any,
) -> dict[str, Any]:
    return w.call(
        who,
        "check_out",
        p_command_id=command or uuid.uuid4(),
        p_project_id=w.project,
        p_asset_ids=[w.id(t) for t in tags],
        p_crew_ids=[w.people[c].id for c in crew],
        **extra,
    )


class TestReadiness:
    def test_a_compliant_kit_is_ready(self, world: World) -> None:
        r = readiness(world, "DRN-0001", "BAT-0001", "GNS-0001", crew=("pilot", "surveyor"))
        assert r["ready"] and r["blockers"] == [] and r["warnings"] == []
        assert len(r["assetIds"]) == 3

    def test_every_blocker_is_named(self, world: World) -> None:
        w = world
        w.status("BAT-0002", "unserviceable")
        w.status("GNS-0002", "serviceable", "in_maintenance")
        w.asset("DRONE_AIRFRAME", "DRN-0009")  # no UIN, no insurance
        w.asset("GNSS_RECEIVER", "GNS-0009")
        w.document("GNS-0009", "calibration", DAY - timedelta(days=1))  # expired
        r = readiness(
            w,
            "DRN-0009",
            "BAT-0002",
            "GNS-0002",
            "GNS-0009",
            crew=("lapsed", "gone"),
            p_gcp_quantity=80,
            p_gcp_site_id=w.sites["MAIN"],
        )
        text = "\n".join(r["blockers"])
        for expected in (
            "BAT-0002 (Drone flight battery) is grounded.",
            "GNS-0002 (DGPS receiver (base / rover)) is in maintenance.",
            "DRN-0009: UIN (Digital Sky) missing",
            "DRN-0009: Third-party insurance missing",
            f"GNS-0009: Calibration certificate expired {(DAY - timedelta(days=1)).strftime('%d %b %Y')}",
            "Old Pilot's DGCA pilot certificate has expired.",
            "Left Company is not an active user.",
            "A drone is going out, so the crew needs a pilot with a valid DGCA certificate.",
            "Only 50 GCP banners are in that store; 80 requested.",
        ):
            assert expected in text, (expected, text)
        assert not r["ready"]

    def test_empty_choices_and_gcp_without_a_store(self, world: World) -> None:
        r = world.call("pilot", "checkout_readiness", p_project_id=world.project, p_gcp_quantity=5)
        assert "Choose the equipment to take." in r["blockers"]
        assert "Choose the crew." in r["blockers"]
        assert "Choose the store the GCP banners come from." in r["blockers"]

    def test_warnings_do_not_block(self, world: World) -> None:
        w = world
        w.status("TRP-0001", "limited")
        w.db.sql(
            "update ims.users set licence_expires_on = %s where username = 'pilot'",
            DAY + timedelta(days=20),
        )
        w.db.sql(
            "update ims.asset_documents set valid_until = %s where kind = 'insurance' and asset_id = %s",
            DAY + timedelta(days=10),
            w.id("DRN-0001"),
        )
        r = readiness(w, "DRN-0001", "TRP-0001")
        assert r["ready"], r["blockers"]
        text = "\n".join(r["warnings"])
        assert "TRP-0001 (Tripod) has a recorded limitation." in text
        assert "Ravi Kumar's DGCA pilot certificate expires on" in text
        assert "DRN-0001: Third-party insurance expires" in text

    def test_maintenance_fitted_parts_and_bookings_block(self, world: World) -> None:
        w = world
        # The fitted motor reaches its 600 h life limit; the drone's 50 h inspection is overdue.
        w.db.sql(
            "insert into ims.usage_entries (id, asset_id, sequence, meter, amount, occurred_on, source, "
            "recorded_at, recorded_by, command_id, note) values (gen_random_uuid(), %s, 2, 'hours', 600, %s, "
            "'adjustment', now(), %s, gen_random_uuid(), 'old hours')",
            w.id("MOT-0001"),
            DAY,
            w.people["admin"].id,
        )
        w.db.sql(
            "insert into ims.usage_entries (id, asset_id, sequence, meter, amount, occurred_on, source, "
            "recorded_at, recorded_by, command_id, note) values (gen_random_uuid(), %s, 4, 'hours', 50, %s, "
            "'adjustment', now(), %s, gen_random_uuid(), 'old hours')",
            w.id("DRN-0001"),
            DAY,
            w.people["admin"].id,
        )
        # Another project has GNS-0001 booked over today.
        other = w.new_project("PRJ-JSP-2612")
        res = uuid.uuid4()
        w.db.sql(
            "insert into ims.reservations (id, project_id, starts_on, ends_on, requested_by, requested_at, status) "
            "values (%s, %s, %s, %s, %s, now(), 'approved')",
            res,
            other,
            DAY,
            DAY + timedelta(days=4),
            w.people["admin"].id,
        )
        w.db.sql(
            "insert into ims.booking_events (id, asset_id, sequence, change, reservation_id, project_id, "
            "starts_on, ends_on, recorded_at, recorded_by, command_id) values (gen_random_uuid(), %s, 1, "
            "'booked', %s, %s, %s, %s, now(), %s, gen_random_uuid())",
            w.id("GNS-0001"),
            res,
            other,
            DAY,
            DAY + timedelta(days=4),
            w.people["admin"].id,
        )
        r = readiness(w, "DRN-0001", "GNS-0001", crew=("pilot", "surveyor"))
        text = "\n".join(r["blockers"])
        assert "DRN-0001: fitted motor MOT-0001: Motor life limit life limit reached" in text, text
        assert "DRN-0001: maintenance overdue (Routine inspection overdue (" in text, text
        assert "GNS-0001 is booked for PRJ-JSP-2612, 08 \u2013 12 Nov." in text, text
        # Our own project's bookings never block us.
        w.db.sql("update ims.booking_events set project_id = %s", w.project)
        assert "booked" not in "\n".join(readiness(w, "GNS-0001", crew=("surveyor",))["blockers"])


class TestCheckOut:
    def test_check_out_writes_everything_at_once(self, world: World) -> None:
        w = world
        done = check_out(
            w,
            "DRN-0001",
            "BAT-0001",
            "GNS-0001",
            p_gcp_quantity=20,
            p_gcp_site_id=w.sites["MAIN"],
            p_notes="Morning shift",
        )
        dep = done["deploymentId"]
        assert w.db.one("select state from ims.deployments where id = %s", dep) == "out"
        for tag in ("DRN-0001", "BAT-0001", "GNS-0001"):
            assert w.db.one("select (ims.asset_status(%s)).custody", w.id(tag)) == "deployed"
        assert w.db.one("select status from ims.projects where id = %s", w.project) == "active"
        gtype = w.db.one(
            "select id from ims.item_types where tracking = 'consumable' order by code limit 1"
        )
        assert w.db.one("select ims.on_hand(%s, %s)", gtype, w.sites["MAIN"]) == 30
        assert (
            w.db.one("select count(*) from ims.audit_log where action = 'deployment.create'") == 1
        )
        detail = w.call("surveyor", "project_detail", p_project_id=w.project)
        assert detail["status"] == "active" and len(detail["deployments"]) == 1
        assert detail["totals"]["gcpIssued"] == 20

    def test_a_refused_check_out_leaves_no_trace(self, world: World) -> None:
        w = world
        w.status("BAT-0002", "unserviceable")
        with refused("IMS01", "BAT-0002 (Drone flight battery) is grounded."):
            check_out(w, "DRN-0001", "BAT-0002")
        assert w.db.one("select count(*) from ims.deployments") == 0
        assert w.db.one("select (ims.asset_status(%s)).custody", w.id("DRN-0001")) == "in_store"
        assert w.db.one("select count(*) from ims.command_log") == 0

    def test_a_retry_returns_the_first_answer(self, world: World) -> None:
        w = world
        command = uuid.uuid4()
        first = check_out(w, "DRN-0001", "BAT-0001", command=command)
        again = check_out(w, "DRN-0001", "BAT-0001", command=command)  # e.g. the reply was lost
        assert again["deploymentId"] == first["deploymentId"]
        assert w.db.one("select count(*) from ims.deployments") == 1
        with refused("IMS04", "already used"):
            w.call(
                "pilot",
                "report_defect",
                p_command_id=command,
                p_asset_id=w.id("TRP-0001"),
                p_description="Reusing a request id",
            )
        with refused("IMS04", "already used"):  # someone else cannot replay my request
            check_out(w, "DRN-0001", who="surveyor", command=command)

    def test_two_phones_cannot_take_the_same_drone(self, world: World) -> None:
        w = world
        results: list[Any] = []
        start = threading.Barrier(2)

        def attempt(who: str) -> None:
            with w.db.connect() as conn:
                start.wait()
                try:
                    results.append(
                        w.db.call(
                            w.people[who].auth,
                            "check_out",
                            conn=conn,
                            p_command_id=uuid.uuid4(),
                            p_project_id=w.project,
                            p_asset_ids=[w.id("DRN-0002"), w.id("BAT-0002")],
                            p_crew_ids=[w.people["pilot"].id],
                        )
                    )
                except psycopg.Error as e:
                    results.append(e)

        threads = [threading.Thread(target=attempt, args=(who,)) for who in ("pilot", "surveyor")]
        for t in threads:
            t.start()
        for t in threads:
            t.join()
        wins = [r for r in results if isinstance(r, dict)]
        losses = [r for r in results if isinstance(r, psycopg.Error)]
        assert len(wins) == 1 and len(losses) == 1, results
        assert "is already deployed" in str(losses[0])
        assert w.db.one("select count(*) from ims.deployments") == 1

    def test_closed_projects_and_future_dates_are_refused(self, world: World) -> None:
        w = world
        with refused("IMS01", "cannot be deployed with a date in the future"):
            check_out(w, "TRP-0001", p_deployed_on=DAY + timedelta(days=1))
        w.db.sql("update ims.projects set status = 'completed' where id = %s", w.project)
        with refused("IMS01", "is completed"):
            check_out(w, "TRP-0001")
        with refused("IMS02", "not open for check-out"):
            w.call("pilot", "checkout_options", p_project_id=w.project)

    def test_check_out_options(self, world: World) -> None:
        w = world
        w.status("TRP-0001", "retired")
        options = w.call("pilot", "checkout_options", p_project_id=w.project)
        tags = {e["tag"] for e in options["equipment"]}
        assert "DRN-0001" in tags and "TRP-0001" not in tags  # retired items are not offered
        assert {c["name"] for c in options["crew"]} >= {"Ravi Kumar", "Anita Das"}
        assert "Left Company" not in {c["name"] for c in options["crew"]}
        assert options["stores"][0]["gcpOnHand"] == 50 and options["canIssueGcp"]
