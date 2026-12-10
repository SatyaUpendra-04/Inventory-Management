-- Keep-alive: a tiny function anyone with the public (anon) key may call, so a scheduled
-- job (.github/workflows/keep-alive.yml) can touch the database every few days and the
-- free Supabase plan never pauses the project for inactivity.
-- It reveals nothing: it only answers 'ok' and the database time.

create or replace function public.keep_alive()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object('ok', true, 'at', now());
$$;

revoke all on function public.keep_alive() from public, anon, authenticated;
grant execute on function public.keep_alive() to anon;  -- the one thing anon may call
