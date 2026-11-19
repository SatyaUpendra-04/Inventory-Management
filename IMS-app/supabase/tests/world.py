"""A small, realistic world for the database tests: people with Supabase accounts, sites,
compliant equipment, a project and GCP banners. Built with plain SQL as the database
owner (the way an administrator's tools would load it)."""

from __future__ import annotations

import uuid
from dataclasses import dataclass, field
from datetime import date, timedelta
from typing import Any

from conftest import TODAY, Db

DAY = date.fromisoformat(TODAY)


@dataclass
class Person:
    id: uuid.UUID
    auth: uuid.UUID
    name: str


@dataclass
class World:
    db: Db
    people: dict[str, Person] = field(default_factory=dict)
    sites: dict[str, uuid.UUID] = field(default_factory=dict)
    assets: dict[str, uuid.UUID] = field(default_factory=dict)
    project: uuid.UUID | None = None

    # ------------------------------------------------------------------ building blocks

    def person(
        self,
        key: str,
        role: str,
        name: str,
        *,
        licence_until: date | None = None,
        active: bool = True,
        linked: bool = True,
    ) -> Person:
        pid, auth = uuid.uuid4(), uuid.uuid4()
        self.db.sql(
            "insert into auth.users (id, email) values (%s, %s)", auth, f"{key}@example.com"
        )
        self.db.sql(
            "insert into ims.users (id, auth_user_id, username, full_name, role, employee_id, email, "
            "phone, licence_number, licence_expires_on, is_active) "
            "values (%s, %s, %s, %s, %s, %s, %s, '9000000000', %s, %s, %s)",
            pid,
            auth if linked else None,
            key,
            name,
            role,
            f"EMP-{key}",
            f"{key}@example.com",
            "DGCA-RPC-1" if licence_until else None,
            licence_until,
            active,
        )
        self.people[key] = Person(pid, auth, name)
        return self.people[key]

    def site(self, code: str, kind: str = "store") -> uuid.UUID:
        sid = uuid.uuid4()
        self.db.sql(
            "insert into ims.sites (id, code, name, kind) values (%s, %s, %s, %s)",
            sid,
            code,
            code.title(),
            kind,
        )
        self.sites[code] = sid
        return sid

    def type_id(self, code: str) -> uuid.UUID:
        return self.db.one("select id from ims.item_types where code = %s", code)

    def asset(self, code: str, tag: str, *, serial: str | None = None, **meters: Any) -> uuid.UUID:
        aid = uuid.uuid4()
        self.db.sql(
            "insert into ims.assets (id, item_type_id, asset_tag, serial_number, home_site_id, acquired_on) "
            "values (%s, %s, %s, %s, %s, %s)",
            aid,
            self.type_id(code),
            tag,
            serial or f"SN-{tag}",
            self.sites.get("MAIN"),
            DAY - timedelta(days=30),
        )
        for i, (meter, amount) in enumerate(meters.items(), start=1):
            self.db.sql(
                "insert into ims.usage_entries (id, asset_id, sequence, meter, amount, occurred_on, source, "
                "recorded_at, recorded_by, command_id, note) values (gen_random_uuid(), %s, %s, %s, %s, %s, "
                "'opening_balance', now(), %s, gen_random_uuid(), 'opening')",
                aid,
                i,
                meter,
                amount,
                DAY - timedelta(days=30),
                self.people["admin"].id,
            )
        self.assets[tag] = aid
        return aid

    def document(self, tag: str, kind: str, valid_until: date | None) -> None:
        self.db.sql(
            "insert into ims.asset_documents (id, asset_id, kind, reference, valid_until) "
            "values (gen_random_uuid(), %s, %s, %s, %s)",
            self.assets[tag],
            kind,
            f"REF-{kind}",
            valid_until,
        )

    def status(self, tag: str, serviceability: str, custody: str = "in_store") -> None:
        aid = self.assets[tag]
        seq = self.db.one(
            "select coalesce(max(sequence), 0) from ims.status_events where asset_id = %s", aid
        )
        before = self.db.sql(
            "select (ims.asset_status(%s)).serviceability, (ims.asset_status(%s)).custody", aid, aid
        )[0]
        self.db.sql(
            "insert into ims.status_events (id, asset_id, sequence, command_id, recorded_at, recorded_by, "
            "before_serviceability, before_custody, after_serviceability, after_custody, reason) "
            "values (gen_random_uuid(), %s, %s, gen_random_uuid(), now(), %s, %s, %s, %s, %s, 'test')",
            aid,
            seq + 1,
            self.people["admin"].id,
            before[0],
            before[1],
            serviceability,
            custody,
        )

    def gcp(self, site: str, quantity: int) -> None:
        gtype = self.db.one(
            "select id from ims.item_types where tracking = 'consumable' order by code limit 1"
        )
        seq = self.db.one(
            "select coalesce(max(sequence), 0) from ims.stock_movements where item_type_id = %s",
            gtype,
        )
        self.db.sql(
            "insert into ims.stock_movements (id, item_type_id, sequence, location_id, kind, quantity, "
            "recorded_at, recorded_by, command_id) values (gen_random_uuid(), %s, %s, %s, 'received', %s, now(), %s, "
            "gen_random_uuid())",
            gtype,
            seq + 1,
            self.sites[site],
            quantity,
            self.people["admin"].id,
        )

    def new_project(self, code: str = "PRJ-KJR-2611", status: str = "planned") -> uuid.UUID:
        pid = uuid.uuid4()
        self.db.sql(
            "insert into ims.projects (id, code, name, site_id, starts_on, chief_pilot_id, surveyor_id, status) "
            "values (%s, %s, 'Pit survey', %s, %s, %s, %s, %s)",
            pid,
            code,
            self.sites["KJR"],
            DAY,
            self.people["pilot"].id,
            self.people["surveyor"].id,
            status,
        )
        return pid

    def install(self, part: str, airframe: str) -> None:
        self.db.sql(
            "insert into ims.configuration_events (id, component_id, sequence, change, parent_id, position, "
            "recorded_at, recorded_by, command_id) values (gen_random_uuid(), %s, 1, 'installed', %s, 'Motor 1', "
            "now(), %s, gen_random_uuid())",
            self.assets[part],
            self.assets[airframe],
            self.people["admin"].id,
        )

    # ------------------------------------------------------------------ calling the API

    def call(self, who: str | None, function: str, **args: Any) -> Any:
        auth = self.people[who].auth if who else None
        return self.db.call(auth, function, **args)

    def id(self, tag: str) -> uuid.UUID:
        return self.assets[tag]


def build(db: Db) -> World:
    w = World(db)
    later = DAY + timedelta(days=400)
    w.person("admin", "admin", "Satya Upendra")
    w.person("pilot", "pilot", "Ravi Kumar", licence_until=later)
    w.person("surveyor", "surveyor", "Anita Das")
    w.person("lapsed", "pilot", "Old Pilot", licence_until=DAY - timedelta(days=1))
    w.person("gone", "surveyor", "Left Company", active=False)
    w.person("stranger", "pilot", "No Profile", licence_until=later, linked=False)
    w.site("MAIN")
    w.site("KJR", "mine_site")
    w.asset("DRONE_AIRFRAME", "DRN-0001", hours="10", cycles="20", landings="20")
    w.document("DRN-0001", "uin", None)
    w.document("DRN-0001", "insurance", DAY + timedelta(days=300))
    w.asset("DRONE_AIRFRAME", "DRN-0002")
    w.document("DRN-0002", "uin", None)
    w.document("DRN-0002", "insurance", DAY + timedelta(days=300))
    w.asset("DRONE_BATTERY", "BAT-0001", cycles="10")
    w.asset("DRONE_BATTERY", "BAT-0002", cycles="12")
    w.asset("GNSS_RECEIVER", "GNS-0001")
    w.document("GNS-0001", "calibration", DAY + timedelta(days=200))
    w.asset("GNSS_RECEIVER", "GNS-0002")
    w.document("GNS-0002", "calibration", DAY + timedelta(days=200))
    w.asset("SD_CARD", "SDC-0001")
    w.asset("TRIPOD", "TRP-0001")
    w.asset("MOTOR", "MOT-0001", hours="10")
    w.install("MOT-0001", "DRN-0001")
    w.gcp("MAIN", 50)
    w.project = w.new_project()
    return w
