-- IMS proof of concept: test data.
--
-- Paste this whole file into Supabase > SQL Editor and press Run, AFTER the five
-- migrations. Running it again changes nothing (fixed ids, "on conflict do nothing").
-- Dates are relative to the day you run it, so licences and maintenance stay realistic.
--
-- What it creates
--   Sites    MAIN-STORE (Bhubaneswar store), KJR-MINE (Keonjhar), JSP-MINE (Jajpur)
--   People   (sign in with these emails once you have created them in Authentication)
--     admin@example.com   Priya Sharma    Administrator
--     ravi@example.com    Ravi Kumar      Pilot, DGCA certificate valid for over a year
--     sunil@example.com   Sunil Patra     Pilot, certificate expires in 40 days (warning)
--     anita@example.com   Anita Das       Surveyor
--   Equipment, chosen to show the app's checks working:
--     DRN-0001  drone, ready, 46.5 h (its 50 h inspection is "due soon"), 4 motors fitted
--     DRN-0002  drone, ready
--     DRN-0003  drone with NO insurance: check-out is refused
--     BAT-0001..0003 good flight batteries; BAT-0004 near its cycle limit (warning);
--     BAT-0005 swollen at its last check: grounded
--     GNS-0001, GNS-0002 receivers (calibrated); GNS-0003 calibration EXPIRED: refused
--     GBT-0001..0002 receiver batteries, CTL-0001 controller, SDC-0001..0003 SD cards,
--     TRP-0001..0002 tripods, LAP-0001 laptop, DCH-0001 charger
--   Kits     KIT-DRN-01 "Mapping kit 1", KIT-GNS-01 "DGPS set 1"
--   Stock    120 GCP banners in MAIN-STORE (reorder level 30)
--   Projects PRJ-KJR-2611 "Keonjhar pit volume survey" (Ravi and Anita), PRJ-JSP-2612
--   History  two finished projects with numbered flights (PRJ-KJR-2609 flown by Ravi,
--            PRJ-JSP-2610 flown by Sunil), a chipped propeller on DRN-0001 found, fixed and
--            signed off, firmware updates, monthly checks on BAT-0002, a GNSS calibration,
--            and a noisy charger just reported (for the charts and the alerts page)
--
-- Then: Authentication > Users > Add user > Create new user, for each email above (any
-- password of 12+ characters, tick "Auto Confirm User"), and run:
--     select * from ims.link_accounts();

-- Fixed ids from names, so the script can be run twice safely.
create or replace function pg_temp.pid(p_key text) returns uuid language sql immutable
as $$ select md5('ims-poc:' || p_key)::uuid $$;
create or replace function pg_temp.type_id(p_code text) returns uuid language sql stable
as $$ select id from ims.item_types where code = p_code $$;

do $$
begin
    if not exists (select 1 from ims.item_types where code = 'DRONE_AIRFRAME') then
        raise exception 'Run the five migrations in supabase/migrations first.';
    end if;
end $$;

-- ------------------------------------------------------------------- sites

insert into ims.sites (id, code, name, kind, region, mineral, status) values
    (pg_temp.pid('site:MAIN'), 'MAIN-STORE', 'Bhubaneswar main store', 'store', 'Khordha, Odisha', '', 'active'),
    (pg_temp.pid('site:KJR'), 'KJR-MINE', 'Keonjhar iron ore mine', 'mine_site', 'Keonjhar, Odisha', 'Iron ore', 'active'),
    (pg_temp.pid('site:JSP'), 'JSP-MINE', 'Jajpur chromite mine', 'mine_site', 'Jajpur, Odisha', 'Chromite', 'active')
on conflict (id) do nothing;

-- ------------------------------------------------------------------- people

insert into ims.users (id, username, full_name, role, employee_id, email, phone, licence_number, licence_expires_on) values
    (pg_temp.pid('user:admin'), 'priya', 'Priya Sharma', 'admin', 'EMP-0001', 'admin@example.com', '9000000001', null, null),
    (pg_temp.pid('user:ravi'), 'ravi', 'Ravi Kumar', 'pilot', 'EMP-0102', 'ravi@example.com', '9000000002', 'DGCA-RPC-2291', current_date + 420),
    (pg_temp.pid('user:sunil'), 'sunil', 'Sunil Patra', 'pilot', 'EMP-0107', 'sunil@example.com', '9000000003', 'DGCA-RPC-3155', current_date + 40),
    (pg_temp.pid('user:anita'), 'anita', 'Anita Das', 'surveyor', 'EMP-0144', 'anita@example.com', '9000000004', null, null)
on conflict (id) do nothing;

-- ------------------------------------------------------------------- equipment

insert into ims.assets (id, item_type_id, asset_tag, serial_number, make, model, home_site_id, acquired_on)
select pg_temp.pid('asset:' || a.tag), pg_temp.type_id(a.code), a.tag, a.serial, a.make, a.model,
       pg_temp.pid('site:MAIN'), current_date - 200
from (values
    ('DRN-0001', 'DRONE_AIRFRAME', '1581F5FHD231A', 'DJI', 'Matrice 350 RTK'),
    ('DRN-0002', 'DRONE_AIRFRAME', '1581F5FHD231B', 'DJI', 'Matrice 350 RTK'),
    ('DRN-0003', 'DRONE_AIRFRAME', '1581F5FHD231C', 'DJI', 'Matrice 300 RTK'),
    ('MOT-0001', 'MOTOR', 'M350-MOT-1001', 'DJI', 'M350 motor'),
    ('MOT-0002', 'MOTOR', 'M350-MOT-1002', 'DJI', 'M350 motor'),
    ('MOT-0003', 'MOTOR', 'M350-MOT-1003', 'DJI', 'M350 motor'),
    ('MOT-0004', 'MOTOR', 'M350-MOT-1004', 'DJI', 'M350 motor'),
    ('BAT-0001', 'DRONE_BATTERY', 'TB65-2391', 'DJI', 'TB65'),
    ('BAT-0002', 'DRONE_BATTERY', 'TB65-2392', 'DJI', 'TB65'),
    ('BAT-0003', 'DRONE_BATTERY', 'TB65-2393', 'DJI', 'TB65'),
    ('BAT-0004', 'DRONE_BATTERY', 'TB65-1188', 'DJI', 'TB65'),
    ('BAT-0005', 'DRONE_BATTERY', 'TB65-0907', 'DJI', 'TB65'),
    ('GNS-0001', 'GNSS_RECEIVER', '6034F00123', 'Trimble', 'R12i'),
    ('GNS-0002', 'GNSS_RECEIVER', '6034F00124', 'Trimble', 'R12i'),
    ('GNS-0003', 'GNSS_RECEIVER', '5911A00877', 'Trimble', 'R10'),
    ('GBT-0001', 'GNSS_BATTERY', 'R12-BAT-01', 'Trimble', 'R12 battery'),
    ('GBT-0002', 'GNSS_BATTERY', 'R12-BAT-02', 'Trimble', 'R12 battery'),
    ('CTL-0001', 'CONTROLLER', 'TSC7-55120', 'Trimble', 'TSC7'),
    ('SDC-0001', 'SD_CARD', null, 'SanDisk', 'Extreme 256 GB'),
    ('SDC-0002', 'SD_CARD', null, 'SanDisk', 'Extreme 256 GB'),
    ('SDC-0003', 'SD_CARD', null, 'SanDisk', 'Extreme 256 GB'),
    ('TRP-0001', 'TRIPOD', null, 'Leica', 'GST120'),
    ('TRP-0002', 'TRIPOD', null, 'Leica', 'GST120'),
    ('LAP-0001', 'LAPTOP', null, 'Dell', 'Latitude 5440'),
    ('DCH-0001', 'DRONE_BATTERY_CHARGER', null, 'DJI', 'BS65')
) as a(tag, code, serial, make, model)
on conflict (id) do nothing;

-- Usage before the history below (opening balances); the flights below bring DRN-0001
-- to 46.5 h, BAT-0001 to 42 cycles and BAT-0002 to 44.
insert into ims.usage_entries (id, asset_id, sequence, meter, amount, occurred_on, source, recorded_at,
                               recorded_by, command_id, note)
select pg_temp.pid('usage:' || u.tag || ':' || u.meter), pg_temp.pid('asset:' || u.tag), u.seq, u.meter, u.amount,
       current_date - 120, 'opening_balance', now(), pg_temp.pid('user:admin'), pg_temp.pid('command:poc'),
       'Opening balance at registration'
from (values
    ('DRN-0001', 1, 'cycles', 201), ('DRN-0001', 2, 'hours', 41.25), ('DRN-0001', 3, 'landings', 203),
    ('DRN-0002', 1, 'cycles', 40), ('DRN-0002', 2, 'hours', 12.25), ('DRN-0002', 3, 'landings', 41),
    ('DRN-0003', 1, 'hours', 5),
    ('MOT-0001', 1, 'hours', 41.25), ('MOT-0002', 1, 'hours', 41.25),
    ('MOT-0003', 1, 'hours', 41.25), ('MOT-0004', 1, 'hours', 41.25),
    ('BAT-0001', 1, 'cycles', 37), ('BAT-0002', 1, 'cycles', 40), ('BAT-0003', 1, 'cycles', 12),
    ('BAT-0004', 1, 'cycles', 185), ('BAT-0005', 1, 'cycles', 96),
    ('GNS-0001', 1, 'hours', 310), ('GNS-0002', 1, 'hours', 295), ('GNS-0003', 1, 'hours', 1210),
    ('GBT-0001', 1, 'cycles', 60), ('GBT-0002', 1, 'cycles', 58)
) as u(tag, seq, meter, amount)
on conflict (id) do nothing;

-- Papers: UIN and insurance for drones (DRN-0003 has no insurance); calibration for receivers.
insert into ims.asset_documents (id, asset_id, kind, reference, issuer, issued_on, valid_until)
select pg_temp.pid('doc:' || d.tag || ':' || d.kind), pg_temp.pid('asset:' || d.tag), d.kind, d.reference, d.issuer,
       current_date - 180, d.valid_until
from (values
    ('DRN-0001', 'uin', 'UA2024OD0001231', 'Digital Sky', null::date),
    ('DRN-0001', 'insurance', 'POL-77812', 'New India Assurance', current_date + 250),
    ('DRN-0002', 'uin', 'UA2024OD0001232', 'Digital Sky', null),
    ('DRN-0002', 'insurance', 'POL-77813', 'New India Assurance', current_date + 250),
    ('DRN-0003', 'uin', 'UA2023OD0000877', 'Digital Sky', null),
    ('GNS-0001', 'calibration', 'CAL-2026-118', 'Trimble service centre, Kolkata', current_date + 200),
    ('GNS-0002', 'calibration', 'CAL-2026-119', 'Trimble service centre, Kolkata', current_date + 200),
    ('GNS-0003', 'calibration', 'CAL-2025-044', 'Trimble service centre, Kolkata', current_date - 10)
) as d(tag, kind, reference, issuer, valid_until)
on conflict (id) do nothing;

-- Four motors fitted to DRN-0001.
insert into ims.configuration_events (id, component_id, sequence, change, parent_id, position, recorded_at,
                                      recorded_by, command_id, note)
select pg_temp.pid('fit:' || m.tag), pg_temp.pid('asset:' || m.tag), 1, 'installed', pg_temp.pid('asset:DRN-0001'),
       m.position, now(), pg_temp.pid('user:admin'), pg_temp.pid('command:poc'), ''
from (values ('MOT-0001', 'Motor 1'), ('MOT-0002', 'Motor 2'), ('MOT-0003', 'Motor 3'), ('MOT-0004', 'Motor 4'))
     as m(tag, position)
on conflict (id) do nothing;

-- Battery checks: BAT-0001 healthy; BAT-0005 found swollen, so it is grounded.
insert into ims.battery_checks (id, asset_id, sequence, checked_on, health_pct, internal_resistance_mohm,
                                swelling, damage, charge_state, notes, recorded_at, recorded_by, command_id) values
    (pg_temp.pid('check:BAT-0001'), pg_temp.pid('asset:BAT-0001'), 1, current_date - 5, 94, 4.2, false, false,
     'storage', '', now(), pg_temp.pid('user:admin'), pg_temp.pid('command:poc')),
    (pg_temp.pid('check:BAT-0005'), pg_temp.pid('asset:BAT-0005'), 1, current_date - 3, null, null, true, false,
     'unknown', 'Pack puffed on one side after a hot day', now(), pg_temp.pid('user:admin'), pg_temp.pid('command:poc'))
on conflict (id) do nothing;
insert into ims.status_events (id, asset_id, sequence, command_id, recorded_at, recorded_by, before_serviceability,
                               before_custody, after_serviceability, after_custody, reason)
values (pg_temp.pid('status:BAT-0005'), pg_temp.pid('asset:BAT-0005'), 1, pg_temp.pid('command:poc'), now(),
        pg_temp.pid('user:admin'), 'serviceable', 'in_store', 'unserviceable', 'in_store',
        'Grounded automatically: Battery swelling found at the last check: retire it safely')
on conflict (id) do nothing;

-- ------------------------------------------------------------------- kits

insert into ims.kits (id, code, name, template_id, members, home_site_id) values
    (pg_temp.pid('kit:DRN-01'), 'KIT-DRN-01', 'Mapping kit 1',
     (select id from ims.kit_templates where name_key = 'drone kit'),
     array[pg_temp.pid('asset:DRN-0001'), pg_temp.pid('asset:BAT-0001'), pg_temp.pid('asset:BAT-0002'),
           pg_temp.pid('asset:SDC-0001'), pg_temp.pid('asset:DCH-0001')], pg_temp.pid('site:MAIN')),
    (pg_temp.pid('kit:GNS-01'), 'KIT-GNS-01', 'DGPS set 1',
     (select id from ims.kit_templates where name_key = 'dgps set'),
     array[pg_temp.pid('asset:GNS-0001'), pg_temp.pid('asset:GNS-0002'), pg_temp.pid('asset:GBT-0001'),
           pg_temp.pid('asset:GBT-0002'), pg_temp.pid('asset:CTL-0001'), pg_temp.pid('asset:TRP-0001'),
           pg_temp.pid('asset:TRP-0002')], pg_temp.pid('site:MAIN'))
on conflict (id) do nothing;

-- ------------------------------------------------------------------- GCP banners

insert into ims.stock_movements (id, item_type_id, sequence, location_id, kind, quantity, recorded_at, recorded_by,
                                 command_id, reason)
select pg_temp.pid('gcp:received'), pg_temp.type_id('GCP_BANNER'),
       (select coalesce(max(sequence), 0) + 1 from ims.stock_movements where item_type_id = pg_temp.type_id('GCP_BANNER')),
       pg_temp.pid('site:MAIN'), 'received', 120, now(), pg_temp.pid('user:admin'), pg_temp.pid('command:poc'),
       'PO-2026-041'
where not exists (select 1 from ims.stock_movements where id = pg_temp.pid('gcp:received'));
insert into ims.reorder_levels (id, item_type_id, location_id, level)
values (pg_temp.pid('reorder:MAIN'), pg_temp.type_id('GCP_BANNER'), pg_temp.pid('site:MAIN'), 30)
on conflict (id) do nothing;

-- ------------------------------------------------------------------- projects

insert into ims.projects (id, code, name, site_id, client, starts_on, ends_on, chief_pilot_id, surveyor_id, status) values
    (pg_temp.pid('project:KJR'), 'PRJ-KJR-2611', 'Keonjhar pit volume survey', pg_temp.pid('site:KJR'),
     'Odisha Mining Corporation', current_date, current_date + 10, pg_temp.pid('user:ravi'),
     pg_temp.pid('user:anita'), 'planned'),
    (pg_temp.pid('project:JSP'), 'PRJ-JSP-2612', 'Jajpur stockpile volumes', pg_temp.pid('site:JSP'),
     '', current_date + 7, current_date + 14, pg_temp.pid('user:sunil'), pg_temp.pid('user:anita'), 'planned')
on conflict (id) do nothing;

-- ------------------------------------------------------------------- history

-- Two finished projects, so items and people have a story: flights per month, projects,
-- a defect found and fixed, firmware, battery checks and a calibration.
insert into ims.projects (id, code, name, site_id, client, starts_on, ends_on, chief_pilot_id, surveyor_id, status) values
    (pg_temp.pid('project:KJR9'), 'PRJ-KJR-2609', 'Keonjhar monthly volumes, September', pg_temp.pid('site:KJR'),
     'Odisha Mining Corporation', current_date - 76, current_date - 72, pg_temp.pid('user:ravi'),
     pg_temp.pid('user:anita'), 'completed'),
    (pg_temp.pid('project:JSP10'), 'PRJ-JSP-2610', 'Jajpur haul road survey', pg_temp.pid('site:JSP'),
     '', current_date - 36, current_date - 31, pg_temp.pid('user:sunil'), pg_temp.pid('user:anita'), 'completed')
on conflict (id) do nothing;

do $$
declare
    v_items uuid[] := array[pg_temp.pid('asset:DRN-0001'), pg_temp.pid('asset:BAT-0001'),
                            pg_temp.pid('asset:BAT-0002'), pg_temp.pid('asset:SDC-0001')];
    v_admin uuid := pg_temp.pid('user:admin');
    v_cmd uuid := pg_temp.pid('command:poc-history');
    v_drone uuid := pg_temp.pid('asset:DRN-0001');
    v_f record;
    v_entries jsonb;
    v_part uuid;
begin
    if exists (select 1 from ims.sorties where id = pg_temp.pid('flight:KJR9:1')) then
        return;   -- already loaded
    end if;
    if (select amount from ims.usage_entries where id = pg_temp.pid('usage:DRN-0001:hours')) <> 41.25 then
        raise notice 'Older test data is loaded: run poc_remove_all_data.sql, then this file, to add the history.';
        return;
    end if;
    insert into ims.deployments (id, project_id, asset_ids, crew_ids, deployed_on, created_at, created_by, state,
                                 returned_on, returned_by, returns, return_site_id)
    select pg_temp.pid('deployment:' || d.key), pg_temp.pid('project:' || d.key), v_items,
           array[pg_temp.pid('user:' || d.pilot), pg_temp.pid('user:anita')], current_date - d.out_days,
           (current_date - d.out_days)::timestamptz + interval '8 hours', pg_temp.pid('user:' || d.pilot), 'returned',
           current_date - d.back_days, pg_temp.pid('user:' || d.pilot),
           (select jsonb_agg(jsonb_build_object('asset_id', i, 'condition', 'ok', 'note', '')) from unnest(v_items) i),
           pg_temp.pid('site:MAIN')
      from (values ('KJR9', 'ravi', 76, 72), ('JSP10', 'sunil', 36, 31)) d(key, pilot, out_days, back_days);

    -- out and back for each item; DRN-0001 grounded by a chipped propeller in between
    insert into ims.status_events (id, asset_id, sequence, command_id, recorded_at, recorded_by, before_serviceability,
                                   before_custody, after_serviceability, after_custody, reason, project_id)
    select gen_random_uuid(), e.asset, e.seq, v_cmd, (current_date - e.days)::timestamptz + e.at, v_admin,
           e.bs, e.bc, e.s, e.c, e.reason, pg_temp.pid('project:' || e.project)
      from (select i asset, x.* from unnest(v_items[2:4]) i cross join (values
                (1, 76, interval '8 hours', 'serviceable', 'in_store', 'serviceable', 'deployed', '', 'KJR9'),
                (2, 72, interval '17 hours', 'serviceable', 'deployed', 'serviceable', 'in_store', 'Returned', 'KJR9'),
                (3, 36, interval '8 hours', 'serviceable', 'in_store', 'serviceable', 'deployed', '', 'JSP10'),
                (4, 31, interval '17 hours', 'serviceable', 'deployed', 'serviceable', 'in_store', 'Returned', 'JSP10'))
                x(seq, days, at, bs, bc, s, c, reason, project)
            union all
            select v_drone, x.* from (values
                (1, 76, interval '8 hours', 'serviceable', 'in_store', 'serviceable', 'deployed', '', 'KJR9'),
                (2, 73, interval '10 hours', 'serviceable', 'deployed', 'unserviceable', 'deployed',
                 'DEF-0001: propeller chipped on landing after F-04', 'KJR9'),
                (3, 72, interval '17 hours', 'unserviceable', 'deployed', 'unserviceable', 'in_store', 'Returned', 'KJR9'),
                (4, 70, interval '15 hours', 'unserviceable', 'in_store', 'serviceable', 'in_store',
                 'WO-0001 signed off: propeller set replaced', null),
                (5, 36, interval '8 hours', 'serviceable', 'in_store', 'serviceable', 'deployed', '', 'JSP10'),
                (6, 31, interval '17 hours', 'serviceable', 'deployed', 'serviceable', 'in_store', 'Returned', 'JSP10'))
                x(seq, days, at, bs, bc, s, c, reason, project)) e;

    -- the flights, with the usage they put on the drone, its motors and the batteries
    for v_f in
        select * from (values
            ('KJR9', 1, 75, 'ravi', 0.60, 'BAT-0001', 'North pit, benches 1-3', time '09:10', time '09:46', 420),
            ('KJR9', 2, 75, 'ravi', 0.55, 'BAT-0002', 'North pit, benches 4-6', time '10:05', time '10:38', 388),
            ('KJR9', 3, 74, 'ravi', 0.65, 'BAT-0001', 'South dump', time '09:20', time '09:59', 451),
            ('KJR9', 4, 73, 'ravi', 0.70, 'BAT-0002', 'Stockpile yard', time '09:00', time '09:42', 502),
            ('JSP10', 1, 35, 'sunil', 0.50, 'BAT-0001', 'Haul road, km 0-2', time '08:30', time '09:00', 310),
            ('JSP10', 2, 35, 'sunil', 0.60, 'BAT-0002', 'Haul road, km 2-4', time '09:20', time '09:56', 355),
            ('JSP10', 3, 34, 'sunil', 0.40, 'BAT-0001', 'Crusher area', time '08:45', time '09:09', 240),
            ('JSP10', 4, 33, 'sunil', 0.75, 'BAT-0002', 'Haul road, km 4-7', time '08:15', time '09:00', 530),
            ('JSP10', 5, 33, 'sunil', 0.50, 'BAT-0001', 'Weighbridge', time '09:30', time '10:00', 298))
            f(project, no, days, pilot, hours, battery, mission, took_off, landed, images)
        order by days desc, no
    loop
        v_entries := jsonb_build_array(
            jsonb_build_array(v_drone, ims.append_usage(v_drone, 'hours', v_f.hours, current_date - v_f.days, 'sortie',
                pg_temp.pid('project:' || v_f.project), 'Flight', v_cmd, v_admin)),
            jsonb_build_array(v_drone, ims.append_usage(v_drone, 'landings', 1, current_date - v_f.days, 'sortie',
                pg_temp.pid('project:' || v_f.project), 'Flight', v_cmd, v_admin)),
            jsonb_build_array(v_drone, ims.append_usage(v_drone, 'cycles', 1, current_date - v_f.days, 'sortie',
                pg_temp.pid('project:' || v_f.project), 'Flight', v_cmd, v_admin)),
            jsonb_build_array(pg_temp.pid('asset:' || v_f.battery), ims.append_usage(pg_temp.pid('asset:' || v_f.battery),
                'cycles', 1, current_date - v_f.days, 'sortie', pg_temp.pid('project:' || v_f.project), 'Flight',
                v_cmd, v_admin)));
        for v_part in select f from ims.fitted_parts(v_drone) f loop
            v_entries := v_entries || jsonb_build_array(jsonb_build_array(v_part, ims.append_usage(v_part, 'hours',
                v_f.hours, current_date - v_f.days, 'sortie', pg_temp.pid('project:' || v_f.project), 'Flight',
                v_cmd, v_admin)));
        end loop;
        insert into ims.sorties (id, project_id, deployment_id, drone_id, pilot_id, flown_on, hours, landings, cycles,
                                 battery_ids, media_ids, notes, recorded_at, recorded_by, usage_entries, images,
                                 flight_no, mission, took_off_at, landed_at)
        values (pg_temp.pid('flight:' || v_f.project || ':' || v_f.no), pg_temp.pid('project:' || v_f.project),
                pg_temp.pid('deployment:' || v_f.project), v_drone, pg_temp.pid('user:' || v_f.pilot),
                current_date - v_f.days, v_f.hours, 1, 1, array[pg_temp.pid('asset:' || v_f.battery)],
                array[pg_temp.pid('asset:SDC-0001')], '', (current_date - v_f.days)::timestamptz + v_f.landed,
                pg_temp.pid('user:' || v_f.pilot), v_entries, v_f.images, v_f.no, v_f.mission, v_f.took_off, v_f.landed);
    end loop;

    -- the chipped propeller: reported by Ravi, grounded, fixed and signed off
    insert into ims.work_orders (id, number, asset_id, title, defect_ids, state, opened_by, opened_at, work_done,
                                 parts, completed_by, completed_at, certified_by, certified_at)
    values (pg_temp.pid('workorder:1'), 'WO-0001', v_drone, 'Replace chipped propeller set',
            array[pg_temp.pid('defect:1')], 'certified', v_admin, (current_date - 72)::timestamptz + interval '18 hours',
            'Propeller set replaced; motors checked; test hover OK.', 'Propeller set 2110S',
            v_admin, (current_date - 71)::timestamptz + interval '16 hours',
            v_admin, (current_date - 70)::timestamptz + interval '15 hours');
    insert into ims.defects (id, number, asset_id, description, reported_by, reported_at, found_on, state,
                             assessed_by, assessed_at, assessment_note, work_order_id)
    values (pg_temp.pid('defect:1'), 'DEF-0001', v_drone, 'Propeller chipped on landing after F-04 (stony ground).',
            pg_temp.pid('user:ravi'), (current_date - 73)::timestamptz + interval '10 hours', current_date - 73,
            'rectified', v_admin, (current_date - 70)::timestamptz + interval '15 hours',
            'Propeller set replaced under WO-0001.', pg_temp.pid('workorder:1'));
    -- a charger just reported as faulty (for the alerts page)
    insert into ims.defects (id, number, asset_id, description, reported_by, reported_at, found_on, state)
    values (pg_temp.pid('defect:2'), 'DEF-0002', pg_temp.pid('asset:DCH-0001'),
            'Charger fan is noisy and the case gets very hot.', pg_temp.pid('user:sunil'),
            (current_date - 2)::timestamptz + interval '18 hours', current_date - 2, 'reported');

    -- the annual service and firmware on DRN-0001
    insert into ims.task_completions (id, asset_id, sequence, task_id, done_on, meters, notes, recorded_at,
                                      recorded_by, command_id)
    select pg_temp.pid('completion:DRN-0001:annual'), v_drone, 1, t.id, current_date - 110,
           '{"hours": "41.25", "cycles": "201", "landings": "203"}', 'All checks passed; IMU and compass calibrated.',
           (current_date - 110)::timestamptz + interval '12 hours', v_admin, v_cmd
      from ims.maintenance_tasks t
     where t.name = 'Annual service' and t.item_type_id = pg_temp.type_id('DRONE_AIRFRAME');
    insert into ims.firmware_records (id, asset_id, sequence, version, installed_on, recorded_at, recorded_by,
                                      command_id, note) values
        (pg_temp.pid('firmware:DRN-0001:1'), v_drone, 1, 'v09.01.0300', current_date - 150, now(), v_admin, v_cmd, ''),
        (pg_temp.pid('firmware:DRN-0001:2'), v_drone, 2, 'v10.00.0200', current_date - 45, now(), v_admin, v_cmd,
         'Improved RTK fix time');

    -- monthly checks on BAT-0002: slowly ageing, as batteries do
    insert into ims.battery_checks (id, asset_id, sequence, checked_on, health_pct, internal_resistance_mohm,
                                    cell_imbalance_mv, swelling, damage, charge_state, notes, recorded_at, recorded_by,
                                    command_id)
    select pg_temp.pid('check:BAT-0002:' || c.seq), pg_temp.pid('asset:BAT-0002'), c.seq, current_date - c.days,
           c.health, c.resistance, c.imbalance, false, false, 'storage', '', now(), v_admin, v_cmd
      from (values (1, 100, 99, 3.5, 8), (2, 74, 97, 3.7, 10), (3, 37, 95, 3.9, 12), (4, 12, 93, 4.1, 15))
           c(seq, days, health, resistance, imbalance);

    -- a calibration of GNS-0001 at the service centre
    insert into ims.calibration_records (id, asset_id, sequence, kind, done_on, method, reference, result,
                                         horizontal_mm, vertical_mm, valid_until, notes, recorded_at, recorded_by,
                                         command_id)
    values (pg_temp.pid('calibration:GNS-0001:1'), pg_temp.pid('asset:GNS-0001'), 1, 'calibration',
            current_date - 165, 'Zero baseline and known points', 'CAL-2026-118', 'pass', 8, 15,
            current_date + 200, '', now(), v_admin, v_cmd);
end $$;

-- A summary to check it worked.
select 'sites' as what, count(*) as how_many from ims.sites
union all select 'people', count(*) from ims.users
union all select 'equipment', count(*) from ims.assets
union all select 'kits', count(*) from ims.kits
union all select 'projects', count(*) from ims.projects
union all select 'GCP banners in MAIN-STORE',
          ims.on_hand(pg_temp.type_id('GCP_BANNER'), pg_temp.pid('site:MAIN'));
