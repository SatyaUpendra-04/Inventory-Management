"""The proof-of-concept data loads cleanly, works with the app's functions, shows the
checks it is meant to show, can be loaded twice, and can be removed again."""

from __future__ import annotations

import uuid
from decimal import Decimal
from pathlib import Path
from typing import Any

from conftest import Db, refused

POC = Path(__file__).parent.parent / "poc"


def load(db: Db) -> list[tuple[Any, ...]]:
    """Runs the script the way the SQL editor does: the whole file in one session. The
    data is dated from the real today, so the real clock is used, as on Supabase."""
    db.sql("update ims.app_settings set test_clock = false")
    with db.connect() as conn:
        cur = conn.execute((POC / "poc_test_data.sql").read_text(encoding="utf-8"))
        while cur.nextset():  # the editor shows the last result: the summary
            pass
        return list(cur.fetchall())


def sign_up(db: Db, email: str) -> uuid.UUID:
    """What 'Add user' in the Supabase dashboard does, then the linking step."""
    auth = uuid.uuid4()
    db.sql("insert into auth.users (id, email) values (%s, %s)", auth, email)
    return auth


def test_loads_twice_and_links_the_people(db: Db) -> None:
    summary = dict(load(db))
    assert summary == {"sites": 3, "people": 4, "equipment": 25, "kits": 2, "projects": 4,
                       "GCP banners in MAIN-STORE": 120}  # fmt: skip
    assert dict(load(db)) == summary  # running it again changes nothing
    for email in (
        "admin@example.com",
        "ravi@example.com",
        "sunil@example.com",
        "anita@example.com",
    ):
        sign_up(db, email)
    results = {r[1]: r[2] for r in db.sql("select * from ims.link_accounts()")}
    assert set(results.values()) == {"linked"}


def test_the_demo_shows_what_it_should(db: Db) -> None:
    load(db)
    ravi = sign_up(db, "ravi@example.com")
    sign_up(db, "sunil@example.com")
    db.sql("select * from ims.link_accounts()")
    me = db.call(ravi, "me")
    assert me["fullName"] == "Ravi Kumar" and me["licence"]["status"] == "valid"
    projects = db.call(ravi, "my_projects")
    assert [p["code"] for p in projects] == ["PRJ-KJR-2611", "PRJ-KJR-2609"]  # open first
    project = projects[0]["id"]
    options = db.call(ravi, "checkout_options", p_project_id=project)
    ids = {e["tag"]: e["id"] for e in options["equipment"]}
    kits = {k["code"]: k["id"] for k in options["kits"]}
    crew = {c["name"]: c["id"] for c in options["crew"]}
    assert "BAT-0005" in ids  # grounded items are still listed, with their status
    # every item carries the desktop's look: tile, tone and one-line note
    looks = {e["tag"]: e for e in options["equipment"]}
    assert (looks["BAT-0005"]["tone"], looks["BAT-0005"]["note"]) == ("danger", "Grounded")
    assert looks["GNS-0003"]["tone"] == "danger" and "Calibration" in looks["GNS-0003"]["note"]
    assert looks["DRN-0003"]["note"] == "Third-party insurance missing"
    assert (looks["BAT-0004"]["note"], looks["DRN-0002"]["note"]) == ("185 cycles", "12.3 h")
    assert looks["DRN-0001"]["tile"] == "drone" and looks["GNS-0001"]["tile"] == "gnss"
    assert looks["TRP-0002"]["tile"] == "field" and looks["MOT-0001"]["isComponent"]
    assert looks["BAT-0001"]["kitCode"] == "KIT-DRN-01" and looks["BAT-0003"]["kitCode"] is None
    cards = {k["code"]: k for k in options["kits"]}
    mapping = cards["KIT-DRN-01"]
    assert mapping["icon"] == "drone" and mapping["tone"] == "warning"
    assert mapping["note"].startswith("Packed 5 of") and mapping["packed"] == 5
    assert cards["KIT-GNS-01"]["icon"] == "satellite" and len(cards["KIT-GNS-01"]["memberIds"]) == 7

    def ready(
        *tags: str, kit_codes: tuple[str, ...] = (), people: tuple[str, ...] = ("Ravi Kumar",)
    ) -> Any:
        return db.call(
            ravi,
            "checkout_readiness",
            p_project_id=project,
            p_asset_ids=[ids[t] for t in tags],
            p_kit_ids=[kits[k] for k in kit_codes],
            p_crew_ids=[crew[p] for p in people],
        )

    good = ready(kit_codes=("KIT-DRN-01", "KIT-GNS-01"), people=("Ravi Kumar", "Anita Das"))
    assert good["ready"], good["blockers"]
    blockers = "\n".join(ready("DRN-0003", "BAT-0005", "GNS-0003")["blockers"])
    assert "DRN-0003: Third-party insurance missing" in blockers
    assert "BAT-0005 (Drone flight battery) is grounded." in blockers
    assert "GNS-0003: Calibration certificate expired" in blockers
    warnings = "\n".join(ready("DRN-0002", "BAT-0004", people=("Sunil Patra",))["warnings"])
    assert "Sunil Patra's DGCA pilot certificate expires on" in warnings
    drone = db.call(ravi, "asset_detail", p_code="IMS:DRN-0001")
    assert {m["state"] for m in drone["maintenance"]} >= {"due_soon"}  # 46.5 of 50 h
    assert len(drone["fittedParts"]) == 4
    assert db.call(ravi, "asset_detail", p_code="BAT-0004")["battery"]["condition"] == "near_limit"

    # And a real check-out of the two kits works end to end.
    done = db.call(
        ravi,
        "check_out",
        p_command_id=uuid.uuid4(),
        p_project_id=project,
        p_kit_ids=[kits["KIT-DRN-01"], kits["KIT-GNS-01"]],
        p_crew_ids=[crew["Ravi Kumar"], crew["Anita Das"]],
        p_gcp_quantity=20,
        p_gcp_site_id=options["stores"][0]["id"],
    )
    assert done["deploymentId"]

    # the item passport: one sentence, the next check, the kit, the deployment it is on
    def passport(tag: str) -> Any:
        return db.call(ravi, "asset_detail", p_code=f"IMS:{tag}")

    assert passport("BAT-0005")["headline"]["tone"] == "danger"
    assert passport("BAT-0005")["headline"]["text"].startswith("Grounded: ")
    assert passport("DRN-0003")["headline"] == {"tone": "danger",
                                                "text": "Cannot go out: Third-party insurance missing"}  # fmt: skip
    assert passport("DRN-0002")["headline"] == {
        "tone": "success",
        "text": "Ready to fly · in MAIN-STORE",
    }
    assert passport("LAP-0001")["headline"]["text"] == "Ready to go · in MAIN-STORE"
    out_now = passport("DRN-0001")
    assert out_now["headline"] == {"tone": "info", "text": "Out on PRJ-KJR-2611"}
    assert (
        out_now["deployment"]["id"] == done["deploymentId"]
        and out_now["kit"]["code"] == "KIT-DRN-01"
    )
    check = out_now["nextCheck"]
    assert (Decimal(str(check["used"])), Decimal(str(check["every"])), check["unit"]) == (
        Decimal("46.5"),
        Decimal(50),
        "h",
    )
    assert out_now["tile"] == "drone" and out_now["isDrone"] and out_now["canReturn"]


def test_remove_all_data_needs_its_confirmation_and_keeps_reference_data(db: Db) -> None:
    load(db)
    script = (POC / "poc_remove_all_data.sql").read_text(encoding="utf-8")
    unconfirmed = script.replace("set ims.confirm_remove_all_data = 'yes';", "")
    with db.connect() as conn, refused("P0001", "Not confirmed"):
        conn.execute(unconfirmed)
    assert db.one("select count(*) from ims.assets") == 25
    with db.connect() as conn:
        conn.execute(script)
    assert (
        db.one("select count(*) from ims.assets") == 0
        and db.one("select count(*) from ims.users") == 0
    )
    assert db.one("select count(*) from ims.item_types") > 20  # reference data kept
    assert db.one("select count(*) from ims.maintenance_tasks") > 0


def test_history_people_and_alerts(db: Db) -> None:
    load(db)
    accounts = {name: sign_up(db, f"{name}@example.com") for name in ("admin", "ravi", "sunil")}
    db.sql("select * from ims.link_accounts()")
    admin, ravi = accounts["admin"], accounts["ravi"]
    drone = db.call(ravi, "asset_detail", p_code="DRN-0001")

    # the item's whole story, shaped for charts
    story = db.call(ravi, "asset_history", p_asset_id=drone["id"])
    totals = story["totals"]
    assert (Decimal(str(totals["hours"])), totals["flights"], totals["projects"]) == (
        Decimal("46.5"),
        9,
        2,
    )
    assert len(story["usage"]) == 12 and Decimal(
        str(sum(Decimal(str(m["hours"])) for m in story["usage"]))
    ) == Decimal("5.25")
    assert [p["code"] for p in story["projects"]] == ["PRJ-JSP-2610", "PRJ-KJR-2609"]
    assert story["work"][0]["label"] == "F-05" and story["work"][0]["person"] == "Sunil Patra"
    assert story["people"][0]["name"] == "Sunil Patra"  # 2.75 h against Ravi's 2.5 h
    assert (
        story["defects"][0]["state"] == "rectified"
        and story["workOrders"][0]["number"] == "WO-0001"
    )
    assert story["completions"][0]["task"] == "Annual service"
    assert [f["version"] for f in story["firmware"]] == ["v10.00.0200", "v09.01.0300"]
    titles = [e["title"] for e in story["timeline"]]
    assert "Grounded" in titles and "Back in service" in titles and "WO-0001 signed off" in titles
    assert "Checked out to PRJ-KJR-2609" in titles and "Returned from PRJ-JSP-2610" in titles
    battery = db.call(ravi, "asset_detail", p_code="BAT-0002")
    checks = db.call(ravi, "asset_history", p_asset_id=battery["id"])["batteryChecks"]
    assert [c["health"] for c in checks] == [99, 97, 95, 93]
    motor = db.call(ravi, "asset_detail", p_code="MOT-0001")
    assert (
        db.call(ravi, "asset_history", p_asset_id=motor["id"])["work"][0]["part"] == "Fitted part"
    )

    # people and alerts are for administrators; anyone may see their own work
    with refused("IMS03", "administrators"):
        db.call(ravi, "people_overview")
    with refused("IMS03", "administrators"):
        db.call(ravi, "alerts")
    with refused("IMS03", "own work"):
        db.call(ravi, "person_detail", p_user_id=db.call(admin, "me")["id"])
    me = db.call(ravi, "person_detail", p_user_id=db.call(ravi, "me")["id"])
    assert me["totals"]["flights"] == 4 and Decimal(str(me["totals"]["flightHours"])) == Decimal(
        "2.5"
    )
    assert me["recent"][0]["label"] == "F-04" and me["drones"][0]["tag"] == "DRN-0001"
    assert {p["code"] for p in me["projects"]} == {"PRJ-KJR-2611", "PRJ-KJR-2609"}

    people = db.call(admin, "people_overview")
    by_name = {p["name"]: p for p in people["people"]}
    assert by_name["Sunil Patra"]["licence"] == "expiring" and by_name["Ravi Kumar"][
        "projects"
    ] == ["PRJ-KJR-2611"]
    assert people["counts"]["licenceIssues"] == 1
    team = {p["code"]: {x["name"] for x in p["people"]} for p in people["projects"]}
    assert team["PRJ-KJR-2611"] == {"Ravi Kumar", "Anita Das"}

    alerts = db.call(admin, "alerts")
    kinds = {(a["kind"], a.get("tag")) for a in alerts["items"]}
    assert ("defect", "DCH-0001") in kinds and ("battery", "BAT-0005") in kinds
    assert (
        ("grounded", "BAT-0005") in kinds
        and ("papers", "DRN-0003") in kinds
        and ("licence", None) in kinds
    )
    assert alerts["items"][0]["tone"] == "danger" and alerts["counts"]["danger"] >= 3

    fleet = db.call(admin, "fleet_summary")
    assert fleet["grounded"] == 1 and len(fleet["days"]) == 14
    assert (
        fleet["total"] == fleet["ready"] + fleet["out"] + fleet["grounded"] + fleet["maintenance"]
    )
