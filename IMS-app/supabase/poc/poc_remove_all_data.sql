-- IMS proof of concept: remove ALL IMS data, to start clean before real use.
--
-- WARNING: this deletes every person, site, item of equipment, project, check-out, log,
-- defect and stock movement in IMS: not only the test data. It keeps the reference data
-- (kinds of equipment, kit templates, maintenance programme, battery limits) and the
-- settings. It cannot be undone. The sign-in accounts under Authentication > Users are
-- not touched: delete those there.
--
-- To run it, keep the next line as it is (it is the confirmation) and press Run.
set ims.confirm_remove_all_data = 'yes';

do $$
begin
    if current_setting('ims.confirm_remove_all_data', true) is distinct from 'yes' then
        raise exception 'Not confirmed: nothing was deleted.';
    end if;
    truncate ims.audit_log, ims.command_log, ims.calibration_records, ims.battery_checks, ims.work_orders,
             ims.defects, ims.task_completions, ims.booking_events, ims.reservations, ims.survey_sessions,
             ims.sorties, ims.deployments, ims.projects, ims.reorder_levels, ims.kits, ims.firmware_records,
             ims.asset_documents, ims.configuration_events, ims.stock_movements, ims.usage_entries,
             ims.status_events, ims.assets, ims.sites, ims.users;
    raise notice 'All IMS data removed. Reference data and settings were kept.';
end $$;

reset ims.confirm_remove_all_data;
