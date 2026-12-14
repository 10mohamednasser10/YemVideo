-- YemVideo: adds Live to a project that is already set up. Nothing is erased.
-- Supabase -> SQL Editor -> New query -> paste this whole file -> Run.

-- ---------- Live ----------
-- One row per channel that is live right now. The video itself never passes through the
-- database: it goes straight from the broadcaster's phone to each viewer.
create table if not exists public.yv_live (
  owner uuid primary key references public.yv_channels (id) on delete cascade,
  title text not null default '' check (char_length(title) <= 100),
  picture text check (picture is null or char_length(picture) <= 200000),
  started_at timestamptz not null default now(),
  seen_at timestamptz not null default now()
);

alter table public.yv_live enable row level security;
revoke all on public.yv_live from anon, authenticated;
grant select on public.yv_live to anon, authenticated;
grant insert, update, delete on public.yv_live to authenticated;

drop policy if exists "yv_live_read" on public.yv_live;
create policy "yv_live_read" on public.yv_live
  for select using (true);

drop policy if exists "yv_live_insert_own" on public.yv_live;
create policy "yv_live_insert_own" on public.yv_live
  for insert to authenticated with check (auth.uid() = owner);

drop policy if exists "yv_live_update_own" on public.yv_live;
create policy "yv_live_update_own" on public.yv_live
  for update to authenticated using (auth.uid() = owner) with check (auth.uid() = owner);

drop policy if exists "yv_live_delete_own" on public.yv_live;
create policy "yv_live_delete_own" on public.yv_live
  for delete to authenticated using (auth.uid() = owner);

-- Called every few seconds while live. The clock is the database's, so a phone with a wrong
-- clock cannot look live for ever. The rules above still decide whose row it may touch.
create or replace function public.yv_live_beat(live_title text, live_picture text default null)
returns void language sql security invoker set search_path = public as $$
  insert into public.yv_live (owner, title, picture)
  values (auth.uid(), left(coalesce(live_title, ''), 100), live_picture)
  on conflict (owner) do update
    set title = excluded.title,
        picture = coalesce(excluded.picture, public.yv_live.picture),
        seen_at = now();
$$;
revoke all on function public.yv_live_beat(text, text) from public, anon;
grant execute on function public.yv_live_beat(text, text) to authenticated;

-- Who is live now: only channels heard from in the last 40 seconds.
create or replace function public.yv_live_now()
returns table (owner uuid, title text, picture text, started_at timestamptz, name text, avatar text, accent text)
language sql stable security invoker set search_path = public as $$
  select l.owner, l.title, l.picture, l.started_at, c.name, c.look->>'avatar', c.look->>'accent'
  from public.yv_live l join public.yv_channels c on c.id = l.owner
  where l.seen_at > now() - interval '40 seconds'
  order by l.started_at desc;
$$;
revoke all on function public.yv_live_now() from public;
grant execute on function public.yv_live_now() to anon, authenticated;

notify pgrst, 'reload schema';
