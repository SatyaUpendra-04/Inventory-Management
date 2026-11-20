"""The presentation data loads, tells the story it promises through the app's own
functions, can be loaded twice, and is removed completely by the remove script."""

from __future__ import annotations

from decimal import Decimal
from pathlib import Path
from typing import Any

from conftest import Db

ROOT = Path(__file__).parent.parent
DEMO = ROOT / "demo" / "demo_presentation_data.sql"
REMOVE = ROOT / "poc" / "poc_remove_all_data.sql"
PASSWORD = "Demo-Field-2026!"
PEOPLE = [
    "priya",
    "arjun",
    "ravi",
    "sunil",
    "deepak",
    "meena",
    "kiran",
    "vikram",
    "anita",
    "rahul",
    "fatima",
]


def run_script(db: Db, path: Path) -> list[tuple[Any, ...]]:
    """As the SQL editor runs it: the whole file in one session, the last result shown."""
    db.sql("update ims.app_settings set test_clock = false")
    with db.connect() as conn:
        cur = conn.execute(path.read_text(encoding="utf-8"))
        while cur.nextset():
            pass
        return list(cur.fetchall()) if cur.description else []


def auth_of(db: Db, username: str) -> Any:
    return db.one("select auth_user_id from ims.users where username = %s", username)


def test_the_demo_loads_twice_and_tells_its_story(db: Db) -> None:
    summary = dict(run_script(db, DEMO))
    assert summary["people"] == "11" and summary["sites"] == "6" and summary["kits"] == "4"
    assert int(summary["equipment"]) >= 65 and summary["projects"] == "6"
    assert (
        summary["flights"] == "21"
        and summary["survey sessions"] == "6"
        and summary["defects"] == "4"
    )
    assert summary["phone sign-ins linked"] == "11"
    assert summary["desktop logins"] == "ims_desk_arjun, ims_desk_priya"
    assert summary["GCP banners in MAIN-STORE"] == str(200 - 40 + 28 - 30 + 18 - 30)
    assert dict(run_script(db, DEMO)) == summary  # running it again changes nothing

    # everyone signs in with the demo password; Vikram is deactivated
    check = "select encrypted_password = extensions.crypt(%s, encrypted_password) from auth.users where id = %s"
    assert all(db.one(check, PASSWORD, auth_of(db, name)) for name in PEOPLE)
    ravi, priya, sunil, meena = (auth_of(db, n) for n in ("ravi", "priya", "sunil", "meena"))
    me = db.call(ravi, "me")
    assert me["fullName"] == "Ravi Kumar" and me["licence"]["status"] == "valid"
    assert db.call(sunil, "me")["licence"]["status"] == "expiring"
    assert db.call(meena, "me")["licence"]["status"] == "expired"

    # Ravi: the live project, out in the field, five flights so far
    mine = {p["code"]: p for p in db.call(ravi, "my_projects")}
    assert set(mine) == {"PRJ-KJR-2611", "PRJ-KJR-2608"}
    live = db.call(ravi, "project_detail", p_project_id=mine["PRJ-KJR-2611"]["id"])
    assert live["status"] == "active" and len(live["flights"]) == 5
    assert [d["state"] for d in live["deployments"]] == ["out"]

    def headline(code: str) -> dict[str, str]:
        return db.call(ravi, "asset_detail", p_code=code)["headline"]  # type: ignore[no-any-return]

    assert headline("DRN-0002")["tone"] == "warning"  # deferred defect: usable with a limitation
    assert headline("DRN-0003") == {
        "tone": "danger",
        "text": "Cannot go out: Third-party insurance missing",
    }
    assert headline("DRN-0004")["text"] == "Out on PRJ-KJR-2611"
    assert headline("DRN-0005")["text"].startswith("Grounded: ")
    assert headline("BAT-0005")["text"].startswith("Grounded: ")
    assert headline("BAT-0010")["text"] == "Retired"
    assert headline("GNS-0005")["tone"] == "danger"
    busy = db.call(ravi, "asset_detail", p_code="DRN-0001")
    check_bar = busy["nextCheck"]
    assert (Decimal(str(check_bar["used"])), check_bar["unit"]) == (Decimal("47.3"), "h")
    history = db.call(ravi, "asset_history", p_asset_id=busy["id"])
    assert history["totals"]["flights"] == 10 and history["totals"]["projects"] == 2
    assert {d["state"] for d in history["defects"]} == {"rectified"}

    # Priya (admin): the fleet, the people and the alerts
    fleet = db.call(priya, "fleet_summary")
    assert fleet["out"] >= 10 and fleet["grounded"] == 2
    people = {p["name"]: p for p in db.call(priya, "people_overview")["people"]}
    assert people["Ravi Kumar"]["outOn"] == "PRJ-KJR-2611" and not people["Vikram Singh"]["active"]
    kinds = {(a["kind"], a.get("tag")) for a in db.call(priya, "alerts")["items"]}
    for expected in (("defect", "DCH-0002"), ("defect", "DRN-0005"), ("battery", "BAT-0005"),
                     ("grounded", "DRN-0005"), ("papers", "DRN-0003"), ("papers", "GNS-0005"),
                     ("return", "BAT-0007")):  # fmt: skip
        assert expected in kinds, expected
    assert ("licence", None) in kinds
    # the planned Talcher project has its kits reserved: they are booked there
    tlc = next(p for p in db.call(priya, "my_projects") if p["code"] == "PRJ-TLC-2612")
    options = db.call(priya, "checkout_options", p_project_id=tlc["id"])
    assert {k["code"] for k in options["kits"]} >= {"KIT-DRN-01", "KIT-GNS-01"}


def test_the_remove_script_clears_the_demo_completely(db: Db) -> None:
    run_script(db, DEMO)
    run_script(db, REMOVE)
    for table in ("users", "assets", "projects", "sorties", "defects", "files", "sites"):
        assert db.one(f"select count(*) from ims.{table}") == 0, table  # noqa: S608 (fixed names)
    assert db.one("select count(*) from auth.users where email like '%%@demo.example.com'") == 0
    assert db.one("select count(*) from auth.identities") == 0
    assert db.sql("select * from ims.desktop_logins()") == []
    assert db.one("select count(*) from ims.item_types") > 20  # reference data kept
    summary = dict(run_script(db, DEMO))  # and the demo loads again on the clean database
    assert summary["people"] == "11" and summary["phone sign-ins linked"] == "11"
    run_script(db, REMOVE)  # leave no cluster-wide logins behind
