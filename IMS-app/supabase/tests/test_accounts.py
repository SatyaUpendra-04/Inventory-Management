"""Linking Supabase sign-in accounts to IMS people (an owner-only tool)."""

from __future__ import annotations

import uuid

import psycopg
import pytest
from world import World

from conftest import refused


def test_linking_by_matching_email(world: World) -> None:
    w = world
    stranger = w.people["stranger"]  # has a Supabase account but is not linked yet
    with refused("IMS03", "not set up in IMS"):
        w.call("stranger", "me")
    rows = w.db.sql("select username, result from ims.link_accounts('STRANGER@example.com ')")
    assert rows == [("stranger", "linked")]
    assert w.call("stranger", "me")["fullName"] == stranger.name
    assert w.db.sql("select result from ims.link_accounts('stranger@example.com')") == [
        ("already linked",)
    ]
    assert w.db.one("select count(*) from ims.audit_log where action = 'user.link_account'") == 1


def test_an_account_cannot_be_linked_to_two_people(world: World) -> None:
    w = world
    pid = uuid.uuid4()
    # Someone typed the admin's email on a second IMS record: refused, not silently linked.
    w.db.sql("update ims.users set email = 'admin2@example.com' where username = 'admin'")
    w.db.sql(
        "insert into ims.users (id, username, full_name, role, employee_id, email, phone) "
        "values (%s, 'copycat', 'Copy Cat', 'admin', 'EMP-CC', 'admin@example.com', '1')",
        pid,
    )
    rows = dict(w.db.sql("select username, result from ims.link_accounts('admin@example.com')"))
    assert rows["copycat"].startswith("NOT linked")


def test_unlinking_stops_the_app_at_once(world: World) -> None:
    w = world
    assert w.db.one("select ims.unlink_account('pilot@example.com')") == "unlinked"
    with refused("IMS03", "not set up in IMS"):
        w.call("pilot", "my_projects")


def test_phones_cannot_use_the_tools(world: World) -> None:
    sub = str(world.people["admin"].auth)
    with (
        world.db.connect() as conn,
        pytest.raises(psycopg.errors.InsufficientPrivilege),
        conn.transaction(),
    ):
        conn.execute("set local role authenticated")
        conn.execute("select set_config('request.jwt.claim.sub', %s, true)", (sub,))
        conn.execute("select * from ims.link_accounts()")
