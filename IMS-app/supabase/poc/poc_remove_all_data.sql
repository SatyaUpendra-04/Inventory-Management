-- IMS: remove ALL IMS data, to start clean (before a demo, or before real use).
--
-- WARNING: this deletes every person, site, item of equipment, project, check-out, log,
-- defect, stock movement, picture and certificate in IMS: not only test data. It also
-- removes the sign-in accounts of those people (Authentication > Users entries linked to
-- an IMS person; other accounts are left alone) and every desktop login (ims_desk_...).
-- It keeps the reference data (kinds of equipment, kit templates, maintenance programme,
-- battery limits) and the settings. It cannot be undone: make a backup first
-- (desktop: Settings > Data > Back up now).
--
-- To run it, keep the next line as it is (it is the confirmation) and press Run.
set ims.confirm_remove_all_data = 'yes';

do $$
declare
    v_login text;
    v_sign_ins integer := 0;
    v_logins integer := 0;
begin
    if current_setting('ims.confirm_remove_all_data', true) is distinct from 'yes' then
        raise exception 'Not confirmed: nothing was deleted.';
    end if;
    -- the phone sign-ins of IMS people (their identities go with them)
    if to_regclass('auth.users') is not null then
        delete from auth.users a where a.id in (select u.auth_user_id from ims.users u where u.auth_user_id is not null);
        get diagnostics v_sign_ins = row_count;
    end if;
    -- every desktop login (members of ims_desktop)
    if exists (select 1 from pg_roles where rolname = 'ims_desktop') then
        for v_login in select r.rolname from pg_roles r join pg_auth_members m on m.member = r.oid
                        join pg_roles g on g.oid = m.roleid and g.rolname = 'ims_desktop' loop
            execute format('drop role %I', v_login);
            v_logins := v_logins + 1;
        end loop;
    end if;
    if to_regclass('ims.files') is not null then
        truncate ims.files;
    end if;
    truncate ims.audit_log, ims.command_log, ims.calibration_records, ims.battery_checks, ims.work_orders,
             ims.defects, ims.task_completions, ims.booking_events, ims.reservations, ims.survey_sessions,
             ims.sorties, ims.deployments, ims.projects, ims.reorder_levels, ims.kits, ims.firmware_records,
             ims.asset_documents, ims.configuration_events, ims.stock_movements, ims.usage_entries,
             ims.status_events, ims.assets, ims.sites, ims.users;
    raise notice 'All IMS data removed (and % sign-in accounts, % desktop logins). Reference data and settings were kept.',
        v_sign_ins, v_logins;
end $$;

reset ims.confirm_remove_all_data;
