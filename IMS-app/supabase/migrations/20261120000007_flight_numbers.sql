-- Flight numbers, mission names and take-off / landing times (desktop: SQLite migration
-- 0009 and src/ims/domain/operations/field_logs.py). Flights are numbered per project
-- (F-01, F-02 ...); a cancelled log keeps its number. Existing flights are numbered in
-- the order they were flown and logged. The phone's flight timer sends the take-off and
-- landing times and the flight time is worked out here, to the minute.

alter table ims.sorties
    add column flight_no integer not null default 0 check (flight_no between 0 and 9999),
    add column mission text not null default '' check (length(mission) <= 80),
    add column took_off_at time,
    add column landed_at time,
    add constraint sorties_times_check check (
        (took_off_at is null) = (landed_at is null) and (took_off_at is null or landed_at > took_off_at));

update ims.sorties s set flight_no = n.n
  from (select f.id, row_number() over (partition by f.project_id
                                        order by f.flown_on, f.recorded_at, f.id) n
          from ims.sorties f) n
 where n.id = s.id;

create unique index sorties_project_flight_no on ims.sorties (project_id, flight_no) where flight_no > 0;

-- log_flight gains the mission and the take-off / landing times: replace the old signature.
drop function public.log_flight(uuid, uuid, uuid, uuid, date, numeric, integer, integer, integer, uuid[], uuid[], uuid, text);

create function public.log_flight(
    p_command_id uuid, p_deployment_id uuid, p_drone_id uuid, p_pilot_id uuid, p_flown_on date,
    p_hours numeric default null, p_landings integer default 1, p_cycles integer default 1,
    p_images integer default 0, p_battery_ids uuid[] default '{}', p_media_ids uuid[] default '{}',
    p_ppk_base_id uuid default null, p_notes text default '', p_mission text default '',
    p_took_off_at time default null, p_landed_at time default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
    v_user ims.users := ims.require('usage.record');
    v_done jsonb;
    v_d ims.deployments;
    v_pilot ims.users;
    v_batteries uuid[] := ims.check_ids(p_battery_ids, 'batteries', 20);
    v_media uuid[] := ims.check_ids(p_media_ids, 'data cards', 20);
    v_notes text := ims.check_text(p_notes, 'Notes', 2000);
    v_mission text := ims.check_text(p_mission, 'Mission', 80);
    v_hours numeric := p_hours;
    v_no integer;
    v_involved uuid[];
    v_problems text[] := array[]::text[];
    v_plan record;
    v_entries jsonb := '[]'::jsonb;
    v_entry uuid;
    v_sortie uuid := gen_random_uuid();
    v_used uuid[] := array[]::uuid[];
    v_id uuid;
begin
    v_done := ims.begin_command(p_command_id, 'sortie.log', v_user.id);
    if v_done is not null then
        return v_done;
    end if;
    select * into v_d from ims.deployments d where d.id = p_deployment_id;
    if not found then
        perform ims.fail('Deployment not found.', 'IMS02');
    end if;
    select * into v_pilot from ims.users u where u.id = p_pilot_id;
    if not found then
        perform ims.fail('Person not found.', 'IMS02');
    end if;
    -- timed from the clock (the phone's flight timer): the time is worked out, to the minute
    if (p_took_off_at is null) <> (p_landed_at is null) then
        perform ims.fail('Enter both the take-off and the landing time.');
    elsif p_took_off_at is not null then
        if p_landed_at <= p_took_off_at then
            perform ims.fail('The landing time must be after the take-off time.');
        end if;
        v_hours := round(floor(extract(epoch from (p_landed_at - p_took_off_at)) / 60) / 60, 2);
    end if;
    -- the Sortie model's own rules
    if p_flown_on is null then v_problems := v_problems || 'Choose the date of the flight.'::text; end if;
    if v_hours is null or v_hours <= 0 then v_problems := v_problems || 'Enter the flight time.'::text;
    elsif v_hours > 8 then v_problems := v_problems || 'A single flight cannot be longer than 8 hours.'::text;
    elsif v_hours <> round(v_hours, 2) then v_problems := v_problems || 'Flight time can have at most two decimal places of an hour.'::text;
    end if;
    if coalesce(p_landings, -1) not between 0 and 100 then v_problems := v_problems || 'Landings must be between 0 and 100.'::text; end if;
    if coalesce(p_cycles, -1) not between 0 and 100 then v_problems := v_problems || 'Cycles must be between 0 and 100.'::text; end if;
    if coalesce(p_images, -1) not between 0 and 100000 then v_problems := v_problems || 'Images must be between 0 and 100,000.'::text; end if;
    if cardinality(v_batteries) <> (select count(distinct x) from unnest(v_batteries) x) then
        v_problems := v_problems || 'Each battery once per flight.'::text;
    end if;
    if p_drone_id = any (v_batteries || v_media) then
        v_problems := v_problems || 'The drone cannot also be a battery or data card.'::text;
    end if;
    perform ims.fail_if(v_problems);
    -- check_sortie
    v_involved := array[p_drone_id] || v_batteries || v_media
                  || case when p_ppk_base_id is null then array[]::uuid[] else array[p_ppk_base_id] end;
    v_problems := ims.check_log_dates(v_d, p_flown_on, v_involved);
    if not (p_pilot_id = any (v_d.crew_ids)) then
        v_problems := v_problems || format('%s is not in this deployment''s crew.', v_pilot.full_name);
    end if;
    if not ims.licence_valid(v_pilot, p_flown_on) then
        v_problems := v_problems || format('%s had no valid DGCA pilot certificate on that day.', v_pilot.full_name);
    end if;
    if (ims.type_of(p_drone_id)).category is distinct from 'drone' then
        v_problems := v_problems || 'Choose a drone airframe.'::text;
    end if;
    if exists (select 1 from unnest(v_batteries) b where (ims.type_of(b)).code is distinct from 'DRONE_BATTERY') then
        v_problems := v_problems || 'Only drone flight batteries can power a flight.'::text;
    end if;
    if exists (select 1 from unnest(v_media) m where (ims.type_of(m)).category is distinct from 'data_media') then
        v_problems := v_problems || 'Only SD cards and hard disks can carry flight data.'::text;
    end if;
    if p_ppk_base_id is not null and not ('hours' = any ((ims.type_of(p_ppk_base_id)).meters)) then
        v_problems := v_problems || 'Choose a GNSS receiver as the PPK base.'::text;
    end if;
    perform ims.fail_if(v_problems);

    -- the usage a flight puts on every item (sortie_usage)
    for v_plan in
        select x.asset, x.meter, x.amount, x.ord from (
            select p_drone_id asset, 'hours' meter, v_hours amount, 1 ord
            union all select p_drone_id, 'landings', p_landings, 2
            union all select p_drone_id, 'cycles', p_cycles, 3
            union all select b, 'cycles', 1, 4 from unnest(v_batteries) b
            union all select f, 'hours', v_hours, 5 from ims.fitted_parts(p_drone_id) f
            union all select f, 'landings', p_landings, 6 from ims.fitted_parts(p_drone_id) f
            union all select p_ppk_base_id, 'hours', v_hours, 7 where p_ppk_base_id is not null) x
        where x.amount > 0 and x.meter = any ((ims.type_of(x.asset)).meters)
        order by x.ord, x.asset
    loop
        if not v_plan.asset = any (v_used) then
            perform ims.lock_assets(array[v_plan.asset]);
            v_used := v_used || v_plan.asset;
        end if;
        v_entry := ims.append_usage(v_plan.asset, v_plan.meter, v_plan.amount, p_flown_on, 'sortie',
                                    v_d.project_id, 'Flight', p_command_id, v_user.id);
        v_entries := v_entries || jsonb_build_array(jsonb_build_array(v_plan.asset, v_entry));
    end loop;
    -- the project's next flight number; the project row lock keeps two phones apart
    perform 1 from ims.projects p where p.id = v_d.project_id for update;
    select coalesce(max(f.flight_no), 0) + 1 into v_no from ims.sorties f where f.project_id = v_d.project_id;
    insert into ims.sorties (id, project_id, deployment_id, drone_id, pilot_id, flown_on, hours, landings,
        cycles, battery_ids, ppk_base_id, media_ids, notes, recorded_at, recorded_by, usage_entries, images,
        flight_no, mission, took_off_at, landed_at)
    values (v_sortie, v_d.project_id, v_d.id, p_drone_id, p_pilot_id, p_flown_on, v_hours, p_landings,
        p_cycles, v_batteries, p_ppk_base_id, v_media, v_notes, now(), v_user.id, v_entries, p_images,
        v_no, v_mission, p_took_off_at, p_landed_at);
    -- Anything this flight took past a limit is grounded straight away.
    foreach v_id in array v_used loop
        perform ims.ground_if_needed(v_id, p_command_id, v_user.id);
    end loop;
    perform ims.audit(p_command_id, v_user.id, 'sortie.log', 'sortie', v_sortie::text, null,
        jsonb_build_object('drone', p_drone_id, 'hours', v_hours, 'flownOn', p_flown_on, 'flightNo', v_no));
    return ims.finish_command(p_command_id, v_sortie::text, jsonb_build_object('sortieId', v_sortie, 'flightNo', v_no, 'hours', v_hours));
end $$;

create or replace function public.project_detail(p_project_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
    v_user ims.users := ims.require('project.view');
    v_project ims.projects;
    v_gcp ims.item_types := ims.gcp_type();
begin
    select * into v_project from ims.projects p where p.id = p_project_id and p.deleted_at is null;
    if not found then
        perform ims.fail('Project not found.', 'IMS02');
    end if;
    return jsonb_build_object(
        'id', v_project.id, 'version', v_project.version, 'code', v_project.code,
        'name', v_project.name, 'client', v_project.client, 'status', v_project.status,
        'startsOn', v_project.starts_on, 'endsOn', v_project.ends_on,
        'site', (select s.code || ' · ' || s.name from ims.sites s where s.id = v_project.site_id),
        'chiefPilot', (select u.full_name from ims.users u where u.id = v_project.chief_pilot_id),
        'leadSurveyor', (select u.full_name from ims.users u where u.id = v_project.surveyor_id),
        'isOpen', v_project.status in ('planned', 'active'),
        'canCheckOut', v_project.status in ('planned', 'active') and ims.can(v_user.role, 'deployment.create'),
        'canLog', ims.can(v_user.role, 'usage.record'),
        'totals', jsonb_build_object(
            'flights', (select count(*) from ims.sorties f where f.project_id = v_project.id and f.voided_at is null),
            'flightHours', (select coalesce(sum(f.hours), 0) from ims.sorties f
                             where f.project_id = v_project.id and f.voided_at is null),
            'sessions', (select count(*) from ims.survey_sessions v where v.project_id = v_project.id and v.voided_at is null),
            'surveyHours', (select coalesce(sum(v.hours), 0) from ims.survey_sessions v
                             where v.project_id = v_project.id and v.voided_at is null),
            'gcpIssued', (select coalesce(sum(m.quantity), 0) from ims.stock_movements m
                           where m.project_id = v_project.id and m.kind = 'issued' and m.item_type_id = v_gcp.id),
            'gcpUsed', (select coalesce(sum(m.quantity), 0) from ims.stock_movements m
                         where m.project_id = v_project.id and m.kind = 'consumed' and m.item_type_id = v_gcp.id)),
        'deployments', coalesce((select jsonb_agg(jsonb_build_object(
                'id', d.id, 'version', d.version, 'state', d.state, 'deployedOn', d.deployed_on,
                'returnedOn', d.returned_on, 'gcpQuantity', d.gcp_quantity,
                'items', (select jsonb_agg(ims.asset_brief(x) order by x) from unnest(d.asset_ids) x),
                'crew', (select jsonb_agg(u.full_name order by u.full_name) from ims.users u where u.id = any (d.crew_ids)))
                order by d.deployed_on desc, d.created_at desc)
            from ims.deployments d where d.project_id = v_project.id and d.state <> 'cancelled'), '[]'::jsonb),
        'flights', coalesce((select jsonb_agg(jsonb_build_object(
                'id', f.id, 'flightNo', f.flight_no, 'mission', f.mission,
                'flownOn', f.flown_on, 'tookOffAt', to_char(f.took_off_at, 'HH24:MI'),
                'landedAt', to_char(f.landed_at, 'HH24:MI'), 'hours', f.hours, 'landings', f.landings,
                'images', f.images, 'void', f.voided_at is not null, 'voidReason', f.void_reason,
                'deploymentId', f.deployment_id, 'droneId', f.drone_id, 'pilotId', f.pilot_id,
                'batteryIds', to_jsonb(f.battery_ids), 'mediaIds', to_jsonb(f.media_ids),
                'ppkBaseId', f.ppk_base_id,
                'drone', (select a.asset_tag from ims.assets a where a.id = f.drone_id),
                'batteries', (select coalesce(jsonb_agg(a.asset_tag order by a.asset_tag), '[]') from ims.assets a
                               where a.id = any (f.battery_ids)),
                'pilot', (select u.full_name from ims.users u where u.id = f.pilot_id))
                order by f.flown_on desc, f.flight_no desc, f.recorded_at desc)
            from ims.sorties f where f.project_id = v_project.id), '[]'::jsonb),
        'sessions', coalesce((select jsonb_agg(jsonb_build_object(
                'id', v.id, 'surveyedOn', v.surveyed_on, 'hours', v.hours, 'mode', v.mode,
                'areaHa', v.area_ha, 'points', v.points, 'fixRate', v.fix_rate,
                'void', v.voided_at is not null, 'voidReason', v.void_reason,
                'surveyor', (select u.full_name from ims.users u where u.id = v.surveyor_id))
                order by v.surveyed_on desc, v.recorded_at desc)
            from ims.survey_sessions v where v.project_id = v_project.id), '[]'::jsonb));
end $$;

revoke execute on function public.log_flight(uuid, uuid, uuid, uuid, date, numeric, integer, integer, integer,
    uuid[], uuid[], uuid, text, text, time, time) from public;
do $$
begin
    if exists (select 1 from pg_roles where rolname = 'anon') then
        execute 'revoke execute on function public.log_flight(uuid, uuid, uuid, uuid, date, numeric, integer, '
             || 'integer, integer, uuid[], uuid[], uuid, text, text, time, time) from anon';
    end if;
    if exists (select 1 from pg_roles where rolname = 'authenticated') then
        execute 'grant execute on function public.log_flight(uuid, uuid, uuid, uuid, date, numeric, integer, '
             || 'integer, integer, uuid[], uuid[], uuid, text, text, time, time) to authenticated';
    end if;
end $$;
