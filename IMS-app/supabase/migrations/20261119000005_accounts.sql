-- IMS on Supabase: linking sign-in accounts to IMS people.
--
-- A person can use the phone app only when their Supabase Auth account (created by an
-- administrator's invite, never by public sign-up) is linked to their IMS record. This is
-- an administrator's tool, run in the Supabase SQL editor as the database owner; no app
-- can call it.
--
--   select * from ims.link_accounts();          -- link everyone whose email matches
--   select * from ims.link_accounts('ravi@company.com');   -- just one person

create function ims.link_accounts(p_email text default null)
returns table (username text, email text, result text)
language plpgsql security definer set search_path = '' as $$
declare
    v_user ims.users;
    v_auth uuid;
begin
    for v_user in
        select * from ims.users u
         where u.deleted_at is null
           and (p_email is null or lower(u.email) = lower(trim(p_email)))
         order by u.username
    loop
        select a.id into v_auth from auth.users a where lower(a.email) = lower(v_user.email);
        username := v_user.username;
        email := v_user.email;
        if v_auth is null then
            result := 'no sign-in account with this email yet: invite them first';
        elsif v_user.auth_user_id = v_auth then
            result := 'already linked';
        elsif exists (select 1 from ims.users o where o.auth_user_id = v_auth and o.id <> v_user.id) then
            result := 'NOT linked: that sign-in account belongs to another IMS person';
        else
            update ims.users set auth_user_id = v_auth, version = version + 1 where id = v_user.id;
            perform ims.audit(gen_random_uuid(), null, 'user.link_account', 'user', v_user.id::text,
                              jsonb_build_object('auth_user_id', v_user.auth_user_id),
                              jsonb_build_object('auth_user_id', v_auth));
            result := 'linked';
        end if;
        return next;
    end loop;
end $$;

-- Unlinking (for example when someone leaves): their sign-in stops working with IMS at
-- once, even if their Supabase account still exists.
create function ims.unlink_account(p_email text)
returns text language plpgsql security definer set search_path = '' as $$
declare
    v_id uuid;
begin
    update ims.users set auth_user_id = null, version = version + 1
     where lower(email) = lower(trim(p_email)) and auth_user_id is not null
    returning id into v_id;
    if v_id is null then
        return 'nobody with that email was linked';
    end if;
    perform ims.audit(gen_random_uuid(), null, 'user.unlink_account', 'user', v_id::text, null, null);
    return 'unlinked';
end $$;

revoke all on function ims.link_accounts(text) from public;
revoke all on function ims.unlink_account(text) from public;
do $$
declare r text;
begin
    foreach r in array array['anon', 'authenticated'] loop
        if exists (select 1 from pg_roles where rolname = r) then
            execute format('revoke all on function ims.link_accounts(text) from %I', r);
            execute format('revoke all on function ims.unlink_account(text) from %I', r);
        end if;
    end loop;
end $$;
