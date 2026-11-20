-- What a Supabase project already has, for running the migrations on plain PostgreSQL in
-- tests: the client roles, the auth schema with its users table and auth.uid(), and
-- Supabase's default grants on the public schema (which our migrations must undo).
-- Never run this on a real Supabase project.

create role anon nologin noinherit;
create role authenticated nologin noinherit;
create role service_role nologin noinherit bypassrls;

create schema auth;
-- The columns of Supabase Auth's users and identities that IMS touches (as GoTrue has them).
create table auth.users (
    instance_id uuid, id uuid primary key, aud varchar(255), role varchar(255),
    email varchar(255) unique, encrypted_password varchar(255), email_confirmed_at timestamptz,
    confirmation_token varchar(255), recovery_token varchar(255),
    email_change_token_new varchar(255), email_change varchar(255),
    raw_app_meta_data jsonb, raw_user_meta_data jsonb, banned_until timestamptz,
    created_at timestamptz, updated_at timestamptz);
create table auth.identities (
    id uuid primary key, user_id uuid not null references auth.users (id) on delete cascade,
    provider_id text not null, identity_data jsonb not null, provider text not null,
    last_sign_in_at timestamptz, created_at timestamptz, updated_at timestamptz,
    unique (provider_id, provider));

-- Supabase keeps pgcrypto in the extensions schema. The embedded test PostgreSQL has no
-- pgcrypto, so there a stand-in with the same two functions is used (tests only).
create schema if not exists extensions;
do $$
begin
    create extension if not exists pgcrypto with schema extensions;
exception when others then
    create function extensions.gen_salt(p_type text) returns text language sql volatile as
        $f$ select 'stub$' || substr(md5(random()::text), 1, 8) || '$' $f$;
    create function extensions.crypt(p_password text, p_setting text) returns text language sql immutable as
        $f$ select substr(p_setting, 1, 14) || md5(substr(p_setting, 1, 14) || p_password) $f$;
end $$;

-- As Supabase defines it: the "sub" claim of the request's JWT.
create function auth.uid() returns uuid language sql stable as $$
    select coalesce(
        nullif(current_setting('request.jwt.claim.sub', true), ''),
        (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub')
    )::uuid
$$;

grant usage on schema auth to anon, authenticated, service_role;
grant execute on function auth.uid() to anon, authenticated, service_role;

-- Supabase grants the API roles everything in public by default.
grant usage on schema public to anon, authenticated, service_role;
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
alter default privileges in schema public grant all on functions to anon, authenticated, service_role;
alter default privileges in schema public grant all on sequences to anon, authenticated, service_role;
