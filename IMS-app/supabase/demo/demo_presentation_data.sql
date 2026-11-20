-- IMS: presentation (demo) data.
--
-- A realistic company to show IMS with: 11 people, 6 sites, about 70 items of equipment,
-- 4 kits, 6 projects (finished, live and planned) with four months of flights and survey
-- sessions, maintenance, defects in every state, battery health trends, papers that are
-- missing or expiring, a live check-out in the field, reservations and GCP banner stock.
-- Every date is relative to the day you run it, so the demo always looks current.
--
-- HOW TO USE (details: IMS-app/supabase/demo/DEMO_DATA.md)
--   1. Clear old data: run IMS-app/supabase/poc/poc_remove_all_data.sql.
--   2. Paste this WHOLE file into Supabase > SQL Editor, click at the end (nothing
--      selected) and press Run. The last result is a summary.
--   3. Everyone can sign in at once with the demo password below:
--        phone:   <username>@demo.example.com
--        desktop: priya or arjun (administrators)
--   Change DEMO_PASSWORD on the next line before running if you like (12+ characters).
create or replace function pg_temp.demo_password() returns text language sql immutable
as $$ select 'Demo-Field-2026!' $$;
--
-- Running it twice changes nothing. Remove it all again with poc_remove_all_data.sql.
--
-- What it shows (who to sign in as):
--   priya, arjun (administrators, desktop + phone): fleet overview, People, Alerts.
--   ravi  (pilot): live project PRJ-KJR-2611 in the field, flights today, equipment with him.
--   sunil (pilot): licence expiring in 25 days (warning everywhere).
--   meena (pilot): licence expired 12 days ago (cannot be the pilot on a check-out).
--   kiran (pilot): next project PRJ-TLC-2612 with an approved reservation.
--   anita, rahul, fatima (surveyors): survey sessions, DGPS sets.
--   vikram: deactivated pilot (cannot sign in; history kept).
--   Scan DRN-0001 (busy drone, 50 h check due soon), DRN-0003 (no insurance: refused),
--   DRN-0005 (grounded, in the workshop), BAT-0005 (swollen), GNS-0005 (calibration expired).

create or replace function pg_temp.pid(p_key text) returns uuid language sql immutable
as $$ select md5('ims-demo:' || p_key)::uuid $$;
create or replace function pg_temp.type_id(p_code text) returns uuid language sql stable
as $$ select id from ims.item_types where code = p_code $$;
create or replace function pg_temp.a(p_tag text) returns uuid language sql immutable
as $$ select pg_temp.pid('asset:' || p_tag) $$;
create or replace function pg_temp.u(p_name text) returns uuid language sql immutable
as $$ select pg_temp.pid('user:' || p_name) $$;
create or replace function pg_temp.p(p_key text) returns uuid language sql immutable
as $$ select pg_temp.pid('project:' || p_key) $$;

do $$
begin
    if not exists (select 1 from ims.item_types where code = 'DRONE_AIRFRAME') then
        raise exception 'Run the migrations in supabase/migrations first.';
    end if;
    if exists (select 1 from ims.users where id not in (select pg_temp.pid('user:' || n) from unnest(array[
            'priya','arjun','ravi','sunil','deepak','meena','kiran','vikram','anita','rahul','fatima']) n))
       or exists (select 1 from ims.assets a where a.id <> pg_temp.pid('asset:' || a.asset_tag)) then
        raise exception 'Other IMS data is present. Run poc_remove_all_data.sql first, then this file.';
    end if;
    if length(pg_temp.demo_password()) < 12 then
        raise exception 'The demo password must be at least 12 characters.';
    end if;
end $$;

-- ------------------------------------------------------------------- sites

insert into ims.sites (id, code, name, kind, region, mineral, status) values
    (pg_temp.pid('site:MAIN'), 'MAIN-STORE', 'Bhubaneswar main store', 'store', 'Khordha, Odisha', '', 'active'),
    (pg_temp.pid('site:WS'), 'BBSR-WS', 'Bhubaneswar workshop', 'workshop', 'Khordha, Odisha', '', 'active'),
    (pg_temp.pid('site:KJR'), 'KJR-MINE', 'Keonjhar iron ore mine', 'mine_site', 'Keonjhar, Odisha', 'Iron ore', 'active'),
    (pg_temp.pid('site:JSP'), 'JSP-MINE', 'Jajpur chromite mine', 'mine_site', 'Jajpur, Odisha', 'Chromite', 'active'),
    (pg_temp.pid('site:ANG'), 'ANG-MINE', 'Angul coal mine', 'mine_site', 'Angul, Odisha', 'Coal', 'active'),
    (pg_temp.pid('site:TLC'), 'TLC-MINE', 'Talcher coal mine', 'mine_site', 'Angul, Odisha', 'Coal', 'active')
on conflict (id) do nothing;

-- ------------------------------------------------------------------- people

insert into ims.users (id, username, full_name, role, employee_id, email, phone, licence_number,
                       licence_expires_on, is_active)
select pg_temp.u(p.username), p.username, p.full_name, p.role, p.emp, p.username || '@demo.example.com',
       p.phone, p.licence, case when p.licence is null then null else current_date + p.licence_days end, p.active
from (values
    ('priya',  'Priya Sharma',  'admin',    'EMP-0001', '9437000001', null,            0,   true),
    ('arjun',  'Arjun Mehta',   'admin',    'EMP-0002', '9437000002', null,            0,   true),
    ('ravi',   'Ravi Kumar',    'pilot',    'EMP-0102', '9437000102', 'DGCA-RPC-2291', 420, true),
    ('sunil',  'Sunil Patra',   'pilot',    'EMP-0107', '9437000107', 'DGCA-RPC-3155', 25,  true),
    ('deepak', 'Deepak Nayak',  'pilot',    'EMP-0111', '9437000111', 'DGCA-RPC-4012', 610, true),
    ('meena',  'Meena Rao',     'pilot',    'EMP-0115', '9437000115', 'DGCA-RPC-2870', -12, true),
    ('kiran',  'Kiran Behera',  'pilot',    'EMP-0118', '9437000118', 'DGCA-RPC-5120', 300, true),
    ('vikram', 'Vikram Singh',  'pilot',    'EMP-0090', '9437000090', 'DGCA-RPC-1188', 200, false),
    ('anita',  'Anita Das',     'surveyor', 'EMP-0144', '9437000144', null,            0,   true),
    ('rahul',  'Rahul Mohanty', 'surveyor', 'EMP-0150', '9437000150', null,            0,   true),
    ('fatima', 'Fatima Khan',   'surveyor', 'EMP-0153', '9437000153', null,            0,   true)
) as p(username, full_name, role, emp, phone, licence, licence_days, active)
on conflict (id) do nothing;

-- ------------------------------------------------------------------- equipment

insert into ims.assets (id, item_type_id, asset_tag, serial_number, make, model, home_site_id, acquired_on,
                        warranty_until, notes)
select pg_temp.a(e.tag), pg_temp.type_id(e.code), e.tag, e.serial, e.make, e.model, pg_temp.pid('site:MAIN'),
       current_date - e.age, case when e.warranty is null then null else current_date + e.warranty end, e.notes
from (values
    -- drones
    ('DRN-0001', 'DRONE_AIRFRAME', '1581F5FHD23A1', 'DJI', 'Matrice 350 RTK', 420, 300, 'The workhorse of mapping kit 1'),
    ('DRN-0002', 'DRONE_AIRFRAME', '1581F5FHD23A2', 'DJI', 'Matrice 350 RTK', 380, 340, ''),
    ('DRN-0003', 'DRONE_AIRFRAME', '1581F5FHD19C3', 'DJI', 'Matrice 300 RTK', 900, null, 'Insurance lapsed: renewal requested'),
    ('DRN-0004', 'DRONE_AIRFRAME', '1581F5FHD23A4', 'DJI', 'Matrice 350 RTK', 200, 500, 'Mapping kit 2'),
    ('DRN-0005', 'DRONE_AIRFRAME', '4QRDL7B0021J', 'DJI', 'Mavic 3 Enterprise', 520, null, ''),
    ('DRN-0006', 'DRONE_AIRFRAME', '0AXDF6400B17', 'DJI', 'Phantom 4 RTK', 1400, null, 'Backup drone'),
    -- parts fitted to drones
    ('MOT-0001', 'MOTOR', 'M350-MOT-1001', 'DJI', 'M350 motor', 420, null, ''),
    ('MOT-0002', 'MOTOR', 'M350-MOT-1002', 'DJI', 'M350 motor', 420, null, ''),
    ('MOT-0003', 'MOTOR', 'M350-MOT-1003', 'DJI', 'M350 motor', 420, null, ''),
    ('MOT-0004', 'MOTOR', 'M350-MOT-1004', 'DJI', 'M350 motor', 420, null, ''),
    ('MOT-0005', 'MOTOR', 'M350-MOT-1005', 'DJI', 'M350 motor', 200, null, ''),
    ('MOT-0006', 'MOTOR', 'M350-MOT-1006', 'DJI', 'M350 motor', 200, null, ''),
    ('MOT-0007', 'MOTOR', 'M350-MOT-1007', 'DJI', 'M350 motor', 200, null, ''),
    ('MOT-0008', 'MOTOR', 'M350-MOT-1008', 'DJI', 'M350 motor', 200, null, ''),
    ('PRP-0001', 'PROPELLER_SET', 'P2110S-0451', 'DJI', '2110s propellers', 70, null, 'Replaced after DEF-0001'),
    ('PRP-0002', 'PROPELLER_SET', 'P2110S-0452', 'DJI', '2110s propellers', 200, null, ''),
    ('CAM-0001', 'CAMERA', 'P1-35-11873', 'DJI', 'Zenmuse P1', 420, 300, ''),
    ('CAM-0002', 'CAMERA', 'P1-35-12210', 'DJI', 'Zenmuse P1', 200, 500, ''),
    -- drone batteries
    ('BAT-0001', 'DRONE_BATTERY', 'TB65-2391', 'DJI', 'TB65', 420, null, ''),
    ('BAT-0002', 'DRONE_BATTERY', 'TB65-2392', 'DJI', 'TB65', 420, null, ''),
    ('BAT-0003', 'DRONE_BATTERY', 'TB65-2393', 'DJI', 'TB65', 420, null, ''),
    ('BAT-0004', 'DRONE_BATTERY', 'TB65-1188', 'DJI', 'TB65', 760, null, 'Near its cycle limit'),
    ('BAT-0005', 'DRONE_BATTERY', 'TB65-0907', 'DJI', 'TB65', 640, null, ''),
    ('BAT-0006', 'DRONE_BATTERY', 'TB65-2401', 'DJI', 'TB65', 200, null, ''),
    ('BAT-0007', 'DRONE_BATTERY', 'TB65-2402', 'DJI', 'TB65', 200, null, ''),
    ('BAT-0008', 'DRONE_BATTERY', 'TB65-2403', 'DJI', 'TB65', 200, null, ''),
    ('BAT-0009', 'DRONE_BATTERY', 'TB65-2404', 'DJI', 'TB65', 200, null, 'Spare: long in storage'),
    ('BAT-0010', 'DRONE_BATTERY', 'TB30-5520', 'DJI', 'TB30', 1400, null, 'Retired: worn out'),
    -- DGPS receivers, their batteries and accessories
    ('GNS-0001', 'GNSS_RECEIVER', '6034F00123', 'Trimble', 'R12i', 500, 200, 'DGPS set 1 base'),
    ('GNS-0002', 'GNSS_RECEIVER', '6034F00124', 'Trimble', 'R12i', 500, 200, 'DGPS set 1 rover'),
    ('GNS-0003', 'GNSS_RECEIVER', '6034F00451', 'Trimble', 'R12i', 300, 400, 'DGPS set 2 base'),
    ('GNS-0004', 'GNSS_RECEIVER', '6034F00452', 'Trimble', 'R12i', 300, 400, 'DGPS set 2 rover'),
    ('GNS-0005', 'GNSS_RECEIVER', '5911A00877', 'Trimble', 'R10', 1500, null, ''),
    ('GNS-0006', 'GNSS_RECEIVER', 'CHC-I90-3381', 'CHC Navigation', 'i90', 700, null, ''),
    ('GBT-0001', 'GNSS_BATTERY', 'R12-BAT-01', 'Trimble', 'R12 battery', 500, null, ''),
    ('GBT-0002', 'GNSS_BATTERY', 'R12-BAT-02', 'Trimble', 'R12 battery', 500, null, ''),
    ('GBT-0003', 'GNSS_BATTERY', 'R12-BAT-03', 'Trimble', 'R12 battery', 500, null, ''),
    ('GBT-0004', 'GNSS_BATTERY', 'R12-BAT-04', 'Trimble', 'R12 battery', 500, null, ''),
    ('GBT-0005', 'GNSS_BATTERY', 'R12-BAT-05', 'Trimble', 'R12 battery', 300, null, ''),
    ('GBT-0006', 'GNSS_BATTERY', 'R12-BAT-06', 'Trimble', 'R12 battery', 300, null, ''),
    ('GBT-0007', 'GNSS_BATTERY', 'R12-BAT-07', 'Trimble', 'R12 battery', 300, null, ''),
    ('GBT-0008', 'GNSS_BATTERY', 'R12-BAT-08', 'Trimble', 'R12 battery', 300, null, ''),
    ('CTL-0001', 'CONTROLLER', 'TSC7-55120', 'Trimble', 'TSC7', 500, null, ''),
    ('CTL-0002', 'CONTROLLER', 'TSC7-55988', 'Trimble', 'TSC7', 300, null, ''),
    ('TRP-0001', 'TRIPOD', null, 'Leica', 'GST120', 500, null, ''),
    ('TRP-0002', 'TRIPOD', null, 'Leica', 'GST120', 500, null, ''),
    ('TRP-0003', 'TRIPOD', null, 'Leica', 'GST120', 300, null, ''),
    ('TRP-0004', 'TRIPOD', null, 'Leica', 'GST120', 300, null, ''),
    ('BIP-0001', 'BIPOD', null, 'Seco', 'Thumb-release bipod', 500, null, ''),
    ('BIP-0002', 'BIPOD', null, 'Seco', 'Thumb-release bipod', 300, null, ''),
    ('TBR-0001', 'TRIBRACH', null, 'Leica', 'GDF321', 500, null, ''),
    ('TBR-0002', 'TRIBRACH', null, 'Leica', 'GDF321', 300, null, ''),
    -- field electronics and data
    ('DCH-0001', 'DRONE_BATTERY_CHARGER', null, 'DJI', 'BS65', 420, null, ''),
    ('DCH-0002', 'DRONE_BATTERY_CHARGER', null, 'DJI', 'BS65', 200, null, ''),
    ('LAP-0001', 'LAPTOP', null, 'Dell', 'Precision 3581', 420, 300, ''),
    ('LAP-0002', 'LAPTOP', null, 'Dell', 'Latitude 5440', 200, 500, ''),
    ('SDC-0001', 'SD_CARD', null, 'SanDisk', 'Extreme 256 GB', 420, null, ''),
    ('SDC-0002', 'SD_CARD', null, 'SanDisk', 'Extreme 256 GB', 420, null, ''),
    ('SDC-0003', 'SD_CARD', null, 'SanDisk', 'Extreme 256 GB', 200, null, ''),
    ('SDC-0004', 'SD_CARD', null, 'SanDisk', 'Extreme 256 GB', 200, null, ''),
    ('HDD-0001', 'HARD_DISK', null, 'Samsung', 'T7 2 TB', 420, null, 'Project data archive'),
    ('ANM-0001', 'ANEMOMETER', null, 'Kestrel', '2000', 420, null, ''),
    ('LPC-0001', 'LIPO_CHECKER', null, 'ISDT', 'BattGo BG-8S', 420, null, ''),
    ('PWB-0001', 'POWER_BANK', null, 'Anker', '737', 420, null, ''),
    ('PWB-0002', 'POWER_BANK', null, 'Anker', '737', 200, null, '')
) as e(tag, code, serial, make, model, age, warranty, notes)
on conflict (id) do nothing;

-- ------------------------------------------------------------------- papers

insert into ims.asset_documents (id, asset_id, kind, reference, issuer, issued_on, valid_until)
select pg_temp.pid('doc:' || d.tag || ':' || d.kind), pg_temp.a(d.tag), d.kind, d.reference, d.issuer,
       current_date - 200, case when d.days is null then null else current_date + d.days end
from (values
    ('DRN-0001', 'uin', 'UA2024OD0001231', 'Digital Sky', null::integer),
    ('DRN-0001', 'insurance', 'NIA-POL-77812', 'New India Assurance', 250),
    ('DRN-0002', 'uin', 'UA2024OD0001232', 'Digital Sky', null),
    ('DRN-0002', 'insurance', 'NIA-POL-77813', 'New India Assurance', 18),
    ('DRN-0003', 'uin', 'UA2023OD0000877', 'Digital Sky', null),
    ('DRN-0004', 'uin', 'UA2025OD0004410', 'Digital Sky', null),
    ('DRN-0004', 'insurance', 'NIA-POL-90155', 'New India Assurance', 330),
    ('DRN-0005', 'uin', 'UA2024OD0002990', 'Digital Sky', null),
    ('DRN-0005', 'insurance', 'NIA-POL-80020', 'New India Assurance', 140),
    ('DRN-0006', 'uin', 'UA2022OD0000412', 'Digital Sky', null),
    ('DRN-0006', 'insurance', 'NIA-POL-61200', 'New India Assurance', 60),
    ('GNS-0001', 'calibration', 'CAL-2026-118', 'Trimble service centre, Kolkata', 200),
    ('GNS-0002', 'calibration', 'CAL-2026-119', 'Trimble service centre, Kolkata', 200),
    ('GNS-0003', 'calibration', 'CAL-2026-204', 'Trimble service centre, Kolkata', 310),
    ('GNS-0004', 'calibration', 'CAL-2026-205', 'Trimble service centre, Kolkata', 310),
    ('GNS-0005', 'calibration', 'CAL-2025-044', 'Trimble service centre, Kolkata', -10),
    ('GNS-0006', 'calibration', 'CHC-CAL-7781', 'CHC Navigation, Bhubaneswar', 20)
) as d(tag, kind, reference, issuer, days)
on conflict (id) do nothing;

-- ------------------------------------------------------------------- kits

insert into ims.kits (id, code, name, template_id, members, home_site_id)
select pg_temp.pid('kit:' || k.code), k.code, k.name,
       (select id from ims.kit_templates where name_key = k.template),
       array(select pg_temp.a(m) from unnest(k.members) m), pg_temp.pid('site:MAIN')
from (values
    ('KIT-DRN-01', 'Mapping kit 1', 'drone kit',
     array['DRN-0001','BAT-0001','BAT-0002','BAT-0003','BAT-0009','SDC-0001','SDC-0002','DCH-0001','LAP-0001','ANM-0001','LPC-0001']),
    ('KIT-DRN-02', 'Mapping kit 2', 'drone kit',
     array['DRN-0004','BAT-0006','BAT-0007','BAT-0008','SDC-0003','SDC-0004','DCH-0002','LAP-0002','PWB-0001']),
    ('KIT-GNS-01', 'DGPS set 1', 'dgps set',
     array['GNS-0001','GNS-0002','GBT-0001','GBT-0002','GBT-0003','GBT-0004','CTL-0001','TRP-0001','TRP-0002','BIP-0001','TBR-0001']),
    ('KIT-GNS-02', 'DGPS set 2', 'dgps set',
     array['GNS-0003','GNS-0004','GBT-0005','GBT-0006','GBT-0007','GBT-0008','CTL-0002','TRP-0003','TRP-0004','BIP-0002','TBR-0002'])
) as k(code, name, template, members)
on conflict (id) do nothing;

-- ------------------------------------------------------------------- GCP banners

insert into ims.reorder_levels (id, item_type_id, location_id, level)
values (pg_temp.pid('reorder:MAIN'), pg_temp.type_id('GCP_BANNER'), pg_temp.pid('site:MAIN'), 40)
on conflict (id) do nothing;

-- ------------------------------------------------------------------- projects

insert into ims.projects (id, code, name, site_id, client, starts_on, ends_on, chief_pilot_id, surveyor_id, status, notes)
select pg_temp.p(p.key), p.code, p.name, pg_temp.pid('site:' || p.site), p.client, current_date + p.starts,
       current_date + p.ends, pg_temp.u(p.pilot), pg_temp.u(p.surveyor), p.status, p.notes
from (values
    ('KJR8',  'PRJ-KJR-2608', 'Keonjhar monthly volumes, August', 'KJR', 'Odisha Mining Corporation', -105, -100, 'ravi', 'anita', 'completed', 'Monthly stockpile volumes'),
    ('ANG9',  'PRJ-ANG-2609', 'Angul coal stockpile audit', 'ANG', 'Mahanadi Coalfields', -76, -71, 'deepak', 'rahul', 'completed', 'Quarterly audit'),
    ('JSP10', 'PRJ-JSP-2610', 'Jajpur haul road survey', 'JSP', 'Tata Steel Mining', -40, -35, 'sunil', 'fatima', 'completed', 'Haul road gradients'),
    ('KJR11', 'PRJ-KJR-2611', 'Keonjhar pit volume survey, November', 'KJR', 'Odisha Mining Corporation', -3, 7, 'ravi', 'anita', 'active', 'In the field now'),
    ('TLC12', 'PRJ-TLC-2612', 'Talcher overburden survey', 'TLC', 'Mahanadi Coalfields', 9, 15, 'kiran', 'fatima', 'planned', 'Equipment reserved'),
    ('JSP12', 'PRJ-JSP-2612', 'Jajpur chromite stockpile', 'JSP', 'Tata Steel Mining', 18, 22, 'deepak', 'rahul', 'planned', 'Reservation waiting for approval')
) as p(key, code, name, site, client, starts, ends, pilot, surveyor, status, notes)
on conflict (id) do nothing;

-- ------------------------------------------------------------------- history (once)

-- helpers for this run only
create or replace function pg_temp.use(p_tag text, p_meter text, p_amount numeric, p_day date, p_source text,
                                       p_project uuid) returns uuid language plpgsql as $$
begin
    if p_amount <= 0 or not exists (select 1 from ims.assets a join ims.item_types t on t.id = a.item_type_id
                                     where a.id = pg_temp.a(p_tag) and p_meter = any (t.meters)) then
        return null;
    end if;
    return ims.append_usage(pg_temp.a(p_tag), p_meter, p_amount, p_day, p_source, p_project,
                            case p_source when 'opening_balance' then 'Opening balance' else 'Field work' end,
                            pg_temp.pid('command:demo'), pg_temp.u('priya'));
end $$;

-- a status change, in the order called, at a past moment
create or replace function pg_temp.status(p_tag text, p_days integer, p_hour integer, p_s text, p_c text,
                                          p_reason text, p_project uuid) returns void language plpgsql as $$
declare
    v_now ims.status_t := ims.asset_status(pg_temp.a(p_tag));
begin
    insert into ims.status_events (id, asset_id, sequence, command_id, recorded_at, recorded_by,
        before_serviceability, before_custody, after_serviceability, after_custody, reason, project_id)
    values (gen_random_uuid(), pg_temp.a(p_tag), v_now.seq + 1, pg_temp.pid('command:demo'),
        (current_date - p_days)::timestamptz + make_interval(hours => p_hour), pg_temp.u('priya'),
        v_now.serviceability, v_now.custody, coalesce(p_s, v_now.serviceability), coalesce(p_c, v_now.custody),
        coalesce(p_reason, ''), p_project);
end $$;

create or replace function pg_temp.fly(p_project text, p_deployment text, p_no integer, p_days integer, p_pilot text,
                                       p_drone text, p_minutes integer, p_batteries text[], p_mission text,
                                       p_start time, p_images integer) returns void language plpgsql as $$
declare
    v_day date := current_date - p_days;
    v_hours numeric := round(p_minutes / 60.0, 2);
    v_entries jsonb := '[]';
    v_id uuid;
    v_b text;
    v_part uuid;
    v_tag text;
begin
    v_entries := v_entries || jsonb_build_array(jsonb_build_array(pg_temp.a(p_drone),
        pg_temp.use(p_drone, 'hours', v_hours, v_day, 'sortie', pg_temp.p(p_project))));
    v_entries := v_entries || jsonb_build_array(jsonb_build_array(pg_temp.a(p_drone),
        pg_temp.use(p_drone, 'landings', 1, v_day, 'sortie', pg_temp.p(p_project))));
    v_entries := v_entries || jsonb_build_array(jsonb_build_array(pg_temp.a(p_drone),
        pg_temp.use(p_drone, 'cycles', 1, v_day, 'sortie', pg_temp.p(p_project))));
    foreach v_b in array p_batteries loop
        v_entries := v_entries || jsonb_build_array(jsonb_build_array(pg_temp.a(v_b),
            pg_temp.use(v_b, 'cycles', 1, v_day, 'sortie', pg_temp.p(p_project))));
    end loop;
    for v_part in select f from ims.fitted_parts(pg_temp.a(p_drone)) f loop
        select asset_tag into v_tag from ims.assets where id = v_part;
        v_id := pg_temp.use(v_tag, 'hours', v_hours, v_day, 'sortie', pg_temp.p(p_project));
        if v_id is not null then
            v_entries := v_entries || jsonb_build_array(jsonb_build_array(v_part, v_id));
        end if;
    end loop;
    insert into ims.sorties (id, project_id, deployment_id, drone_id, pilot_id, flown_on, hours, landings, cycles,
                             battery_ids, media_ids, notes, recorded_at, recorded_by, usage_entries, images,
                             flight_no, mission, took_off_at, landed_at)
    values (pg_temp.pid('flight:' || p_project || ':' || p_no), pg_temp.p(p_project),
            pg_temp.pid('deployment:' || p_deployment), pg_temp.a(p_drone), pg_temp.u(p_pilot), v_day, v_hours, 1, 1,
            array(select pg_temp.a(b) from unnest(p_batteries) b),
            array[pg_temp.a(case p_drone when 'DRN-0002' then 'SDC-0003' when 'DRN-0004' then 'SDC-0004' else 'SDC-0001' end)], '',
            v_day::timestamptz + p_start + make_interval(mins => p_minutes), pg_temp.u(p_pilot), v_entries,
            p_images, p_no, p_mission, p_start, p_start + make_interval(mins => p_minutes));
end $$;

create or replace function pg_temp.survey(p_key text, p_project text, p_deployment text, p_days integer,
                                          p_surveyor text, p_mode text, p_base text, p_rover text, p_ctl text,
                                          p_hours numeric, p_area numeric, p_points integer, p_fix numeric)
returns void language plpgsql as $$
declare
    v_day date := current_date - p_days;
    v_entries jsonb := '[]';
begin
    v_entries := v_entries || jsonb_build_array(jsonb_build_array(pg_temp.a(p_base),
        pg_temp.use(p_base, 'hours', p_hours, v_day, 'sortie', pg_temp.p(p_project))));
    v_entries := v_entries || jsonb_build_array(jsonb_build_array(pg_temp.a(p_rover),
        pg_temp.use(p_rover, 'hours', p_hours, v_day, 'sortie', pg_temp.p(p_project))));
    insert into ims.survey_sessions (id, project_id, deployment_id, surveyor_id, surveyed_on, mode, base_id,
                                     rover_ids, controller_id, hours, area_ha, points, fix_rate, notes,
                                     recorded_at, recorded_by, usage_entries)
    values (pg_temp.pid('session:' || p_key), pg_temp.p(p_project), pg_temp.pid('deployment:' || p_deployment),
            pg_temp.u(p_surveyor), v_day, p_mode, pg_temp.a(p_base), array[pg_temp.a(p_rover)], pg_temp.a(p_ctl),
            p_hours, p_area, p_points, p_fix, '', v_day::timestamptz + interval '17 hours', pg_temp.u(p_surveyor),
            v_entries);
end $$;

do $$
declare
    v_admin uuid := pg_temp.u('priya');
    v_cmd uuid := pg_temp.pid('command:demo');
    v_tag text;
    v_kit1 text[] := array['DRN-0001','BAT-0001','BAT-0002','BAT-0003','SDC-0001','SDC-0002','DCH-0001','LAP-0001'];
    v_gns1 text[] := array['GNS-0001','GNS-0002','GBT-0001','GBT-0002','CTL-0001','TRP-0001','TRP-0002'];
    v_out text[];
begin
    if exists (select 1 from ims.sorties where id = pg_temp.pid('flight:KJR8:1')) then
        return;   -- already loaded
    end if;

    -- parts fitted to the drones
    insert into ims.configuration_events (id, component_id, sequence, change, parent_id, position, recorded_at,
                                          recorded_by, command_id, note)
    select pg_temp.pid('fit:' || f.tag), pg_temp.a(f.tag), 1, 'installed', pg_temp.a(f.parent), f.position,
           (current_date - f.days)::timestamptz, v_admin, v_cmd, ''
      from (values ('MOT-0001', 'DRN-0001', 'Motor 1', 400), ('MOT-0002', 'DRN-0001', 'Motor 2', 400),
                   ('MOT-0003', 'DRN-0001', 'Motor 3', 400), ('MOT-0004', 'DRN-0001', 'Motor 4', 400),
                   ('MOT-0005', 'DRN-0004', 'Motor 1', 190), ('MOT-0006', 'DRN-0004', 'Motor 2', 190),
                   ('MOT-0007', 'DRN-0004', 'Motor 3', 190), ('MOT-0008', 'DRN-0004', 'Motor 4', 190),
                   ('PRP-0001', 'DRN-0001', 'Propellers', 70), ('PRP-0002', 'DRN-0004', 'Propellers', 190),
                   ('CAM-0001', 'DRN-0001', 'Payload', 400), ('CAM-0002', 'DRN-0004', 'Payload', 190))
           f(tag, parent, position, days);

    -- usage before the history shown (opening balances)
    perform pg_temp.use(o.tag, o.meter, o.amount, current_date - 150, 'opening_balance', null)
      from (values
        ('DRN-0001', 'hours', 41.5), ('DRN-0001', 'cycles', 196), ('DRN-0001', 'landings', 198),
        ('MOT-0001', 'hours', 41.5), ('MOT-0002', 'hours', 41.5), ('MOT-0003', 'hours', 41.5), ('MOT-0004', 'hours', 41.5),
        ('CAM-0001', 'hours', 41.5),
        ('DRN-0002', 'hours', 22.3), ('DRN-0002', 'cycles', 85), ('DRN-0002', 'landings', 86),
        ('DRN-0003', 'hours', 310.8), ('DRN-0003', 'cycles', 1190), ('DRN-0003', 'landings', 1201),
        ('DRN-0004', 'hours', 8.2), ('DRN-0004', 'cycles', 30), ('DRN-0004', 'landings', 30),
        ('MOT-0005', 'hours', 8.2), ('MOT-0006', 'hours', 8.2), ('MOT-0007', 'hours', 8.2), ('MOT-0008', 'hours', 8.2),
        ('PRP-0002', 'hours', 8.2), ('CAM-0002', 'hours', 8.2),
        ('DRN-0005', 'hours', 96.4), ('DRN-0005', 'cycles', 402), ('DRN-0005', 'landings', 405),
        ('DRN-0006', 'hours', 188.0), ('DRN-0006', 'cycles', 760), ('DRN-0006', 'landings', 771),
        ('BAT-0001', 'cycles', 61), ('BAT-0002', 'cycles', 64), ('BAT-0003', 'cycles', 58),
        ('BAT-0004', 'cycles', 185), ('BAT-0005', 'cycles', 132), ('BAT-0006', 'cycles', 14),
        ('BAT-0007', 'cycles', 15), ('BAT-0008', 'cycles', 13), ('BAT-0009', 'cycles', 22), ('BAT-0010', 'cycles', 300),
        ('GNS-0001', 'hours', 310), ('GNS-0002', 'hours', 295), ('GNS-0003', 'hours', 120), ('GNS-0004', 'hours', 118),
        ('GNS-0005', 'hours', 1210), ('GNS-0006', 'hours', 640),
        ('GBT-0001', 'cycles', 60), ('GBT-0002', 'cycles', 58), ('GBT-0003', 'cycles', 41), ('GBT-0004', 'cycles', 40),
        ('GBT-0005', 'cycles', 22), ('GBT-0006', 'cycles', 21), ('GBT-0007', 'cycles', 19), ('GBT-0008', 'cycles', 18)
      ) o(tag, meter, amount);

    -- GCP banners: received, then issued to projects
    perform ims.append_movement(pg_temp.type_id('GCP_BANNER'), pg_temp.pid('site:MAIN'), m.kind, m.qty,
                                case when m.project is null then null else pg_temp.p(m.project) end, m.reason, v_cmd, v_admin)
      from (values ('received', 200, null, 'PO-2026-041'),
                   ('issued', 40, 'KJR8', 'Keonjhar August'), ('returned', 28, 'KJR8', 'Unused'),
                   ('issued', 30, 'ANG9', 'Angul audit'), ('returned', 18, 'ANG9', 'Unused'),
                   ('issued', 30, 'KJR11', 'Keonjhar November')) m(kind, qty, project, reason);
    update ims.stock_movements set recorded_at = now() - interval '150 days'
     where item_type_id = pg_temp.type_id('GCP_BANNER') and kind = 'received';

    -- the three finished projects: out, flown, surveyed, back
    insert into ims.deployments (id, project_id, asset_ids, kit_ids, crew_ids, gcp_quantity, gcp_site_id, deployed_on,
                                 created_at, created_by, state, returned_on, returned_by, returns, gcp_returned,
                                 gcp_consumed, return_site_id)
    select pg_temp.pid('deployment:' || d.key), pg_temp.p(d.key),
           array(select pg_temp.a(t) from unnest(d.items) t),
           case when d.key = 'ANG9' then '{}'::uuid[] else array[pg_temp.pid('kit:KIT-DRN-01')] end,
           array[pg_temp.u(d.pilot), pg_temp.u(d.surveyor)], d.gcp, pg_temp.pid('site:MAIN'), current_date - d.out_days,
           (current_date - d.out_days)::timestamptz + interval '7 hours', pg_temp.u(d.pilot), 'returned',
           current_date - d.back_days, pg_temp.u(d.pilot),
           (select jsonb_agg(jsonb_build_object('asset_id', pg_temp.a(t),
                    'condition', case when t = d.limited then 'limited' else 'ok' end,
                    'note', case when t = d.limited then 'Connector loose; works if held firmly' else '' end))
              from unnest(d.items) t),
           d.gcp_back, d.gcp - d.gcp_back, pg_temp.pid('site:MAIN')
      from (values ('KJR8', 'ravi', 'anita', 105, 100, 40, 28, null,
                    array['DRN-0001','BAT-0001','BAT-0002','BAT-0003','SDC-0001','DCH-0001','LAP-0001','GNS-0001','GNS-0002','CTL-0001']),
                   ('ANG9', 'deepak', 'rahul', 76, 71, 30, 18, 'BAT-0007',
                    array['DRN-0002','BAT-0006','BAT-0007','SDC-0003','DCH-0002','GNS-0003','GNS-0004','CTL-0002']),
                   ('JSP10', 'sunil', 'fatima', 40, 35, 0, 0, null,
                    array['DRN-0001','BAT-0001','BAT-0002','BAT-0003','SDC-0001','DCH-0001','GNS-0001','GNS-0002','CTL-0001']))
           d(key, pilot, surveyor, out_days, back_days, gcp, gcp_back, limited, items);

    perform pg_temp.status(t, 105, 7, null, 'deployed', '', pg_temp.p('KJR8'))
      from unnest(array['DRN-0001','BAT-0001','BAT-0002','BAT-0003','SDC-0001','DCH-0001','LAP-0001','GNS-0001','GNS-0002','CTL-0001']) t;
    perform pg_temp.fly('KJR8', 'KJR8', 1, 104, 'ravi', 'DRN-0001', 36, array['BAT-0001'], 'North pit, benches 1-3', time '09:10', 420);
    perform pg_temp.fly('KJR8', 'KJR8', 2, 104, 'ravi', 'DRN-0001', 33, array['BAT-0002'], 'North pit, benches 4-6', time '10:05', 388);
    perform pg_temp.fly('KJR8', 'KJR8', 3, 103, 'ravi', 'DRN-0001', 39, array['BAT-0003'], 'South dump', time '09:20', 451);
    perform pg_temp.fly('KJR8', 'KJR8', 4, 102, 'ravi', 'DRN-0001', 42, array['BAT-0001'], 'Stockpile yard', time '09:00', 502);
    perform pg_temp.fly('KJR8', 'KJR8', 5, 101, 'ravi', 'DRN-0001', 30, array['BAT-0002'], 'Crusher area', time '08:40', 310);
    perform pg_temp.survey('KJR8-1', 'KJR8', 'KJR8', 104, 'anita', 'rtk', 'GNS-0001', 'GNS-0002', 'CTL-0001', 6.5, 42.5, 380, 98.2);
    perform pg_temp.survey('KJR8-2', 'KJR8', 'KJR8', 102, 'anita', 'ppk', 'GNS-0001', 'GNS-0002', 'CTL-0001', 5.0, 31.0, 240, 97.1);
    -- the chipped propeller: grounded in the field, fixed and signed off back home
    perform pg_temp.status('DRN-0001', 101, 12, 'unserviceable', null, 'DEF-0001: propeller chipped on landing after F-05', pg_temp.p('KJR8'));
    perform pg_temp.status(t, 100, 17, null, 'in_store', 'Returned', pg_temp.p('KJR8'))
      from unnest(array['DRN-0001','BAT-0001','BAT-0002','BAT-0003','SDC-0001','DCH-0001','LAP-0001','GNS-0001','GNS-0002','CTL-0001']) t;
    perform pg_temp.status('DRN-0001', 98, 15, 'serviceable', null, 'WO-0001 signed off: propeller set replaced', null);

    perform pg_temp.status(t, 76, 7, null, 'deployed', '', pg_temp.p('ANG9'))
      from unnest(array['DRN-0002','BAT-0006','BAT-0007','SDC-0003','DCH-0002','GNS-0003','GNS-0004','CTL-0002']) t;
    perform pg_temp.fly('ANG9', 'ANG9', g.n, g.days, 'deepak', 'DRN-0002', g.mins, array[g.bat], g.mission, g.start, g.img)
      from (values (1, 75, 41, 'BAT-0006', 'Stockpile A', time '08:30', 520), (2, 75, 38, 'BAT-0007', 'Stockpile B', time '09:30', 470),
                   (3, 74, 44, 'BAT-0006', 'Stockpile C', time '08:15', 560), (4, 74, 35, 'BAT-0007', 'Rail siding', time '09:20', 410),
                   (5, 73, 40, 'BAT-0006', 'Coal yard east', time '08:45', 498), (6, 72, 37, 'BAT-0007', 'Coal yard west', time '09:00', 455))
           g(n, days, mins, bat, mission, start, img);
    perform pg_temp.survey('ANG9-1', 'ANG9', 'ANG9', 75, 'rahul', 'rtk', 'GNS-0003', 'GNS-0004', 'CTL-0002', 7.0, 55.0, 512, 98.8);
    perform pg_temp.survey('ANG9-2', 'ANG9', 'ANG9', 73, 'rahul', 'static', 'GNS-0003', 'GNS-0004', 'CTL-0002', 4.0, null, 12, 99.5);
    perform pg_temp.status(t, 71, 17, case when t = 'BAT-0007' then 'limited' end, 'in_store',
                           case when t = 'BAT-0007' then 'Returned: connector loose; works if held firmly' else 'Returned' end,
                           pg_temp.p('ANG9'))
      from unnest(array['DRN-0002','BAT-0006','BAT-0007','SDC-0003','DCH-0002','GNS-0003','GNS-0004','CTL-0002']) t;

    perform pg_temp.status(t, 40, 7, null, 'deployed', '', pg_temp.p('JSP10'))
      from unnest(array['DRN-0001','BAT-0001','BAT-0002','BAT-0003','SDC-0001','DCH-0001','GNS-0001','GNS-0002','CTL-0001']) t;
    perform pg_temp.fly('JSP10', 'JSP10', g.n, g.days, 'sunil', 'DRN-0001', g.mins, array[g.bat], g.mission, g.start, g.img)
      from (values (1, 39, 30, 'BAT-0001', 'Haul road, km 0-2', time '08:30', 310), (2, 39, 36, 'BAT-0002', 'Haul road, km 2-4', time '09:20', 355),
                   (3, 38, 24, 'BAT-0003', 'Crusher area', time '08:45', 240), (4, 37, 45, 'BAT-0001', 'Haul road, km 4-7', time '08:15', 530),
                   (5, 37, 30, 'BAT-0002', 'Weighbridge', time '09:30', 298))
           g(n, days, mins, bat, mission, start, img);
    perform pg_temp.survey('JSP10-1', 'JSP10', 'JSP10', 39, 'fatima', 'rtk', 'GNS-0001', 'GNS-0002', 'CTL-0001', 6.0, 38.5, 344, 97.6);
    perform pg_temp.status(t, 35, 17, null, 'in_store', 'Returned', pg_temp.p('JSP10'))
      from unnest(array['DRN-0001','BAT-0001','BAT-0002','BAT-0003','SDC-0001','DCH-0001','GNS-0001','GNS-0002','CTL-0001']) t;

    -- the live project: mapping kit 2 and DGPS set 2 out in Keonjhar since 3 days ago
    v_out := array['DRN-0004','BAT-0006','BAT-0007','BAT-0008','SDC-0003','SDC-0004','DCH-0002','LAP-0002','PWB-0001',
                   'GNS-0003','GNS-0004','GBT-0005','GBT-0006','GBT-0007','GBT-0008','CTL-0002','TRP-0003','TRP-0004','BIP-0002','TBR-0002'];
    insert into ims.deployments (id, project_id, asset_ids, kit_ids, crew_ids, gcp_quantity, gcp_site_id, deployed_on,
                                 created_at, created_by, state)
    values (pg_temp.pid('deployment:KJR11'), pg_temp.p('KJR11'), array(select pg_temp.a(t) from unnest(v_out) t),
            array[pg_temp.pid('kit:KIT-DRN-02'), pg_temp.pid('kit:KIT-GNS-02')],
            array[pg_temp.u('ravi'), pg_temp.u('anita'), pg_temp.u('kiran')], 30, pg_temp.pid('site:MAIN'), current_date - 3,
            (current_date - 3)::timestamptz + interval '7 hours', pg_temp.u('ravi'), 'out');
    perform pg_temp.status(t, 3, 7, null, 'deployed', '', pg_temp.p('KJR11')) from unnest(v_out) t;
    perform pg_temp.fly('KJR11', 'KJR11', g.n, g.days, g.pilot, 'DRN-0004', g.mins, array[g.bat], g.mission, g.start, g.img)
      from (values (1, 2, 'ravi', 38, 'BAT-0006', 'North pit, benches 1-4', time '09:05', 455),
                   (2, 2, 'ravi', 41, 'BAT-0008', 'North pit, benches 5-8', time '10:10', 490),
                   (3, 1, 'kiran', 35, 'BAT-0006', 'East waste dump', time '08:50', 402),
                   (4, 1, 'ravi', 44, 'BAT-0008', 'Low-grade stockpile', time '10:00', 515),
                   (5, 0, 'ravi', 39, 'BAT-0006', 'Haul road ramp', time '08:40', 433))
           g(n, days, pilot, mins, bat, mission, start, img);
    perform pg_temp.survey('KJR11-1', 'KJR11', 'KJR11', 2, 'anita', 'rtk', 'GNS-0003', 'GNS-0004', 'CTL-0002', 6.5, 47.0, 402, 98.4);

    -- defects: fixed, grounded in the workshop, deferred, and just reported
    insert into ims.work_orders (id, number, asset_id, title, defect_ids, state, opened_by, opened_at, work_done, parts,
                                 completed_by, completed_at, certified_by, certified_at)
    values (pg_temp.pid('wo:1'), 'WO-0001', pg_temp.a('DRN-0001'), 'Replace chipped propeller set', array[pg_temp.pid('defect:1')],
            'certified', v_admin, (current_date - 100)::timestamptz + interval '18 hours',
            'Propeller set replaced (PRP-0001 fitted); motors checked; test hover OK.', 'Propeller set 2110s',
            pg_temp.u('arjun'), (current_date - 99)::timestamptz + interval '16 hours',
            v_admin, (current_date - 98)::timestamptz + interval '15 hours'),
           (pg_temp.pid('wo:2'), 'WO-0002', pg_temp.a('DRN-0005'), 'Gimbal motor replacement', array[pg_temp.pid('defect:2')],
            'awaiting_parts', pg_temp.u('arjun'), (current_date - 20)::timestamptz + interval '11 hours',
            'Gimbal removed; motor ordered from DJI service centre.', 'Gimbal yaw motor (on order)',
            null, null, null, null);
    insert into ims.defects (id, number, asset_id, description, reported_by, reported_at, found_on, state, limitation,
                             deferred_until, assessed_by, assessed_at, assessment_note, work_order_id)
    values (pg_temp.pid('defect:1'), 'DEF-0001', pg_temp.a('DRN-0001'), 'Propeller chipped on landing after F-05 (stony ground).',
            pg_temp.u('ravi'), (current_date - 101)::timestamptz + interval '12 hours', current_date - 101, 'rectified', '', null,
            v_admin, (current_date - 98)::timestamptz + interval '15 hours', 'Fixed under WO-0001.', pg_temp.pid('wo:1')),
           (pg_temp.pid('defect:2'), 'DEF-0002', pg_temp.a('DRN-0005'), 'Gimbal makes a grinding noise and drifts in yaw.',
            pg_temp.u('deepak'), (current_date - 21)::timestamptz + interval '15 hours', current_date - 21, 'grounded', '', null,
            pg_temp.u('arjun'), (current_date - 20)::timestamptz + interval '10 hours', 'Unsafe for survey: grounded.', pg_temp.pid('wo:2')),
           (pg_temp.pid('defect:3'), 'DEF-0003', pg_temp.a('DRN-0002'), 'Left landing leg scuffed and slightly loose.',
            pg_temp.u('deepak'), (current_date - 72)::timestamptz + interval '16 hours', current_date - 72, 'deferred',
            'Check leg before each flight; avoid rough landing areas', current_date + 20,
            v_admin, (current_date - 71)::timestamptz + interval '10 hours', 'Safe with the limitation until the new leg arrives.', null),
           (pg_temp.pid('defect:4'), 'DEF-0004', pg_temp.a('DCH-0002'), 'Charger fan is noisy and the case gets very hot.',
            pg_temp.u('ravi'), (current_date - 1)::timestamptz + interval '19 hours', current_date - 1, 'reported', '', null,
            null, null, '', null);
    perform pg_temp.status('DRN-0005', 21, 15, 'unserviceable', null, 'DEF-0002: gimbal grinding noise, grounded', null);
    perform pg_temp.status('DRN-0005', 20, 11, null, 'in_maintenance', 'WO-0002 opened', null);
    perform pg_temp.status('DRN-0002', 71, 18, 'limited', null, 'DEF-0003 deferred: check left leg before each flight', null);

    -- maintenance done
    insert into ims.task_completions (id, asset_id, sequence, task_id, done_on, meters, notes, recorded_at, recorded_by, command_id)
    select pg_temp.pid('completion:' || c.tag || ':' || c.task), pg_temp.a(c.tag), c.seq, t.id, current_date - c.days,
           c.meters::jsonb, c.notes, (current_date - c.days)::timestamptz + interval '12 hours', pg_temp.u('arjun'), v_cmd
      from (values ('DRN-0001', 'Annual service', 1, 140, '{"hours": "41.5", "cycles": "196", "landings": "198"}', 'All checks passed; IMU and compass calibrated.'),
                   ('DRN-0002', 'Annual service', 1, 120, '{"hours": "22.3", "cycles": "85", "landings": "86"}', 'Annual service done.'),
                   ('DRN-0004', 'Routine inspection', 1, 30, '{"hours": "8.2", "cycles": "30", "landings": "30"}', 'First routine inspection.'),
                   ('DRN-0003', 'Annual service', 1, 200, '{"hours": "300.1", "cycles": "1150", "landings": "1160"}', 'Annual service done.'),
                   ('DRN-0003', 'Routine inspection', 2, 35, '{"hours": "306.5", "cycles": "1180", "landings": "1190"}', 'Routine inspection done.'),
                   ('DRN-0005', 'Annual service', 1, 180, '{"hours": "90.0", "cycles": "380", "landings": "383"}', 'Annual service done.'),
                   ('DRN-0005', 'Routine inspection', 2, 50, '{"hours": "96.4", "cycles": "402", "landings": "405"}', 'Routine inspection done.'),
                   ('DRN-0006', 'Annual service', 1, 160, '{"hours": "180.0", "cycles": "730", "landings": "740"}', 'Annual service done.'),
                   ('DRN-0006', 'Routine inspection', 2, 60, '{"hours": "188.0", "cycles": "760", "landings": "771"}', 'Routine inspection done.'))
           c(tag, task, seq, days, meters, notes)
      join ims.maintenance_tasks t on t.name = c.task and t.item_type_id = pg_temp.type_id('DRONE_AIRFRAME');

    -- firmware
    insert into ims.firmware_records (id, asset_id, sequence, version, installed_on, recorded_at, recorded_by, command_id, note)
    select pg_temp.pid('fw:' || f.tag || ':' || f.seq), pg_temp.a(f.tag), f.seq, f.version, current_date - f.days, now(),
           pg_temp.u('arjun'), v_cmd, f.note
      from (values ('DRN-0001', 1, 'v09.01.0300', 150, ''), ('DRN-0001', 2, 'v10.00.0200', 45, 'Faster RTK fix'),
                   ('DRN-0002', 1, 'v10.00.0200', 44, ''), ('DRN-0004', 1, 'v10.00.0200', 30, ''))
           f(tag, seq, version, days, note);

    -- battery checks: steady ageing, a swollen pack, a worn-out one
    insert into ims.battery_checks (id, asset_id, sequence, checked_on, health_pct, internal_resistance_mohm,
                                    cell_imbalance_mv, swelling, damage, charge_state, notes, recorded_at, recorded_by, command_id)
    select pg_temp.pid('check:' || c.tag || ':' || c.seq), pg_temp.a(c.tag), c.seq, current_date - c.days, c.health,
           c.res, c.imb, c.swelling, false, c.charge, c.notes, now(), pg_temp.u(c.who), v_cmd
      from (values ('BAT-0001', 1, 120, 98, 3.4, 8, false, 'storage', '', 'arjun'),
                   ('BAT-0001', 2, 60, 96, 3.6, 10, false, 'storage', '', 'arjun'),
                   ('BAT-0001', 3, 10, 94, 3.9, 12, false, 'storage', '', 'ravi'),
                   ('BAT-0002', 1, 120, 97, 3.5, 9, false, 'storage', '', 'arjun'),
                   ('BAT-0002', 2, 90, 95, 3.8, 11, false, 'storage', '', 'arjun'),
                   ('BAT-0002', 3, 60, 92, 4.1, 14, false, 'storage', '', 'arjun'),
                   ('BAT-0002', 4, 30, 90, 4.4, 18, false, 'storage', '', 'sunil'),
                   ('BAT-0002', 5, 8, 88, 4.6, 21, false, 'storage', '', 'ravi'),
                   ('BAT-0004', 1, 25, 79, 6.2, 34, false, 'storage', 'Near the end of its life', 'arjun'),
                   ('BAT-0005', 1, 4, null, null, null, true, 'unknown', 'Pack puffed on one side after a hot day in the field', 'meena'),
                   ('BAT-0006', 1, 50, 99, 3.1, 6, false, 'storage', '', 'arjun'))
           c(tag, seq, days, health, res, imb, swelling, charge, notes, who);
    perform pg_temp.status('BAT-0005', 4, 18, 'unserviceable', null,
                           'Grounded automatically: Battery swelling found at the last check: retire it safely', null);
    perform pg_temp.status('BAT-0010', 60, 11, 'retired', null, 'End of life: 300 cycles reached', null);

    -- calibration
    insert into ims.calibration_records (id, asset_id, sequence, kind, done_on, method, reference, result, horizontal_mm,
                                         vertical_mm, valid_until, notes, recorded_at, recorded_by, command_id)
    select pg_temp.pid('cal:' || c.tag), pg_temp.a(c.tag), 1, 'calibration', current_date - c.days,
           'Zero baseline and known points', c.ref, c.result, c.h, c.v, current_date + c.valid, '', now(), pg_temp.u('arjun'), v_cmd
      from (values ('GNS-0001', 165, 'CAL-2026-118', 'pass', 8, 15, 200), ('GNS-0002', 165, 'CAL-2026-119', 'pass', 8, 14, 200),
                   ('GNS-0003', 55, 'CAL-2026-204', 'pass', 7, 12, 310), ('GNS-0004', 55, 'CAL-2026-205', 'adjusted', 9, 16, 310),
                   ('GNS-0005', 375, 'CAL-2025-044', 'pass', 10, 18, -10), ('GNS-0006', 345, 'CHC-CAL-7781', 'pass', 9, 15, 20))
           c(tag, days, ref, result, h, v, valid);

    -- reservations: approved for Talcher (items booked), waiting for approval for Jajpur
    insert into ims.reservations (id, project_id, asset_ids, kit_ids, starts_on, ends_on, gcp_quantity, gcp_site_id, notes,
                                  requested_by, requested_at, status, decided_by, decided_at, decision_note)
    values (pg_temp.pid('res:TLC12'), pg_temp.p('TLC12'), array(select pg_temp.a(t) from unnest(v_kit1 || v_gns1) t),
            array[pg_temp.pid('kit:KIT-DRN-01'), pg_temp.pid('kit:KIT-GNS-01')], current_date + 9, current_date + 15, 40,
            pg_temp.pid('site:MAIN'), 'Full mapping and DGPS', pg_temp.u('kiran'), now() - interval '2 days', 'approved',
            v_admin, now() - interval '1 day', 'Approved'),
           (pg_temp.pid('res:JSP12'), pg_temp.p('JSP12'), array[pg_temp.a('DRN-0002'), pg_temp.a('BAT-0004')], '{}',
            current_date + 18, current_date + 22, 20, pg_temp.pid('site:MAIN'), 'Single drone is enough',
            pg_temp.u('deepak'), now() - interval '5 hours', 'requested', null, null, '');
    foreach v_tag in array v_kit1 || v_gns1 loop
        insert into ims.booking_events (id, asset_id, sequence, change, reservation_id, project_id, starts_on, ends_on,
                                        recorded_at, recorded_by, command_id)
        values (gen_random_uuid(), pg_temp.a(v_tag),
                (select coalesce(max(sequence), 0) + 1 from ims.booking_events where asset_id = pg_temp.a(v_tag)),
                'booked', pg_temp.pid('res:TLC12'), pg_temp.p('TLC12'), current_date + 9, current_date + 15,
                now() - interval '1 day', v_admin, v_cmd);
    end loop;
end $$;

-- ------------------------------------------------------------------- sign-ins

-- Phone sign-ins for everyone (email <username>@demo.example.com, the demo password),
-- linked to their IMS person, and desktop logins for the two administrators.
do $$
declare
    v_user ims.users;
    v_auth uuid;
begin
    for v_user in select * from ims.users where id in (select pg_temp.u(n) from unnest(array[
            'priya','arjun','ravi','sunil','deepak','meena','kiran','vikram','anita','rahul','fatima']) n) loop
        select a.id into v_auth from auth.users a where lower(a.email) = lower(v_user.email);
        if v_auth is null then
            v_auth := gen_random_uuid();
            insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
                raw_app_meta_data, raw_user_meta_data, created_at, updated_at, confirmation_token, recovery_token,
                email_change_token_new, email_change)
            values ('00000000-0000-0000-0000-000000000000', v_auth, 'authenticated', 'authenticated', lower(v_user.email),
                extensions.crypt(pg_temp.demo_password(), extensions.gen_salt('bf')), now(),
                '{"provider": "email", "providers": ["email"]}'::jsonb, '{}'::jsonb, now(), now(), '', '', '', '');
            insert into auth.identities (id, user_id, provider_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
            values (gen_random_uuid(), v_auth, v_auth::text,
                jsonb_build_object('sub', v_auth::text, 'email', lower(v_user.email), 'email_verified', true),
                'email', now(), now(), now());
        else
            update auth.users set encrypted_password = extensions.crypt(pg_temp.demo_password(), extensions.gen_salt('bf')),
                   email_confirmed_at = coalesce(email_confirmed_at, now()), updated_at = now()
             where id = v_auth;
        end if;
        update ims.users set auth_user_id = v_auth where id = v_user.id and auth_user_id is distinct from v_auth;
    end loop;
    perform ims.add_desktop_login('priya', pg_temp.demo_password());
    perform ims.add_desktop_login('arjun', pg_temp.demo_password());
end $$;

-- ------------------------------------------------------------------- summary

select 'people' as what, count(*)::text as how_many from ims.users
union all select 'sites', count(*)::text from ims.sites
union all select 'equipment', count(*)::text from ims.assets
union all select 'kits', count(*)::text from ims.kits
union all select 'projects', count(*)::text from ims.projects
union all select 'flights', count(*)::text from ims.sorties
union all select 'survey sessions', count(*)::text from ims.survey_sessions
union all select 'defects', count(*)::text from ims.defects
union all select 'phone sign-ins linked', count(*)::text from ims.users where auth_user_id is not null
union all select 'desktop logins', string_agg(login, ', ') from ims.desktop_logins()
union all select 'GCP banners in MAIN-STORE', ims.on_hand(pg_temp.type_id('GCP_BANNER'), pg_temp.pid('site:MAIN'))::text
union all select 'demo password', pg_temp.demo_password();
