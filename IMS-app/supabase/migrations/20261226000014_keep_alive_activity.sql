-- Keep-alive, second version. The first one only answered with the time, once every three
-- days, and the free plan still paused the project for "low activity". This one does real
-- work on a table: it updates one row and reads it back. There is only ever that one row,
-- so calling it often cannot fill the database, and it reveals nothing about IMS.

create table if not exists ims.keep_alive (
  id boolean primary key default true check (id),  -- true is the only value: a single row
  last_ping timestamptz not null default now(),
  pings bigint not null default 0
);
alter table ims.keep_alive enable row level security;  -- no policy: only the function below
revoke all on ims.keep_alive from public, anon, authenticated;

create or replace function public.keep_alive()
returns jsonb
language sql
volatile
security definer
set search_path = ''
as $$
  insert into ims.keep_alive as k (id, last_ping, pings) values (true, now(), 1)
  on conflict (id) do update set last_ping = now(), pings = k.pings + 1
  returning jsonb_build_object('ok', true, 'at', k.last_ping);
$$;

revoke all on function public.keep_alive() from public, anon, authenticated;
grant execute on function public.keep_alive() to anon;  -- the one thing anon may call
