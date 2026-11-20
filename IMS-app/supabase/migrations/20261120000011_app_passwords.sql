-- Phone sign-in accounts set from the desktop (ADR-0013, step 2).
--
-- The phone signs in with Supabase Auth (email and password). When an administrator
-- adds a person on the desktop, or resets their password, the desktop calls
-- ims.set_app_password: it creates the person's sign-in account if there is none (email
-- confirmed, no invitation mail needed), or sets the new password on it, and links it to
-- the IMS person. The person changes the temporary password in the phone app (Me).
--
-- Only an active administrator's desktop login may call it (ims.desktop_admin()). It
-- runs as the database owner, so the Supabase service key never leaves Supabase.

create or replace function ims.set_app_password(p_user_id uuid, p_password text)
returns text language plpgsql security definer set search_path = '' as $$
declare
    v_user ims.users;
    v_auth uuid;
    v_email text;
begin
    if not ims.desktop_admin() then
        perform ims.fail('Only an active administrator can set passwords.', 'IMS03');
    end if;
    if length(coalesce(p_password, '')) < 12 then
        perform ims.fail('The password must be at least 12 characters.');
    end if;
    select * into v_user from ims.users u where u.id = p_user_id and u.deleted_at is null for update;
    if v_user.id is null then
        perform ims.fail('No such person.', 'IMS02');
    end if;
    v_email := lower(trim(v_user.email));
    v_auth := v_user.auth_user_id;
    if v_auth is null or not exists (select 1 from auth.users a where a.id = v_auth) then
        select a.id into v_auth from auth.users a where lower(a.email) = v_email;
    end if;
    if v_auth is not null and exists (select 1 from ims.users o
                                       where o.auth_user_id = v_auth and o.id <> v_user.id) then
        perform ims.fail('That email''s sign-in account belongs to another IMS person.');
    end if;

    if v_auth is null then
        -- a new, confirmed email account, as "Add user > Auto Confirm User" makes one
        v_auth := gen_random_uuid();
        insert into auth.users (instance_id, id, aud, role, email, encrypted_password,
            email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
            confirmation_token, recovery_token, email_change_token_new, email_change)
        values ('00000000-0000-0000-0000-000000000000', v_auth, 'authenticated', 'authenticated',
            v_email, extensions.crypt(p_password, extensions.gen_salt('bf')), now(),
            '{"provider": "email", "providers": ["email"]}'::jsonb, '{}'::jsonb, now(), now(),
            '', '', '', '');
        insert into auth.identities (id, user_id, provider_id, identity_data, provider,
                                     last_sign_in_at, created_at, updated_at)
        values (gen_random_uuid(), v_auth, v_auth::text,
            jsonb_build_object('sub', v_auth::text, 'email', v_email, 'email_verified', true),
            'email', now(), now(), now());
    else
        update auth.users
           set encrypted_password = extensions.crypt(p_password, extensions.gen_salt('bf')),
               email_confirmed_at = coalesce(email_confirmed_at, now()),
               banned_until = null, updated_at = now()
         where id = v_auth;
    end if;

    if v_user.auth_user_id is distinct from v_auth then
        update ims.users set auth_user_id = v_auth, version = version + 1 where id = v_user.id;
    end if;
    perform ims.audit(gen_random_uuid(), (select u.id from ims.users u
                                           where 'ims_desk_' || u.username = session_user),
                      'user.set_app_password', 'user', v_user.id::text, null,
                      jsonb_build_object('auth_user_id', v_auth));
    return v_email;
end $$;

-- Whether the person can sign in on the phone yet (an account is linked).
create or replace function ims.has_app_account(p_user_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
    select ims.desktop_admin() and exists (
        select 1 from ims.users u join auth.users a on a.id = u.auth_user_id where u.id = p_user_id)
$$;

revoke all on function ims.set_app_password(uuid, text), ims.has_app_account(uuid) from public;
grant execute on function ims.set_app_password(uuid, text), ims.has_app_account(uuid) to ims_desktop;
