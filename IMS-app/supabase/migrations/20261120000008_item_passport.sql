-- The item passport (desktop: src/ims/ui/viewmodels/looks.py headline / next_check):
-- one sentence that says whether the item can be used and why not, how far it is
-- toward its next meter-based check, its kit and the deployment it is out on, so the
-- phone can offer the next sensible action (return it, log a flight, check it out ...).
-- Replaces functions only: no data changes.

-- How far the item is toward the check that is closest by its meters, e.g. 46.5 of 50 h
-- (programme.py due_status: interval minus what is left).
create or replace function ims.next_check(p_asset uuid)
returns jsonb language plpgsql stable set search_path = '' as $$
declare
    v_asset ims.assets;
    v_task ims.maintenance_tasks;
    v_last ims.task_completions;
    v_meter text;
    v_interval numeric;
    v_since numeric;
    v_best jsonb;
    v_best_share numeric := -1;
begin
    select * into v_asset from ims.assets a where a.id = p_asset;
    for v_task in select * from ims.maintenance_tasks t
                   where t.item_type_id = v_asset.item_type_id and t.is_active order by t.name loop
        select * into v_last from ims.task_completions c
         where c.asset_id = p_asset and c.task_id = v_task.id
         order by c.done_on desc, c.sequence desc limit 1;
        foreach v_meter in array array['hours', 'cycles', 'landings'] loop
            v_interval := case v_meter when 'hours' then v_task.every_hours
                                       when 'cycles' then v_task.every_cycles else v_task.every_landings end;
            continue when v_interval is null or v_interval <= 0;
            v_since := ims.meter_total(p_asset, v_meter);
            if not v_task.life_limit and v_last.id is not null then
                v_since := v_since - coalesce((v_last.meters ->> v_meter)::numeric, 0);
            end if;
            if v_since / v_interval > v_best_share then
                v_best_share := v_since / v_interval;
                v_best := jsonb_build_object('name', v_task.name, 'used', round(greatest(v_since, 0), 1),
                    'every', v_interval, 'unit', case v_meter when 'hours' then 'h' else v_meter end);
            end if;
        end loop;
        v_last := null;
    end loop;
    return v_best;
end $$;

-- One sentence: can it be used, and if not, why (looks.py headline).
create or replace function ims.asset_headline(p_asset uuid, p_day date)
returns jsonb language plpgsql stable set search_path = '' as $$
declare
    v_status ims.status_t := ims.asset_status(p_asset);
    v_type ims.item_types;
    v_reasons text[] := ims.grounding_reasons(p_asset, p_day);
    v_reason text;
    v_danger text;
    v_warning text;
    v_site text;
    v_project text;
begin
    select t.* into v_type from ims.assets a join ims.item_types t on t.id = a.item_type_id where a.id = p_asset;
    select c.message into v_danger from ims.compliance_problems(p_asset, p_day) c where c.severity = 'danger' limit 1;
    select c.message into v_warning from ims.compliance_problems(p_asset, p_day) c where c.severity <> 'danger' limit 1;
    select s.code into v_site from ims.assets a join ims.sites s on s.id = a.home_site_id where a.id = p_asset;
    if v_status.serviceability = 'retired' then
        return jsonb_build_object('tone', 'neutral', 'text', 'Retired');
    elsif v_status.serviceability = 'unserviceable' then
        v_reason := coalesce(v_reasons[1], (select nullif(e.reason, '') from ims.status_events e
                                             where e.asset_id = p_asset order by e.sequence desc limit 1));
        return jsonb_build_object('tone', 'danger', 'text', 'Grounded' || coalesce(': ' || v_reason, ''));
    elsif cardinality(v_reasons) > 0 then
        return jsonb_build_object('tone', 'danger', 'text', 'Must not be used: ' || v_reasons[1]);
    elsif v_status.custody = 'deployed' then
        select p.code into v_project from ims.status_events e join ims.projects p on p.id = e.project_id
         where e.asset_id = p_asset order by e.sequence desc limit 1;
        return jsonb_build_object('tone', 'info', 'text', 'Out on ' || coalesce(v_project, 'a project'));
    elsif v_status.custody in ('in_maintenance', 'in_transit', 'disposed') then
        return jsonb_build_object('tone', 'warning', 'text', case v_status.custody
            when 'in_maintenance' then 'In maintenance' when 'in_transit' then 'In transit' else 'Disposed' end);
    elsif v_danger is not null then
        return jsonb_build_object('tone', 'danger', 'text', 'Cannot go out: ' || v_danger);
    elsif v_status.serviceability = 'limited' then
        return jsonb_build_object('tone', 'warning', 'text', 'Usable, with a recorded limitation');
    elsif v_warning is not null then
        return jsonb_build_object('tone', 'warning', 'text', v_warning);
    end if;
    return jsonb_build_object('tone', 'success',
        'text', case when v_type.category = 'drone' then 'Ready to fly' else 'Ready to go' end
                || case when v_status.custody = 'reserved' then ' · reserved'
                        when v_site is not null then ' · in ' || v_site else '' end);
end $$;

create or replace function public.asset_detail(p_asset_id uuid default null, p_code text default null)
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
        'tile', ims.tile_of(v_type.category),
        'look', ims.asset_look(v_asset.id, v_day),
        'headline', ims.asset_headline(v_asset.id, v_day),
        'nextCheck', ims.next_check(v_asset.id),
        'kit', (select jsonb_build_object('id', k.id, 'code', k.code, 'name', k.name) from ims.kits k
                 where k.deleted_at is null and v_asset.id = any (k.members) limit 1),
        'deployment', (select jsonb_build_object('id', d.id, 'deployedOn', d.deployed_on,
                                                 'project', (select p.code from ims.projects p where p.id = d.project_id))
                         from ims.deployments d
                        where d.state = 'out' and v_asset.id = any (d.asset_ids)
                        order by d.deployed_on desc limit 1),
        'isDrone', v_type.category = 'drone',
        'canReturn', ims.can(v_user.role, 'deployment.return'),
        'canLog', ims.can(v_user.role, 'usage.record'),
        'canCheckOut', ims.can(v_user.role, 'deployment.create'),
        'canReportDefect', ims.can(v_user.role, 'defect.report'),
        'canRecordCheck', v_type.category = 'battery' and ims.can(v_user.role, 'usage.record'));
end $$;

revoke all on function ims.next_check(uuid), ims.asset_headline(uuid, date) from public;
