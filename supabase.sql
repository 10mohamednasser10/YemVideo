-- YemVideo: run this once in the Supabase SQL editor (Dashboard > SQL Editor > New query > Run).
-- It is safe to run again. It adds YemVideo's tables and its file storage,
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


-- ---------- Videos and cuts ----------
create table if not exists public.yv_posts (
  id uuid primary key default gen_random_uuid(),
  owner uuid not null references public.yv_channels (id) on delete cascade,
  kind text not null check (kind in ('video', 'cut')),
  local_id text not null,
  title text not null default '',
  category text,
  duration text,
  effect text,
  sound text,
  picture_url text,
  video_url text,
  created_at timestamptz not null default now(),
  unique (owner, local_id)
);

create index if not exists yv_posts_created_at on public.yv_posts (created_at desc);

alter table public.yv_posts enable row level security;

-- Everyone can see posts; a person can only add, change or delete their own.
drop policy if exists "yv_posts_read" on public.yv_posts;
create policy "yv_posts_read" on public.yv_posts
  for select using (true);

drop policy if exists "yv_posts_insert_own" on public.yv_posts;
create policy "yv_posts_insert_own" on public.yv_posts
  for insert to authenticated with check (auth.uid() = owner);

drop policy if exists "yv_posts_update_own" on public.yv_posts;
create policy "yv_posts_update_own" on public.yv_posts
  for update to authenticated using (auth.uid() = owner) with check (auth.uid() = owner);

drop policy if exists "yv_posts_delete_own" on public.yv_posts;
create policy "yv_posts_delete_own" on public.yv_posts
  for delete to authenticated using (auth.uid() = owner);

grant select on public.yv_posts to anon, authenticated;
grant insert, update, delete on public.yv_posts to authenticated;

-- ---------- File storage for the video and picture files ----------
-- A public bucket: anyone can watch, files are limited to 50 MB (the free plan's limit).
insert into storage.buckets (id, name, public, file_size_limit)
values ('yv-media', 'yv-media', true, 52428800)
on conflict (id) do nothing;

-- A person can only put files in their own folder (the folder is named after their user id).
drop policy if exists "yv_media_read" on storage.objects;
create policy "yv_media_read" on storage.objects
  for select using (bucket_id = 'yv-media');

drop policy if exists "yv_media_insert_own" on storage.objects;
create policy "yv_media_insert_own" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'yv-media' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "yv_media_update_own" on storage.objects;
create policy "yv_media_update_own" on storage.objects
  for update to authenticated
  using (bucket_id = 'yv-media' and (storage.foldername(name))[1] = auth.uid()::text)
  with check (bucket_id = 'yv-media' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "yv_media_delete_own" on storage.objects;
create policy "yv_media_delete_own" on storage.objects
  for delete to authenticated
  using (bucket_id = 'yv-media' and (storage.foldername(name))[1] = auth.uid()::text);


-- ---------- No email verification ----------
-- Every account counts as confirmed the moment it is created, so people can log in
-- straight away without opening a link. This works whatever the "Confirm email" switch says.
create or replace function public.yv_confirm_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.email_confirmed_at is null then
    new.email_confirmed_at := now();
  end if;
  return new;
end;
$$;

drop trigger if exists yv_confirm_new_user on auth.users;
create trigger yv_confirm_new_user
  before insert on auth.users
  for each row execute function public.yv_confirm_new_user();

-- Accounts made before this was added.
update auth.users set email_confirmed_at = now() where email_confirmed_at is null;
