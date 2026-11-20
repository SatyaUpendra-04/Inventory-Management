-- The check-out cart and the shared item look (desktop: src/ims/ui/viewmodels/looks.py
-- and cart.py). Every item carries the same tone, one-line note and category tile as on
-- the desktop; kits come as cards with a packing count. Replaces functions only: no data
-- or table changes, so it is safe to run on a project that already has data.

-- (tone, note) for one item, as src/ims/ui/viewmodels/looks.py item_look: the one thing
-- worth knowing at a glance.
create or replace function ims.asset_look(p_asset uuid, p_day date)
returns jsonb language plpgsql stable set search_path = '' as $$
declare
    v_status ims.status_t := ims.asset_status(p_asset);
    v_type ims.item_types;
    v_danger text;
    v_warning text;
begin
    select t.* into v_type from ims.assets a join ims.item_types t on t.id = a.item_type_id where a.id = p_asset;
    select c.message into v_danger from ims.compliance_problems(p_asset, p_day) c where c.severity = 'danger' limit 1;
    select c.message into v_warning from ims.compliance_problems(p_asset, p_day) c where c.severity <> 'danger' limit 1;
    if v_status.serviceability = 'retired' then
        return jsonb_build_object('tone', 'neutral', 'note', 'Retired');
    elsif v_status.serviceability = 'unserviceable' then
        return jsonb_build_object('tone', 'danger', 'note', 'Grounded');
    elsif v_danger is not null then
        return jsonb_build_object('tone', 'danger', 'note', v_danger);
    elsif v_status.custody not in ('in_store', 'reserved') then
        return jsonb_build_object('tone', 'warning', 'note', case v_status.custody
            when 'deployed' then 'Deployed' when 'in_maintenance' then 'In maintenance'
            when 'in_transit' then 'In transit' else 'Disposed' end);
    elsif v_status.serviceability = 'limited' then
        return jsonb_build_object('tone', 'warning', 'note', 'Has a recorded limitation');
    elsif v_warning is not null then
        return jsonb_build_object('tone', 'warning', 'note', v_warning);
    elsif v_type.category = 'battery' and 'cycles' = any (v_type.meters) then
        return jsonb_build_object('tone', 'success',
            'note', ims.num_text(round(ims.meter_total(p_asset, 'cycles'), 1)) || ' cycles');
    elsif 'hours' = any (v_type.meters) then
        return jsonb_build_object('tone', 'success',
            'note', ims.num_text(round(ims.meter_total(p_asset, 'hours'), 1)) || ' h');
    end if;
    return jsonb_build_object('tone', 'success', 'note', 'Ready');
end $$;

-- The category tile an item sits under in the shop (cart.py tile_of).
create or replace function ims.tile_of(p_category text)
returns text language sql immutable set search_path = '' as $$
    select case p_category when 'drone' then 'drone' when 'battery' then 'battery'
                           when 'gnss' then 'gnss' else 'field' end
$$;

-- An item as every list shows it: what it is, its status, and its look.
create or replace function ims.asset_brief(p_asset uuid)
returns jsonb language sql stable set search_path = '' as $$
    select jsonb_build_object('id', a.id, 'tag', a.asset_tag, 'type', t.name, 'typeCode', t.code,
        'typeId', t.id, 'category', t.category, 'tile', ims.tile_of(t.category),
        'meters', to_jsonb(t.meters), 'serial', a.serial_number,
        'make', a.make, 'model', a.model, 'isComponent', t.is_component,
        'serviceability', (ims.asset_status(a.id)).serviceability,
        'custody', (ims.asset_status(a.id)).custody,
        'kitId', k.id, 'kitCode', k.code)
        || ims.asset_look(a.id, ims.today())
      from ims.assets a join ims.item_types t on t.id = a.item_type_id
      left join ims.kits k on k.deleted_at is null and a.id = any (k.members)
     where a.id = p_asset
$$;

-- A kit as a card in the shop (cart.py kit_card): packing count, its worst problem.
create or replace function ims.kit_card(p_kit uuid)
returns jsonb language plpgsql stable set search_path = '' as $$
declare
    v_kit ims.kits;
    v_lines jsonb;
    v_packed integer := 0;
    v_wanted integer := 0;
    v_problems integer;
    v_out integer;
    v_drone boolean;
    v_tags text[];
    v_tone text;
    v_note text;
begin
    select * into v_kit from ims.kits k where k.id = p_kit;
    v_lines := coalesce((select tpl.lines from ims.kit_templates tpl where tpl.id = v_kit.template_id), '[]');
    -- template lines: count up to what they ask for; anything else counts as itself
    select coalesce(sum(least(have.n, (l ->> 'quantity')::integer)), 0), coalesce(sum((l ->> 'quantity')::integer), 0)
      into v_packed, v_wanted
      from jsonb_array_elements(v_lines) l
      cross join lateral (select count(*)::integer n from ims.assets a
                           where a.id = any (v_kit.members) and a.item_type_id = (l ->> 'item_type_id')::uuid) have;
    select v_packed + count(*), v_wanted + count(*) into v_packed, v_wanted
      from ims.assets a
     where a.id = any (v_kit.members)
       and a.item_type_id not in (select (l ->> 'item_type_id')::uuid from jsonb_array_elements(v_lines) l);
    select count(*) filter (where ims.asset_look(a.id, ims.today()) ->> 'tone' = 'danger'),
           count(*) filter (where (ims.asset_status(a.id)).custody not in ('in_store', 'reserved')),
           bool_or(t.category = 'drone'),
           array_agg(a.asset_tag order by a.asset_tag)
      into v_problems, v_out, v_drone, v_tags
      from ims.assets a join ims.item_types t on t.id = a.item_type_id
     where a.id = any (v_kit.members);
    if v_out > 0 then
        v_tone := 'warning'; v_note := v_out || ' item' || case when v_out = 1 then '' else 's' end || ' not in store';
    elsif v_problems > 0 then
        v_tone := 'danger'; v_note := v_problems || ' problem' || case when v_problems = 1 then '' else 's' end;
    elsif v_wanted > 0 and v_packed < v_wanted then
        v_tone := 'warning'; v_note := 'Packed ' || v_packed || ' of ' || v_wanted;
    else
        v_tone := 'success'; v_note := 'Ready';
    end if;
    return jsonb_build_object(
        'id', v_kit.id, 'code', v_kit.code, 'name', v_kit.name,
        'icon', case when v_drone then 'drone' when v_tags is not null then 'satellite' else 'layers' end,
        'tone', v_tone, 'note', v_note, 'packed', v_packed, 'wanted', v_wanted,
        'memberIds', to_jsonb(v_kit.members),
        'members', coalesce(to_jsonb(v_tags), '[]'::jsonb),
        'summary', coalesce(array_to_string(v_tags[1:4], ', ')
                   || case when cardinality(v_tags) > 4 then ' +' || (cardinality(v_tags) - 4) else '' end, ''));
end $$;

create or replace function public.checkout_options(p_project_id uuid)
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
        'kits', coalesce((select jsonb_agg(ims.kit_card(k.id) order by k.code)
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

revoke all on function ims.asset_look(uuid, date), ims.tile_of(text), ims.kit_card(uuid) from public;
