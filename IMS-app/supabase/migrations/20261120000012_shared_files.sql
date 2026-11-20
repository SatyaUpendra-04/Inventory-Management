-- Shared files: profile pictures, pilot licence copies and calibration certificates.
--
-- They used to stay on the PC where they were added, so other administrators and the
-- phone could not see them. Now they live in this table, named by their content (the
-- SHA-256 of the bytes plus the kind, as the desktop names them), so the same file is
-- stored once and a retried upload changes nothing. Files are small (pictures at most
-- 5 MB, documents 10 MB), so keeping them in the database is simple and means backups,
-- restores and the admin-only access rules cover them too.
--
-- The desktop (an administrator's login) may read and add files; nobody may change or
-- delete one (a new version is a new file). The phone reads one through public.file_data.

create table if not exists ims.files (
    ref         text primary key check (ref ~ '^[0-9a-f]{64}\.(png|jpeg|pdf)$'),
    kind        text not null check (kind in ('png', 'jpeg', 'pdf')),
    size        integer not null check (size between 1 and 10485760),
    content     bytea not null,
    created_at  timestamptz not null default now(),
    created_by  uuid
);
alter table ims.files enable row level security;
revoke all on ims.files from public;
grant select, insert on ims.files to ims_desktop;
drop policy if exists desktop_admin on ims.files;
create policy desktop_admin on ims.files for all to ims_desktop
    using ((select ims.desktop_admin())) with check ((select ims.desktop_admin()));

-- For the phone: one file as base64 with its content type (signed-in IMS people only).
create or replace function public.file_data(p_ref text)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
    v_user ims.users := ims.require('asset.view');
    v_file ims.files;
begin
    select * into v_file from ims.files f where f.ref = p_ref;
    if v_file.ref is null then
        perform ims.fail('That file is not on the shared database yet.', 'IMS02');
    end if;
    return jsonb_build_object(
        'ref', v_file.ref,
        'contentType', case v_file.kind when 'png' then 'image/png' when 'jpeg' then 'image/jpeg'
                                        else 'application/pdf' end,
        'size', v_file.size,
        'base64', encode(v_file.content, 'base64'));
end $$;

revoke all on function public.file_data(text) from public;
do $$
begin
    if exists (select 1 from pg_roles where rolname = 'anon') then
        execute 'revoke execute on function public.file_data(text) from anon';
    end if;
    if exists (select 1 from pg_roles where rolname = 'authenticated') then
        execute 'grant execute on function public.file_data(text) to authenticated';
    end if;
end $$;
