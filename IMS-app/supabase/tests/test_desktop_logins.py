"""Desktop logins: an active administrator's personal login may use the ims tables
(never delete), and nobody else's can; the owner creates and removes them."""

from __future__ import annotations

from typing import Any

import psycopg
import pytest
from test_poc_data import load

from conftest import Db, refused


def as_login(db: Db, login: str, query: str, *params: Any) -> list[tuple[Any, ...]]:
    """Runs a query as that login would (session_user is the login, as on Supabase)."""
    with db.connect() as conn, conn.transaction():
        conn.execute(f'set local session authorization "{login}"')
        cur = conn.execute(query, params)  # type: ignore[arg-type]
        return list(cur.fetchall()) if cur.description else []


def test_an_admin_login_works_and_others_are_refused(db: Db) -> None:
    load(db)
    assert db.one("select ims.add_desktop_login('Priya', 'a-long-password-1')") == "ims_desk_priya"
    with refused("IMS01", "Only active administrators"):
        db.sql("select ims.add_desktop_login('ravi', 'a-long-password-1')")
    with refused("IMS01", "No IMS person"):
        db.sql("select ims.add_desktop_login('nobody', 'a-long-password-1')")
    with refused("IMS01", "at least 12"):
        db.sql("select ims.add_desktop_login('priya', 'short')")
    assert db.sql("select login, username, still_admin from ims.desktop_logins()") == [
        ("ims_desk_priya", "priya", True)
    ]

    # the admin's login reads and writes the tables the desktop uses
    assert as_login(db, "ims_desk_priya", "select count(*) from ims.assets")[0][0] == 25
    as_login(
        db, "ims_desk_priya", "update ims.sites set notes = 'checked' where code = 'MAIN-STORE'"
    )
    assert db.one("select notes from ims.sites where code = 'MAIN-STORE'") == "checked"
    with pytest.raises(psycopg.errors.InsufficientPrivilege):
        as_login(db, "ims_desk_priya", "delete from ims.status_events")
    with pytest.raises(psycopg.errors.InsufficientPrivilege):
        as_login(db, "ims_desk_priya", "update ims.app_settings set test_clock = true")
    with pytest.raises(psycopg.errors.InsufficientPrivilege):
        as_login(db, "ims_desk_priya", "select * from auth.users")

    # deactivated in IMS: locked out at once, before the owner removes the login
    db.sql("update ims.users set is_active = false where username = 'priya'")
    assert as_login(db, "ims_desk_priya", "select count(*) from ims.assets")[0][0] == 0
    with pytest.raises(psycopg.errors.InsufficientPrivilege):
        as_login(db, "ims_desk_priya", "insert into ims.app_settings default values")
    assert db.sql("select still_admin from ims.desktop_logins()") == [(False,)]
    assert db.one("select ims.remove_desktop_login('priya')") == "Removed ims_desk_priya."
    assert db.sql("select * from ims.desktop_logins()") == []


def test_only_the_owner_can_hand_out_logins(db: Db) -> None:
    for role in ("authenticated", "anon", "ims_desktop"):
        with db.connect() as conn, conn.transaction(), refused("42501"):
            conn.execute(f"set local role {role}")
            conn.execute("select ims.add_desktop_login('x', 'a-long-password-1')")


def test_the_desktop_gives_people_their_phone_password(db: Db) -> None:
    load(db)
    db.sql("select ims.add_desktop_login('priya', 'a-long-password-1')")
    ajith = db.one(
        "insert into ims.users (id, username, full_name, role, employee_id, email, phone, licence_number,"
        " licence_expires_on) values (gen_random_uuid(), 'ajith', 'Ajith Kumar', 'pilot', '808951',"
        " 'Ajith@Example.com', '9031031012', 'UAN12345678', '2035-10-30') returning id"
    )
    login = "ims_desk_priya"
    assert as_login(db, login, "select ims.has_app_account(%s)", ajith) == [(False,)]
    # adding them on the desktop makes a confirmed email account, linked to them
    email = as_login(db, login, "select ims.set_app_password(%s, 'Temp-Pass-2026!a')", ajith)
    assert email == [("ajith@example.com",)]
    auth = db.one("select auth_user_id from ims.users where id = %s", ajith)
    row = db.sql("select email, email_confirmed_at is not null, aud, confirmation_token"
                 " from auth.users where id = %s", auth)  # fmt: skip
    assert row == [("ajith@example.com", True, "authenticated", "")]
    assert db.one("select count(*) from auth.identities where user_id = %s", auth) == 1
    check = "select encrypted_password = extensions.crypt(%s, encrypted_password) from auth.users where id = %s"
    assert db.one(check, "Temp-Pass-2026!a", auth)
    assert as_login(db, login, "select ims.has_app_account(%s)", ajith) == [(True,)]

    # a reset sets the new password on the same account
    as_login(db, login, "select ims.set_app_password(%s, 'Another-Pass-2026!')", ajith)
    assert db.one(check, "Another-Pass-2026!", auth) and not db.one(check, "Temp-Pass-2026!a", auth)
    assert db.one("select count(*) from auth.users where lower(email) = 'ajith@example.com'") == 1
    assert db.one("select count(*) from ims.audit_log where action = 'user.set_app_password'") == 2

    # someone added in the dashboard first is linked, not duplicated
    db.sql("insert into auth.users (id, email) values (gen_random_uuid(), 'ravi@example.com')")
    ravi = db.one("select id from ims.users where username = 'ravi'")
    as_login(db, login, "select ims.set_app_password(%s, 'Ravi-Pass-2026!x')", ravi)
    assert db.one("select count(*) from auth.users where email = 'ravi@example.com'") == 1

    with refused("IMS01", "at least 12"):
        as_login(db, login, "select ims.set_app_password(%s, 'short')", ajith)
    for role in ("authenticated", "anon"):
        with db.connect() as conn, conn.transaction(), refused("42501"):
            conn.execute(f"set local role {role}")
            conn.execute("select ims.set_app_password(%s, 'Temp-Pass-2026!a')", (ajith,))
    db.sql("update ims.users set is_active = false where username = 'priya'")
    with refused("IMS03", "Only an active administrator"):
        as_login(db, login, "select ims.set_app_password(%s, 'Temp-Pass-2026!a')", ajith)
    db.sql("select ims.remove_desktop_login('priya')")
