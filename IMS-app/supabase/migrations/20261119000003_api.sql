-- IMS on Supabase: the API. The ONLY functions a phone (or any client) can call.
--
-- Each function:
--   * runs as its owner (security definer) with an empty search_path;
--   * starts by checking who is calling (ims.actor / ims.require) and what their role allows;
--   * validates every input itself (the app's own checks are only for convenience);
--   * changes data in one transaction: it all happens, or none of it does;
--   * for changes, takes a command id from the app, so a retried request (a lost reply,
--     a double tap) returns the first result instead of doing the work twice;
--   * locks the rows it changes, so two phones can never take the same drone.
-- They return JSON with camelCase keys for the app.

-- ------------------------------------------------------------------- small helpers

create function ims.check_text(p_value text, p_label text, p_max integer, p_required boolean default false)
returns text language plpgsql immutable set search_path = '' as $$
declare
    v text := trim(coalesce(p_value, ''));
begin
    if p_required and v = '' then
        perform ims.fail(p_label || ' is required.');
    end if;
    if length(v) > p_max then
        perform ims.fail(format('%s is too long (at most %s characters).', p_label, p_max));
    end if;
    return v;
end $$;

create function ims.check_ids(p_ids uuid[], p_label text, p_max integer default 200)
returns uuid[] language plpgsql immutable set search_path = '' as $$
begin
    if p_ids is null then
        return array[]::uuid[];
    end if;
    if cardinality(p_ids) > p_max then
        perform ims.fail(format('Too many %s (at most %s).', p_label, p_max));
    end if;
    if array_position(p_ids, null) is not null then
        perform ims.fail(format('A %s is missing its id.', p_label));
    end if;
    return p_ids;
end $$;

create function ims.user_json(p_user ims.users)
returns jsonb language sql stable set search_path = '' as $$
    select jsonb_build_object('id', p_user.id, 'name', p_user.full_name, 'role', p_user.role,
        'licenceValid', ims.licence_valid(p_user, ims.today()),
        'licenceExpiresOn', p_user.licence_expires_on)
$$;

create function ims.asset_brief(p_asset uuid)
returns jsonb language sql stable set search_path = '' as $$
    select jsonb_build_object('id', a.id, 'tag', a.asset_tag, 'type', t.name, 'typeCode', t.code,
        'category', t.category, 'meters', to_jsonb(t.meters), 'serial', a.serial_number,
        'serviceability', (ims.asset_status(a.id)).serviceability,
        'custody', (ims.asset_status(a.id)).custody)
      from ims.assets a join ims.item_types t on t.id = a.item_type_id where a.id = p_asset
$$;

-- ------------------------------------------------------------------- reads

-- The signed-in person and what they may do.
create function public.me()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
    v_user ims.users := ims.actor();
    v_day date := ims.today();
begin
    return jsonb_build_object(
        'id', v_user.id, 'username', v_user.username, 'fullName', v_user.full_name,
        'role', v_user.role, 'email', v_user.email, 'phone', v_user.phone,
        'employeeId', v_user.employee_id, 'today', v_day,
        'licence', case when v_user.licence_number is null then null else jsonb_build_object(
            'number', v_user.licence_number, 'expiresOn', v_user.licence_expires_on,
            'status', case when v_user.licence_expires_on < v_day then 'expired'
                           when v_user.licence_expires_on - v_day <= 60 then 'expiring'
                           else 'valid' end) end,
        'permissions', to_jsonb(array(
            select p from unnest(array['asset.view', 'project.view', 'deployment.create',
                'deployment.return', 'usage.record', 'defect.report', 'stock.move',
                'project.manage', 'usage.correct']) p where ims.can(v_user.role, p))));
end $$;

-- Projects for the home screen. Pilots and surveyors see the projects they are part of
-- (named on it, in a crew that took equipment out, or on a log); administrators see all.
create function public.my_projects()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
    v_user ims.users := ims.require('project.view');
    v_admin boolean := v_user.role = 'admin';
begin
    return coalesce((
        select jsonb_agg(row_json order by (row_json ->> 'statusRank')::integer, row_json ->> 'startsOn' desc)
          from (
            select jsonb_build_object(
                'id', p.id, 'code', p.code, 'name', p.name, 'status', p.status,
                'statusRank', case p.status when 'active' then 0 when 'planned' then 1
                                            when 'completed' then 2 else 3 end,
                'site', s.code || ' · ' || s.name, 'startsOn', p.starts_on, 'endsOn', p.ends_on,
                'roles', to_jsonb(array_remove(array[
                    case when p.chief_pilot_id = v_user.id then 'Chief pilot' end,
                    case when p.surveyor_id = v_user.id then 'Lead surveyor' end,
                    case when (p.chief_pilot_id is distinct from v_user.id and p.surveyor_id is distinct from v_user.id)
                              and (exists (select 1 from ims.deployments d where d.project_id = p.id
                                             and v_user.id = any (d.crew_ids) and d.state <> 'cancelled')
                                   or exists (select 1 from ims.sorties f where f.project_id = p.id
                                                and f.pilot_id = v_user.id and f.voided_at is null)
                                   or exists (select 1 from ims.survey_sessions v where v.project_id = p.id
                                                and v.surveyor_id = v_user.id and v.voided_at is null))
                         then 'Crew' end], null)),
                'myFlights', (select count(*) from ims.sorties f where f.project_id = p.id
                                and f.pilot_id = v_user.id and f.voided_at is null),
                'myFlightHours', (select coalesce(sum(f.hours), 0) from ims.sorties f where f.project_id = p.id
                                    and f.pilot_id = v_user.id and f.voided_at is null),
                'mySessions', (select count(*) from ims.survey_sessions v where v.project_id = p.id
                                 and v.surveyor_id = v_user.id and v.voided_at is null),
                'mySurveyHours', (select coalesce(sum(v.hours), 0) from ims.survey_sessions v
                                    where v.project_id = p.id and v.surveyor_id = v_user.id and v.voided_at is null),
                'openDeployments', (select count(*) from ims.deployments d where d.project_id = p.id
                                      and d.state in ('pending', 'out'))) as row_json
              from ims.projects p join ims.sites s on s.id = p.site_id
             where p.deleted_at is null
               and (v_admin and p.status <> 'cancelled'
                    or p.chief_pilot_id = v_user.id or p.surveyor_id = v_user.id
                    or exists (select 1 from ims.deployments d where d.project_id = p.id
                                 and v_user.id = any (d.crew_ids) and d.state <> 'cancelled')
                    or exists (select 1 from ims.sorties f where f.project_id = p.id
                                 and f.pilot_id = v_user.id and f.voided_at is null)
                    or exists (select 1 from ims.survey_sessions v where v.project_id = p.id
                                 and v.surveyor_id = v_user.id and v.voided_at is null))
          ) q), '[]'::jsonb);
end $$;

create function public.project_detail(p_project_id uuid)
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
                'id', f.id, 'flownOn', f.flown_on, 'hours', f.hours, 'landings', f.landings,
                'images', f.images, 'void', f.voided_at is not null, 'voidReason', f.void_reason,
                'drone', (select a.asset_tag from ims.assets a where a.id = f.drone_id),
                'pilot', (select u.full_name from ims.users u where u.id = f.pilot_id))
                order by f.flown_on desc, f.recorded_at desc)
            from ims.sorties f where f.project_id = v_project.id), '[]'::jsonb),
        'sessions', coalesce((select jsonb_agg(jsonb_build_object(
                'id', v.id, 'surveyedOn', v.surveyed_on, 'hours', v.hours, 'mode', v.mode,
                'areaHa', v.area_ha, 'points', v.points, 'fixRate', v.fix_rate,
                'void', v.voided_at is not null, 'voidReason', v.void_reason,
                'surveyor', (select u.full_name from ims.users u where u.id = v.surveyor_id))
                order by v.surveyed_on desc, v.recorded_at desc)
            from ims.survey_sessions v where v.project_id = v_project.id), '[]'::jsonb));
end $$;

-- What can be chosen when checking out for a project.
create function public.checkout_options(p_project_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
    v_user ims.users := ims.require('deployment.create');
    v_gcp ims.item_types := ims.gcp_type();
begin
    if not exists (select 1 from ims.projects p where p.id = p_project_id and p.deleted_at is null
                     and p.status in ('planned', 'active')) then
        perform ims.fail('This project is not open for check-out.', 'IMS02');
    end if;
    return jsonb_build_object(
        'today', ims.today(),
        'kits', coalesce((select jsonb_agg(jsonb_build_object('id', k.id, 'code', k.code, 'name', k.name,
                    'members', (select jsonb_agg(a.asset_tag order by a.asset_tag) from ims.assets a
                                 where a.id = any (k.members)))
                    order by k.code)
                from ims.kits k where k.deleted_at is null), '[]'::jsonb),
        'equipment', coalesce((select jsonb_agg(b order by b ->> 'tag')
                from (select ims.asset_brief(a.id) b from ims.assets a
                       join ims.item_types t on t.id = a.item_type_id
                      where a.deleted_at is null and t.tracking <> 'consumable') q
               where b ->> 'custody' in ('in_store', 'reserved')
                 and b ->> 'serviceability' <> 'retired'), '[]'::jsonb),
        'crew', coalesce((select jsonb_agg(ims.user_json(u) order by u.full_name)
                from ims.users u where u.is_active and u.deleted_at is null), '[]'::jsonb),
        'stores', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'label', s.code || ' · ' || s.name,
                    'gcpOnHand', case when v_gcp.id is null then 0 else ims.on_hand(v_gcp.id, s.id) end)
                    order by s.code)
                from ims.sites s where s.deleted_at is null and s.kind = 'store'), '[]'::jsonb),
        'canIssueGcp', ims.can(v_user.role, 'stock.move'));
end $$;

-- The live check before a check-out: every blocker and warning, nothing written.
create function public.checkout_readiness(
    p_project_id uuid, p_asset_ids uuid[] default '{}', p_kit_ids uuid[] default '{}',
    p_crew_ids uuid[] default '{}', p_gcp_quantity integer default 0,
    p_gcp_site_id uuid default null, p_deployed_on date default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
    perform ims.require('deployment.create');
    return ims.readiness(ims.check_ids(p_asset_ids, 'items'), ims.check_ids(p_kit_ids, 'kits', 50),
                         ims.check_ids(p_crew_ids, 'crew members', 50), coalesce(p_gcp_quantity, 0),
                         p_gcp_site_id, coalesce(p_deployed_on, ims.today()), p_project_id);
end $$;

create function public.deployment_detail(p_deployment_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
    v_user ims.users := ims.require('project.view');
    v_d ims.deployments;
begin
    select * into v_d from ims.deployments d where d.id = p_deployment_id;
    if not found then
        perform ims.fail('Deployment not found.', 'IMS02');
    end if;
    return jsonb_build_object(
        'id', v_d.id, 'version', v_d.version, 'state', v_d.state, 'projectId', v_d.project_id,
        'project', (select p.code || ' · ' || p.name from ims.projects p where p.id = v_d.project_id),
        'deployedOn', v_d.deployed_on, 'returnedOn', v_d.returned_on, 'today', ims.today(),
        'gcpQuantity', v_d.gcp_quantity, 'gcpSiteId', v_d.gcp_site_id,
        'items', (select jsonb_agg(ims.asset_brief(x) order by x) from unnest(v_d.asset_ids) x),
        'crew', (select jsonb_agg(ims.user_json(u) order by u.full_name) from ims.users u where u.id = any (v_d.crew_ids)),
        'stores', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'label', s.code || ' · ' || s.name) order by s.code)
                    from ims.sites s where s.deleted_at is null and s.kind = 'store'), '[]'::jsonb),
        'canReturn', v_d.state = 'out' and ims.can(v_user.role, 'deployment.return'),
        'canLog', v_d.state in ('out', 'returned') and ims.can(v_user.role, 'usage.record'));
end $$;

-- An item by its id, or by the text of its QR label ("IMS:DRN-0001") or its tag.
create function public.asset_detail(p_asset_id uuid default null, p_code text default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
    v_user ims.users := ims.require('asset.view');
    v_day date := ims.today();
    v_asset ims.assets;
    v_type ims.item_types;
    v_status ims.status_t;
    v_tag text;
begin
    if p_asset_id is not null then
        select * into v_asset from ims.assets a where a.id = p_asset_id and a.deleted_at is null;
    else
        v_tag := upper(trim(regexp_replace(coalesce(p_code, ''), '^\s*IMS:', '', 'i')));
        if length(v_tag) > 20 then v_tag := ''; end if;
        select * into v_asset from ims.assets a where a.asset_tag = v_tag and a.deleted_at is null;
    end if;
    if v_asset.id is null then
        perform ims.fail('No equipment with that tag. Check the label, or that it is registered.', 'IMS02');
    end if;
    select * into v_type from ims.item_types t where t.id = v_asset.item_type_id;
    v_status := ims.asset_status(v_asset.id);
    return jsonb_build_object(
        'id', v_asset.id, 'tag', v_asset.asset_tag, 'type', v_type.name, 'category', v_type.category,
        'serial', v_asset.serial_number, 'make', v_asset.make, 'model', v_asset.model,
        'homeSite', (select s.code || ' · ' || s.name from ims.sites s where s.id = v_asset.home_site_id),
        'serviceability', v_status.serviceability, 'custody', v_status.custody,
        'project', (select p.code from ims.status_events e join ims.projects p on p.id = e.project_id
                     where e.asset_id = v_asset.id and v_status.custody = 'deployed'
                     order by e.sequence desc limit 1),
        'meters', (select jsonb_object_agg(m, ims.meter_total(v_asset.id, m)) from unnest(v_type.meters) m),
        'groundingReasons', to_jsonb(ims.grounding_reasons(v_asset.id, v_day)),
        'documents', (select coalesce(jsonb_agg(jsonb_build_object('severity', c.severity, 'message', c.message)), '[]')
                        from ims.compliance_problems(v_asset.id, v_day) c),
        'maintenance', (select coalesce(jsonb_agg(jsonb_build_object('name', s.name, 'state', s.state,
                            'summary', s.summary, 'lifeLimit', s.life_limit) order by -s.rank, s.name), '[]')
                          from ims.task_states(v_asset.id, v_day) s where s.rank > 0),
        'defects', (select coalesce(jsonb_agg(jsonb_build_object('number', d.number, 'state', d.state,
                        'description', d.description, 'foundOn', d.found_on,
                        'limitation', d.limitation, 'deferredUntil', d.deferred_until) order by d.number), '[]')
                      from ims.defects d where d.asset_id = v_asset.id and d.state in ('reported', 'grounded', 'deferred')),
        'battery', ims.battery_state(v_asset.id, v_day),
        'fittedParts', (select coalesce(jsonb_agg(ims.asset_brief(f)), '[]') from ims.fitted_parts(v_asset.id) f),
        'canReportDefect', ims.can(v_user.role, 'defect.report'),
        'canRecordCheck', v_type.category = 'battery' and ims.can(v_user.role, 'usage.record'));
end $$;

-- ------------------------------------------------------------------- check out

create function public.check_out(
    p_command_id uuid, p_project_id uuid, p_asset_ids uuid[] default '{}',
    p_kit_ids uuid[] default '{}', p_crew_ids uuid[] default '{}',
    p_gcp_quantity integer default 0, p_gcp_site_id uuid default null,
    p_deployed_on date default null, p_notes text default '')
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
    v_user ims.users := ims.require('deployment.create');
    v_done jsonb;
    v_project ims.projects;
    v_day date := coalesce(p_deployed_on, ims.today());
    v_notes text := ims.check_text(p_notes, 'Notes', 2000);
    v_check jsonb;
    v_ids uuid[];
    v_id uuid;
    v_deployment uuid := gen_random_uuid();
    v_gcp ims.item_types := ims.gcp_type();
    v_qty integer := coalesce(p_gcp_quantity, 0);
begin
    if v_qty <> 0 and not ims.can(v_user.role, 'stock.move') then
        perform ims.fail('You do not have permission to issue GCP banners.', 'IMS03');
    end if;
    v_done := ims.begin_command(p_command_id, 'deployment.create', v_user.id);
    if v_done is not null then
        return v_done;
    end if;
    select * into v_project from ims.projects p where p.id = p_project_id and p.deleted_at is null for update;
    if not found then
        perform ims.fail('Project not found.', 'IMS02');
    end if;
    if v_project.status not in ('planned', 'active') then
        perform ims.fail(format('Project %s is %s.', v_project.code, v_project.status));
    end if;
    if v_day > ims.today() then
        perform ims.fail('Equipment cannot be deployed with a date in the future.');
    end if;
    if v_qty > 10000 then
        perform ims.fail('That is too many GCP banners for one check-out.');
    end if;
    -- Lock every item (and the banner stock) before checking, so nothing changes under us.
    v_check := ims.readiness(ims.check_ids(p_asset_ids, 'items'), ims.check_ids(p_kit_ids, 'kits', 50),
                             ims.check_ids(p_crew_ids, 'crew members', 50), v_qty, p_gcp_site_id, v_day, p_project_id);
    v_ids := array(select jsonb_array_elements_text(v_check -> 'assetIds')::uuid);
    perform ims.lock_assets(v_ids);
    if v_qty > 0 and v_gcp.id is not null then
        perform 1 from ims.item_types t where t.id = v_gcp.id for update;
    end if;
    v_check := ims.readiness(v_ids, '{}', p_crew_ids, v_qty, p_gcp_site_id, v_day, p_project_id);
    perform ims.fail_if(array(select jsonb_array_elements_text(v_check -> 'blockers')));

    insert into ims.deployments (id, project_id, asset_ids, kit_ids, crew_ids, gcp_quantity, gcp_site_id,
        deployed_on, created_at, created_by, state, notes)
    values (v_deployment, v_project.id, v_ids, coalesce(array(select distinct unnest(p_kit_ids)), '{}'),
        array(select distinct unnest(p_crew_ids)), v_qty, case when v_qty > 0 then p_gcp_site_id end,
        v_day, now(), v_user.id, 'out', v_notes);
    foreach v_id in array v_ids loop
        perform ims.append_status(v_id, null, 'deployed', 'Deployed to ' || v_project.code,
                                  v_project.id, p_command_id, v_user.id);
    end loop;
    if v_qty > 0 then
        if v_gcp.id is null then
            perform ims.fail('The GCP banner item type is missing.', 'IMS02');
        end if;
        perform ims.append_movement(v_gcp.id, p_gcp_site_id, 'issued', v_qty, v_project.id,
                                    'Issued to ' || v_project.code, p_command_id, v_user.id);
    end if;
    if v_project.status = 'planned' then
        update ims.projects set status = 'active', version = version + 1 where id = v_project.id;
    end if;
    perform ims.audit(p_command_id, v_user.id, 'deployment.create', 'deployment', v_deployment::text, null,
        jsonb_build_object('project', v_project.code, 'assets', v_ids, 'crew', p_crew_ids, 'gcp', v_qty));
    return ims.finish_command(p_command_id, v_deployment::text,
        jsonb_build_object('deploymentId', v_deployment, 'warnings', v_check -> 'warnings'));
end $$;

-- ------------------------------------------------------------------- return

-- p_lines: [{"assetId": ..., "condition": "ok" | "limited" | "grounded", "note": ...}]
create function public.return_deployment(
    p_command_id uuid, p_deployment_id uuid, p_expected_version integer, p_lines jsonb,
    p_gcp_returned integer default 0, p_return_site_id uuid default null,
    p_returned_on date default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
    v_user ims.users := ims.require('deployment.return');
    v_done jsonb;
    v_d ims.deployments;
    v_project ims.projects;
    v_day date := coalesce(p_returned_on, ims.today());
    v_returned integer := coalesce(p_gcp_returned, 0);
    v_consumed integer;
    v_line jsonb;
    v_lines jsonb := '[]'::jsonb;
    v_ids uuid[] := array[]::uuid[];
    v_id uuid;
    v_condition text;
    v_note text;
    v_status ims.status_t;
    v_problems text[] := array[]::text[];
    v_gcp ims.item_types := ims.gcp_type();
    v_tag text;
begin
    v_done := ims.begin_command(p_command_id, 'deployment.return', v_user.id);
    if v_done is not null then
        return v_done;
    end if;
    select * into v_d from ims.deployments d where d.id = p_deployment_id for update;
    if not found then
        perform ims.fail('Deployment not found.', 'IMS02');
    end if;
    if v_d.version <> p_expected_version then
        perform ims.fail('This deployment was changed by someone else. Reload and try again.', 'IMS04');
    end if;
    if v_d.gcp_quantity > 0 and not ims.can(v_user.role, 'stock.move') then
        perform ims.fail('You do not have permission to return GCP banners.', 'IMS03');
    end if;
    select * into v_project from ims.projects p where p.id = v_d.project_id;
    if jsonb_typeof(p_lines) is distinct from 'array' or jsonb_array_length(p_lines) > 200 then
        perform ims.fail('The list of returned items is not valid.');
    end if;
    for v_line in select * from jsonb_array_elements(p_lines) loop
        begin
            v_id := (v_line ->> 'assetId')::uuid;
        exception when others then
            perform ims.fail('The list of returned items is not valid.');
        end;
        v_condition := coalesce(v_line ->> 'condition', 'ok');
        v_note := ims.check_text(v_line ->> 'note', 'The defect description', 1000);
        if v_condition not in ('ok', 'limited', 'grounded') then
            perform ims.fail('Choose how each item came back.');
        end if;
        if v_condition <> 'ok' and v_note = '' then
            select a.asset_tag into v_tag from ims.assets a where a.id = v_id;
            v_problems := v_problems || format('%s: describe the defect or damage.', coalesce(v_tag, 'An item'));
        end if;
        v_ids := v_ids || v_id;
        v_lines := v_lines || jsonb_build_object('asset_id', v_id, 'condition', v_condition, 'note', v_note);
    end loop;
    -- the same checks as check_return (src/ims/domain/operations/deployment.py)
    if v_d.state <> 'out' then
        v_problems := v_problems || format('This deployment is %s, not out.', v_d.state);
    end if;
    if cardinality(v_ids) <> (select count(distinct x) from unnest(v_ids) x)
       or not (v_ids @> v_d.asset_ids and v_d.asset_ids @> v_ids) then
        v_problems := v_problems || 'Account for every item that went out, once each.'::text;
    end if;
    v_consumed := v_d.gcp_quantity - v_returned;
    if v_returned < 0 or v_consumed < 0 then
        v_problems := v_problems || format('%s GCP banners went out; you cannot bring back %s.',
                                           v_d.gcp_quantity, v_returned);
    end if;
    if v_day > ims.today() then
        v_problems := v_problems || 'The return date cannot be in the future.'::text;
    end if;
    if v_day < v_d.deployed_on then
        v_problems := v_problems || 'Equipment cannot come back before it went out.'::text;
    end if;
    if v_returned > 0 and p_return_site_id is null then
        v_problems := v_problems || 'Choose the store the GCP banners are returned to.'::text;
    end if;
    perform ims.fail_if(v_problems);

    perform ims.lock_assets(v_ids);
    for v_line in select * from jsonb_array_elements(v_lines) loop
        v_id := (v_line ->> 'asset_id')::uuid;
        v_condition := v_line ->> 'condition';
        v_status := ims.asset_status(v_id);
        -- A return never improves serviceability (return_status_change).
        perform ims.append_status(v_id,
            case v_condition
                when 'limited' then case when v_status.serviceability = 'serviceable' then 'limited' end
                when 'grounded' then case when v_status.serviceability in ('serviceable', 'limited') then 'unserviceable' end
            end,
            case when v_condition = 'grounded' then 'in_maintenance' else 'in_store' end,
            coalesce(nullif(v_line ->> 'note', ''), 'Returned'), v_d.project_id, p_command_id, v_user.id);
        if v_condition <> 'ok' then
            perform ims.add_defect(v_id, v_line ->> 'note', v_day,
                                   case when v_condition = 'grounded' then 'grounded' else 'reported' end, v_user.id);
        end if;
    end loop;
    if v_d.gcp_quantity > 0 then
        if v_returned > 0 then
            perform ims.append_movement(v_gcp.id, p_return_site_id, 'returned', v_returned, v_d.project_id,
                                        'Returned from ' || v_project.code, p_command_id, v_user.id);
        end if;
        if v_consumed > 0 then
            perform ims.append_movement(v_gcp.id, v_d.gcp_site_id, 'consumed', v_consumed, v_d.project_id,
                                        'Used or left on site at ' || v_project.code, p_command_id, v_user.id);
        end if;
    end if;
    update ims.deployments
       set state = 'returned', version = version + 1, returned_on = v_day, returned_by = v_user.id,
           returns = v_lines, gcp_returned = v_returned, gcp_consumed = v_consumed,
           return_site_id = case when v_returned > 0 then p_return_site_id end
     where id = v_d.id;
    perform ims.audit(p_command_id, v_user.id, 'deployment.return', 'deployment', v_d.id::text,
        jsonb_build_object('state', v_d.state), jsonb_build_object('state', 'returned', 'returns', v_lines,
        'gcpReturned', v_returned, 'gcpConsumed', v_consumed));
    return ims.finish_command(p_command_id, v_d.id::text, jsonb_build_object('deploymentId', v_d.id));
end $$;

-- ------------------------------------------------------------------- field logs

create function ims.check_log_dates(p_d ims.deployments, p_day date, p_assets uuid[])
returns text[] language plpgsql stable set search_path = '' as $$
declare
    v text[] := array[]::text[];
begin
    if p_d.state not in ('out', 'returned') then
        v := v || 'Logs can only be added to a deployment that went out.'::text;
    end if;
    if p_day > ims.today() then v := v || 'The date cannot be in the future.'::text; end if;
    if p_day < p_d.deployed_on then v := v || 'The date is before the equipment went out.'::text; end if;
    if p_d.returned_on is not null and p_day > p_d.returned_on then
        v := v || 'The date is after the equipment came back.'::text;
    end if;
    if not (p_d.asset_ids @> p_assets) then
        v := v || 'Only equipment from this deployment can be logged.'::text;
    end if;
    return v;
end $$;

create function ims.type_of(p_asset uuid)
returns ims.item_types language sql stable set search_path = '' as $$
    select t.* from ims.assets a join ims.item_types t on t.id = a.item_type_id where a.id = p_asset
$$;

create function public.log_flight(
    p_command_id uuid, p_deployment_id uuid, p_drone_id uuid, p_pilot_id uuid, p_flown_on date,
    p_hours numeric, p_landings integer default 1, p_cycles integer default 1,
    p_images integer default 0, p_battery_ids uuid[] default '{}', p_media_ids uuid[] default '{}',
    p_ppk_base_id uuid default null, p_notes text default '')
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
    v_user ims.users := ims.require('usage.record');
    v_done jsonb;
    v_d ims.deployments;
    v_pilot ims.users;
    v_batteries uuid[] := ims.check_ids(p_battery_ids, 'batteries', 20);
    v_media uuid[] := ims.check_ids(p_media_ids, 'data cards', 20);
    v_notes text := ims.check_text(p_notes, 'Notes', 2000);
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
    -- the Sortie model's own rules
    if p_flown_on is null then v_problems := v_problems || 'Choose the date of the flight.'::text; end if;
    if p_hours is null or p_hours <= 0 then v_problems := v_problems || 'Enter the flight time.'::text;
    elsif p_hours > 8 then v_problems := v_problems || 'A single flight cannot be longer than 8 hours.'::text;
    elsif p_hours <> round(p_hours, 2) then v_problems := v_problems || 'Flight time can have at most two decimal places of an hour.'::text;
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
            select p_drone_id asset, 'hours' meter, p_hours amount, 1 ord
            union all select p_drone_id, 'landings', p_landings, 2
            union all select p_drone_id, 'cycles', p_cycles, 3
            union all select b, 'cycles', 1, 4 from unnest(v_batteries) b
            union all select f, 'hours', p_hours, 5 from ims.fitted_parts(p_drone_id) f
            union all select f, 'landings', p_landings, 6 from ims.fitted_parts(p_drone_id) f
            union all select p_ppk_base_id, 'hours', p_hours, 7 where p_ppk_base_id is not null) x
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
    insert into ims.sorties (id, project_id, deployment_id, drone_id, pilot_id, flown_on, hours, landings,
        cycles, battery_ids, ppk_base_id, media_ids, notes, recorded_at, recorded_by, usage_entries, images)
    values (v_sortie, v_d.project_id, v_d.id, p_drone_id, p_pilot_id, p_flown_on, p_hours, p_landings,
        p_cycles, v_batteries, p_ppk_base_id, v_media, v_notes, now(), v_user.id, v_entries, p_images);
    -- Anything this flight took past a limit is grounded straight away.
    foreach v_id in array v_used loop
        perform ims.ground_if_needed(v_id, p_command_id, v_user.id);
    end loop;
    perform ims.audit(p_command_id, v_user.id, 'sortie.log', 'sortie', v_sortie::text, null,
        jsonb_build_object('drone', p_drone_id, 'hours', p_hours, 'flownOn', p_flown_on));
    return ims.finish_command(p_command_id, v_sortie::text, jsonb_build_object('sortieId', v_sortie));
end $$;

create function public.log_survey(
    p_command_id uuid, p_deployment_id uuid, p_surveyor_id uuid, p_surveyed_on date,
    p_hours numeric, p_mode text default 'rtk', p_base_id uuid default null,
    p_rover_ids uuid[] default '{}', p_controller_id uuid default null,
    p_battery_ids uuid[] default '{}', p_area_ha numeric default null, p_points integer default 0,
    p_fix_rate numeric default null, p_notes text default '')
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
    v_user ims.users := ims.require('usage.record');
    v_done jsonb;
    v_d ims.deployments;
    v_surveyor ims.users;
    v_rovers uuid[] := ims.check_ids(p_rover_ids, 'rovers', 20);
    v_batteries uuid[] := ims.check_ids(p_battery_ids, 'batteries', 20);
    v_receivers uuid[];
    v_notes text := ims.check_text(p_notes, 'Notes', 2000);
    v_problems text[] := array[]::text[];
    v_plan record;
    v_entries jsonb := '[]'::jsonb;
    v_entry uuid;
    v_session uuid := gen_random_uuid();
    v_used uuid[] := array[]::uuid[];
    v_id uuid;
begin
    v_done := ims.begin_command(p_command_id, 'survey_session.log', v_user.id);
    if v_done is not null then
        return v_done;
    end if;
    select * into v_d from ims.deployments d where d.id = p_deployment_id;
    if not found then
        perform ims.fail('Deployment not found.', 'IMS02');
    end if;
    select * into v_surveyor from ims.users u where u.id = p_surveyor_id;
    if not found then
        perform ims.fail('Person not found.', 'IMS02');
    end if;
    v_receivers := case when p_base_id is null then array[]::uuid[] else array[p_base_id] end || v_rovers;
    -- the SurveySession model's own rules
    if p_surveyed_on is null then v_problems := v_problems || 'Choose the date of the session.'::text; end if;
    if p_mode is null or p_mode not in ('rtk', 'ppk', 'static') then v_problems := v_problems || 'Choose the method: RTK, PPK or static.'::text; end if;
    if p_hours is null or p_hours <= 0 then v_problems := v_problems || 'Enter the hours.'::text;
    elsif p_hours > 24 then v_problems := v_problems || 'A survey session cannot be longer than 24 hours.'::text;
    elsif p_hours <> round(p_hours, 2) then v_problems := v_problems || 'Hours can have at most two decimal places.'::text;
    end if;
    if p_base_id is null and cardinality(v_rovers) = 0 then v_problems := v_problems || 'Choose the base or at least one rover.'::text; end if;
    if cardinality(v_rovers) <> (select count(distinct x) from unnest(v_rovers) x) then v_problems := v_problems || 'Each rover once.'::text; end if;
    if p_base_id is not null and p_base_id = any (v_rovers) then
        v_problems := v_problems || 'One receiver cannot be the base and a rover in the same session.'::text;
    end if;
    if p_area_ha is not null and (p_area_ha < 0 or p_area_ha > 100000 or p_area_ha <> round(p_area_ha, 2)) then
        v_problems := v_problems || 'Area must be between 0 and 100,000 ha, with at most two decimals.'::text;
    end if;
    if coalesce(p_points, -1) not between 0 and 1000000 then v_problems := v_problems || 'Points must be between 0 and 1,000,000.'::text; end if;
    if p_fix_rate is not null and (p_fix_rate < 0 or p_fix_rate > 100 or p_fix_rate <> round(p_fix_rate, 1)) then
        v_problems := v_problems || 'Fix rate must be between 0 and 100%, with at most one decimal.'::text;
    end if;
    perform ims.fail_if(v_problems);
    -- check_session
    v_problems := ims.check_log_dates(v_d, p_surveyed_on, v_receivers || v_batteries
                  || case when p_controller_id is null then array[]::uuid[] else array[p_controller_id] end);
    if not (p_surveyor_id = any (v_d.crew_ids)) then
        v_problems := v_problems || format('%s is not in this deployment''s crew.', v_surveyor.full_name);
    end if;
    if exists (select 1 from unnest(v_receivers) r where (ims.type_of(r)).category is distinct from 'gnss'
               or not ('hours' = any ((ims.type_of(r)).meters))) then
        v_problems := v_problems || 'Base and rovers must be GNSS receivers.'::text;
    end if;
    if p_controller_id is not null and (ims.type_of(p_controller_id)).code is distinct from 'CONTROLLER' then
        v_problems := v_problems || 'Choose a survey controller.'::text;
    end if;
    if exists (select 1 from unnest(v_batteries) b where (ims.type_of(b)).category is distinct from 'battery') then
        v_problems := v_problems || 'Only batteries can be logged as batteries.'::text;
    end if;
    perform ims.fail_if(v_problems);

    -- session_usage
    for v_plan in
        select x.asset, x.meter, x.amount, x.ord from (
            select r asset, 'hours' meter, p_hours amount, 1 ord from unnest(v_receivers) r
            union all select b, 'cycles', 1, 2 from unnest(v_batteries) b) x
        where x.meter = any ((ims.type_of(x.asset)).meters)
        order by x.ord, x.asset
    loop
        if not v_plan.asset = any (v_used) then
            perform ims.lock_assets(array[v_plan.asset]);
            v_used := v_used || v_plan.asset;
        end if;
        v_entry := ims.append_usage(v_plan.asset, v_plan.meter, v_plan.amount, p_surveyed_on, 'sortie',
                                    v_d.project_id, 'Survey session', p_command_id, v_user.id);
        v_entries := v_entries || jsonb_build_array(jsonb_build_array(v_plan.asset, v_entry));
    end loop;
    insert into ims.survey_sessions (id, project_id, deployment_id, surveyor_id, surveyed_on, mode, base_id,
        rover_ids, controller_id, hours, area_ha, points, fix_rate, battery_ids, notes, recorded_at,
        recorded_by, usage_entries)
    values (v_session, v_d.project_id, v_d.id, p_surveyor_id, p_surveyed_on, p_mode, p_base_id, v_rovers,
        p_controller_id, p_hours, p_area_ha, coalesce(p_points, 0), p_fix_rate, v_batteries, v_notes, now(),
        v_user.id, v_entries);
    foreach v_id in array v_used loop
        perform ims.ground_if_needed(v_id, p_command_id, v_user.id);
    end loop;
    perform ims.audit(p_command_id, v_user.id, 'survey_session.log', 'survey_session', v_session::text, null,
        jsonb_build_object('hours', p_hours, 'surveyedOn', p_surveyed_on));
    return ims.finish_command(p_command_id, v_session::text, jsonb_build_object('sessionId', v_session));
end $$;

-- ------------------------------------------------------------------- defects and battery checks

create function public.report_defect(
    p_command_id uuid, p_asset_id uuid, p_description text, p_found_on date default null,
    p_unsafe boolean default false)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
    v_user ims.users := ims.require('defect.report');
    v_done jsonb;
    v_description text := ims.check_text(p_description, 'What is wrong', 2000, true);
    v_day date := coalesce(p_found_on, ims.today());
    v_defect ims.defects;
begin
    v_done := ims.begin_command(p_command_id, 'defect.report', v_user.id);
    if v_done is not null then
        return v_done;
    end if;
    if not exists (select 1 from ims.assets a where a.id = p_asset_id and a.deleted_at is null) then
        perform ims.fail('Asset not found.', 'IMS02');
    end if;
    if v_day > ims.today() then
        perform ims.fail('A defect cannot be found in the future.');
    end if;
    perform ims.lock_assets(array[p_asset_id]);
    v_defect := ims.add_defect(p_asset_id, v_description, v_day,
                               case when p_unsafe then 'grounded' else 'reported' end, v_user.id);
    if p_unsafe and (ims.asset_status(p_asset_id)).serviceability in ('serviceable', 'limited') then
        perform ims.append_status(p_asset_id, 'unserviceable', null,
                                  left(v_defect.number || ': ' || v_description, 1000), null, p_command_id, v_user.id);
    end if;
    perform ims.audit(p_command_id, v_user.id, 'defect.report', 'defect', v_defect.id::text, null,
        jsonb_build_object('number', v_defect.number, 'asset', p_asset_id, 'unsafe', coalesce(p_unsafe, false)));
    return ims.finish_command(p_command_id, v_defect.id::text,
        jsonb_build_object('defectId', v_defect.id, 'number', v_defect.number));
end $$;

create function public.record_battery_check(
    p_command_id uuid, p_asset_id uuid, p_checked_on date default null, p_health_pct integer default null,
    p_resistance_mohm numeric default null, p_imbalance_mv integer default null,
    p_swelling boolean default false, p_damage boolean default false,
    p_charge_state text default 'unknown', p_notes text default '')
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
    v_user ims.users := ims.require('usage.record');
    v_done jsonb;
    v_day date := coalesce(p_checked_on, ims.today());
    v_notes text := ims.check_text(p_notes, 'Notes', 1000);
    v_problems text[] := array[]::text[];
    v_id uuid := gen_random_uuid();
    v_grounded boolean;
begin
    v_done := ims.begin_command(p_command_id, 'battery.check', v_user.id);
    if v_done is not null then
        return v_done;
    end if;
    if (ims.type_of(p_asset_id)).category is distinct from 'battery'
       or not exists (select 1 from ims.assets a where a.id = p_asset_id and a.deleted_at is null) then
        perform ims.fail('That item is not a battery.', 'IMS02');
    end if;
    if v_day > ims.today() then v_problems := v_problems || 'A check cannot be dated in the future.'::text; end if;
    if p_health_pct is not null and p_health_pct not between 0 and 100 then
        v_problems := v_problems || 'Health must be between 0 and 100%.'::text;
    end if;
    if p_resistance_mohm is not null and (p_resistance_mohm < 0 or p_resistance_mohm > 10000
                                          or p_resistance_mohm <> round(p_resistance_mohm, 1)) then
        v_problems := v_problems || 'Resistance must be between 0 and 10,000 mΩ, with at most one decimal.'::text;
    end if;
    if p_imbalance_mv is not null and p_imbalance_mv not between 0 and 5000 then
        v_problems := v_problems || 'Cell imbalance must be between 0 and 5,000 mV.'::text;
    end if;
    if coalesce(p_charge_state, '') not in ('storage', 'full', 'low', 'unknown') then
        v_problems := v_problems || 'Choose the charge it was left at.'::text;
    end if;
    if (coalesce(p_swelling, false) or coalesce(p_damage, false)) and v_notes = '' then
        v_problems := v_problems || 'Describe the swelling or damage.'::text;
    end if;
    perform ims.fail_if(v_problems);
    perform ims.lock_assets(array[p_asset_id]);
    insert into ims.battery_checks (id, asset_id, sequence, checked_on, health_pct, internal_resistance_mohm,
        cell_imbalance_mv, swelling, damage, charge_state, notes, recorded_at, recorded_by, command_id)
    values (v_id, p_asset_id,
        (select coalesce(max(c.sequence), 0) + 1 from ims.battery_checks c where c.asset_id = p_asset_id),
        v_day, p_health_pct, p_resistance_mohm, p_imbalance_mv, coalesce(p_swelling, false),
        coalesce(p_damage, false), p_charge_state, v_notes, now(), v_user.id, p_command_id);
    v_grounded := ims.ground_if_needed(p_asset_id, p_command_id, v_user.id);
    perform ims.audit(p_command_id, v_user.id, 'battery.check', 'battery_check', v_id::text, null,
        jsonb_build_object('asset', p_asset_id, 'health', p_health_pct, 'swelling', p_swelling, 'damage', p_damage));
    return ims.finish_command(p_command_id, v_id::text, jsonb_build_object('checkId', v_id, 'grounded', v_grounded));
end $$;

-- ------------------------------------------------------------------- who may call what

-- Nothing is callable by default; signed-in users may call exactly the API above.
-- (Supabase grants every new function in "public" to anon and authenticated; undo that.)
revoke execute on all functions in schema public from public;
revoke execute on all functions in schema ims from public;
do $$
declare
    r text;
    f text;
    api text[] := array[
        'public.me()', 'public.my_projects()', 'public.project_detail(uuid)',
        'public.checkout_options(uuid)',
        'public.checkout_readiness(uuid, uuid[], uuid[], uuid[], integer, uuid, date)',
        'public.deployment_detail(uuid)', 'public.asset_detail(uuid, text)',
        'public.check_out(uuid, uuid, uuid[], uuid[], uuid[], integer, uuid, date, text)',
        'public.return_deployment(uuid, uuid, integer, jsonb, integer, uuid, date)',
        'public.log_flight(uuid, uuid, uuid, uuid, date, numeric, integer, integer, integer, uuid[], uuid[], uuid, text)',
        'public.log_survey(uuid, uuid, uuid, date, numeric, text, uuid, uuid[], uuid, uuid[], numeric, integer, numeric, text)',
        'public.report_defect(uuid, uuid, text, date, boolean)',
        'public.record_battery_check(uuid, uuid, date, integer, numeric, integer, boolean, boolean, text, text)'];
begin
    foreach r in array array['anon', 'authenticated', 'service_role'] loop
        if exists (select 1 from pg_roles where rolname = r) then
            execute format('revoke execute on all functions in schema public from %I', r);
            execute format('revoke execute on all functions in schema ims from %I', r);
        end if;
    end loop;
    if exists (select 1 from pg_roles where rolname = 'authenticated') then
        foreach f in array api loop
            execute format('grant execute on function %s to authenticated', f);
        end loop;
    end if;
end $$;
alter default privileges in schema public revoke execute on functions from public;
