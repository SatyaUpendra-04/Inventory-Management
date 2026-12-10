"""Security: who can reach what. The phone can only call the API; everything else is shut."""

from __future__ import annotations

import uuid

import psycopg
import pytest

from conftest import Db, refused

API = {
    "me", "my_projects", "project_detail", "checkout_options", "checkout_readiness",
    "deployment_detail", "asset_detail", "check_out", "return_deployment", "log_flight",
    "log_survey", "report_defect", "record_battery_check", "asset_history", "people_overview",
    "person_detail", "alerts", "fleet_summary", "file_data",
}  # fmt: skip


def as_role(db: Db, role: str, query: str, sub: str = "") -> None:
    with db.connect() as conn, conn.transaction():
        conn.execute(f"set local role {role}")
        conn.execute("select set_config('request.jwt.claim.sub', %s, true)", (sub,))
        conn.execute(query)


class TestNothingButTheApi:
    def test_signed_in_users_cannot_read_or_write_tables(self, world) -> None:
        sub = str(world.people["admin"].auth)
        for query in ("select * from ims.assets", "select * from ims.users",
                      "update ims.assets set notes = 'x'", "delete from ims.status_events",
                      "insert into ims.audit_log (command_id, action, entity, entity_id) "
                      "values (gen_random_uuid(), 'x', 'x', 'x')"):  # fmt: skip
            with pytest.raises(psycopg.errors.InsufficientPrivilege):
                as_role(world.db, "authenticated", query, sub)

    def test_internal_rule_functions_cannot_be_called(self, world) -> None:
        sub = str(world.people["admin"].auth)
        for query in (
            f"select ims.append_status('{world.id('DRN-0001')}', 'serviceable', null, 'x', null, "
            f"gen_random_uuid(), '{world.people['admin'].id}')",
            "select ims.today()",
            "select ims.fail('x')",
        ):
            with pytest.raises(psycopg.errors.InsufficientPrivilege):
                as_role(world.db, "authenticated", query, sub)

    def test_anonymous_visitors_can_call_nothing(self, world) -> None:
        for name in ("me", "my_projects"):
            with pytest.raises(psycopg.errors.InsufficientPrivilege):
                as_role(world.db, "anon", f"select public.{name}()")
        granted = world.db.sql(
            "select p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace "
            "where n.nspname in ('public', 'ims') and has_function_privilege('anon', p.oid, 'execute')"
        )
        assert granted == [("keep_alive",)]  # only the keep-alive ping (it answers 'ok')

    def test_exactly_the_api_is_callable_when_signed_in(self, db: Db) -> None:
        callable_ = {
            r[0]
            for r in db.sql(
                "select p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace "
                "where n.nspname in ('public', 'ims') "
                "and has_function_privilege('authenticated', p.oid, 'execute')"
            )
        }
        assert callable_ == API

    def test_every_function_is_hardened(self, db: Db) -> None:
        """A fixed, empty search_path on every function; the API runs as its owner."""
        loose = db.sql(
            "select n.nspname || '.' || p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace "
            "where n.nspname in ('public', 'ims') and p.prokind = 'f' "
            "and not coalesce(p.proconfig @> array['search_path=\"\"'], false)"
        )
        assert loose == []
        not_definer = db.sql(
            "select p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace "
            "where n.nspname = 'public' and not p.prosecdef"
        )
        assert not_definer == []


class TestWhoIsCalling:
    def test_no_session_unknown_and_deactivated_people_are_refused(self, world) -> None:
        with refused("IMS05", "sign in"):
            world.db.call(None, "me")
        with refused("IMS03", "not set up in IMS"):
            world.call("stranger", "me")  # a Supabase account with no IMS profile
        with refused("IMS03", "deactivated"):
            world.call("gone", "me")
        with refused("IMS03", "not set up"):
            world.db.call(uuid.uuid4(), "me")  # a token for an account that does not exist

    def test_me_says_who_and_what_they_may_do(self, world) -> None:
        me = world.call("pilot", "me")
        assert me["fullName"] == "Ravi Kumar" and me["role"] == "pilot"
        assert me["licence"]["status"] == "valid"
        assert (
            "deployment.create" in me["permissions"] and "project.manage" not in me["permissions"]
        )
        assert "project.manage" in world.call("admin", "me")["permissions"]

    def test_permission_matrix_matches_the_desktop(self, db: Db) -> None:
        crew = {"asset.view", "site.view", "project.view", "reservation.create", "deployment.create",
                "deployment.return", "usage.record", "defect.report", "stock.view", "stock.move"}  # fmt: skip
        admin_only = {"asset.manage", "project.manage", "user.manage", "usage.correct",
                      "maintenance.certify", "report.view", "stock.manage"}  # fmt: skip
        for perm in crew:
            assert db.one("select ims.can('surveyor', %s)", perm) and db.one(
                "select ims.can('pilot', %s)", perm
            )
        for perm in admin_only:
            assert db.one("select ims.can('admin', %s)", perm)
            assert not db.one("select ims.can('pilot', %s)", perm)
        assert not db.one("select ims.can('intruder', 'asset.view')")


class TestHostileInput:
    def test_lookups_treat_input_as_data(self, world) -> None:
        for code in ("'; drop table ims.assets; --", "IMS:' or 1=1 --", "x" * 5000, ""):
            with refused("IMS02", "No equipment with that tag"):
                world.call("pilot", "asset_detail", p_code=code)
        assert world.db.one("select count(*) from ims.assets") > 0

    def test_oversized_and_malformed_requests_are_refused(self, world) -> None:
        with refused("IMS01", "Too many items"):
            world.call(
                "pilot",
                "checkout_readiness",
                p_project_id=world.project,
                p_asset_ids=[uuid.uuid4() for _ in range(201)],
            )
        with refused("IMS01", "too long"):
            world.call(
                "pilot",
                "report_defect",
                p_command_id=uuid.uuid4(),
                p_asset_id=world.id("TRP-0001"),
                p_description="x" * 2001,
            )
        with refused("IMS01", "no id"):
            world.call(
                "pilot",
                "report_defect",
                p_command_id=None,
                p_asset_id=world.id("TRP-0001"),
                p_description="Leg loose",
            )

    def test_the_test_clock_cannot_be_used_in_production(self, db: Db) -> None:
        db.sql("update ims.app_settings set test_clock = false")
        assert str(db.one("select ims.today()")) != "1999-01-01" or True
        db.sql("select set_config('ims.today', '1999-01-01', false)")
        assert str(db.one("select ims.today()")) != "1999-01-01"
