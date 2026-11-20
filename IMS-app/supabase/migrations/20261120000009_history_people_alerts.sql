-- The whole story of an item, the people page and the alerts page.
--
--   * public.asset_history: everything the database knows about one item, shaped for
--     charts: totals, usage per month, the projects it went on, every flight or survey
--     it worked on, who flew it, maintenance, defects, battery checks, calibration,
--     firmware, parts fitted and removed, and one timeline of all of it.
--   * public.people_overview / public.person_detail: administrators see who is on which
--     project and each person's work in depth (anyone may open their own page).
--   * public.alerts: administrators see everything reported or wrong in one list:
--     defects, damaged returns, swollen batteries, grounded items, maintenance, papers,
--     licences and equipment kept out past the project's end.
--   * public.fleet_summary: the administrator's home: the fleet at a glance.
-- Read-only: no tables change.

-- A moment as a day in the business's time zone.
create or replace function ims.local_day(p_at timestamptz)
returns date language sql stable set search_path = '' as $$
    select (p_at at time zone s.time_zone)::date from ims.app_settings s
$$;

create or replace function ims.user_name(p_user uuid)
returns text language sql stable set search_path = '' as $$
    select u.full_name from ims.users u where u.id = p_user
$$;

create or replace function ims.require_admin()
returns ims.users language plpgsql stable security definer set search_path = '' as $$
declare
    v_user ims.users := ims.actor();
begin
    if v_user.role <> 'admin' then
        perform ims.fail('Only administrators can see this.', 'IMS03');
    end if;
    return v_user;
end $$;

-- The work (flights and survey sessions) an item took part in, and in what part.
create or replace function ims.asset_work(p_asset uuid)
returns table (kind text, id uuid, project_id uuid, on_day date, hours numeric, person uuid,
               part text, label text, detail text, voided boolean, flight_no integer)
language sql stable security definer set search_path = '' as $$
    select 'flight', f.id, f.project_id, f.flown_on, f.hours, f.pilot_id,
           case when f.drone_id = p_asset then 'Drone'
                when p_asset = any (f.battery_ids) then 'Battery'
                when f.ppk_base_id = p_asset then 'PPK base'
                when p_asset = any (f.media_ids) then 'Data card'
                else 'Fitted part' end,
           case when f.flight_no > 0 then 'F-' || lpad(f.flight_no::text, 2, '0') else 'Flight' end,
           f.mission, f.voided_at is not null, f.flight_no
      from ims.sorties f
     where f.drone_id = p_asset or p_asset = any (f.battery_ids) or f.ppk_base_id = p_asset
        or p_asset = any (f.media_ids) or f.usage_entries @> jsonb_build_array(jsonb_build_array(p_asset::text))
    union all
    select 'survey', v.id, v.project_id, v.surveyed_on, v.hours, v.surveyor_id,
           case when v.base_id = p_asset then 'Base'
                when p_asset = any (v.rover_ids) then 'Rover'
                when v.controller_id = p_asset then 'Controller'
                else 'Battery' end,
           upper(v.mode) || ' survey',
           concat_ws(' · ', case when v.area_ha is not null then ims.num_text(v.area_ha) || ' ha' end,
                     case when v.points > 0 then v.points || ' points' end),
           v.voided_at is not null, 0
      from ims.survey_sessions v
     where v.base_id = p_asset or p_asset = any (v.rover_ids) or v.controller_id = p_asset
        or p_asset = any (v.battery_ids)
$$;

-- Twelve months, oldest first, ending with this month.
create or replace function ims.last_months(p_day date)
returns table (month_start date)
language sql immutable set search_path = '' as $$
    select m::date from generate_series(date_trunc('month', p_day) - interval '11 months',
                                        date_trunc('month', p_day), interval '1 month') m
$$;

create or replace function public.asset_history(p_asset_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
    v_user ims.users := ims.require('asset.view');
    v_day date := ims.today();
    v_asset ims.assets;
    v_type ims.item_types;
begin
    select * into v_asset from ims.assets a where a.id = p_asset_id and a.deleted_at is null;
    if v_asset.id is null then
        perform ims.fail('No equipment with that id.', 'IMS02');
    end if;
    select * into v_type from ims.item_types t where t.id = v_asset.item_type_id;
    return jsonb_build_object(
        'id', v_asset.id,
        'meters', to_jsonb(v_type.meters),
        'acquiredOn', v_asset.acquired_on,
        'totals', jsonb_build_object(
            'hours', ims.meter_total(v_asset.id, 'hours'),
            'cycles', ims.meter_total(v_asset.id, 'cycles'),
            'landings', ims.meter_total(v_asset.id, 'landings'),
            'flights', (select count(*) from ims.asset_work(v_asset.id) w where w.kind = 'flight' and not w.voided),
            'surveys', (select count(*) from ims.asset_work(v_asset.id) w where w.kind = 'survey' and not w.voided),
            'projects', (select count(distinct d.project_id) from ims.deployments d
                          where v_asset.id = any (d.asset_ids) and d.state in ('out', 'returned')),
            'daysOut', (select coalesce(sum(coalesce(d.returned_on, v_day) - d.deployed_on + 1), 0)
                          from ims.deployments d
                         where v_asset.id = any (d.asset_ids) and d.state in ('out', 'returned')),
            'defects', (select count(*) from ims.defects d where d.asset_id = v_asset.id and d.state <> 'cancelled'),
            'ageDays', case when v_asset.acquired_on is null then null else v_day - v_asset.acquired_on end),
        -- usage per month from work (opening balances and corrections left out)
        'usage', (select jsonb_agg(jsonb_build_object('month', to_char(x.month_start, 'YYYY-MM'),
                        'label', to_char(x.month_start, 'Mon'), 'hours', x.hours, 'cycles', x.cycles,
                        'landings', x.landings) order by x.month_start)
                    from (select m.month_start,
                                 coalesce(sum(u.amount) filter (where u.meter = 'hours'), 0) hours,
                                 coalesce(sum(u.amount) filter (where u.meter = 'cycles'), 0) cycles,
                                 coalesce(sum(u.amount) filter (where u.meter = 'landings'), 0) landings
                            from ims.last_months(v_day) m
                            left join ims.usage_entries u
                              on u.asset_id = v_asset.id and u.source in ('sortie', 'return', 'charge', 'reversal')
                             and date_trunc('month', u.occurred_on) = m.month_start
                           group by m.month_start) x),
        'projects', (select coalesce(jsonb_agg(jsonb_build_object(
                        'id', p.id, 'code', p.code, 'name', p.name, 'status', p.status,
                        'site', s.code, 'from', x.from_day, 'to', x.to_day, 'out', x.still_out,
                        'hours', (select coalesce(sum(u.amount), 0) from ims.usage_entries u
                                   where u.asset_id = v_asset.id and u.project_id = p.id and u.meter = 'hours'),
                        'jobs', (select count(*) from ims.asset_work(v_asset.id) w
                                  where w.project_id = p.id and not w.voided))
                        order by x.from_day desc), '[]')
                       from (select d.project_id, min(d.deployed_on) from_day,
                                    max(coalesce(d.returned_on, v_day)) to_day, bool_or(d.state = 'out') still_out
                               from ims.deployments d
                              where v_asset.id = any (d.asset_ids) and d.state in ('out', 'returned')
                              group by d.project_id) x
                       join ims.projects p on p.id = x.project_id
                       join ims.sites s on s.id = p.site_id),
        'work', (select coalesce(jsonb_agg(jsonb_build_object(
                    'kind', w.kind, 'id', w.id, 'label', w.label, 'on', w.on_day, 'hours', w.hours,
                    'person', ims.user_name(w.person), 'part', w.part, 'detail', w.detail, 'void', w.voided,
                    'project', (select p.code from ims.projects p where p.id = w.project_id))
                    order by w.on_day desc, w.flight_no desc), '[]')
                   from (select * from ims.asset_work(v_asset.id) order by on_day desc, flight_no desc limit 40) w),
        'people', (select coalesce(jsonb_agg(jsonb_build_object('name', ims.user_name(x.person),
                        'hours', x.hours, 'jobs', x.jobs) order by x.hours desc), '[]')
                     from (select w.person, sum(w.hours) hours, count(*) jobs from ims.asset_work(v_asset.id) w
                            where not w.voided group by w.person order by sum(w.hours) desc limit 5) x),
        'completions', (select coalesce(jsonb_agg(jsonb_build_object('task', t.name, 'on', c.done_on,
                            'by', ims.user_name(c.recorded_by), 'notes', c.notes,
                            'workOrder', (select o.number from ims.work_orders o where o.id = c.work_order_id))
                            order by c.done_on desc, c.sequence desc), '[]')
                          from ims.task_completions c join ims.maintenance_tasks t on t.id = c.task_id
                         where c.asset_id = v_asset.id),
        'workOrders', (select coalesce(jsonb_agg(jsonb_build_object('number', o.number, 'title', o.title,
                           'state', o.state, 'openedOn', ims.local_day(o.opened_at),
                           'closedOn', ims.local_day(coalesce(o.certified_at, o.completed_at)),
                           'workDone', o.work_done, 'parts', o.parts) order by o.opened_at desc), '[]')
                         from ims.work_orders o where o.asset_id = v_asset.id),
        'defects', (select coalesce(jsonb_agg(jsonb_build_object('number', d.number, 'state', d.state,
                        'description', d.description, 'foundOn', d.found_on,
                        'by', ims.user_name(d.reported_by), 'note', d.assessment_note,
                        'limitation', d.limitation) order by d.found_on desc, d.number desc), '[]')
                      from ims.defects d where d.asset_id = v_asset.id),
        'batteryChecks', (select coalesce(jsonb_agg(jsonb_build_object('on', c.checked_on,
                              'health', c.health_pct, 'resistance', c.internal_resistance_mohm,
                              'imbalance', c.cell_imbalance_mv, 'swelling', c.swelling, 'damage', c.damage,
                              'by', ims.user_name(c.recorded_by), 'notes', c.notes)
                              order by c.checked_on, c.sequence), '[]')
                            from ims.battery_checks c where c.asset_id = v_asset.id),
        'calibrations', (select coalesce(jsonb_agg(jsonb_build_object('kind', c.kind, 'on', c.done_on,
                             'result', c.result, 'horizontalMm', c.horizontal_mm, 'verticalMm', c.vertical_mm,
                             'validUntil', c.valid_until, 'reference', c.reference)
                             order by c.done_on desc), '[]')
                           from ims.calibration_records c where c.asset_id = v_asset.id),
        'firmware', (select coalesce(jsonb_agg(jsonb_build_object('version', f.version, 'on', f.installed_on,
                         'note', f.note) order by f.installed_on desc, f.sequence desc), '[]')
                       from ims.firmware_records f where f.asset_id = v_asset.id),
        'papers', (select coalesce(jsonb_agg(jsonb_build_object('kind', d.kind, 'reference', d.reference,
                       'issuer', d.issuer, 'validUntil', d.valid_until,
                       'state', case when d.valid_until is null then 'ok'
                                     when d.valid_until < v_day then 'expired'
                                     when d.valid_until - v_day <= 30 then 'expiring' else 'ok' end)
                       order by d.kind), '[]')
                     from ims.asset_documents d where d.asset_id = v_asset.id and d.deleted_at is null),
        'timeline', (select coalesce(jsonb_agg(e.item order by e.at desc), '[]') from (
            select e.at, e.item from (
                select s.recorded_at at, jsonb_build_object('on', ims.local_day(s.recorded_at),
                    'icon', case when s.after_custody = 'deployed' and s.before_custody <> 'deployed' then 'out'
                                 when s.before_custody = 'deployed' and s.after_custody <> 'deployed' then 'back'
                                 when s.after_serviceability <> s.before_serviceability then 'status'
                                 else 'move' end,
                    'tone', case when s.after_serviceability in ('unserviceable', 'retired') then 'danger'
                                 when s.after_serviceability = 'limited' then 'warning'
                                 when s.after_serviceability = 'serviceable' and s.before_serviceability <> 'serviceable' then 'success'
                                 else 'info' end,
                    'title', case
                        when s.after_custody = 'deployed' and s.before_custody <> 'deployed'
                            then 'Checked out' || coalesce(' to ' || (select p.code from ims.projects p where p.id = s.project_id), '')
                        when s.before_custody = 'deployed' and s.after_custody <> 'deployed'
                            then 'Returned' || coalesce(' from ' || (select p.code from ims.projects p where p.id = s.project_id), '')
                        when s.after_serviceability = 'unserviceable' and s.before_serviceability <> 'unserviceable' then 'Grounded'
                        when s.after_serviceability = 'retired' then 'Retired'
                        when s.after_serviceability = 'limited' and s.before_serviceability <> 'limited' then 'Usable with a limitation'
                        when s.after_serviceability = 'serviceable' and s.before_serviceability <> 'serviceable' then 'Back in service'
                        else initcap(replace(s.after_custody, '_', ' ')) end,
                    'detail', s.reason, 'by', ims.user_name(s.recorded_by)) item
                  from ims.status_events s where s.asset_id = v_asset.id
                union all
                select c.done_on::timestamptz, jsonb_build_object('on', c.done_on, 'icon', 'wrench', 'tone', 'success',
                    'title', t.name || ' done', 'detail', c.notes, 'by', ims.user_name(c.recorded_by))
                  from ims.task_completions c join ims.maintenance_tasks t on t.id = c.task_id where c.asset_id = v_asset.id
                union all
                select d.reported_at, jsonb_build_object('on', d.found_on, 'icon', 'defect',
                    'tone', case when d.state in ('rectified', 'cancelled') then 'neutral' else 'warning' end,
                    'title', d.number || ' reported', 'detail', d.description, 'by', ims.user_name(d.reported_by))
                  from ims.defects d where d.asset_id = v_asset.id
                union all
                select o.certified_at, jsonb_build_object('on', ims.local_day(o.certified_at), 'icon', 'wrench',
                    'tone', 'success', 'title', o.number || ' signed off', 'detail', coalesce(nullif(o.work_done, ''), o.title),
                    'by', ims.user_name(o.certified_by))
                  from ims.work_orders o where o.asset_id = v_asset.id and o.certified_at is not null
                union all
                select c.checked_on::timestamptz + interval '12 hours', jsonb_build_object('on', c.checked_on, 'icon', 'battery',
                    'tone', case when c.swelling or c.damage then 'danger' else 'info' end,
                    'title', case when c.swelling then 'Battery check: swelling'
                                  when c.damage then 'Battery check: damage'
                                  else 'Battery check' || coalesce(': ' || c.health_pct || '% health', '') end,
                    'detail', c.notes, 'by', ims.user_name(c.recorded_by))
                  from ims.battery_checks c where c.asset_id = v_asset.id
                union all
                select c.done_on::timestamptz, jsonb_build_object('on', c.done_on, 'icon', 'target',
                    'tone', case c.result when 'fail' then 'danger' else 'success' end,
                    'title', initcap(c.kind) || ': ' || c.result, 'detail', c.reference, 'by', ims.user_name(c.recorded_by))
                  from ims.calibration_records c where c.asset_id = v_asset.id
                union all
                select f.installed_on::timestamptz, jsonb_build_object('on', f.installed_on, 'icon', 'chip', 'tone', 'info',
                    'title', 'Firmware ' || f.version, 'detail', f.note, 'by', ims.user_name(f.recorded_by))
                  from ims.firmware_records f where f.asset_id = v_asset.id
                union all
                select c.recorded_at, jsonb_build_object('on', ims.local_day(c.recorded_at), 'icon', 'part', 'tone', 'info',
                    'title', case when c.component_id = v_asset.id
                                  then initcap(c.change) || case c.change when 'installed' then ' on ' else ' from ' end
                                       || (select a.asset_tag from ims.assets a where a.id = c.parent_id)
                                  else (select a.asset_tag from ims.assets a where a.id = c.component_id) || ' '
                                       || c.change end,
                    'detail', c.position, 'by', ims.user_name(c.recorded_by))
                  from ims.configuration_events c where c.component_id = v_asset.id or c.parent_id = v_asset.id
            ) e order by e.at desc limit 60) e));
end $$;

-- ------------------------------------------------------------------- people

create or replace function ims.licence_state(p_user ims.users, p_day date)
returns text language sql immutable set search_path = '' as $$
    select case when p_user.licence_number is null then 'none'
                when p_user.licence_expires_on < p_day then 'expired'
                when p_user.licence_expires_on - p_day <= 60 then 'expiring'
                else 'valid' end
$$;

-- Projects a person is on: chief pilot, lead surveyor, in a crew or on a log.
create or replace function ims.person_projects(p_user uuid)
returns table (project_id uuid, roles text[])
language sql stable security definer set search_path = '' as $$
    select p.id, array_remove(array[
               case when p.chief_pilot_id = p_user then 'Chief pilot' end,
               case when p.surveyor_id = p_user then 'Lead surveyor' end,
               case when exists (select 1 from ims.deployments d where d.project_id = p.id
                                   and p_user = any (d.crew_ids) and d.state <> 'cancelled')
                    and p.chief_pilot_id is distinct from p_user and p.surveyor_id is distinct from p_user
                    then 'Crew' end,
               case when not exists (select 1 from ims.deployments d where d.project_id = p.id
                                       and p_user = any (d.crew_ids) and d.state <> 'cancelled')
                    and p.chief_pilot_id is distinct from p_user and p.surveyor_id is distinct from p_user
                    then 'On a log' end], null)
      from ims.projects p
     where p.deleted_at is null and p.status <> 'cancelled'
       and (p.chief_pilot_id = p_user or p.surveyor_id = p_user
            or exists (select 1 from ims.deployments d where d.project_id = p.id
                         and p_user = any (d.crew_ids) and d.state <> 'cancelled')
            or exists (select 1 from ims.sorties f where f.project_id = p.id and f.pilot_id = p_user and f.voided_at is null)
            or exists (select 1 from ims.survey_sessions v where v.project_id = p.id and v.surveyor_id = p_user
                         and v.voided_at is null))
$$;

create or replace function public.people_overview()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
    v_user ims.users := ims.require_admin();
    v_day date := ims.today();
begin
    return jsonb_build_object(
        'people', (select coalesce(jsonb_agg(x.person order by x.rank, x.person ->> 'name'), '[]') from (
            select case when out_now.code is not null then 0 when u.is_active then 1 else 2 end rank,
                   jsonb_build_object('id', u.id, 'name', u.full_name, 'role', u.role, 'employeeId', u.employee_id,
                       'phone', u.phone, 'email', u.email, 'active', u.is_active,
                       'licence', ims.licence_state(u, v_day), 'licenceExpiresOn', u.licence_expires_on,
                       'outOn', out_now.code,
                       'projects', (select coalesce(jsonb_agg(p.code order by p.starts_on), '[]')
                                      from ims.person_projects(u.id) pp join ims.projects p on p.id = pp.project_id
                                     where p.status in ('planned', 'active')),
                       'hours30', (select coalesce(sum(f.hours), 0) from ims.sorties f where f.pilot_id = u.id
                                     and f.voided_at is null and f.flown_on > v_day - 30)
                                + (select coalesce(sum(v.hours), 0) from ims.survey_sessions v where v.surveyor_id = u.id
                                     and v.voided_at is null and v.surveyed_on > v_day - 30),
                       'jobs30', (select count(*) from ims.sorties f where f.pilot_id = u.id
                                    and f.voided_at is null and f.flown_on > v_day - 30)
                               + (select count(*) from ims.survey_sessions v where v.surveyor_id = u.id
                                    and v.voided_at is null and v.surveyed_on > v_day - 30),
                       'lastWorked', greatest(
                           (select max(f.flown_on) from ims.sorties f where f.pilot_id = u.id and f.voided_at is null),
                           (select max(v.surveyed_on) from ims.survey_sessions v where v.surveyor_id = u.id and v.voided_at is null))
                   ) person
              from ims.users u
              left join lateral (select p.code from ims.deployments d join ims.projects p on p.id = d.project_id
                                  where d.state = 'out' and u.id = any (d.crew_ids)
                                  order by d.deployed_on desc limit 1) out_now on true
             where u.deleted_at is null) x),
        'projects', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'code', p.code, 'name', p.name,
                         'status', p.status, 'site', s.code, 'startsOn', p.starts_on, 'endsOn', p.ends_on,
                         'out', exists (select 1 from ims.deployments d where d.project_id = p.id and d.state = 'out'),
                         'people', (select coalesce(jsonb_agg(jsonb_build_object('id', u.id, 'name', u.full_name,
                                        'role', array_to_string(pp.roles, ', ')) order by u.full_name), '[]')
                                      from ims.users u cross join lateral ims.person_projects(u.id) pp
                                     where pp.project_id = p.id and u.deleted_at is null))
                         order by case p.status when 'active' then 0 else 1 end, p.starts_on), '[]')
                       from ims.projects p join ims.sites s on s.id = p.site_id
                      where p.deleted_at is null and p.status in ('planned', 'active')),
        'counts', jsonb_build_object(
            'people', (select count(*) from ims.users u where u.deleted_at is null and u.is_active),
            'inField', (select count(distinct c) from ims.deployments d cross join unnest(d.crew_ids) c where d.state = 'out'),
            'licenceIssues', (select count(*) from ims.users u where u.deleted_at is null and u.is_active
                                and ims.licence_state(u, v_day) in ('expired', 'expiring'))));
end $$;

create or replace function public.person_detail(p_user_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
    v_me ims.users := ims.actor();
    v_day date := ims.today();
    v_user ims.users;
begin
    if v_me.role <> 'admin' and v_me.id is distinct from p_user_id then
        perform ims.fail('You can only see your own work.', 'IMS03');
    end if;
    select * into v_user from ims.users u where u.id = p_user_id and u.deleted_at is null;
    if v_user.id is null then
        perform ims.fail('No such person.', 'IMS02');
    end if;
    return jsonb_build_object(
        'id', v_user.id, 'name', v_user.full_name, 'role', v_user.role, 'employeeId', v_user.employee_id,
        'email', v_user.email, 'phone', v_user.phone, 'active', v_user.is_active,
        'licence', jsonb_build_object('number', v_user.licence_number, 'expiresOn', v_user.licence_expires_on,
            'state', ims.licence_state(v_user, v_day),
            'daysLeft', case when v_user.licence_expires_on is null then null else v_user.licence_expires_on - v_day end),
        'totals', jsonb_build_object(
            'flights', (select count(*) from ims.sorties f where f.pilot_id = v_user.id and f.voided_at is null),
            'flightHours', (select coalesce(sum(f.hours), 0) from ims.sorties f where f.pilot_id = v_user.id and f.voided_at is null),
            'surveys', (select count(*) from ims.survey_sessions v where v.surveyor_id = v_user.id and v.voided_at is null),
            'surveyHours', (select coalesce(sum(v.hours), 0) from ims.survey_sessions v
                              where v.surveyor_id = v_user.id and v.voided_at is null),
            'images', (select coalesce(sum(f.images), 0) from ims.sorties f where f.pilot_id = v_user.id and f.voided_at is null),
            'projects', (select count(*) from ims.person_projects(v_user.id)),
            'defectsReported', (select count(*) from ims.defects d where d.reported_by = v_user.id)),
        'monthly', (select jsonb_agg(jsonb_build_object('month', to_char(m.month_start, 'YYYY-MM'),
                        'label', to_char(m.month_start, 'Mon'),
                        'flightHours', (select coalesce(sum(f.hours), 0) from ims.sorties f where f.pilot_id = v_user.id
                                          and f.voided_at is null and date_trunc('month', f.flown_on) = m.month_start),
                        'surveyHours', (select coalesce(sum(v.hours), 0) from ims.survey_sessions v
                                          where v.surveyor_id = v_user.id and v.voided_at is null
                                            and date_trunc('month', v.surveyed_on) = m.month_start))
                        order by m.month_start)
                      from ims.last_months(v_day) m),
        'projects', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'code', p.code, 'name', p.name,
                         'status', p.status, 'roles', to_jsonb(pp.roles), 'startsOn', p.starts_on, 'endsOn', p.ends_on,
                         'flights', (select count(*) from ims.sorties f where f.project_id = p.id
                                       and f.pilot_id = v_user.id and f.voided_at is null),
                         'hours', (select coalesce(sum(f.hours), 0) from ims.sorties f where f.project_id = p.id
                                     and f.pilot_id = v_user.id and f.voided_at is null)
                                + (select coalesce(sum(v.hours), 0) from ims.survey_sessions v where v.project_id = p.id
                                     and v.surveyor_id = v_user.id and v.voided_at is null))
                         order by p.starts_on desc), '[]')
                       from ims.person_projects(v_user.id) pp join ims.projects p on p.id = pp.project_id),
        'recent', (select coalesce(jsonb_agg(x.item order by x.on_day desc, x.n desc), '[]') from (
                       select f.flown_on on_day, f.flight_no n, jsonb_build_object('kind', 'flight',
                           'label', case when f.flight_no > 0 then 'F-' || lpad(f.flight_no::text, 2, '0') else 'Flight' end,
                           'on', f.flown_on, 'hours', f.hours, 'mission', f.mission,
                           'project', (select p.code from ims.projects p where p.id = f.project_id),
                           'equipment', (select a.asset_tag from ims.assets a where a.id = f.drone_id),
                           'equipmentId', f.drone_id) item
                         from ims.sorties f where f.pilot_id = v_user.id and f.voided_at is null
                       union all
                       select v.surveyed_on, 0, jsonb_build_object('kind', 'survey', 'label', upper(v.mode) || ' survey',
                           'on', v.surveyed_on, 'hours', v.hours, 'mission', '',
                           'project', (select p.code from ims.projects p where p.id = v.project_id),
                           'equipment', (select a.asset_tag from ims.assets a where a.id = v.base_id),
                           'equipmentId', v.base_id)
                         from ims.survey_sessions v where v.surveyor_id = v_user.id and v.voided_at is null
                       order by 1 desc, 2 desc limit 15) x),
        'equipmentOut', (select coalesce(jsonb_agg(jsonb_build_object('deploymentId', d.id,
                             'project', (select p.code from ims.projects p where p.id = d.project_id),
                             'since', d.deployed_on, 'count', cardinality(d.asset_ids),
                             'tags', (select coalesce(jsonb_agg(a.asset_tag order by a.asset_tag), '[]')
                                        from ims.assets a where a.id = any (d.asset_ids)))
                             order by d.deployed_on desc), '[]')
                           from ims.deployments d where d.state = 'out' and v_user.id = any (d.crew_ids)),
        'drones', (select coalesce(jsonb_agg(jsonb_build_object('tag', a.asset_tag, 'id', a.id, 'hours', x.hours)
                       order by x.hours desc), '[]')
                     from (select f.drone_id, sum(f.hours) hours from ims.sorties f
                            where f.pilot_id = v_user.id and f.voided_at is null group by f.drone_id) x
                     join ims.assets a on a.id = x.drone_id),
        'defects', (select coalesce(jsonb_agg(jsonb_build_object('number', d.number, 'tag', a.asset_tag,
                        'assetId', a.id, 'state', d.state, 'foundOn', d.found_on, 'description', d.description)
                        order by d.found_on desc), '[]')
                      from ims.defects d join ims.assets a on a.id = d.asset_id where d.reported_by = v_user.id));
end $$;

-- ------------------------------------------------------------------- alerts

create or replace function public.alerts()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
    v_user ims.users := ims.require_admin();
    v_day date := ims.today();
    v_items jsonb;
begin
    with live as (
        select a.id, a.asset_tag tag from ims.assets a
         where a.deleted_at is null and (ims.asset_status(a.id)).serviceability <> 'retired'
           and (ims.asset_status(a.id)).custody <> 'disposed'
    ), items as (
        -- defects: open ones, and ones closed in the last 60 days
        select case d.state when 'grounded' then 0 when 'reported' then 1 when 'deferred' then 2 else 4 end rank,
               d.found_on on_day,
               jsonb_build_object('kind', 'defect',
                   'tone', case d.state when 'grounded' then 'danger' when 'reported' then 'warning'
                                        when 'deferred' then 'info' else 'neutral' end,
                   'title', a.asset_tag || ': ' || left(d.description, 120),
                   'detail', d.number || ' · ' || case d.state when 'reported' then 'waiting for assessment'
                       when 'grounded' then 'grounded' when 'deferred' then 'deferred: ' || d.limitation
                       when 'rectified' then 'fixed' else 'cancelled' end,
                   'state', d.state, 'on', d.found_on, 'by', ims.user_name(d.reported_by),
                   'assetId', a.id, 'tag', a.asset_tag) item
          from ims.defects d join ims.assets a on a.id = d.asset_id
         where d.state in ('reported', 'grounded', 'deferred')
            or (d.state in ('rectified', 'cancelled') and coalesce(ims.local_day(d.assessed_at), d.found_on) > v_day - 60)
        union all
        -- battery checks that found swelling or damage (last 90 days)
        select 0, c.checked_on, jsonb_build_object('kind', 'battery', 'tone', 'danger',
                   'title', a.asset_tag || ': ' || case when c.swelling and c.damage then 'swelling and damage'
                                                         when c.swelling then 'swelling' else 'damage' end || ' found',
                   'detail', coalesce(nullif(c.notes, ''), 'Battery check'), 'on', c.checked_on,
                   'by', ims.user_name(c.recorded_by), 'assetId', a.id, 'tag', a.asset_tag)
          from ims.battery_checks c join ims.assets a on a.id = c.asset_id
         where (c.swelling or c.damage) and c.checked_on > v_day - 90
        union all
        -- equipment that came back limited or grounded (last 90 days)
        select case r ->> 'condition' when 'grounded' then 0 else 2 end, d.returned_on,
               jsonb_build_object('kind', 'return',
                   'tone', case r ->> 'condition' when 'grounded' then 'danger' else 'warning' end,
                   'title', a.asset_tag || ' came back ' || case r ->> 'condition' when 'grounded' then 'unusable'
                                                                 else 'with a limitation' end,
                   'detail', concat_ws(' · ', nullif(r ->> 'note', ''), p.code), 'on', d.returned_on,
                   'by', ims.user_name(d.returned_by), 'assetId', a.id, 'tag', a.asset_tag)
          from ims.deployments d cross join jsonb_array_elements(d.returns) r
          join ims.assets a on a.id = (r ->> 'asset_id')::uuid
          join ims.projects p on p.id = d.project_id
         where d.state = 'returned' and r ->> 'condition' in ('limited', 'grounded') and d.returned_on > v_day - 90
        union all
        -- grounded equipment
        select 1, ims.local_day((select e.recorded_at from ims.status_events e where e.asset_id = l.id
                                  order by e.sequence desc limit 1)),
               jsonb_build_object('kind', 'grounded', 'tone', 'danger', 'title', l.tag || ' is grounded',
                   'detail', coalesce((select nullif(e.reason, '') from ims.status_events e where e.asset_id = l.id
                                        order by e.sequence desc limit 1), 'Not serviceable'),
                   'on', ims.local_day((select e.recorded_at from ims.status_events e where e.asset_id = l.id
                                         order by e.sequence desc limit 1)),
                   'assetId', l.id, 'tag', l.tag)
          from live l where (ims.asset_status(l.id)).serviceability = 'unserviceable'
        union all
        -- maintenance due or overdue
        select case when s.state = 'overdue' then 1 else 3 end, coalesce(s.due_on, v_day),
               jsonb_build_object('kind', 'maintenance', 'tone', case when s.state = 'overdue' then 'danger' else 'warning' end,
                   'title', l.tag || ': ' || s.name || case when s.state = 'overdue' then ' overdue' else ' due' end,
                   'detail', s.summary, 'on', s.due_on, 'assetId', l.id, 'tag', l.tag)
          from live l cross join lateral ims.task_states(l.id, v_day) s
         where s.state in ('overdue', 'due')
        union all
        -- papers missing, expired or expiring
        select case when c.severity = 'danger' then 2 else 3 end, v_day,
               jsonb_build_object('kind', 'papers', 'tone', case when c.severity = 'danger' then 'danger' else 'warning' end,
                   'title', l.tag || ': ' || c.message, 'detail', 'Papers', 'assetId', l.id, 'tag', l.tag)
          from live l cross join lateral ims.compliance_problems(l.id, v_day) c
        union all
        -- pilot licences
        select case when ims.licence_state(u, v_day) = 'expired' then 2 else 3 end, u.licence_expires_on,
               jsonb_build_object('kind', 'licence',
                   'tone', case when ims.licence_state(u, v_day) = 'expired' then 'danger' else 'warning' end,
                   'title', u.full_name || '''s DGCA certificate ' ||
                            case when ims.licence_state(u, v_day) = 'expired' then 'has expired' else 'expires soon' end,
                   'detail', 'Valid until ' || ims.day_text(u.licence_expires_on), 'on', u.licence_expires_on,
                   'userId', u.id)
          from ims.users u
         where u.deleted_at is null and u.is_active and ims.licence_state(u, v_day) in ('expired', 'expiring')
        union all
        -- equipment kept out past the project's end
        select 2, p.ends_on, jsonb_build_object('kind', 'overdue', 'tone', 'warning',
                   'title', p.code || ': equipment still out',
                   'detail', cardinality(d.asset_ids) || ' items out since ' || ims.day_text(d.deployed_on, false)
                             || '; the project ended ' || ims.day_text(p.ends_on, false),
                   'on', p.ends_on, 'projectId', p.id)
          from ims.deployments d join ims.projects p on p.id = d.project_id
         where d.state = 'out' and p.ends_on < v_day
    )
    select coalesce(jsonb_agg(i.item order by i.rank, i.on_day desc nulls last), '[]') into v_items from items i;
    return jsonb_build_object(
        'items', v_items,
        'counts', jsonb_build_object(
            'danger', (select count(*) from jsonb_array_elements(v_items) x where x ->> 'tone' = 'danger'),
            'warning', (select count(*) from jsonb_array_elements(v_items) x where x ->> 'tone' = 'warning'),
            'other', (select count(*) from jsonb_array_elements(v_items) x where x ->> 'tone' not in ('danger', 'warning'))));
end $$;

-- ------------------------------------------------------------------- the fleet at a glance

create or replace function public.fleet_summary()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
    v_user ims.users := ims.require_admin();
    v_day date := ims.today();
begin
    return (
        with fleet as (
            select a.id, ims.tile_of(t.category) tile, (ims.asset_status(a.id)).serviceability s,
                   (ims.asset_status(a.id)).custody c
              from ims.assets a join ims.item_types t on t.id = a.item_type_id
             where a.deleted_at is null and not t.is_component
        ), live as (select * from fleet where s <> 'retired' and c <> 'disposed')
        select jsonb_build_object(
            'total', (select count(*) from live),
            'ready', (select count(*) from live where s in ('serviceable', 'limited') and c in ('in_store', 'reserved')),
            'out', (select count(*) from live where c = 'deployed'),
            'grounded', (select count(*) from live where s = 'unserviceable'),
            'maintenance', (select count(*) from live where c in ('in_maintenance', 'in_transit') and s <> 'unserviceable'),
            'tiles', (select coalesce(jsonb_agg(jsonb_build_object('tile', x.tile, 'total', x.total, 'ready', x.ready,
                          'out', x.out_, 'grounded', x.grounded) order by x.total desc), '[]')
                        from (select tile, count(*) total,
                                     count(*) filter (where s in ('serviceable', 'limited') and c in ('in_store', 'reserved')) ready,
                                     count(*) filter (where c = 'deployed') out_,
                                     count(*) filter (where s = 'unserviceable') grounded
                                from live group by tile) x),
            'days', (select jsonb_agg(jsonb_build_object('day', g::date, 'label', to_char(g, 'Dy'),
                         'flights', (select count(*) from ims.sorties f where f.flown_on = g::date and f.voided_at is null),
                         'hours', (select coalesce(sum(f.hours), 0) from ims.sorties f
                                    where f.flown_on = g::date and f.voided_at is null)
                                + (select coalesce(sum(v.hours), 0) from ims.survey_sessions v
                                    where v.surveyed_on = g::date and v.voided_at is null))
                         order by g)
                       from generate_series((v_day - 13)::timestamp, v_day::timestamp, interval '1 day') g),
            'month', jsonb_build_object(
                'flights', (select count(*) from ims.sorties f where f.voided_at is null and f.flown_on > v_day - 30),
                'hours', (select coalesce(sum(f.hours), 0) from ims.sorties f where f.voided_at is null and f.flown_on > v_day - 30),
                'surveys', (select count(*) from ims.survey_sessions v where v.voided_at is null and v.surveyed_on > v_day - 30),
                'images', (select coalesce(sum(f.images), 0) from ims.sorties f where f.voided_at is null and f.flown_on > v_day - 30)),
            'projects', jsonb_build_object(
                'active', (select count(*) from ims.projects p where p.deleted_at is null and p.status = 'active'),
                'planned', (select count(*) from ims.projects p where p.deleted_at is null and p.status = 'planned'))));
end $$;

-- ------------------------------------------------------------------- who may call what

revoke all on function ims.local_day(timestamptz), ims.user_name(uuid), ims.require_admin(),
    ims.asset_work(uuid), ims.last_months(date), ims.licence_state(ims.users, date),
    ims.person_projects(uuid) from public;
revoke all on function public.asset_history(uuid), public.people_overview(), public.person_detail(uuid),
    public.alerts(), public.fleet_summary() from public;
do $$
declare
    f text;
begin
    foreach f in array array['public.asset_history(uuid)', 'public.people_overview()',
                             'public.person_detail(uuid)', 'public.alerts()', 'public.fleet_summary()'] loop
        if exists (select 1 from pg_roles where rolname = 'anon') then
            execute format('revoke execute on function %s from anon', f);
        end if;
        if exists (select 1 from pg_roles where rolname = 'authenticated') then
            execute format('grant execute on function %s to authenticated', f);
        end if;
    end loop;
end $$;
