-- YemVideo: run this once in the Supabase SQL editor (Dashboard > SQL Editor > New query > Run).
-- It is safe to run again. It adds YemVideo's channel table next to BloxdSpace's tables
-- and does not change anything that already exists.

create table if not exists public.yv_channels (
  id uuid primary key references auth.users (id) on delete cascade,
  name text not null default 'My Channel',
  handle text not null default 'channel',
  description text not null default '',
  look jsonb not null default '{}'::jsonb,
  community_public boolean not null default false,
  updated_at bigint not null default 0
);

alter table public.yv_channels enable row level security;

-- Everyone can see channels; a person can only create or change their own.
drop policy if exists "yv_channels_read" on public.yv_channels;
create policy "yv_channels_read" on public.yv_channels
  for select using (true);

drop policy if exists "yv_channels_insert_own" on public.yv_channels;
create policy "yv_channels_insert_own" on public.yv_channels
  for insert to authenticated with check (auth.uid() = id);

drop policy if exists "yv_channels_update_own" on public.yv_channels;
create policy "yv_channels_update_own" on public.yv_channels
  for update to authenticated using (auth.uid() = id) with check (auth.uid() = id);

grant select on public.yv_channels to anon, authenticated;
grant insert, update on public.yv_channels to authenticated;
