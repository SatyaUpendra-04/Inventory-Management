"""The migrations apply cleanly and leave nothing open to the client roles."""

from __future__ import annotations

from conftest import Db


def test_every_table_has_row_level_security(db: Db) -> None:
    open_tables = db.sql(
        "select tablename from pg_tables where schemaname = 'ims' and not rowsecurity"
    )
    assert open_tables == []


def test_client_roles_have_no_privileges_on_the_data(db: Db) -> None:
    for role in ("anon", "authenticated"):
        assert db.one("select has_schema_privilege(%s, 'ims', 'usage')", role) is False
        granted = db.sql(
            "select table_name, privilege_type from information_schema.role_table_grants "
            "where table_schema = 'ims' and grantee = %s",
            role,
        )
        assert granted == [], (role, granted)
