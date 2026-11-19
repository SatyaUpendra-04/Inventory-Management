-- IMS on Supabase: the rules.
--
-- Internal functions in the private "ims" schema. They are the PostgreSQL version of the
-- desktop app's Python rules (src/ims/domain and src/ims/application) and must stay in
-- step with them: the message texts are the same, so people see the same words on the
-- phone and on the desktop. Clients cannot call these; the API functions do.
--
-- Every function runs with a fixed, empty search_path and fully qualified names, so no
-- object a user could create can be picked up by mistake.
--
-- Errors use our own codes, which the app turns into plain messages:
--   IMS01 a rule stops it        IMS02 not found        IMS03 not allowed
--   IMS04 someone else changed it meanwhile            IMS05 not signed in

-- ------------------------------------------------------------------- basics

create function ims.fail(p_message text, p_code text default 'IMS01')
returns void language plpgsql set search_path = '' as $$
begin
    raise exception using message = p_message, errcode = p_code;
end $$;

-- Raises one rule error listing every problem (one per line), if there are any.
create function ims.fail_if(p_problems text[])
returns void language plpgsql set search_path = '' as $$
begin
    if coalesce(array_length(p_problems, 1), 0) > 0 then
        perform ims.fail(array_to_string(p_problems, E'\n'));
    end if;
end $$;

-- "Today" where the company works (India by default), not on the server's clock.
create function ims.today()
returns date language sql stable set search_path = '' as $$
    select case
        when s.test_clock and nullif(current_setting('ims.today', true), '') is not null
            then current_setting('ims.today', true)::date
        else (now() at time zone s.time_zone)::date
    end
    from ims.app_settings s
$$;

create function ims.day_text(p_day date, p_with_year boolean default true)
returns text language sql immutable set search_path = '' as $$
    select to_char(p_day, case when p_with_year then 'DD Mon YYYY' else 'DD Mon' end)
$$;

-- 12.50 -> "12.5", 10.00 -> "10" (as Python's Decimal.normalize does).
create function ims.num_text(p numeric)
returns text language sql immutable set search_path = '' as $$
    select trim_scale(p)::text
$$;

-- ------------------------------------------------------------------- who is asking

-- The signed-in person's IMS record: refused if not signed in, unknown or deactivated.
create function ims.actor()
returns ims.users language plpgsql stable security definer set search_path = '' as $$
declare
    v_uid uuid := auth.uid();
    v_user ims.users;
begin
    if v_uid is null then
        perform ims.fail('Please sign in again.', 'IMS05');
    end if;
    select * into v_user from ims.users u where u.auth_user_id = v_uid and u.deleted_at is null;
    if not found then
        perform ims.fail('Your account is not set up in IMS yet. Ask an administrator.', 'IMS03');
    end if;
    if not v_user.is_active then
        perform ims.fail('Your account has been deactivated. Ask an administrator.', 'IMS03');
    end if;
    return v_user;
end $$;

-- The permission matrix (src/ims/domain/identity/roles.py): administrators may do
-- everything; pilots and surveyors (the crew) the field work.
create function ims.can(p_role text, p_permission text)
returns boolean language sql immutable set search_path = '' as $$
    select p_role = 'admin' or (p_role in ('pilot', 'surveyor') and p_permission = any (array[
        'asset.view', 'site.view', 'project.view', 'reservation.create', 'deployment.create',
        'deployment.return', 'usage.record', 'defect.report', 'stock.view', 'stock.move']))
$$;

create function ims.require(p_permission text)
returns ims.users language plpgsql stable security definer set search_path = '' as $$
declare
    v_user ims.users := ims.actor();
begin
    if not ims.can(v_user.role, p_permission) then
        perform ims.fail('You do not have permission to do this.', 'IMS03');
    end if;
    return v_user;
end $$;

-- ------------------------------------------------------------------- commands and audit

-- Starts a command. Returns the earlier result if this command already ran (a retry),
-- or null if the work should be done now. Concurrent retries wait for the first to finish.
create function ims.begin_command(p_command_id uuid, p_action text, p_actor uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
    v_row ims.command_log;
begin
    if p_command_id is null then
        perform ims.fail('The request has no id. Update the app and try again.');
    end if;
    insert into ims.command_log (command_id, action, actor_id)
    values (p_command_id, p_action, p_actor)
    on conflict (command_id) do nothing;
    if found then
        return null;
    end if;
    select * into v_row from ims.command_log c where c.command_id = p_command_id;
    if v_row.actor_id is distinct from p_actor or v_row.action <> p_action then
        perform ims.fail('This request was already used for something else.', 'IMS04');
    end if;
    return coalesce(v_row.result, '{}'::jsonb);
end $$;

create function ims.finish_command(p_command_id uuid, p_result_id text, p_result jsonb)
returns jsonb language sql security definer set search_path = '' as $$
    update ims.command_log
       set result_id = p_result_id, result = p_result, completed_at = now()
     where command_id = p_command_id
    returning result
$$;

create function ims.audit(
    p_command_id uuid, p_actor uuid, p_action text, p_entity text, p_entity_id text,
    p_before jsonb, p_after jsonb)
returns void language sql security definer set search_path = '' as $$
    insert into ims.audit_log (command_id, actor_id, action, entity, entity_id, before_json, after_json)
    values (p_command_id, p_actor, p_action, p_entity, p_entity_id, p_before, p_after)
$$;

-- ------------------------------------------------------------------- equipment status

create type ims.status_t as (serviceability text, custody text, seq integer);

create function ims.asset_status(p_asset uuid)
returns ims.status_t language sql stable set search_path = '' as $$
    select coalesce(
        (select row(e.after_serviceability, e.after_custody, e.sequence)::ims.status_t
           from ims.status_events e where e.asset_id = p_asset
          order by e.sequence desc limit 1),
        row('serviceable', 'in_store', 0)::ims.status_t)
$$;

-- Applies a status change with the same rules as src/ims/domain/assets/status.py.
-- Pass null for the dimension that does not change. Lock the asset row first.
create function ims.append_status(
    p_asset uuid, p_serviceability text, p_custody text, p_reason text, p_project uuid,
    p_command uuid, p_actor uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
    v_now ims.status_t := ims.asset_status(p_asset);
    v_s text := coalesce(p_serviceability, v_now.serviceability);
    v_c text := coalesce(p_custody, v_now.custody);
    v_s_moves boolean := v_s <> v_now.serviceability;
    v_c_moves boolean := v_c <> v_now.custody;
    v_tag text;
begin
    select a.asset_tag into v_tag from ims.assets a where a.id = p_asset;
    if v_s_moves and not (v_s = any (case v_now.serviceability
            when 'serviceable'   then array['limited', 'unserviceable', 'retired']
            when 'limited'       then array['serviceable', 'unserviceable', 'retired']
            when 'unserviceable' then array['serviceable', 'limited', 'retired']
            else array[]::text[] end)) then
        perform ims.fail(format('%s: cannot change serviceability from %s to %s.',
                                v_tag, v_now.serviceability, v_s));
    end if;
    if v_c_moves and not (v_c = any (case v_now.custody
            when 'in_store'       then array['reserved', 'deployed', 'in_maintenance', 'in_transit', 'disposed']
            when 'reserved'       then array['in_store', 'deployed']
            when 'deployed'       then array['in_store', 'in_maintenance']
            when 'in_maintenance' then array['in_store', 'in_transit', 'disposed']
            when 'in_transit'     then array['in_store', 'in_maintenance']
            else array[]::text[] end)) then
        perform ims.fail(format('%s: cannot move an asset from %s to %s.', v_tag, v_now.custody, v_c));
    end if;
    if not v_s_moves and not v_c_moves then
        perform ims.fail(format('%s already has this status.', v_tag));
    end if;
    if v_c = 'deployed' and v_now.custody <> 'deployed' then
        if v_now.serviceability not in ('serviceable', 'limited') or v_s not in ('serviceable', 'limited') then
            perform ims.fail('Grounded or retired equipment cannot be deployed.');
        end if;
        if v_s_moves then
            perform ims.fail('Change serviceability and deploy as separate steps.');
        end if;
        if p_project is null then
            perform ims.fail('Deploying an asset requires a project.');
        end if;
    end if;
    if v_s = 'retired' and v_c not in ('in_store', 'in_maintenance', 'disposed') then
        perform ims.fail('Equipment must be back in store or in maintenance before it is retired.');
    end if;
    if v_now.serviceability = 'retired' and v_c <> 'disposed' then
        perform ims.fail('Retired equipment can only be disposed of.');
    end if;
    if v_c = 'disposed' and v_s <> 'retired' then
        perform ims.fail('Only retired equipment can be disposed of.');
    end if;
    if (p_serviceability in ('limited', 'unserviceable', 'retired') or p_custody = 'disposed')
       and coalesce(trim(p_reason), '') = '' then
        perform ims.fail('A reason is required for this change.');
    end if;
    insert into ims.status_events (id, asset_id, sequence, command_id, recorded_at, recorded_by,
        before_serviceability, before_custody, after_serviceability, after_custody, reason, project_id)
    values (gen_random_uuid(), p_asset, v_now.seq + 1, p_command, now(), p_actor,
        v_now.serviceability, v_now.custody, v_s, v_c, left(coalesce(p_reason, ''), 1000), p_project);
end $$;

-- ------------------------------------------------------------------- usage

create function ims.meter_total(p_asset uuid, p_meter text)
returns numeric language sql stable set search_path = '' as $$
    select coalesce(sum(u.amount), 0) from ims.usage_entries u
     where u.asset_id = p_asset and u.meter = p_meter
$$;

-- Adds usage with the rules of src/ims/domain/usage/ledger.py. Lock the asset row first.
create function ims.append_usage(
    p_asset uuid, p_meter text, p_amount numeric, p_day date, p_source text, p_project uuid,
    p_note text, p_command uuid, p_actor uuid)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
    v_type ims.item_types;
    v_id uuid := gen_random_uuid();
    v_seq integer;
    v_max numeric := case p_meter when 'hours' then 24 else 100 end;
begin
    select t.* into v_type from ims.assets a join ims.item_types t on t.id = a.item_type_id
     where a.id = p_asset;
    if not (p_meter = any (v_type.meters)) then
        perform ims.fail(format('%s does not track %s.', v_type.name, p_meter));
    end if;
    if p_meter <> 'hours' and p_amount <> trunc(p_amount) then
        perform ims.fail(format('%s must be a whole number.', initcap(p_meter)));
    end if;
    if p_meter = 'hours' and p_amount <> round(p_amount, 2) then
        perform ims.fail('Hours can have at most two decimal places.');
    end if;
    if p_source in ('sortie', 'return', 'opening_balance', 'charge') then
        if p_amount <= 0 then
            perform ims.fail('Recorded usage must be greater than zero.');
        end if;
        if p_source <> 'opening_balance' and p_amount > v_max then
            perform ims.fail(format('%s %s in one entry is more than the allowed %s; check the value.',
                                    ims.num_text(p_amount), p_meter, v_max));
        end if;
    end if;
    if p_source = 'sortie' and p_project is null then
        perform ims.fail('A flight or survey must belong to a project.');
    end if;
    select coalesce(max(u.sequence), 0) + 1 into v_seq from ims.usage_entries u where u.asset_id = p_asset;
    insert into ims.usage_entries (id, asset_id, sequence, meter, amount, occurred_on, source,
        recorded_at, recorded_by, command_id, project_id, note)
    values (v_id, p_asset, v_seq, p_meter, p_amount, p_day, p_source, now(), p_actor, p_command,
        p_project, coalesce(p_note, ''));
    return v_id;
end $$;

-- ------------------------------------------------------------------- GCP banner stock

create function ims.gcp_type()
returns ims.item_types language sql stable set search_path = '' as $$
    select t.* from ims.item_types t where t.tracking = 'consumable' and t.is_active
     order by t.code limit 1
$$;

create function ims.store_delta(p_kind text, p_quantity integer)
returns integer language sql immutable set search_path = '' as $$
    select case p_kind when 'received' then p_quantity when 'returned' then p_quantity
                       when 'issued' then -p_quantity when 'written_off' then -p_quantity
                       when 'adjusted' then p_quantity else 0 end
$$;

create function ims.project_delta(p_kind text, p_quantity integer)
returns integer language sql immutable set search_path = '' as $$
    select case p_kind when 'issued' then p_quantity
                       when 'returned' then -p_quantity when 'consumed' then -p_quantity
                       else 0 end
$$;

create function ims.on_hand(p_type uuid, p_site uuid)
returns integer language sql stable set search_path = '' as $$
    select coalesce(sum(ims.store_delta(m.kind, m.quantity)), 0)::integer
      from ims.stock_movements m where m.item_type_id = p_type and m.location_id = p_site
$$;

-- Records a movement (rules of src/ims/domain/stock/ledger.py); locks the item type so
-- two movements can never take the same banners.
create function ims.append_movement(
    p_type uuid, p_site uuid, p_kind text, p_quantity integer, p_project uuid, p_reason text,
    p_command uuid, p_actor uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
    v_type ims.item_types;
    v_seq integer;
    v_store integer;
    v_outstanding integer;
begin
    select * into v_type from ims.item_types t where t.id = p_type for update;
    if p_quantity <= 0 then
        perform ims.fail('Quantity must be greater than zero.');
    end if;
    v_store := ims.on_hand(p_type, p_site);
    if v_store + ims.store_delta(p_kind, p_quantity) < 0 then
        perform ims.fail(format('Only %s %s are in this store.', v_store,
                                v_type.name || case when v_store = 1 then '' else 's' end));
    end if;
    if p_project is not null then
        select coalesce(sum(ims.project_delta(m.kind, m.quantity)), 0) into v_outstanding
          from ims.stock_movements m where m.item_type_id = p_type and m.project_id = p_project;
        if v_outstanding + ims.project_delta(p_kind, p_quantity) < 0 then
            perform ims.fail(format('The project only has %s %s outstanding.', v_outstanding,
                                    v_type.name || case when v_outstanding = 1 then '' else 's' end));
        end if;
    end if;
    select coalesce(max(m.sequence), 0) + 1 into v_seq from ims.stock_movements m where m.item_type_id = p_type;
    insert into ims.stock_movements (id, item_type_id, sequence, location_id, kind, quantity,
        recorded_at, recorded_by, command_id, project_id, reason)
    values (gen_random_uuid(), p_type, v_seq, p_site, p_kind, p_quantity, now(), p_actor, p_command,
        p_project, coalesce(p_reason, ''));
end $$;

-- ------------------------------------------------------------------- airworthiness

-- Parts fitted to an airframe right now.
create function ims.fitted_parts(p_parent uuid)
returns setof uuid language sql stable set search_path = '' as $$
    select c.component_id from (
        select distinct on (e.component_id) e.component_id, e.change, e.parent_id, e.sequence
          from ims.configuration_events e
         where e.component_id in (select x.component_id from ims.configuration_events x where x.parent_id = p_parent)
         order by e.component_id, e.sequence desc) c
     where c.change = 'installed' and c.parent_id = p_parent
     order by c.component_id
$$;

-- Where every active maintenance task stands on one item (src/ims/domain/maintenance/
-- programme.py: due_status), worst first. rank: 0 ok, 1 due soon, 2 due, 3 overdue.
create function ims.task_states(p_asset uuid, p_day date)
returns table (task_id uuid, name text, life_limit boolean, state text, rank integer,
               summary text, due_on date)
language plpgsql stable security definer set search_path = '' as $$
declare
    v_asset ims.assets;
    v_task ims.maintenance_tasks;
    v_last ims.task_completions;
    v_rank integer;
    v_parts text[];
    v_over text[];
    v_past boolean;
    v_left numeric;
    v_since numeric;
    v_interval numeric;
    v_tolerance numeric;
    v_start date;
    v_soon integer;
    v_meter text;
    v_unit text;
begin
    select * into v_asset from ims.assets a where a.id = p_asset;
    if not found then
        return;
    end if;
    for v_task in
        select * from ims.maintenance_tasks t
         where t.item_type_id = v_asset.item_type_id and t.is_active order by t.name
    loop
        select * into v_last from ims.task_completions c
         where c.asset_id = p_asset and c.task_id = v_task.id
         order by c.done_on desc, c.sequence desc limit 1;
        v_rank := 0;
        v_parts := array[]::text[];
        v_over := array[]::text[];
        v_past := false;
        due_on := null;
        foreach v_meter in array array['hours', 'cycles', 'landings'] loop
            v_interval := case v_meter when 'hours' then v_task.every_hours
                                       when 'cycles' then v_task.every_cycles
                                       else v_task.every_landings end;
            continue when v_interval is null;
            v_tolerance := case v_meter when 'hours' then v_task.tolerance_hours
                                        when 'cycles' then v_task.tolerance_cycles
                                        else v_task.tolerance_landings end;
            v_unit := case v_meter when 'hours' then 'h' else v_meter end;
            v_since := ims.meter_total(p_asset, v_meter);
            if not v_task.life_limit and v_last.id is not null then
                v_since := v_since - coalesce((v_last.meters ->> v_meter)::numeric, 0);
            end if;
            v_left := v_interval - v_since;
            if v_left <= 0 then
                v_rank := greatest(v_rank, case when v_task.life_limit or -v_left > v_tolerance then 3 else 2 end);
                v_past := true;
                if v_left < 0 then
                    v_over := v_over || (ims.num_text(abs(v_left)) || ' ' || v_unit);
                end if;
            elsif v_left <= v_interval * 0.1 then
                v_rank := greatest(v_rank, 1);
            end if;
            v_parts := v_parts || (ims.num_text(abs(v_left)) || ' ' || v_unit);
        end loop;
        if v_task.every_days is not null then
            v_start := greatest(v_task.effective_from, coalesce(v_asset.acquired_on, v_task.effective_from));
            due_on := coalesce(v_last.done_on, v_start) + v_task.every_days;
            v_left := due_on - p_day;
            v_soon := greatest(7, v_task.every_days / 10);
            if v_left < 0 then
                v_rank := greatest(v_rank, case when -v_left > v_task.tolerance_days then 3 else 2 end);
                v_past := true;
                v_over := v_over || (abs(v_left)::text || ' days');
            elsif v_left = 0 then
                v_rank := greatest(v_rank, 2);
                v_past := true;
            elsif v_left <= v_soon then
                v_rank := greatest(v_rank, 1);
            end if;
            v_parts := v_parts || (abs(v_left)::text || ' days');
        end if;
        task_id := v_task.id;
        name := v_task.name;
        life_limit := v_task.life_limit;
        rank := v_rank;
        state := (array['ok', 'due_soon', 'due', 'overdue'])[v_rank + 1];
        summary := case
            when v_past and v_task.life_limit then
                case when cardinality(v_over) > 0
                     then 'limit reached (' || array_to_string(v_over, ' and ') || ' over)'
                     else 'limit reached' end
            when v_past then
                case when cardinality(v_over) > 0 then array_to_string(v_over, ' and ') || ' over'
                     else 'due now' end
            else array_to_string(v_parts, ' or ') || ' left'
        end;
        return next;
    end loop;
end $$;

-- A battery's state (src/ims/domain/batteries.py: battery_state), or null for anything
-- that is not a battery.
create function ims.battery_state(p_asset uuid, p_day date)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
    v_type ims.item_types;
    v_policy ims.battery_policies;
    v_last ims.battery_checks;
    v_measured ims.battery_checks;
    v_cycles integer;
    v_health numeric;
    v_is_measured boolean := false;
    v_reasons text[] := array[]::text[];
    v_warnings text[] := array[]::text[];
    v_condition text := 'ok';
    v_last_used date;
    v_idle integer;
    v_stored boolean;
begin
    select t.* into v_type from ims.assets a join ims.item_types t on t.id = a.item_type_id
     where a.id = p_asset;
    if not found or v_type.category <> 'battery' then
        return null;
    end if;
    select * into v_policy from ims.battery_policies p where p.item_type_id = v_type.id;
    v_cycles := trunc(ims.meter_total(p_asset, 'cycles'))::integer;
    select * into v_last from ims.battery_checks c where c.asset_id = p_asset order by c.sequence desc limit 1;
    select * into v_measured from ims.battery_checks c
     where c.asset_id = p_asset and c.health_pct is not null order by c.sequence desc limit 1;
    if v_measured.id is not null then
        v_health := v_measured.health_pct;
        v_is_measured := true;
    elsif v_policy.id is not null then
        v_health := greatest(0, 100 - v_cycles::numeric / v_policy.cycle_limit * 35);
    end if;
    if v_last.id is not null and (v_last.swelling or v_last.damage) then
        v_reasons := v_reasons || format('%s found at the check on %s: retire it safely',
            case when v_last.swelling then 'swelling' else 'damage' end, ims.day_text(v_last.checked_on));
        v_condition := 'unsafe';
    end if;
    if v_policy.id is not null then
        if v_cycles >= v_policy.cycle_limit then
            v_reasons := v_reasons || format('cycle limit reached (%s of %s)', v_cycles, v_policy.cycle_limit);
        elsif v_cycles >= v_policy.cycle_limit * 0.9 then
            v_warnings := v_warnings || format('%s cycles left before retirement', v_policy.cycle_limit - v_cycles);
        end if;
        if v_is_measured and v_health < v_policy.health_floor then
            v_reasons := v_reasons || format('health %s%% is below the %s%% limit',
                                             ims.num_text(v_health), v_policy.health_floor);
        end if;
    end if;
    if cardinality(v_reasons) > 0 and v_condition <> 'unsafe' then
        v_condition := 'retire';
    elsif cardinality(v_warnings) > 0 and v_condition = 'ok' then
        v_condition := 'near_limit';
    end if;
    select max(u.occurred_on) into v_last_used from ims.usage_entries u
     where u.asset_id = p_asset and u.source in ('sortie', 'charge') and u.amount > 0;
    v_idle := p_day - greatest(v_last_used, v_last.checked_on);   -- null when never used or checked
    v_stored := v_last.id is not null and v_last.charge_state = 'storage'
                and (v_last_used is null or v_last.checked_on >= v_last_used);
    if v_policy.id is not null and v_idle is not null and v_idle >= v_policy.idle_days and not v_stored then
        v_warnings := v_warnings || format('idle %s days: put it at storage charge', v_idle);
        if v_condition = 'ok' then
            v_condition := 'storage_due';
        end if;
    end if;
    return jsonb_build_object(
        'cycles', v_cycles, 'cycleLimit', v_policy.cycle_limit,
        'health', case when v_health is null then null else round(v_health) end,
        'healthMeasured', v_is_measured, 'condition', v_condition,
        'reasons', to_jsonb(v_reasons), 'warnings', to_jsonb(v_warnings), 'idleDays', v_idle,
        'lastCheck', case when v_last.id is null then null else v_last.checked_on end);
end $$;

-- Why this item must not fly or go out (src/ims/application/airworthiness.py).
create function ims.grounding_reasons(p_asset uuid, p_day date)
returns text[] language plpgsql stable security definer set search_path = '' as $$
declare
    v_reasons text[];
    v_battery jsonb := ims.battery_state(p_asset, p_day);
    v_cal ims.calibration_records;
    v_defect ims.defects;
begin
    select coalesce(array_agg(format('%s %s (%s)', s.name,
                    case when s.life_limit then 'life limit reached' else 'overdue' end, s.summary)
                    order by -s.rank, s.name), array[]::text[])
      into v_reasons
      from ims.task_states(p_asset, p_day) s where s.state = 'overdue';
    if v_battery is not null then
        v_reasons := v_reasons || array(select 'Battery ' || r from jsonb_array_elements_text(v_battery -> 'reasons') r);
    end if;
    select * into v_cal from ims.calibration_records c where c.asset_id = p_asset
     order by c.done_on desc, c.sequence desc limit 1;
    if v_cal.id is not null and v_cal.result = 'fail' then
        v_reasons := v_reasons || format('Calibration: last %s on %s failed: %s',
                                         v_cal.kind, ims.day_text(v_cal.done_on), v_cal.notes);
    end if;
    for v_defect in select * from ims.defects d where d.asset_id = p_asset order by d.number loop
        if v_defect.state = 'grounded' then
            v_reasons := v_reasons || format('%s grounds it: %s', v_defect.number, v_defect.description);
        elsif v_defect.state = 'deferred' and v_defect.deferred_until is not null
              and p_day > v_defect.deferred_until then
            v_reasons := v_reasons || format('%s was deferred until %s and is not fixed',
                                             v_defect.number, ims.day_text(v_defect.deferred_until, false));
        end if;
    end loop;
    return v_reasons;
end $$;

-- Grounds a usable item that something grounds; true if it did.
create function ims.ground_if_needed(p_asset uuid, p_command uuid, p_actor uuid)
returns boolean language plpgsql security definer set search_path = '' as $$
declare
    v_reasons text[] := ims.grounding_reasons(p_asset, ims.today());
begin
    if cardinality(v_reasons) = 0
       or (ims.asset_status(p_asset)).serviceability not in ('serviceable', 'limited') then
        return false;
    end if;
    perform ims.append_status(p_asset, 'unserviceable', null,
                              left('Grounded automatically: ' || v_reasons[1], 1000), null, p_command, p_actor);
    return true;
end $$;

-- Documents an item needs before it can go out (src/ims/domain/assets/documents.py).
create function ims.compliance_problems(p_asset uuid, p_day date)
returns table (severity text, message text)
language plpgsql stable security definer set search_path = '' as $$
declare
    v_type ims.item_types;
    v_kind text;
    v_doc ims.asset_documents;
    v_label text;
begin
    select t.* into v_type from ims.assets a join ims.item_types t on t.id = a.item_type_id where a.id = p_asset;
    foreach v_kind in array
        (case when v_type.category = 'drone' then array['uin', 'insurance'] else array[]::text[] end)
        || (case when v_type.tracks_calibration then array['calibration'] else array[]::text[] end)
    loop
        v_label := case v_kind when 'uin' then 'UIN (Digital Sky)' when 'insurance' then 'Third-party insurance'
                               else 'Calibration certificate' end;
        select * into v_doc from ims.asset_documents d
         where d.asset_id = p_asset and d.kind = v_kind and d.deleted_at is null
         order by coalesce(d.valid_until, 'infinity'::date) desc limit 1;
        if v_doc.id is null then
            severity := 'danger'; message := v_label || ' missing'; return next;
        elsif v_doc.valid_until is not null and v_doc.valid_until < p_day then
            severity := 'danger'; message := v_label || ' expired ' || ims.day_text(v_doc.valid_until); return next;
        elsif v_doc.valid_until is not null and v_doc.valid_until - p_day <= 30 then
            severity := 'warning'; message := v_label || ' expires ' || ims.day_text(v_doc.valid_until); return next;
        end if;
        v_doc := null;
    end loop;
end $$;

-- e.g. "PRJ-JSP-2612, 10 – 14 Dec" (src/ims/domain/operations/reservation.py).
create function ims.booking_label(p_code text, p_from date, p_to date)
returns text language sql immutable set search_path = '' as $$
    select p_code || ', ' || case
        when p_from = p_to then to_char(p_from, 'DD Mon')
        when date_trunc('month', p_from) = date_trunc('month', p_to)
            then to_char(p_from, 'DD') || ' ' || chr(8211) || ' ' || to_char(p_to, 'DD Mon')
        else to_char(p_from, 'DD Mon') || ' ' || chr(8211) || ' ' || to_char(p_to, 'DD Mon') end
$$;

-- Other projects' bookings of this item on that day (they block a check-out).
create function ims.booked_elsewhere(p_asset uuid, p_day date, p_project uuid)
returns setof text language sql stable security definer set search_path = '' as $$
    select ims.booking_label(coalesce(p.code, 'another project'), b.starts_on, b.ends_on)
      from (select distinct on (e.reservation_id) e.reservation_id, e.change, e.project_id, e.starts_on, e.ends_on
              from ims.booking_events e where e.asset_id = p_asset
             order by e.reservation_id, e.sequence desc) b
      left join ims.projects p on p.id = b.project_id
     where b.change = 'booked' and b.project_id is distinct from p_project
       and p_day between b.starts_on and b.ends_on
     order by b.starts_on
$$;

create function ims.licence_valid(p_user ims.users, p_day date)
returns boolean language sql immutable set search_path = '' as $$
    select p_user.licence_number is not null and p_user.licence_expires_on is not null
           and p_day <= p_user.licence_expires_on
$$;

-- ------------------------------------------------------------------- check-out readiness

-- Everything that would stop a check-out, and things worth a second look
-- (src/ims/domain/operations/deployment.py: check_readiness, plus the application checks).
-- Returns {"blockers": [...], "warnings": [...], "assetIds": [...], "gcpAvailable": n}.
create function ims.readiness(
    p_asset_ids uuid[], p_kit_ids uuid[], p_crew_ids uuid[], p_gcp_quantity integer,
    p_gcp_site uuid, p_day date, p_project uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
    v_blockers text[] := array[]::text[];
    v_warnings text[] := array[]::text[];
    v_ids uuid[] := array[]::uuid[];
    v_incomplete text[] := array[]::text[];
    v_seen_kits uuid[] := array[]::uuid[];
    v_kit ims.kits;
    v_kit_id uuid;
    v_id uuid;
    v_asset ims.assets;
    v_type ims.item_types;
    v_status ims.status_t;
    v_name text;
    v_problem record;
    v_part uuid;
    v_part_asset ims.assets;
    v_part_type ims.item_types;
    v_reasons text[];
    v_reason text;
    v_user ims.users;
    v_flying boolean := false;
    v_licensed integer := 0;
    v_gcp ims.item_types := ims.gcp_type();
    v_available integer := 0;
    v_missing boolean;
begin
    -- kits first (everything in a kit goes), then the extra items, each once
    foreach v_kit_id in array coalesce(p_kit_ids, array[]::uuid[]) loop
        continue when v_kit_id = any (v_seen_kits);   -- a kit chosen twice counts once
        v_seen_kits := v_seen_kits || v_kit_id;
        select * into v_kit from ims.kits k where k.id = v_kit_id and k.deleted_at is null;
        if not found then
            perform ims.fail('Kit not found.', 'IMS02');
        end if;
        foreach v_id in array v_kit.members loop
            if not v_id = any (v_ids) then v_ids := v_ids || v_id; end if;
        end loop;
        if v_kit.template_id is not null then
            select exists (
                select 1 from ims.kit_templates tpl, jsonb_array_elements(tpl.lines) l
                 where tpl.id = v_kit.template_id
                   and (select count(*) from ims.assets a
                         where a.id = any (v_kit.members) and a.item_type_id = (l ->> 'item_type_id')::uuid)
                       < (l ->> 'quantity')::integer)
              into v_missing;
            if v_missing then v_incomplete := v_incomplete || v_kit.code; end if;
        end if;
    end loop;
    foreach v_id in array coalesce(p_asset_ids, array[]::uuid[]) loop
        if not v_id = any (v_ids) then v_ids := v_ids || v_id; end if;
    end loop;

    if cardinality(v_ids) = 0 then
        v_blockers := v_blockers || 'Choose the equipment to take.'::text;
    end if;
    foreach v_id in array v_ids loop
        select * into v_asset from ims.assets a where a.id = v_id and a.deleted_at is null;
        if not found then
            perform ims.fail('Asset not found.', 'IMS02');
        end if;
        select * into v_type from ims.item_types t where t.id = v_asset.item_type_id;
        v_status := ims.asset_status(v_id);
        v_name := format('%s (%s)', v_asset.asset_tag, v_type.name);
        if v_type.category = 'drone' then v_flying := true; end if;
        if v_status.serviceability = 'unserviceable' then
            v_blockers := v_blockers || format('%s is grounded.', v_name);
        elsif v_status.serviceability = 'retired' then
            v_blockers := v_blockers || format('%s is retired.', v_name);
        elsif v_status.serviceability = 'limited' then
            v_warnings := v_warnings || format('%s has a recorded limitation.', v_name);
        end if;
        if v_status.custody not in ('in_store', 'reserved') then
            v_blockers := v_blockers || format('%s %s.', v_name, case v_status.custody
                when 'deployed' then 'is already deployed' when 'in_maintenance' then 'is in maintenance'
                when 'in_transit' then 'is in transit' else 'has been disposed of' end);
        end if;
        for v_problem in select * from ims.compliance_problems(v_id, p_day) loop
            if v_problem.severity = 'danger' then
                v_blockers := v_blockers || format('%s: %s', v_asset.asset_tag, v_problem.message);
            else
                v_warnings := v_warnings || format('%s: %s', v_asset.asset_tag, v_problem.message);
            end if;
        end loop;
        for v_part in select * from ims.fitted_parts(v_id) loop
            select * into v_part_asset from ims.assets a where a.id = v_part;
            select * into v_part_type from ims.item_types t where t.id = v_part_asset.item_type_id;
            v_name := format('fitted %s %s', lower(v_part_type.name), v_part_asset.asset_tag);
            v_reasons := ims.grounding_reasons(v_part, p_day);
            if (ims.asset_status(v_part)).serviceability not in ('serviceable', 'limited') then
                v_blockers := v_blockers || format('%s: %s is grounded%s', v_asset.asset_tag, v_name,
                    case when cardinality(v_reasons) > 0 then ' (' || v_reasons[1] || ')' else '' end);
            else
                foreach v_reason in array v_reasons loop
                    v_blockers := v_blockers || format('%s: %s: %s', v_asset.asset_tag, v_name, v_reason);
                end loop;
            end if;
        end loop;
        foreach v_reason in array ims.grounding_reasons(v_id, p_day) loop
            v_blockers := v_blockers || format('%s: maintenance overdue (%s).', v_asset.asset_tag, v_reason);
        end loop;
        for v_reason in select * from ims.booked_elsewhere(v_id, p_day, p_project) loop
            v_blockers := v_blockers || format('%s is booked for %s.', v_asset.asset_tag, v_reason);
        end loop;
    end loop;

    if cardinality(coalesce(p_crew_ids, array[]::uuid[])) = 0 then
        v_blockers := v_blockers || 'Choose the crew.'::text;
    end if;
    foreach v_id in array coalesce(p_crew_ids, array[]::uuid[]) loop
        select * into v_user from ims.users u where u.id = v_id;
        if not found then
            perform ims.fail('Person not found.', 'IMS02');
        end if;
        if not v_user.is_active or v_user.deleted_at is not null then
            v_blockers := v_blockers || format('%s is not an active user.', v_user.full_name);
        elsif ims.licence_valid(v_user, p_day) then
            v_licensed := v_licensed + 1;
        end if;
        if v_user.role = 'pilot' and not ims.licence_valid(v_user, p_day) then
            v_blockers := v_blockers || format('%s''s DGCA pilot certificate has expired.', v_user.full_name);
        elsif ims.licence_valid(v_user, p_day) and v_user.licence_expires_on - p_day <= 60 then
            v_warnings := v_warnings || format('%s''s DGCA pilot certificate expires on %s.',
                                               v_user.full_name, ims.day_text(v_user.licence_expires_on));
        end if;
    end loop;
    if v_flying and v_licensed = 0 then
        v_blockers := v_blockers || 'A drone is going out, so the crew needs a pilot with a valid DGCA certificate.'::text;
    end if;
    foreach v_reason in array v_incomplete loop
        v_warnings := v_warnings || format('%s is incomplete.', v_reason);
    end loop;
    if v_gcp.id is not null and p_gcp_site is not null then
        v_available := ims.on_hand(v_gcp.id, p_gcp_site);
    end if;
    if coalesce(p_gcp_quantity, 0) > v_available then
        v_blockers := v_blockers || format('Only %s GCP banners are in that store; %s requested.',
                                           v_available, p_gcp_quantity);
    end if;
    if coalesce(p_gcp_quantity, 0) > 0 and p_gcp_site is null then
        v_blockers := v_blockers || 'Choose the store the GCP banners come from.'::text;
    end if;
    if coalesce(p_gcp_quantity, 0) < 0 then
        v_blockers := v_blockers || 'The number of GCP banners cannot be negative.'::text;
    end if;
    return jsonb_build_object('blockers', to_jsonb(v_blockers), 'warnings', to_jsonb(v_warnings),
                              'assetIds', to_jsonb(v_ids), 'gcpAvailable', v_available,
                              'ready', cardinality(v_blockers) = 0);
end $$;

-- ------------------------------------------------------------------- defects

-- A new defect with the next DEF number (src/ims/application/airworthiness.py: add_defect).
create function ims.add_defect(p_asset uuid, p_description text, p_found_on date, p_state text,
                               p_actor uuid)
returns ims.defects language plpgsql security definer set search_path = '' as $$
declare
    v_defect ims.defects;
    v_next integer;
begin
    perform pg_advisory_xact_lock(hashtext('ims.defect-number'));   -- numbers never clash
    select coalesce(max(substr(d.number, 5)::integer), 0) + 1 into v_next
      from ims.defects d where d.number ~ '^DEF-[0-9]+$';
    insert into ims.defects (id, number, asset_id, description, reported_by, reported_at, found_on,
        state, assessed_by, assessed_at)
    values (gen_random_uuid(), 'DEF-' || lpad(v_next::text, 4, '0'), p_asset, p_description, p_actor,
        now(), p_found_on, p_state,
        case when p_state = 'grounded' then p_actor end, case when p_state = 'grounded' then now() end)
    returning * into v_defect;
    return v_defect;
end $$;

-- Lock helpers: rows are always locked in id order, so two requests can never deadlock.
create function ims.lock_assets(p_ids uuid[])
returns void language sql security definer set search_path = '' as $$
    select 1 from ims.assets a where a.id = any (p_ids) order by a.id for update
$$;

do $$ begin
    execute 'revoke all on all functions in schema ims from public';
end $$;
