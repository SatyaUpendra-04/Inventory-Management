-- Desktop logins for administrators (ADR-0013).
--
-- The desktop app is the administrators' office tool. It connects straight to this
-- database and runs its own (tested) Python rules on the ims tables, as it does on its
-- local file. Each administrator gets a personal database login, ims_desk_<username>:
--   * created and removed only by the project owner, with the functions below;
--   * a member of the ims_desktop group, which may read, add and change rows in the ims
--     tables, but never delete them (ledgers and history are append-only);
--   * let in by row level security only while the IMS person with that username is an
--     active administrator. Deactivating them in IMS (or changing their role) locks the
--     login out at once, even before the owner removes it.
-- The phone keeps using only the API functions; nothing here changes what it can do.
--
-- Owner, in the SQL editor:
--     select ims.add_desktop_login('priya', 'a long password');   -- create or reset
--     select * from ims.desktop_logins();                         -- who has one
--     select ims.remove_desktop_login('priya');                   -- take it away

do $$
begin
    if not exists (select 1 from pg_roles where rolname = 'ims_desktop') then
        create role ims_desktop nologin;
    end if;
end $$;

grant usage on schema ims to ims_desktop;
grant select, insert, update on all tables in schema ims to ims_desktop;
revoke insert, update on ims.app_settings from ims_desktop;

-- The IMS person behind the database login this session signed in with (session_user,
-- which a security definer function does not change), if they are an active admin.
create or replace function ims.desktop_admin()
returns boolean language sql stable security definer set search_path = '' as $$
    select exists (
        select 1 from ims.users u
         where 'ims_desk_' || u.username = session_user
           and u.role = 'admin' and u.is_active and u.deleted_at is null)
$$;
revoke all on function ims.desktop_admin() from public;
grant execute on function ims.desktop_admin() to ims_desktop;

-- One policy per table: an active administrator's desktop login may use every row.
do $$
declare
    t record;
begin
    for t in select tablename from pg_tables where schemaname = 'ims' loop
        execute format('drop policy if exists desktop_admin on ims.%I', t.tablename);
        execute format('create policy desktop_admin on ims.%I for all to ims_desktop '
                       'using ((select ims.desktop_admin())) with check ((select ims.desktop_admin()))',
                       t.tablename);
    end loop;
end $$;

-- Gives an administrator a desktop login, or sets a new password on theirs.
create or replace function ims.add_desktop_login(p_username text, p_password text)
returns text language plpgsql security definer set search_path = '' as $$
declare
    v_user ims.users;
    v_role text;
begin
    select * into v_user from ims.users u where u.username = lower(trim(p_username)) and u.deleted_at is null;
    if v_user.id is null then
        perform ims.fail('No IMS person has that username.');
    end if;
    if v_user.role <> 'admin' or not v_user.is_active then
        perform ims.fail('Only active administrators get a desktop login. Pilots and surveyors use the phone app.');
    end if;
    if length(coalesce(p_password, '')) < 12 then
        perform ims.fail('The password must be at least 12 characters.');
    end if;
    v_role := 'ims_desk_' || v_user.username;
    if exists (select 1 from pg_roles where rolname = v_role) then
        execute format('alter role %I with login password %L', v_role, p_password);
    else
        execute format('create role %I with login password %L connection limit 10 in role ims_desktop',
                       v_role, p_password);
    end if;
    return v_role;
end $$;

create or replace function ims.remove_desktop_login(p_username text)
returns text language plpgsql security definer set search_path = '' as $$
declare
    v_role text := 'ims_desk_' || lower(trim(p_username));
begin
    if not exists (select 1 from pg_roles where rolname = v_role) then
        return 'No desktop login for ' || lower(trim(p_username)) || '.';
    end if;
    execute format('drop role %I', v_role);
    return 'Removed ' || v_role || '.';
end $$;

create or replace function ims.desktop_logins()
returns table (login text, username text, full_name text, still_admin boolean)
language sql stable security definer set search_path = '' as $$
    select r.rolname::text, u.username, u.full_name,
           coalesce(u.role = 'admin' and u.is_active and u.deleted_at is null, false)
      from pg_roles r
      join pg_auth_members m on m.member = r.oid
      join pg_roles g on g.oid = m.roleid and g.rolname = 'ims_desktop'
      left join ims.users u on 'ims_desk_' || u.username = r.rolname
     order by r.rolname
$$;

revoke all on function ims.add_desktop_login(text, text), ims.remove_desktop_login(text),
    ims.desktop_logins() from public;
