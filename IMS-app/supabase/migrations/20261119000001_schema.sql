-- IMS on Supabase (PostgreSQL): the schema.
--
-- Same tables and column names as the desktop app's database (src/ims/adapters/sqlite),
-- with proper PostgreSQL types. Everything lives in the private schema "ims", which the
-- Supabase API does not expose: phones and the desktop never touch these tables directly.
-- Every read and every change goes through the vetted functions in the "public" schema
-- (see the api migration), which check who is asking and enforce every rule.
--
-- Defence in depth: row level security is switched on for every table with no policies
-- (so even a mistaken grant would expose nothing), and no client role gets any privilege.

create schema if not exists ims;
revoke all on schema ims from public;

-- Settings that only the database owner can change.
create table ims.app_settings (
    id          boolean primary key default true check (id),  -- a single row
    time_zone   text    not null default 'Asia/Kolkata',      -- what "today" means
    test_clock  boolean not null default false                -- tests may fix "today"
);
insert into ims.app_settings default values;

-- ------------------------------------------------------------------- people and places

create table ims.users (
    id                    uuid primary key,
    version               integer not null default 1 check (version >= 1),
    auth_user_id          uuid unique,               -- the Supabase Auth account, if any
    username              text not null unique check (username ~ '^[a-z0-9][a-z0-9._-]{2,31}$'),
    full_name             text not null check (length(full_name) between 1 and 100),
    role                  text not null check (role in ('admin', 'pilot', 'surveyor')),
    employee_id           text not null unique check (length(employee_id) between 1 and 20),
    email                 text not null unique check (length(email) between 3 and 254),
    phone                 text not null check (length(phone) <= 20),
    licence_number        text check (length(licence_number) <= 40),
    licence_expires_on    date,
    licence_document      text,
    profile_picture       text,
    is_active             boolean not null default true,
    must_change_password  boolean not null default false,
    deleted_at            timestamptz
);

create table ims.sites (
    id             uuid primary key,
    version        integer not null default 1,
    code           text not null unique check (length(code) between 1 and 20),
    name           text not null check (length(name) between 1 and 100),
    kind           text not null check (kind in ('store', 'mine_site', 'workshop', 'office')),
    region         text not null default '',
    latitude       numeric(9, 6),
    longitude      numeric(9, 6),
    area_hectares  numeric(12, 2),
    mineral        text not null default '',
    status         text not null default 'active',
    notes          text not null default '',
    deleted_at     timestamptz
);

-- ------------------------------------------------------------------- equipment

create table ims.item_types (
    id                  uuid primary key,
    version             integer not null default 1,
    code                text not null unique,
    name                text not null,
    category            text not null check (category in ('drone', 'drone_component', 'battery',
                         'gnss', 'field_electronics', 'survey_accessory', 'data_media', 'consumable')),
    discipline          text not null,
    tracking            text not null check (tracking in ('serialized', 'tagged', 'consumable')),
    meters              text[] not null default '{}'
                        check (meters <@ array['cycles', 'hours', 'landings']),
    is_component        boolean not null default false,
    tag_prefix          text,
    tracks_warranty     boolean not null default false,
    tracks_calibration  boolean not null default false,
    battery_family      text,
    is_active           boolean not null default true
);

create table ims.assets (
    id              uuid primary key,
    version         integer not null default 1,
    item_type_id    uuid not null references ims.item_types (id),
    asset_tag       text not null unique check (asset_tag ~ '^[A-Z]{2,4}-[A-Z0-9]{3,12}$'),
    serial_number   text check (length(serial_number) <= 64),
    make            text,
    model           text,
    acquired_on     date,
    warranty_until  date,
    home_site_id    uuid references ims.sites (id),
    notes           text not null default '',
    deleted_at      timestamptz,
    unique (item_type_id, serial_number)
);

-- Append-only ledgers: one chain per asset, numbered 1, 2, 3 ... (duplicates refused).
create table ims.status_events (
    id                     uuid primary key,
    asset_id               uuid not null references ims.assets (id),
    sequence               integer not null check (sequence >= 1),
    command_id             uuid not null,
    recorded_at            timestamptz not null,
    recorded_by            uuid not null,
    before_serviceability  text not null,
    before_custody         text not null,
    after_serviceability   text not null check (after_serviceability in
                           ('serviceable', 'limited', 'unserviceable', 'retired')),
    after_custody          text not null check (after_custody in
                           ('in_store', 'reserved', 'deployed', 'in_maintenance', 'in_transit', 'disposed')),
    reason                 text not null default '',
    project_id             uuid,
    unique (asset_id, sequence)
);

create table ims.usage_entries (
    id           uuid primary key,
    asset_id     uuid not null references ims.assets (id),
    sequence     integer not null check (sequence >= 1),
    meter        text not null check (meter in ('hours', 'cycles', 'landings')),
    amount       numeric(12, 2) not null,
    occurred_on  date not null,
    source       text not null check (source in
                 ('sortie', 'return', 'opening_balance', 'adjustment', 'reversal', 'charge')),
    recorded_at  timestamptz not null,
    recorded_by  uuid not null,
    command_id   uuid not null,
    project_id   uuid,
    reverses     uuid unique,
    note         text not null default '',
    unique (asset_id, sequence)
);

create table ims.stock_movements (
    id            uuid primary key,
    item_type_id  uuid not null references ims.item_types (id),
    sequence      integer not null check (sequence >= 1),
    location_id   uuid not null references ims.sites (id),
    kind          text not null check (kind in
                  ('received', 'issued', 'returned', 'consumed', 'written_off', 'adjusted')),
    quantity      integer not null,
    recorded_at   timestamptz not null,
    recorded_by   uuid not null,
    command_id    uuid not null,
    project_id    uuid,
    reason        text not null default '',
    unique (item_type_id, sequence)
);

create table ims.configuration_events (
    id            uuid primary key,
    component_id  uuid not null references ims.assets (id),
    sequence      integer not null check (sequence >= 1),
    change        text not null check (change in ('installed', 'removed')),
    parent_id     uuid not null references ims.assets (id),
    position      text not null default '',
    recorded_at   timestamptz not null,
    recorded_by   uuid not null,
    command_id    uuid not null,
    note          text not null default '',
    unique (component_id, sequence)
);
create index on ims.configuration_events (parent_id);

create table ims.asset_documents (
    id           uuid primary key,
    version      integer not null default 1,
    asset_id     uuid not null references ims.assets (id),
    kind         text not null check (kind in
                 ('uin', 'type_certificate', 'insurance', 'calibration', 'other')),
    reference    text not null check (length(reference) between 1 and 80),
    issuer       text not null default '',
    issued_on    date,
    valid_until  date,
    file         text,
    notes        text not null default '',
    deleted_at   timestamptz
);
create index on ims.asset_documents (asset_id);

create table ims.firmware_records (
    id            uuid primary key,
    asset_id      uuid not null references ims.assets (id),
    sequence      integer not null,
    version       text not null,
    installed_on  date not null,
    recorded_at   timestamptz not null,
    recorded_by   uuid not null,
    command_id    uuid not null,
    note          text not null default '',
    unique (asset_id, sequence)
);

create table ims.kit_templates (
    id          uuid primary key,
    version     integer not null default 1,
    name        text not null,
    name_key    text not null unique,
    discipline  text not null,
    lines       jsonb not null default '[]',   -- [{"item_type_id": ..., "quantity": n}]
    notes       text not null default '',
    is_active   boolean not null default true
);

create table ims.kits (
    id            uuid primary key,
    version       integer not null default 1,
    code          text not null unique,
    name          text not null,
    template_id   uuid references ims.kit_templates (id),
    members       uuid[] not null default '{}',
    home_site_id  uuid references ims.sites (id),
    notes         text not null default '',
    deleted_at    timestamptz
);

create table ims.reorder_levels (
    id            uuid primary key,
    version       integer not null default 1,
    item_type_id  uuid not null references ims.item_types (id),
    location_id   uuid not null references ims.sites (id),
    level         integer not null check (level >= 0),
    unique (item_type_id, location_id)
);

-- ------------------------------------------------------------------- operations

create table ims.projects (
    id              uuid primary key,
    version         integer not null default 1,
    code            text not null unique,
    name            text not null check (length(name) between 1 and 120),
    site_id         uuid not null references ims.sites (id),
    client          text not null default '',
    starts_on       date not null,
    ends_on         date,
    chief_pilot_id  uuid references ims.users (id),
    surveyor_id     uuid references ims.users (id),
    status          text not null check (status in ('planned', 'active', 'completed', 'cancelled')),
    notes           text not null default '',
    deleted_at      timestamptz
);

create table ims.deployments (
    id              uuid primary key,
    version         integer not null default 1,
    project_id      uuid not null references ims.projects (id),
    asset_ids       uuid[] not null,
    kit_ids         uuid[] not null default '{}',
    crew_ids        uuid[] not null,
    gcp_quantity    integer not null default 0 check (gcp_quantity between 0 and 10000),
    gcp_site_id     uuid references ims.sites (id),
    deployed_on     date not null,
    created_at      timestamptz not null,
    created_by      uuid not null,
    state           text not null check (state in ('pending', 'out', 'returned', 'cancelled')),
    notes           text not null default '',
    failure         text not null default '',
    returned_on     date,
    returned_by     uuid,
    returns         jsonb not null default '[]',   -- [{"asset_id", "condition", "note"}]
    gcp_returned    integer not null default 0 check (gcp_returned >= 0),
    gcp_consumed    integer not null default 0 check (gcp_consumed >= 0),
    return_site_id  uuid references ims.sites (id),
    reservation_id  uuid
);
create index on ims.deployments (project_id);

create table ims.sorties (
    id             uuid primary key,
    version        integer not null default 1,
    project_id     uuid not null references ims.projects (id),
    deployment_id  uuid not null references ims.deployments (id),
    drone_id       uuid not null references ims.assets (id),
    pilot_id       uuid not null references ims.users (id),
    flown_on       date not null,
    hours          numeric(6, 2) not null check (hours > 0 and hours <= 8),
    landings       integer not null check (landings between 0 and 100),
    cycles         integer not null check (cycles between 0 and 100),
    battery_ids    uuid[] not null default '{}',
    ppk_base_id    uuid references ims.assets (id),
    media_ids      uuid[] not null default '{}',
    notes          text not null default '' check (length(notes) <= 2000),
    recorded_at    timestamptz not null,
    recorded_by    uuid not null,
    usage_entries  jsonb not null default '[]',
    images         integer not null default 0 check (images between 0 and 100000),
    voided_at      timestamptz,
    void_reason    text not null default ''
);
create index on ims.sorties (project_id);

create table ims.survey_sessions (
    id             uuid primary key,
    version        integer not null default 1,
    project_id     uuid not null references ims.projects (id),
    deployment_id  uuid not null references ims.deployments (id),
    surveyor_id    uuid not null references ims.users (id),
    surveyed_on    date not null,
    mode           text not null check (mode in ('rtk', 'ppk', 'static')),
    base_id        uuid references ims.assets (id),
    rover_ids      uuid[] not null default '{}',
    controller_id  uuid references ims.assets (id),
    hours          numeric(6, 2) not null check (hours > 0 and hours <= 24),
    area_ha        numeric(12, 2) check (area_ha between 0 and 100000),
    points         integer not null default 0 check (points between 0 and 1000000),
    fix_rate       numeric(4, 1) check (fix_rate between 0 and 100),
    battery_ids    uuid[] not null default '{}',
    notes          text not null default '' check (length(notes) <= 2000),
    recorded_at    timestamptz not null,
    recorded_by    uuid not null,
    usage_entries  jsonb not null default '[]',
    voided_at      timestamptz,
    void_reason    text not null default ''
);
create index on ims.survey_sessions (project_id);

create table ims.reservations (
    id              uuid primary key,
    version         integer not null default 1,
    project_id      uuid not null references ims.projects (id),
    asset_ids       uuid[] not null default '{}',
    kit_ids         uuid[] not null default '{}',
    starts_on       date not null,
    ends_on         date not null,
    gcp_quantity    integer not null default 0,
    gcp_site_id     uuid,
    notes           text not null default '',
    requested_by    uuid not null,
    requested_at    timestamptz not null,
    status          text not null check (status in
                    ('requested', 'approved', 'rejected', 'cancelled', 'fulfilled')),
    decided_by      uuid,
    decided_at      timestamptz,
    decision_note   text not null default '',
    deployment_id   uuid
);
create index on ims.reservations (project_id);

create table ims.booking_events (
    id              uuid primary key,
    asset_id        uuid not null references ims.assets (id),
    sequence        integer not null check (sequence >= 1),
    change          text not null check (change in ('booked', 'released')),
    reservation_id  uuid not null references ims.reservations (id),
    project_id      uuid not null,
    starts_on       date not null,
    ends_on         date not null,
    recorded_at     timestamptz not null,
    recorded_by     uuid not null,
    command_id      uuid not null,
    unique (asset_id, sequence)
);

-- ------------------------------------------------------------------- maintenance

create table ims.maintenance_tasks (
    id                  uuid primary key,
    version             integer not null default 1,
    item_type_id        uuid not null references ims.item_types (id),
    name                text not null,
    every_hours         numeric(10, 2),
    every_cycles        integer,
    every_landings      integer,
    every_days          integer,
    tolerance_hours     numeric(10, 2) not null default 0,
    tolerance_cycles    integer not null default 0,
    tolerance_landings  integer not null default 0,
    tolerance_days      integer not null default 0,
    life_limit          boolean not null default false,
    instructions        text not null default '',
    effective_from      date not null,
    is_active           boolean not null default true
);

create table ims.task_completions (
    id             uuid primary key,
    asset_id       uuid not null references ims.assets (id),
    sequence       integer not null,
    task_id        uuid not null references ims.maintenance_tasks (id),
    done_on        date not null,
    meters         jsonb not null default '{}',   -- {"hours": "12.50", ...} readings then
    work_order_id  uuid,
    notes          text not null default '',
    recorded_at    timestamptz not null,
    recorded_by    uuid not null,
    command_id     uuid not null,
    unique (asset_id, sequence)
);

create table ims.defects (
    id               uuid primary key,
    version          integer not null default 1,
    number           text not null unique,
    asset_id         uuid not null references ims.assets (id),
    description      text not null check (length(description) between 1 and 2000),
    reported_by      uuid not null,
    reported_at      timestamptz not null,
    found_on         date not null,
    state            text not null check (state in
                     ('reported', 'grounded', 'deferred', 'rectified', 'cancelled')),
    limitation       text not null default '',
    deferred_until   date,
    assessed_by      uuid,
    assessed_at      timestamptz,
    assessment_note  text not null default '',
    work_order_id    uuid
);
create index on ims.defects (asset_id);

create table ims.work_orders (
    id            uuid primary key,
    version       integer not null default 1,
    number        text not null unique,
    asset_id      uuid not null references ims.assets (id),
    title         text not null,
    task_ids      uuid[] not null default '{}',
    defect_ids    uuid[] not null default '{}',
    state         text not null,
    opened_by     uuid not null,
    opened_at     timestamptz not null,
    work_done     text not null default '',
    parts         text not null default '',
    completed_by  uuid,
    completed_at  timestamptz,
    certified_by  uuid,
    certified_at  timestamptz,
    note          text not null default ''
);
create index on ims.work_orders (asset_id);

create table ims.battery_policies (
    id            uuid primary key,
    version       integer not null default 1,
    item_type_id  uuid not null unique references ims.item_types (id),
    cycle_limit   integer not null check (cycle_limit between 1 and 100000),
    health_floor  integer not null check (health_floor between 0 and 100),
    idle_days     integer not null check (idle_days >= 1),
    notes         text not null default ''
);

create table ims.battery_checks (
    id                        uuid primary key,
    asset_id                  uuid not null references ims.assets (id),
    sequence                  integer not null,
    checked_on                date not null,
    health_pct                integer check (health_pct between 0 and 100),
    internal_resistance_mohm  numeric(7, 1) check (internal_resistance_mohm between 0 and 10000),
    cell_imbalance_mv         integer check (cell_imbalance_mv between 0 and 5000),
    swelling                  boolean not null default false,
    damage                    boolean not null default false,
    charge_state              text not null default 'unknown'
                              check (charge_state in ('storage', 'full', 'low', 'unknown')),
    notes                     text not null default '' check (length(notes) <= 1000),
    recorded_at               timestamptz not null,
    recorded_by               uuid not null,
    command_id                uuid not null,
    unique (asset_id, sequence)
);

create table ims.calibration_records (
    id             uuid primary key,
    asset_id       uuid not null references ims.assets (id),
    sequence       integer not null,
    kind           text not null check (kind in ('calibration', 'verification')),
    done_on        date not null,
    method         text not null default '',
    reference      text not null default '',
    result         text not null check (result in ('pass', 'adjusted', 'fail')),
    horizontal_mm  numeric(8, 1),
    vertical_mm    numeric(8, 1),
    valid_until    date,
    document_id    uuid,
    notes          text not null default '',
    recorded_at    timestamptz not null,
    recorded_by    uuid not null,
    command_id     uuid not null,
    unique (asset_id, sequence)
);

-- ------------------------------------------------------------------- the record of changes

create table ims.audit_log (
    id           uuid primary key default gen_random_uuid(),
    command_id   uuid not null,
    at           timestamptz not null default now(),
    actor_id     uuid,
    action       text not null,
    entity       text not null,
    entity_id    text not null,
    before_json  jsonb,
    after_json   jsonb
);
create index on ims.audit_log (entity, entity_id);
create index on ims.audit_log (at);

-- One row per command: a phone that retries (a lost reply, a double tap) gets the first
-- answer back instead of doing the work twice.
create table ims.command_log (
    command_id    uuid primary key,
    action        text not null,
    actor_id      uuid,
    completed_at  timestamptz not null default now(),
    result_id     text not null default '',
    result        jsonb
);

-- ------------------------------------------------------------------- lock everything down

do $$
declare t record;
begin
    for t in select tablename from pg_tables where schemaname = 'ims' loop
        execute format('alter table ims.%I enable row level security', t.tablename);
        execute format('revoke all on ims.%I from public', t.tablename);
    end loop;
end $$;

-- Supabase's client roles get nothing in this schema, now or later.
do $$
declare r text;
begin
    foreach r in array array['anon', 'authenticated'] loop
        if exists (select 1 from pg_roles where rolname = r) then
            execute format('revoke all on schema ims from %I', r);
            execute format('revoke all on all tables in schema ims from %I', r);
            execute format('revoke all on all sequences in schema ims from %I', r);
            execute format('revoke all on all functions in schema ims from %I', r);
            execute format('alter default privileges in schema ims revoke all on tables from %I', r);
            execute format('alter default privileges in schema ims revoke all on functions from %I', r);
        end if;
    end loop;
end $$;
alter default privileges in schema ims revoke all on functions from public;
