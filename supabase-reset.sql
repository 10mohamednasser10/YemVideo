-- YemVideo: START OVER.
-- This erases everything YemVideo keeps in this Supabase project (every account, channel,
-- video and cut record, like, comment, friend request and notification) and then sets
-- the project up again from nothing. It cannot be undone.
-- How to use: Supabase -> SQL Editor -> New query -> paste this whole file -> Run.
-- It should end with "Success. No rows returned".

-- ===== Part 1: erase =====
drop trigger if exists yv_confirm_new_user on auth.users;
drop function if exists public.yv_pin_comment(uuid, boolean);
drop function if exists public.yv_comment_likes(uuid[]);
drop table if exists public.yv_comment_likes cascade;
drop function if exists public.yv_poll_results(uuid[]);
drop table if exists public.yv_shares cascade;
drop table if exists public.yv_playlist_items cascade;
drop table if exists public.yv_playlists cascade;
drop table if exists public.yv_community_messages cascade;
drop table if exists public.yv_poll_votes cascade;
drop table if exists public.yv_community_posts cascade;
drop function if exists public.yv_studio();
drop function if exists public.yv_watch_time(text, integer, text);
drop function if exists public.yv_subscriber_counts(uuid[]);
drop table if exists public.yv_watch cascade;
drop table if exists public.yv_reports cascade;
drop table if exists public.yv_subscriptions cascade;
drop function if exists public.yv_push_key();
drop function if exists public.yv_push_register(text, text, text);
drop table if exists public.yv_push_subscriptions cascade;
drop table if exists public.yv_push_private cascade;
drop table if exists public.yv_collabs cascade;
drop table if exists public.yv_announcements cascade;
drop function if exists public.yv_view(text, text);
drop table if exists public.yv_views cascade;
drop function if exists public.yv_live_now();
drop function if exists public.yv_live_beat(text, text);
drop table if exists public.yv_live cascade;
drop table if exists public.yv_notifications cascade;
drop table if exists public.yv_friend_requests cascade;
drop table if exists public.yv_comments cascade;
drop table if exists public.yv_likes cascade;
drop table if exists public.yv_posts cascade;
drop table if exists public.yv_channels cascade;
drop function if exists public.yv_counts(text[]);
drop function if exists public.yv_content_owner(text);
drop function if exists public.yv_on_like();
drop function if exists public.yv_on_subscribe();
drop function if exists public.yv_on_post();
drop function if exists public.yv_on_post_delete();
drop function if exists public.yv_check_post();
drop function if exists public.yv_check_vote();
drop function if exists public.yv_check_playlist();
drop function if exists public.yv_on_share();
drop function if exists public.yv_check_reply();
drop function if exists public.yv_check_comment();
drop function if exists public.yv_on_comment();
drop function if exists public.yv_on_friend_request();
drop function if exists public.yv_confirm_new_user();
drop function if exists public.yv_on_notification_push();
drop policy if exists "yv_media_read" on storage.objects;
drop policy if exists "yv_media_insert_own" on storage.objects;
drop policy if exists "yv_media_update_own" on storage.objects;
drop policy if exists "yv_media_delete_own" on storage.objects;

-- Every account. Everyone has to sign up again afterwards.
delete from auth.users;

-- ===== Part 2: set up again (the same as supabase.sql) =====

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


-- =====================================================================
-- Social features: likes, comments, friend requests, notifications
-- =====================================================================
-- A piece of content is named by a short text key:
--   video:<owner id>:<post id>   or   cut:<owner id>:<post id>      (posted by a person)
--   video:sample:<title>         or   cut:sample:<id>               (built into the app)

-- ---------- Likes ----------
create table if not exists public.yv_likes (
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  content text not null check (char_length(content) between 3 and 200),
  created_at timestamptz not null default now(),
  primary key (user_id, content)          -- one like per person per piece of content
);

create index if not exists yv_likes_content on public.yv_likes (content);

alter table public.yv_likes enable row level security;

-- A person sees, adds and removes only their own likes. Totals come from yv_counts() below.
drop policy if exists "yv_likes_read_own" on public.yv_likes;
create policy "yv_likes_read_own" on public.yv_likes
  for select to authenticated using (auth.uid() = user_id);

drop policy if exists "yv_likes_insert_own" on public.yv_likes;
create policy "yv_likes_insert_own" on public.yv_likes
  for insert to authenticated with check (auth.uid() = user_id);

drop policy if exists "yv_likes_delete_own" on public.yv_likes;
create policy "yv_likes_delete_own" on public.yv_likes
  for delete to authenticated using (auth.uid() = user_id);

revoke all on public.yv_likes from anon, authenticated;
grant select, insert, delete on public.yv_likes to authenticated;


-- ---------- Comments ----------
create table if not exists public.yv_comments (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references public.yv_channels (id) on delete cascade,
  content text not null check (char_length(content) between 3 and 200),
  body text not null default '' check (char_length(body) <= 500),
  gif text check (gif is null or char_length(gif) <= 400),
  created_at timestamptz not null default now(),
  check (char_length(btrim(body)) > 0 or gif is not null)     -- never empty
);

create index if not exists yv_comments_content on public.yv_comments (content, created_at desc);

alter table public.yv_comments enable row level security;

-- Everyone can read comments; a person can only write and delete their own.
drop policy if exists "yv_comments_read" on public.yv_comments;
create policy "yv_comments_read" on public.yv_comments
  for select using (true);

drop policy if exists "yv_comments_insert_own" on public.yv_comments;
create policy "yv_comments_insert_own" on public.yv_comments
  for insert to authenticated with check (auth.uid() = user_id);

drop policy if exists "yv_comments_delete_own" on public.yv_comments;
create policy "yv_comments_delete_own" on public.yv_comments
  for delete to authenticated using (auth.uid() = user_id);

revoke all on public.yv_comments from anon, authenticated;
grant select on public.yv_comments to anon, authenticated;
grant insert, delete on public.yv_comments to authenticated;


-- Like and comment totals for a list of content keys (readable by everyone, names nobody).
-- (The totals function yv_counts is made further down, in the Views part.)


-- ---------- Friend requests and friendships ----------
-- One row per pair of people. "pending" is a request, "accepted" is a friendship.
create table if not exists public.yv_friend_requests (
  id uuid primary key default gen_random_uuid(),
  sender uuid not null default auth.uid() references public.yv_channels (id) on delete cascade,
  recipient uuid not null references public.yv_channels (id) on delete cascade,
  status text not null default 'pending' check (status in ('pending', 'accepted', 'rejected')),
  created_at timestamptz not null default now(),
  check (sender <> recipient)             -- nobody can add themselves
);

-- No duplicates, whichever of the two people asked first.
create unique index if not exists yv_friend_requests_pair
  on public.yv_friend_requests (least(sender, recipient), greatest(sender, recipient));

alter table public.yv_friend_requests enable row level security;

-- Only the two people involved can see a request.
drop policy if exists "yv_friends_read_own" on public.yv_friend_requests;
create policy "yv_friends_read_own" on public.yv_friend_requests
  for select to authenticated using (auth.uid() = sender or auth.uid() = recipient);

-- A request is always sent as yourself and always starts as pending.
drop policy if exists "yv_friends_send" on public.yv_friend_requests;
create policy "yv_friends_send" on public.yv_friend_requests
  for insert to authenticated with check (auth.uid() = sender and status = 'pending');

-- Only the person who received a pending request can accept or reject it.
drop policy if exists "yv_friends_answer" on public.yv_friend_requests;
create policy "yv_friends_answer" on public.yv_friend_requests
  for update to authenticated
  using (auth.uid() = recipient and status = 'pending')
  with check (auth.uid() = recipient and status in ('accepted', 'rejected'));

-- Either person can cancel the request or end the friendship.
drop policy if exists "yv_friends_remove" on public.yv_friend_requests;
create policy "yv_friends_remove" on public.yv_friend_requests
  for delete to authenticated using (auth.uid() = sender or auth.uid() = recipient);

revoke all on public.yv_friend_requests from anon, authenticated;
grant select, delete on public.yv_friend_requests to authenticated;
grant insert (sender, recipient) on public.yv_friend_requests to authenticated;
grant update (status) on public.yv_friend_requests to authenticated;   -- nothing else can be changed


-- ---------- Notifications ----------
create table if not exists public.yv_notifications (
  id uuid primary key default gen_random_uuid(),
  recipient uuid not null references auth.users (id) on delete cascade,
  actor uuid not null references public.yv_channels (id) on delete cascade,
  kind text not null check (kind in ('like', 'comment', 'friend_request', 'friend_accepted')),
  content text,
  detail text,
  read boolean not null default false,
  created_at timestamptz not null default now()
);

create index if not exists yv_notifications_recipient on public.yv_notifications (recipient, created_at desc);

alter table public.yv_notifications enable row level security;

-- A person sees, marks as read and clears only their own notifications.
-- Nobody can create one directly: the database writes them itself (triggers below).
drop policy if exists "yv_notifications_read_own" on public.yv_notifications;
create policy "yv_notifications_read_own" on public.yv_notifications
  for select to authenticated using (auth.uid() = recipient);

drop policy if exists "yv_notifications_mark_own" on public.yv_notifications;
create policy "yv_notifications_mark_own" on public.yv_notifications
  for update to authenticated using (auth.uid() = recipient) with check (auth.uid() = recipient);

drop policy if exists "yv_notifications_clear_own" on public.yv_notifications;
create policy "yv_notifications_clear_own" on public.yv_notifications
  for delete to authenticated using (auth.uid() = recipient);

revoke all on public.yv_notifications from anon, authenticated;
grant select, delete on public.yv_notifications to authenticated;
grant update (read) on public.yv_notifications to authenticated;


-- Who owns a piece of content (nobody, for content built into the app).
create or replace function public.yv_content_owner(key text)
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  post_kind text := split_part(key, ':', 1);
  who text := split_part(key, ':', 2);
  found uuid;
begin
  if post_kind not in ('video', 'cut') or who !~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$' then
    return null;
  end if;
  select p.owner into found from public.yv_posts p
    where p.owner = who::uuid and p.kind = post_kind and p.local_id = substr(key, char_length(post_kind) + 39)
    limit 1;
  return found;
end;
$$;

create or replace function public.yv_on_like()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  post_owner uuid := public.yv_content_owner(new.content);
begin
  if post_owner is not null and post_owner <> new.user_id
     and exists (select 1 from public.yv_channels c where c.id = new.user_id)
     and not exists (select 1 from public.yv_notifications n
                     where n.recipient = post_owner and n.actor = new.user_id and n.kind = 'like' and n.content = new.content) then
    insert into public.yv_notifications (recipient, actor, kind, content) values (post_owner, new.user_id, 'like', new.content);
  end if;
  return new;
end;
$$;

create or replace function public.yv_on_comment()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  post_owner uuid := public.yv_content_owner(new.content);
begin
  if post_owner is not null and post_owner <> new.user_id then
    insert into public.yv_notifications (recipient, actor, kind, content, detail)
      values (post_owner, new.user_id, 'comment', new.content, case when new.gif is not null then 'GIF' else left(new.body, 120) end);
  end if;
  return new;
end;
$$;

create or replace function public.yv_on_friend_request()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    insert into public.yv_notifications (recipient, actor, kind) values (new.recipient, new.sender, 'friend_request');
  elsif new.status = 'accepted' and old.status <> 'accepted' then
    insert into public.yv_notifications (recipient, actor, kind) values (new.sender, new.recipient, 'friend_accepted');
  end if;
  return new;
end;
$$;

revoke all on function public.yv_content_owner(text) from public, anon, authenticated;
revoke all on function public.yv_on_like() from public, anon, authenticated;
revoke all on function public.yv_on_comment() from public, anon, authenticated;
revoke all on function public.yv_on_friend_request() from public, anon, authenticated;

drop trigger if exists yv_on_like on public.yv_likes;
create trigger yv_on_like after insert on public.yv_likes
  for each row execute function public.yv_on_like();

drop trigger if exists yv_on_comment on public.yv_comments;
create trigger yv_on_comment after insert on public.yv_comments
  for each row execute function public.yv_on_comment();

drop trigger if exists yv_on_friend_request on public.yv_friend_requests;
create trigger yv_on_friend_request after insert or update of status on public.yv_friend_requests
  for each row execute function public.yv_on_friend_request();

-- ---------- Instant notifications ----------
-- Lets the app hear about a new notification the moment it is made (Supabase Realtime).
-- Each person still only receives their own: the rule above decides what they may read.
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (select 1 from pg_publication_tables
                     where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'yv_notifications') then
    alter publication supabase_realtime add table public.yv_notifications;
  end if;
end;
$$;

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

-- ---------- Views ----------
-- One row per person, per video or cut, per day: watching the same thing again the same day
-- does not add a view, and nobody can add views to their own posts. Rows can only be written
-- through the function below; nobody can read who watched what, only the totals.
create table if not exists public.yv_views (
  content text not null check (char_length(content) between 3 and 300),
  viewer text not null check (char_length(viewer) between 8 and 80),
  day date not null default current_date,
  created_at timestamptz not null default now(),
  primary key (content, viewer, day)
);
create index if not exists yv_views_content on public.yv_views (content);

alter table public.yv_views enable row level security;
revoke all on public.yv_views from anon, authenticated;

-- Called by the app after a few seconds of real watching. A logged-in person is counted by
-- their account; a guest by an id kept in their browser.
create or replace function public.yv_view(key text, device text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := auth.uid();
  who text;
begin
  if key is null or key !~ '^(video|cut):[A-Za-z0-9-]{1,40}:.{1,200}$' then return; end if;
  if me is not null then
    if split_part(key, ':', 2) = me::text then return; end if;   -- your own post
    who := me::text;
  else
    if device is null or device !~ '^[A-Za-z0-9]{12,60}$' then return; end if;
    who := 'd:' || device;
  end if;
  insert into public.yv_views (content, viewer) values (key, who) on conflict do nothing;
end;
$$;
revoke all on function public.yv_view(text, text) from public;
grant execute on function public.yv_view(text, text) to anon, authenticated;

-- The totals now include views. (The function is replaced because its columns changed.)
drop function if exists public.yv_counts(text[]);
create function public.yv_counts(keys text[])
returns table (content text, likes integer, comments integer, views integer)
language sql
stable
security definer
set search_path = ''
as $$
  select k.content,
         (select count(*)::integer from public.yv_likes l where l.content = k.content),
         (select count(*)::integer from public.yv_comments c where c.content = k.content),
         (select count(*)::integer from public.yv_views v where v.content = k.content)
  from unnest(keys[1:200]) as k (content);
$$;
revoke all on function public.yv_counts(text[]) from public;
grant execute on function public.yv_counts(text[]) to anon, authenticated;

-- ---------- Push notifications (delivered even when YemVideo is closed) ----------
-- The devices each person has switched phone notifications on for.
create table if not exists public.yv_push_subscriptions (
  endpoint text primary key check (endpoint like 'https://%' and char_length(endpoint) <= 1000),
  user_id uuid not null references auth.users (id) on delete cascade,
  p256dh text not null check (char_length(p256dh) between 80 and 100),
  auth text not null check (char_length(auth) between 16 and 40),
  created_at timestamptz not null default now()
);
create index if not exists yv_push_subscriptions_user on public.yv_push_subscriptions (user_id);

alter table public.yv_push_subscriptions enable row level security;
revoke all on public.yv_push_subscriptions from anon, authenticated;
grant select, insert, delete on public.yv_push_subscriptions to authenticated;

drop policy if exists "yv_push_read_own" on public.yv_push_subscriptions;
create policy "yv_push_read_own" on public.yv_push_subscriptions
  for select to authenticated using (auth.uid() = user_id);

drop policy if exists "yv_push_insert_own" on public.yv_push_subscriptions;
create policy "yv_push_insert_own" on public.yv_push_subscriptions
  for insert to authenticated with check (auth.uid() = user_id);

drop policy if exists "yv_push_delete_own" on public.yv_push_subscriptions;
create policy "yv_push_delete_own" on public.yv_push_subscriptions
  for delete to authenticated using (auth.uid() = user_id);

-- Server-only settings: the signing key (made by the yv-push function the first time it runs)
-- and the secret the database uses to prove a call really comes from it. Nobody using the
-- app can read this table: it has row level security and no rules, and no access is granted.
create table if not exists public.yv_push_private (
  id integer primary key default 1 check (id = 1),
  push_url text not null,
  contact text not null,
  hook_secret text not null,
  vapid_public text,
  vapid_private jsonb
);
alter table public.yv_push_private enable row level security;
revoke all on public.yv_push_private from anon, authenticated;

insert into public.yv_push_private (id, push_url, contact, hook_secret)
values (1,
        'https://uhmxbvfxowwxpycctpcn.supabase.co/functions/v1/swift-endpoint',
        'https://10mohamednasser10.github.io/YemVideo/',
        replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', ''))
on conflict (id) do nothing;

-- The public half of the signing key, which every browser needs in order to subscribe.
create or replace function public.yv_push_key()
returns text language sql stable security definer set search_path = '' as $$
  select vapid_public from public.yv_push_private where id = 1;
$$;
revoke all on function public.yv_push_key() from public;
grant execute on function public.yv_push_key() to anon, authenticated;

-- A device is registered to whoever is logged in on it now (the same phone may change accounts).
create or replace function public.yv_push_register(device_endpoint text, device_p256dh text, device_auth text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'log in first'; end if;
  delete from public.yv_push_subscriptions where endpoint = device_endpoint;
  insert into public.yv_push_subscriptions (endpoint, user_id, p256dh, auth)
  values (device_endpoint, auth.uid(), device_p256dh, device_auth);
end;
$$;
revoke all on function public.yv_push_register(text, text, text) from public, anon;
grant execute on function public.yv_push_register(text, text, text) to authenticated;

-- Lets the database make web requests (used to call the yv-push function).
do $$
begin
  create extension if not exists pg_net;
exception when others then
  raise notice 'pg_net could not be switched on here: %', sqlerrm;
end;
$$;

-- Every new notification is handed to the yv-push function. If that cannot be done for any
-- reason, the like, comment or friend request itself still goes through.
create or replace function public.yv_on_notification_push()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  settings record;
begin
  begin
    select push_url, hook_secret into settings from public.yv_push_private where id = 1;
    if settings.push_url is not null and to_regproc('net.http_post') is not null then
      execute 'select net.http_post(url := $1, body := $2, headers := $3)'
        using settings.push_url,
              jsonb_build_object('id', new.id),
              jsonb_build_object('Content-Type', 'application/json', 'x-yv-hook', settings.hook_secret);
    end if;
  exception when others then
    null;
  end;
  return new;
end;
$$;
revoke all on function public.yv_on_notification_push() from public, anon, authenticated;

drop trigger if exists yv_on_notification_push on public.yv_notifications;
create trigger yv_on_notification_push after insert on public.yv_notifications
  for each row execute function public.yv_on_notification_push();

-- Tell the API about the new tables straight away.
notify pgrst, 'reload schema';


-- ---------- Subscriptions ----------
create table if not exists public.yv_subscriptions (
  subscriber uuid not null references public.yv_channels (id) on delete cascade,
  channel uuid not null references public.yv_channels (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (subscriber, channel),
  check (subscriber <> channel)
);

create index if not exists yv_subscriptions_channel on public.yv_subscriptions (channel);

alter table public.yv_subscriptions enable row level security;

-- A person sees, adds and removes only their own subscriptions.
drop policy if exists "yv_subscriptions_read_own" on public.yv_subscriptions;
create policy "yv_subscriptions_read_own" on public.yv_subscriptions
  for select to authenticated using (auth.uid() = subscriber);

drop policy if exists "yv_subscriptions_insert_own" on public.yv_subscriptions;
create policy "yv_subscriptions_insert_own" on public.yv_subscriptions
  for insert to authenticated with check (auth.uid() = subscriber);

drop policy if exists "yv_subscriptions_delete_own" on public.yv_subscriptions;
create policy "yv_subscriptions_delete_own" on public.yv_subscriptions
  for delete to authenticated using (auth.uid() = subscriber);

revoke all on public.yv_subscriptions from anon, authenticated;
grant select, delete on public.yv_subscriptions to authenticated;
grant insert (subscriber, channel) on public.yv_subscriptions to authenticated;

-- Two more kinds of notification.
alter table public.yv_notifications drop constraint if exists yv_notifications_kind_check;
alter table public.yv_notifications add constraint yv_notifications_kind_check
  check (kind in ('like', 'comment', 'friend_request', 'friend_accepted', 'subscribe', 'new_post'));

-- Somebody subscribed: tell the channel's owner (once per person, even if they leave and come back).
create or replace function public.yv_on_subscribe()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not exists (select 1 from public.yv_notifications n
                 where n.recipient = new.channel and n.actor = new.subscriber and n.kind = 'subscribe') then
    insert into public.yv_notifications (recipient, actor, kind) values (new.channel, new.subscriber, 'subscribe');
  end if;
  return new;
end;
$$;

-- A new video or cut: tell everyone subscribed to that channel.
create or replace function public.yv_on_post()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.yv_notifications (recipient, actor, kind, content)
    select s.subscriber, new.owner, 'new_post', new.kind || ':' || new.owner::text || ':' || new.local_id
    from public.yv_subscriptions s where s.channel = new.owner
      and coalesce(to_jsonb(new) ->> 'visibility', 'public') = 'public';   -- only public posts are announced
  return new;
end;
$$;

revoke all on function public.yv_on_subscribe() from public, anon, authenticated;
revoke all on function public.yv_on_post() from public, anon, authenticated;

drop trigger if exists yv_on_subscribe on public.yv_subscriptions;
create trigger yv_on_subscribe after insert on public.yv_subscriptions
  for each row execute function public.yv_on_subscribe();

drop trigger if exists yv_on_post on public.yv_posts;
create trigger yv_on_post after insert on public.yv_posts
  for each row execute function public.yv_on_post();

notify pgrst, 'reload schema';


-- ---------- Reports ----------
create table if not exists public.yv_reports (
  id uuid primary key default gen_random_uuid(),
  reporter uuid not null references auth.users (id) on delete cascade,
  content text not null check (char_length(content) between 1 and 300),
  reason text not null check (char_length(reason) between 1 and 60),
  created_at timestamptz not null default now(),
  unique (reporter, content)
);

alter table public.yv_reports enable row level security;

-- A logged-in person can send a report in their own name and see only their own.
-- Nobody using the app can read other people's reports, change one or delete one.
drop policy if exists "yv_reports_insert_own" on public.yv_reports;
create policy "yv_reports_insert_own" on public.yv_reports
  for insert to authenticated with check (auth.uid() = reporter);

drop policy if exists "yv_reports_read_own" on public.yv_reports;
create policy "yv_reports_read_own" on public.yv_reports
  for select to authenticated using (auth.uid() = reporter);

revoke all on public.yv_reports from anon, authenticated;
grant select on public.yv_reports to authenticated;
grant insert (reporter, content, reason) on public.yv_reports to authenticated;

notify pgrst, 'reload schema';


alter table public.yv_posts add column if not exists visibility text not null default 'public';
alter table public.yv_posts add column if not exists description text;
alter table public.yv_posts add column if not exists location text;
alter table public.yv_posts add column if not exists for_kids boolean not null default false;
alter table public.yv_posts add column if not exists paid boolean not null default false;
alter table public.yv_posts add column if not exists comments_off boolean not null default false;
alter table public.yv_posts add column if not exists ai_content boolean not null default false;
alter table public.yv_posts add column if not exists tags text;

alter table public.yv_posts drop constraint if exists yv_posts_details_check;
alter table public.yv_posts add constraint yv_posts_details_check check (
  visibility in ('public', 'unlisted', 'private')
  and (description is null or char_length(description) <= 2000)
  and (location is null or char_length(location) <= 80)
  and (tags is null or char_length(tags) <= 200)
);

-- A private post can be read by its owner only. Public and unlisted posts by everyone
-- (an unlisted one is simply not shown on Home; whoever has its link can watch it).
drop policy if exists "yv_posts_read" on public.yv_posts;
create policy "yv_posts_read" on public.yv_posts
  for select using (visibility <> 'private' or owner = (select auth.uid()));

-- No comments on a video whose owner turned them off or marked it as made for kids,
-- and none from other people on a private video.
create or replace function public.yv_check_comment()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  post_kind text := split_part(new.content, ':', 1);
  who text := split_part(new.content, ':', 2);
  post public.yv_posts%rowtype;
begin
  if post_kind not in ('video', 'cut') or who !~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$' then
    return new;
  end if;
  select * into post from public.yv_posts p
    where p.owner = who::uuid and p.kind = post_kind and p.local_id = substr(new.content, char_length(post_kind) + 39)
    limit 1;
  if found and (post.comments_off or post.for_kids or (post.visibility = 'private' and post.owner <> new.user_id)) then
    raise exception 'yv_comments_off' using errcode = 'check_violation';
  end if;
  return new;
end;
$$;

revoke all on function public.yv_check_comment() from public, anon, authenticated;

drop trigger if exists yv_check_comment on public.yv_comments;
create trigger yv_check_comment before insert on public.yv_comments
  for each row execute function public.yv_check_comment();

notify pgrst, 'reload schema';


-- ========== YemStudio (creator dashboard) ==========
-- These two tables normally exist already (supabase-views.sql and supabase-subscribers.sql).
-- If one of those scripts was never run, an empty locked table is made here so the dashboard
-- still opens; run that script afterwards to switch the feature on.
create table if not exists public.yv_views (
  content text not null check (char_length(content) between 3 and 300),
  viewer text not null check (char_length(viewer) between 8 and 80),
  day date not null default current_date,
  created_at timestamptz not null default now(),
  primary key (content, viewer, day)
);
alter table public.yv_views enable row level security;
create table if not exists public.yv_subscriptions (
  subscriber uuid not null references public.yv_channels (id) on delete cascade,
  channel uuid not null references public.yv_channels (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (subscriber, channel),
  check (subscriber <> channel)
);
alter table public.yv_subscriptions enable row level security;

-- ---------- Watch time ----------
-- Seconds watched per person, per video or cut, per day. Rows can only be written through the
-- function below; nobody can read who watched what, only a creator's own totals (yv_studio).
create table if not exists public.yv_watch (
  content text not null check (char_length(content) between 3 and 300),
  viewer text not null check (char_length(viewer) between 8 and 80),
  day date not null default current_date,
  seconds integer not null default 0 check (seconds between 0 and 21600),
  primary key (content, viewer, day)
);
create index if not exists yv_watch_content on public.yv_watch (content);

alter table public.yv_watch enable row level security;
revoke all on public.yv_watch from anon, authenticated;

-- Called by the app every little while during real watching. At most two minutes per call and
-- six hours per person, per post, per day; only for posts that exist, never for your own.
create or replace function public.yv_watch_time(key text, secs integer, device text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := auth.uid();
  who text;
  owner_text text;
  local_text text;
begin
  if secs is null or secs < 1 then return; end if;
  if key is null or key !~ '^(video|cut):[0-9a-f-]{36}:.{1,200}$' then return; end if;
  owner_text := split_part(key, ':', 2);
  local_text := substr(key, length(split_part(key, ':', 1)) + length(owner_text) + 3);
  if me is not null then
    if owner_text = me::text then return; end if;
    who := me::text;
  else
    if device is null or device !~ '^[A-Za-z0-9]{12,60}$' then return; end if;
    who := 'd:' || device;
  end if;
  if not exists (select 1 from public.yv_posts p
                 where p.owner::text = owner_text and p.local_id = local_text and p.kind = split_part(key, ':', 1)) then
    return;
  end if;
  insert into public.yv_watch as w (content, viewer, seconds) values (key, who, least(secs, 120))
  on conflict (content, viewer, day) do update set seconds = least(w.seconds + excluded.seconds, 21600);
end;
$$;
revoke all on function public.yv_watch_time(text, integer, text) from public;
grant execute on function public.yv_watch_time(text, integer, text) to anon, authenticated;

-- ---------- Subscriber totals ----------
-- Anyone can see how many subscribers a channel has (not who they are).
create or replace function public.yv_subscriber_counts(ids uuid[])
returns table (channel uuid, subscribers integer)
language sql
stable
security definer
set search_path = ''
as $$
  select k.id, (select count(*)::integer from public.yv_subscriptions s where s.channel = k.id)
  from unnest(ids[1:200]) as k (id);
$$;
revoke all on function public.yv_subscriber_counts(uuid[]) from public;
grant execute on function public.yv_subscriber_counts(uuid[]) to anon, authenticated;

-- ---------- The dashboard ----------
-- Everything YemStudio shows, for the logged-in person's own channel only.
create or replace function public.yv_studio()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  me uuid := auth.uid();
  result jsonb;
begin
  if me is null then
    raise exception 'yv_login_needed' using errcode = '28000';
  end if;
  with posts as (
    select p.kind, p.local_id, p.title, p.category, p.duration, p.picture_url, p.created_at,
           coalesce(to_jsonb(p) ->> 'visibility', 'public') as visibility,
           to_jsonb(p) ->> 'description' as description,
           p.kind || ':' || p.owner::text || ':' || p.local_id as content
    from public.yv_posts p
    where p.owner = me
  ),
  stats as (
    select po.*,
           (select count(*)::integer from public.yv_views v where v.content = po.content) as views,
           (select count(*)::integer from public.yv_likes l where l.content = po.content) as likes,
           (select count(*)::integer from public.yv_comments c where c.content = po.content) as comments,
           (select coalesce(sum(w.seconds), 0)::integer from public.yv_watch w where w.content = po.content) as seconds
    from posts po
  ),
  days as (
    select d::date as day from generate_series(current_date - 27, current_date, interval '1 day') as d
  )
  select jsonb_build_object(
    'subscribers', (select count(*)::integer from public.yv_subscriptions s where s.channel = me),
    'posts', coalesce((select jsonb_agg(to_jsonb(s) - 'content' order by s.created_at desc) from stats s), '[]'::jsonb),
    'days', (select jsonb_agg(jsonb_build_object(
               'day', d.day,
               'views', (select count(*)::integer from public.yv_views v join posts po on po.content = v.content where v.day = d.day),
               'seconds', (select coalesce(sum(w.seconds), 0)::integer from public.yv_watch w join posts po on po.content = w.content where w.day = d.day),
               'subscribers', (select count(*)::integer from public.yv_subscriptions s where s.channel = me and s.created_at::date = d.day)
             ) order by d.day) from days d)
  ) into result;
  return result;
end;
$$;
revoke all on function public.yv_studio() from public;
grant execute on function public.yv_studio() to authenticated;

-- ---------- Deleting a post ----------
-- When a creator deletes a video or cut, its likes, comments, views, watch time and
-- notifications go with it, so nothing is left pointing at a post that is gone.
create or replace function public.yv_on_post_delete()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  key text := old.kind || ':' || old.owner::text || ':' || old.local_id;
begin
  delete from public.yv_likes where content = key;
  delete from public.yv_comments where content = key;
  delete from public.yv_views where content = key;
  delete from public.yv_watch where content = key;
  delete from public.yv_notifications where content = key;
  return old;
end;
$$;
revoke all on function public.yv_on_post_delete() from public, anon, authenticated;

drop trigger if exists yv_post_deleted on public.yv_posts;
create trigger yv_post_deleted after delete on public.yv_posts
  for each row execute function public.yv_on_post_delete();

notify pgrst, 'reload schema';


-- ========== Comment replies, likes, pins and mentions ==========
-- ---------- Replies and pins ----------
alter table public.yv_comments add column if not exists parent uuid references public.yv_comments (id) on delete cascade;
alter table public.yv_comments add column if not exists pinned boolean not null default false;
create index if not exists yv_comments_parent on public.yv_comments (parent);

-- A person chooses only the words, the GIF and what they reply to. The time, the id and
-- "pinned" are set by the database, so nobody can pin their own comment or change its date.
revoke insert on public.yv_comments from authenticated;
grant insert (user_id, content, body, gif, parent) on public.yv_comments to authenticated;

-- A reply must answer a comment on the same video or cut. A reply to a reply joins the same
-- thread, so threads are one level deep.
create or replace function public.yv_check_reply()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  up record;
begin
  new.pinned := false;
  if new.parent is not null then
    select c.content, c.parent into up from public.yv_comments c where c.id = new.parent;
    if not found or up.content <> new.content then
      raise exception 'yv_reply_parent' using errcode = 'check_violation';
    end if;
    if up.parent is not null then new.parent := up.parent; end if;
  end if;
  return new;
end;
$$;
revoke all on function public.yv_check_reply() from public, anon, authenticated;

drop trigger if exists yv_check_reply on public.yv_comments;
create trigger yv_check_reply before insert on public.yv_comments
  for each row execute function public.yv_check_reply();

-- Only the owner of the video or cut can pin, and only one comment at a time.
create or replace function public.yv_pin_comment(comment uuid, pin boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := auth.uid();
  target record;
begin
  select c.content, c.parent into target from public.yv_comments c where c.id = comment;
  if not found then
    raise exception 'yv_comment_missing' using errcode = 'no_data_found';
  end if;
  if me is null or public.yv_content_owner(target.content) is distinct from me then
    raise exception 'yv_not_owner' using errcode = '42501';
  end if;
  if target.parent is not null then
    raise exception 'yv_pin_reply' using errcode = 'check_violation';
  end if;
  update public.yv_comments c set pinned = false where c.content = target.content and c.pinned;
  if pin then
    update public.yv_comments c set pinned = true where c.id = comment;
  end if;
end;
$$;
revoke all on function public.yv_pin_comment(uuid, boolean) from public;
grant execute on function public.yv_pin_comment(uuid, boolean) to authenticated;

-- ---------- Likes on comments ----------
create table if not exists public.yv_comment_likes (
  comment uuid not null references public.yv_comments (id) on delete cascade,
  user_id uuid not null default auth.uid() references public.yv_channels (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (comment, user_id)          -- one like per person per comment
);

alter table public.yv_comment_likes enable row level security;

-- A person sees, adds and removes only their own likes. Totals come from the function below.
drop policy if exists "yv_comment_likes_read_own" on public.yv_comment_likes;
create policy "yv_comment_likes_read_own" on public.yv_comment_likes
  for select to authenticated using (auth.uid() = user_id);

drop policy if exists "yv_comment_likes_insert_own" on public.yv_comment_likes;
create policy "yv_comment_likes_insert_own" on public.yv_comment_likes
  for insert to authenticated with check (auth.uid() = user_id);

drop policy if exists "yv_comment_likes_delete_own" on public.yv_comment_likes;
create policy "yv_comment_likes_delete_own" on public.yv_comment_likes
  for delete to authenticated using (auth.uid() = user_id);

revoke all on public.yv_comment_likes from anon, authenticated;
grant select, delete on public.yv_comment_likes to authenticated;
grant insert (comment, user_id) on public.yv_comment_likes to authenticated;

-- How many likes each comment has, and whether the person asking liked it. Names nobody.
create or replace function public.yv_comment_likes(ids uuid[])
returns table (comment uuid, likes integer, mine boolean)
language sql
stable
security definer
set search_path = ''
as $$
  select k.id,
         (select count(*)::integer from public.yv_comment_likes l where l.comment = k.id),
         exists (select 1 from public.yv_comment_likes l where l.comment = k.id and l.user_id = auth.uid())
  from unnest(ids[1:300]) as k (id);
$$;
revoke all on function public.yv_comment_likes(uuid[]) from public;
grant execute on function public.yv_comment_likes(uuid[]) to anon, authenticated;

-- ---------- Notifications for replies and @mentions ----------
alter table public.yv_notifications drop constraint if exists yv_notifications_kind_check;
alter table public.yv_notifications add constraint yv_notifications_kind_check
  check (kind in ('like', 'comment', 'friend_request', 'friend_accepted', 'subscribe', 'new_post', 'reply', 'mention', 'share'));

create index if not exists yv_channels_handle_lower on public.yv_channels (lower(handle));

-- One comment tells each person once at most: the person replied to, then the owner of the
-- post, then up to five people mentioned with @handle. A handle shared by several channels
-- tells nobody, and nobody is told about a private video they cannot open.
create or replace function public.yv_on_comment()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  post_owner uuid := public.yv_content_owner(new.content);
  short text := case when new.gif is not null then 'GIF' else left(new.body, 120) end;
  told uuid[] := array[new.user_id];
  parent_author uuid;
  hidden boolean := false;
  tag text;
  who uuid;
  matches integer;
begin
  if new.parent is not null then
    select c.user_id into parent_author from public.yv_comments c where c.id = new.parent;
    if parent_author is not null and parent_author <> all (told) then
      insert into public.yv_notifications (recipient, actor, kind, content, detail)
        values (parent_author, new.user_id, 'reply', new.content, short);
      told := told || parent_author;
    end if;
  end if;
  if post_owner is not null and post_owner <> all (told) then
    insert into public.yv_notifications (recipient, actor, kind, content, detail)
      values (post_owner, new.user_id, 'comment', new.content, short);
    told := told || post_owner;
  end if;
  if new.gif is null and position('@' in new.body) > 0 then
    if post_owner is not null then
      select coalesce(to_jsonb(p) ->> 'visibility', 'public') = 'private' into hidden
      from public.yv_posts p
      where p.owner = post_owner and p.kind = split_part(new.content, ':', 1)
        and p.local_id = substr(new.content, char_length(split_part(new.content, ':', 1)) + 39)
      limit 1;
    end if;
    if not coalesce(hidden, false) then
      for tag in
        select distinct lower(rtrim(m[1], '.-')) from regexp_matches(new.body, '@([A-Za-z0-9_.-]{1,40})', 'g') as m limit 5
      loop
        select (array_agg(c.id))[1], count(*)::integer into who, matches
        from public.yv_channels c where lower(c.handle) = tag;
        if matches = 1 and who <> all (told) then
          insert into public.yv_notifications (recipient, actor, kind, content, detail)
            values (who, new.user_id, 'mention', new.content, short);
          told := told || who;
        end if;
      end loop;
    end if;
  end if;
  return new;
end;
$$;
revoke all on function public.yv_on_comment() from public, anon, authenticated;

-- ---------- Phone notifications ----------
-- The push function words each kind of notification. Until the newest function code is
-- deployed it does not know "reply" and "mention", so those two wait (they still appear in
-- the bell). The function marks itself as up to date the first time the new code runs.
do $$
begin
  if to_regclass('public.yv_push_private') is not null then
    alter table public.yv_push_private add column if not exists function_version integer not null default 1;
  end if;
end $$;

create or replace function public.yv_on_notification_push()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  settings record;
begin
  begin
    select push_url, hook_secret, function_version into settings from public.yv_push_private where id = 1;
    if new.kind in ('reply', 'mention') and coalesce(settings.function_version, 1) < 2 then
      return new;
    end if;
    if new.kind = 'share' and coalesce(settings.function_version, 1) < 3 then
      return new;
    end if;
    if settings.push_url is not null and to_regproc('net.http_post') is not null then
      execute 'select net.http_post(url := $1, body := $2, headers := $3)'
        using settings.push_url,
              jsonb_build_object('id', new.id),
              jsonb_build_object('Content-Type', 'application/json', 'x-yv-hook', settings.hook_secret);
    end if;
  exception when others then
    null;
  end;
  return new;
end;
$$;
revoke all on function public.yv_on_notification_push() from public, anon, authenticated;

notify pgrst, 'reload schema';


-- ========== Community posts, playlists and sharing ==========
-- ---------- Posts on a channel ----------
create table if not exists public.yv_community_posts (
  id uuid primary key default gen_random_uuid(),
  owner uuid not null default auth.uid() references public.yv_channels (id) on delete cascade,
  body text not null default '' check (char_length(body) <= 1000),
  image_url text check (image_url is null or (char_length(image_url) <= 400 and image_url ~ '^https?://')),
  poll jsonb check (poll is null or (jsonb_typeof(poll) = 'array' and jsonb_array_length(poll) between 2 and 5)),
  created_at timestamptz not null default now(),
  check (char_length(btrim(body)) > 0 or image_url is not null or poll is not null)     -- never empty
);
create index if not exists yv_community_posts_owner on public.yv_community_posts (owner, created_at desc);

alter table public.yv_community_posts enable row level security;

-- Everyone can read posts; a person can only add and delete their own. Posts are not edited,
-- so a poll cannot be changed after people voted.
drop policy if exists "yv_community_posts_read" on public.yv_community_posts;
create policy "yv_community_posts_read" on public.yv_community_posts
  for select using (true);

drop policy if exists "yv_community_posts_insert_own" on public.yv_community_posts;
create policy "yv_community_posts_insert_own" on public.yv_community_posts
  for insert to authenticated with check (auth.uid() = owner);

drop policy if exists "yv_community_posts_delete_own" on public.yv_community_posts;
create policy "yv_community_posts_delete_own" on public.yv_community_posts
  for delete to authenticated using (auth.uid() = owner);

revoke all on public.yv_community_posts from anon, authenticated;
grant select on public.yv_community_posts to anon, authenticated;
grant insert (owner, body, image_url, poll) on public.yv_community_posts to authenticated;
grant delete on public.yv_community_posts to authenticated;

-- Every poll choice is a short piece of text.
create or replace function public.yv_check_post()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  choice jsonb;
begin
  if new.poll is not null then
    for choice in select * from jsonb_array_elements(new.poll) loop
      if jsonb_typeof(choice) <> 'string' or char_length(btrim(choice #>> '{}')) not between 1 and 80 then
        raise exception 'yv_poll_choice' using errcode = 'check_violation';
      end if;
    end loop;
  end if;
  return new;
end;
$$;
drop trigger if exists yv_check_post on public.yv_community_posts;
create trigger yv_check_post before insert on public.yv_community_posts
  for each row execute function public.yv_check_post();

-- ---------- Poll votes ----------
create table if not exists public.yv_poll_votes (
  post uuid not null references public.yv_community_posts (id) on delete cascade,
  user_id uuid not null default auth.uid() references public.yv_channels (id) on delete cascade,
  choice smallint not null check (choice between 0 and 4),
  created_at timestamptz not null default now(),
  primary key (post, user_id)             -- one vote per person per poll
);

alter table public.yv_poll_votes enable row level security;

-- A person sees, casts and takes back only their own vote. Totals come from the function below.
drop policy if exists "yv_poll_votes_read_own" on public.yv_poll_votes;
create policy "yv_poll_votes_read_own" on public.yv_poll_votes
  for select to authenticated using (auth.uid() = user_id);

drop policy if exists "yv_poll_votes_insert_own" on public.yv_poll_votes;
create policy "yv_poll_votes_insert_own" on public.yv_poll_votes
  for insert to authenticated with check (auth.uid() = user_id);

drop policy if exists "yv_poll_votes_delete_own" on public.yv_poll_votes;
create policy "yv_poll_votes_delete_own" on public.yv_poll_votes
  for delete to authenticated using (auth.uid() = user_id);

revoke all on public.yv_poll_votes from anon, authenticated;
grant select, delete on public.yv_poll_votes to authenticated;
grant insert (post, user_id, choice) on public.yv_poll_votes to authenticated;

-- The vote must be for a choice the poll really has.
create or replace function public.yv_check_vote()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  choices integer;
begin
  select jsonb_array_length(p.poll) into choices from public.yv_community_posts p where p.id = new.post;
  if choices is null or new.choice >= choices then
    raise exception 'yv_poll_vote' using errcode = 'check_violation';
  end if;
  return new;
end;
$$;
revoke all on function public.yv_check_vote() from public, anon, authenticated;
drop trigger if exists yv_check_vote on public.yv_poll_votes;
create trigger yv_check_vote before insert on public.yv_poll_votes
  for each row execute function public.yv_check_vote();

-- Votes per choice for each poll, and the choice of the person asking. Names nobody.
create or replace function public.yv_poll_results(ids uuid[])
returns table (post uuid, votes integer[], mine smallint)
language sql
stable
security definer
set search_path = ''
as $$
  select p.id,
         array(select (select count(*)::integer from public.yv_poll_votes v where v.post = p.id and v.choice = o.n)
               from generate_series(0, jsonb_array_length(p.poll) - 1) as o (n) order by o.n),
         (select v.choice from public.yv_poll_votes v where v.post = p.id and v.user_id = auth.uid())
  from public.yv_community_posts p
  where p.id = any (ids[1:100]) and p.poll is not null;
$$;
revoke all on function public.yv_poll_results(uuid[]) from public;
grant execute on function public.yv_poll_results(uuid[]) to anon, authenticated;

-- ---------- Community messages on a channel ----------
create table if not exists public.yv_community_messages (
  id uuid primary key default gen_random_uuid(),
  channel uuid not null references public.yv_channels (id) on delete cascade,
  user_id uuid not null default auth.uid() references public.yv_channels (id) on delete cascade,
  body text not null check (char_length(btrim(body)) between 1 and 500),
  created_at timestamptz not null default now()
);
create index if not exists yv_community_messages_channel on public.yv_community_messages (channel, created_at desc);

alter table public.yv_community_messages enable row level security;

-- Messages show (and can be written) only while the channel's owner keeps the community
-- public; the owner always sees and can write. A message can be deleted by its writer or by
-- the channel's owner.
drop policy if exists "yv_community_messages_read" on public.yv_community_messages;
create policy "yv_community_messages_read" on public.yv_community_messages
  for select using (exists (select 1 from public.yv_channels c
                            where c.id = channel and (c.community_public or c.id = auth.uid())));

drop policy if exists "yv_community_messages_insert" on public.yv_community_messages;
create policy "yv_community_messages_insert" on public.yv_community_messages
  for insert to authenticated
  with check (auth.uid() = user_id
              and exists (select 1 from public.yv_channels c
                          where c.id = channel and (c.community_public or c.id = auth.uid())));

drop policy if exists "yv_community_messages_delete" on public.yv_community_messages;
create policy "yv_community_messages_delete" on public.yv_community_messages
  for delete to authenticated using (auth.uid() = user_id or auth.uid() = channel);

revoke all on public.yv_community_messages from anon, authenticated;
grant select on public.yv_community_messages to anon, authenticated;
grant insert (channel, user_id, body) on public.yv_community_messages to authenticated;
grant delete on public.yv_community_messages to authenticated;

-- ---------- Playlists ----------
create table if not exists public.yv_playlists (
  id uuid primary key default gen_random_uuid(),
  owner uuid not null default auth.uid() references public.yv_channels (id) on delete cascade,
  title text not null check (char_length(btrim(title)) between 1 and 100),
  visibility text not null default 'private' check (visibility in ('public', 'private')),
  created_at timestamptz not null default now()
);
create index if not exists yv_playlists_owner on public.yv_playlists (owner, created_at desc);

create table if not exists public.yv_playlist_items (
  playlist uuid not null references public.yv_playlists (id) on delete cascade,
  content text not null check (char_length(content) between 3 and 300),
  title text not null default '' check (char_length(title) <= 200),
  picture text check (picture is null or (char_length(picture) <= 400 and picture ~ '^https?://')),
  added_at timestamptz not null default now(),
  primary key (playlist, content)         -- a video is in a playlist once
);

alter table public.yv_playlists enable row level security;
alter table public.yv_playlist_items enable row level security;

-- A private playlist is seen only by its owner; a public one by everyone. Only the owner
-- changes a playlist or what is in it.
drop policy if exists "yv_playlists_read" on public.yv_playlists;
create policy "yv_playlists_read" on public.yv_playlists
  for select using (visibility = 'public' or auth.uid() = owner);

drop policy if exists "yv_playlists_insert_own" on public.yv_playlists;
create policy "yv_playlists_insert_own" on public.yv_playlists
  for insert to authenticated with check (auth.uid() = owner);

drop policy if exists "yv_playlists_update_own" on public.yv_playlists;
create policy "yv_playlists_update_own" on public.yv_playlists
  for update to authenticated using (auth.uid() = owner) with check (auth.uid() = owner);

drop policy if exists "yv_playlists_delete_own" on public.yv_playlists;
create policy "yv_playlists_delete_own" on public.yv_playlists
  for delete to authenticated using (auth.uid() = owner);

drop policy if exists "yv_playlist_items_read" on public.yv_playlist_items;
create policy "yv_playlist_items_read" on public.yv_playlist_items
  for select using (exists (select 1 from public.yv_playlists p
                            where p.id = playlist and (p.visibility = 'public' or p.owner = auth.uid())));

drop policy if exists "yv_playlist_items_insert_own" on public.yv_playlist_items;
create policy "yv_playlist_items_insert_own" on public.yv_playlist_items
  for insert to authenticated
  with check (exists (select 1 from public.yv_playlists p where p.id = playlist and p.owner = auth.uid()));

drop policy if exists "yv_playlist_items_delete_own" on public.yv_playlist_items;
create policy "yv_playlist_items_delete_own" on public.yv_playlist_items
  for delete to authenticated
  using (exists (select 1 from public.yv_playlists p where p.id = playlist and p.owner = auth.uid()));

revoke all on public.yv_playlists from anon, authenticated;
grant select on public.yv_playlists to anon, authenticated;
grant insert (owner, title, visibility) on public.yv_playlists to authenticated;
grant update (title, visibility) on public.yv_playlists to authenticated;
grant delete on public.yv_playlists to authenticated;

revoke all on public.yv_playlist_items from anon, authenticated;
grant select on public.yv_playlist_items to anon, authenticated;
grant insert (playlist, content, title, picture) on public.yv_playlist_items to authenticated;
grant delete on public.yv_playlist_items to authenticated;

-- Sensible ceilings: 100 playlists per person, 500 videos per playlist.
create or replace function public.yv_check_playlist()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_table_name = 'yv_playlists' then
    if (select count(*) from public.yv_playlists p where p.owner = new.owner) >= 100 then
      raise exception 'yv_playlists_full' using errcode = 'check_violation';
    end if;
  elsif (select count(*) from public.yv_playlist_items i where i.playlist = new.playlist) >= 500 then
    raise exception 'yv_playlist_full' using errcode = 'check_violation';
  end if;
  return new;
end;
$$;
revoke all on function public.yv_check_playlist() from public, anon, authenticated;
drop trigger if exists yv_check_playlist on public.yv_playlists;
create trigger yv_check_playlist before insert on public.yv_playlists
  for each row execute function public.yv_check_playlist();
drop trigger if exists yv_check_playlist_item on public.yv_playlist_items;
create trigger yv_check_playlist_item before insert on public.yv_playlist_items
  for each row execute function public.yv_check_playlist();

-- ---------- Sending a video or cut to a friend ----------
create table if not exists public.yv_shares (
  id uuid primary key default gen_random_uuid(),
  sender uuid not null default auth.uid() references public.yv_channels (id) on delete cascade,
  recipient uuid not null references public.yv_channels (id) on delete cascade,
  content text not null check (char_length(content) between 3 and 300),
  created_at timestamptz not null default now(),
  unique (sender, recipient, content),    -- the same thing is sent to the same friend once
  check (sender <> recipient)
);

alter table public.yv_shares enable row level security;

-- Only to people you are friends with (an accepted friend request, either way round).
drop policy if exists "yv_shares_read_own" on public.yv_shares;
create policy "yv_shares_read_own" on public.yv_shares
  for select to authenticated using (auth.uid() = sender or auth.uid() = recipient);

drop policy if exists "yv_shares_insert_friend" on public.yv_shares;
create policy "yv_shares_insert_friend" on public.yv_shares
  for insert to authenticated
  with check (auth.uid() = sender
              and exists (select 1 from public.yv_friend_requests f
                          where f.status = 'accepted'
                            and ((f.sender = auth.uid() and f.recipient = yv_shares.recipient)
                              or (f.recipient = auth.uid() and f.sender = yv_shares.recipient))));

revoke all on public.yv_shares from anon, authenticated;
grant select on public.yv_shares to authenticated;
grant insert (sender, recipient, content) on public.yv_shares to authenticated;

alter table public.yv_notifications drop constraint if exists yv_notifications_kind_check;
alter table public.yv_notifications add constraint yv_notifications_kind_check
  check (kind in ('like', 'comment', 'friend_request', 'friend_accepted', 'subscribe', 'new_post', 'reply', 'mention', 'share'));

-- The friend is told. A private video cannot be sent: the friend could not open it.
create or replace function public.yv_on_share()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  post_owner uuid := public.yv_content_owner(new.content);
  hidden boolean := false;
begin
  if post_owner is not null then
    select coalesce(to_jsonb(p) ->> 'visibility', 'public') = 'private' into hidden
    from public.yv_posts p
    where p.owner = post_owner and p.kind = split_part(new.content, ':', 1)
      and p.local_id = substr(new.content, char_length(split_part(new.content, ':', 1)) + 39)
    limit 1;
  end if;
  if coalesce(hidden, false) then
    raise exception 'yv_share_private' using errcode = 'check_violation';
  end if;
  insert into public.yv_notifications (recipient, actor, kind, content) values (new.recipient, new.sender, 'share', new.content);
  return new;
end;
$$;
revoke all on function public.yv_on_share() from public, anon, authenticated;
drop trigger if exists yv_on_share on public.yv_shares;
create trigger yv_on_share before insert on public.yv_shares
  for each row execute function public.yv_on_share();

-- ---------- YemTrending and discovery (also in supabase-trending.sql) ----------
create or replace function public.yv_discover()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with me as (select auth.uid() as id),
  open_posts as (
    select p.kind || ':' || p.owner || ':' || p.local_id as key
    from public.yv_posts p
    where coalesce(to_jsonb(p) ->> 'visibility', 'public') = 'public'
  ),
  v as (select content, count(*)::int as n from public.yv_views where day >= current_date - 6 group by content),
  l as (select content, count(*)::int as n from public.yv_likes where created_at > now() - interval '7 days' group by content),
  c as (select content, count(*)::int as n from public.yv_comments where created_at > now() - interval '7 days' group by content),
  keys as (select content from v union select content from l union select content from c),
  trending as (
    select k.content as key, coalesce(v.n, 0) as views, coalesce(l.n, 0) as likes, coalesce(c.n, 0) as comments
    from keys k
    left join v on v.content = k.content
    left join l on l.content = k.content
    left join c on c.content = k.content
    where k.content ~ '^(video|cut):sample:' or k.content in (select key from open_posts)
    order by coalesce(v.n, 0) + 3 * coalesce(l.n, 0) + 2 * coalesce(c.n, 0) desc, k.content
    limit 40
  ),
  totals as (select channel, count(*)::int as n from public.yv_subscriptions group by channel),
  gains as (select channel, count(*)::int as n from public.yv_subscriptions where created_at > now() - interval '14 days' group by channel),
  creators as (
    select ch.id, ch.name, ch.handle, ch.look ->> 'avatar' as avatar, ch.look ->> 'accent' as accent, t.n as subscribers
    from totals t join public.yv_channels ch on ch.id = t.channel
    order by t.n desc, ch.name limit 12
  ),
  rising as (
    select ch.id, ch.name, ch.handle, ch.look ->> 'avatar' as avatar, ch.look ->> 'accent' as accent,
           coalesce(t.n, 0) as subscribers, g.n as gained
    from gains g join public.yv_channels ch on ch.id = g.channel left join totals t on t.channel = g.channel
    order by g.n desc, ch.name limit 12
  ),
  my_keys as (
    select content from (
      select content, created_at as at from public.yv_likes, me where user_id = me.id
      union all
      select content, created_at as at from public.yv_views, me where me.id is not null and viewer = me.id::text and day >= current_date - 90
    ) mine order by at desc limit 300
  )
  select jsonb_build_object(
    'trending', coalesce((select jsonb_agg(to_jsonb(t)) from trending t), '[]'::jsonb),
    'creators', coalesce((select jsonb_agg(to_jsonb(x)) from creators x), '[]'::jsonb),
    'rising',   coalesce((select jsonb_agg(to_jsonb(x)) from rising x), '[]'::jsonb),
    'mine', case when (select id from me) is null then null else jsonb_build_object(
      'keys', coalesce((select jsonb_agg(distinct content) from my_keys), '[]'::jsonb),
      'channels', coalesce((select jsonb_agg(s.channel) from public.yv_subscriptions s, me where s.subscriber = me.id), '[]'::jsonb)) end
  );
$$;
revoke all on function public.yv_discover() from public;
grant execute on function public.yv_discover() to anon, authenticated;

-- ---------- Achievements (also in supabase-achievements.sql) ----------
create or replace function public.yv_achievements(ids uuid[])
returns table (channel uuid, posts integer, subscribers integer, badges jsonb)
language sql
stable
security definer
set search_path = ''
as $$
  with wanted as (select distinct id from unnest(ids[1:50]) as id),
  found as (select ch.id from public.yv_channels ch join wanted w on w.id = ch.id),
  p as (
    select pp.owner, count(*)::int as n from public.yv_posts pp
    where pp.owner in (select id from found) and coalesce(to_jsonb(pp) ->> 'visibility', 'public') = 'public'
    group by pp.owner
  ),
  s as (select ss.channel, count(*)::int as n from public.yv_subscriptions ss where ss.channel in (select id from found) group by ss.channel)
  select f.id, coalesce(p.n, 0), coalesce(s.n, 0),
    (select jsonb_agg(jsonb_build_object('id', b.id, 'need', b.need, 'have', least(b.have, b.need), 'earned', b.have >= b.need) order by b.ord)
     from (values (1, 'beginner', 1, 1),
                  (2, 'rising', 5, coalesce(p.n, 0)),
                  (3, 'active', 25, coalesce(p.n, 0)),
                  (4, 'popular', 100, coalesce(s.n, 0)),
                  (5, 'elite', 1000, coalesce(s.n, 0)),
                  (6, 'legend', 10000, coalesce(s.n, 0))) as b(ord, id, need, have))
  from found f left join p on p.owner = f.id left join s on s.channel = f.id;
$$;
revoke all on function public.yv_achievements(uuid[]) from public;
grant execute on function public.yv_achievements(uuid[]) to anon, authenticated;

notify pgrst, 'reload schema';

-- ========== Collaboration invitations and announcements (also in supabase-collabs.sql) ==========
-- YemVideo: collaboration invitations and platform announcements (stage 7).
-- Run once in Supabase > SQL Editor. Safe to run again. Run it after the other setup files.
--
-- To make an announcement: Supabase > Table Editor > yv_announcements > Insert row,
-- fill in "title" (and "body" if you like). Everyone with an account gets it in the bell.
-- Deleting the row takes it out of everyone's bell again. Only you can do this: the app
-- itself has no permission to add, change or delete announcements.

-- An announcement comes from the platform, not from a person.
alter table public.yv_notifications alter column actor drop not null;

alter table public.yv_notifications drop constraint if exists yv_notifications_kind_check;
alter table public.yv_notifications add constraint yv_notifications_kind_check
  check (kind in ('like', 'comment', 'friend_request', 'friend_accepted', 'subscribe', 'new_post', 'reply', 'mention', 'share',
                  'collab_invite', 'collab_accepted', 'announcement'));

-- ----- Collaboration invitations -----
create table if not exists public.yv_collabs (
  id uuid primary key default gen_random_uuid(),
  sender uuid not null references public.yv_channels (id) on delete cascade,
  recipient uuid not null references public.yv_channels (id) on delete cascade,
  content text not null,
  note text not null default '' check (char_length(note) <= 200),
  status text not null default 'pending' check (status in ('pending', 'accepted', 'declined')),
  created_at timestamptz not null default now(),
  unique (sender, recipient, content),
  check (sender <> recipient)
);
create index if not exists yv_collabs_content on public.yv_collabs (content);
create index if not exists yv_collabs_recipient on public.yv_collabs (recipient);

alter table public.yv_collabs enable row level security;

-- The two people involved see an invitation; everyone sees accepted ones (they are shown on the video).
drop policy if exists "yv_collabs_read" on public.yv_collabs;
create policy "yv_collabs_read" on public.yv_collabs
  for select using (status = 'accepted' or sender = auth.uid() or recipient = auth.uid());

drop policy if exists "yv_collabs_invite" on public.yv_collabs;
create policy "yv_collabs_invite" on public.yv_collabs
  for insert to authenticated with check (sender = auth.uid());

-- Only the invited person answers.
drop policy if exists "yv_collabs_answer" on public.yv_collabs;
create policy "yv_collabs_answer" on public.yv_collabs
  for update to authenticated using (recipient = auth.uid()) with check (recipient = auth.uid());

-- Either side can take it away again.
drop policy if exists "yv_collabs_remove" on public.yv_collabs;
create policy "yv_collabs_remove" on public.yv_collabs
  for delete to authenticated using (sender = auth.uid() or recipient = auth.uid());

revoke all on public.yv_collabs from anon, authenticated;
grant select on public.yv_collabs to anon, authenticated;
grant insert (recipient, content, note) on public.yv_collabs to authenticated;
grant update (status) on public.yv_collabs to authenticated;
grant delete on public.yv_collabs to authenticated;

-- An invitation is always for your own public or unlisted video or cut, starts as "pending",
-- and the invited person is told once.
create or replace function public.yv_on_collab_invite()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  found boolean;
begin
  new.sender := coalesce(auth.uid(), new.sender);
  new.status := 'pending';
  new.created_at := now();
  new.note := btrim(coalesce(new.note, ''));
  select true into found from public.yv_posts p
   where p.owner = new.sender
     and new.content = p.kind || ':' || p.owner::text || ':' || p.local_id
     and coalesce(to_jsonb(p) ->> 'visibility', 'public') <> 'private'
   limit 1;
  if not coalesce(found, false) then
    raise exception 'yv_collab_not_yours' using errcode = 'check_violation';
  end if;
  if (select count(*) from public.yv_collabs c where c.content = new.content) >= 10 then
    raise exception 'yv_collab_full' using errcode = 'check_violation';
  end if;
  insert into public.yv_notifications (recipient, actor, kind, content, detail)
  values (new.recipient, new.sender, 'collab_invite', new.content, nullif(new.note, ''));
  return new;
end;
$$;
revoke all on function public.yv_on_collab_invite() from public, anon, authenticated;
drop trigger if exists yv_on_collab_invite on public.yv_collabs;
create trigger yv_on_collab_invite before insert on public.yv_collabs
  for each row execute function public.yv_on_collab_invite();

-- An invitation is answered once. Accepting tells the person who invited.
create or replace function public.yv_on_collab_answer()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.status = old.status then
    return new;
  end if;
  if old.status <> 'pending' or new.status = 'pending' then
    raise exception 'yv_collab_answered' using errcode = 'check_violation';
  end if;
  if new.status = 'accepted' then
    insert into public.yv_notifications (recipient, actor, kind, content)
    values (new.sender, new.recipient, 'collab_accepted', new.content);
  end if;
  return new;
end;
$$;
revoke all on function public.yv_on_collab_answer() from public, anon, authenticated;
drop trigger if exists yv_on_collab_answer on public.yv_collabs;
create trigger yv_on_collab_answer before update on public.yv_collabs
  for each row execute function public.yv_on_collab_answer();

-- Taking an invitation away also takes its notifications away.
create or replace function public.yv_on_collab_remove()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.yv_notifications n
   where n.content = old.content
     and ((n.kind = 'collab_invite' and n.recipient = old.recipient and n.actor = old.sender)
       or (n.kind = 'collab_accepted' and n.recipient = old.sender and n.actor = old.recipient));
  return old;
end;
$$;
revoke all on function public.yv_on_collab_remove() from public, anon, authenticated;
drop trigger if exists yv_on_collab_remove on public.yv_collabs;
create trigger yv_on_collab_remove after delete on public.yv_collabs
  for each row execute function public.yv_on_collab_remove();

-- A deleted video takes its invitations with it; a video made private drops out of sight
-- on its own (the app only shows collaborators on videos people can open).
create or replace function public.yv_on_post_delete_collabs()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.yv_collabs where content = old.kind || ':' || old.owner::text || ':' || old.local_id;
  return old;
end;
$$;
revoke all on function public.yv_on_post_delete_collabs() from public, anon, authenticated;
drop trigger if exists yv_on_post_delete_collabs on public.yv_posts;
create trigger yv_on_post_delete_collabs after delete on public.yv_posts
  for each row execute function public.yv_on_post_delete_collabs();

-- ----- Platform announcements -----
create table if not exists public.yv_announcements (
  id uuid primary key default gen_random_uuid(),
  title text not null check (char_length(btrim(title)) between 1 and 80),
  body text not null default '' check (char_length(body) <= 300),
  created_at timestamptz not null default now()
);
alter table public.yv_announcements enable row level security;
drop policy if exists "yv_announcements_read" on public.yv_announcements;
create policy "yv_announcements_read" on public.yv_announcements for select using (true);
-- Reading only. Nobody can write through the app; the owner writes in the Supabase dashboard.
revoke all on public.yv_announcements from anon, authenticated;
grant select on public.yv_announcements to anon, authenticated;

-- A new announcement goes into every account's bell, once.
create or replace function public.yv_on_announcement()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.yv_notifications (recipient, actor, kind, content, detail)
  select ch.id, null, 'announcement', 'announcement:' || new.id::text,
         btrim(new.title) || case when btrim(new.body) <> '' then E'\n' || btrim(new.body) else '' end
  from public.yv_channels ch
  where not exists (select 1 from public.yv_notifications n
                     where n.recipient = ch.id and n.content = 'announcement:' || new.id::text);
  return new;
end;
$$;
revoke all on function public.yv_on_announcement() from public, anon, authenticated;
drop trigger if exists yv_on_announcement on public.yv_announcements;
create trigger yv_on_announcement after insert on public.yv_announcements
  for each row execute function public.yv_on_announcement();

create or replace function public.yv_on_announcement_delete()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.yv_notifications where kind = 'announcement' and content = 'announcement:' || old.id::text;
  return old;
end;
$$;
revoke all on function public.yv_on_announcement_delete() from public, anon, authenticated;
drop trigger if exists yv_on_announcement_delete on public.yv_announcements;
create trigger yv_on_announcement_delete after delete on public.yv_announcements
  for each row execute function public.yv_on_announcement_delete();

-- Push: the new kinds wait until the newest yv-push function code is deployed (they still
-- show in the bell straight away).
do $$
begin
  if to_regclass('public.yv_push_private') is not null then
    alter table public.yv_push_private add column if not exists function_version integer not null default 1;
  end if;
end $$;

create or replace function public.yv_on_notification_push()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  settings record;
begin
  begin
    select push_url, hook_secret, function_version into settings from public.yv_push_private where id = 1;
    if new.kind in ('reply', 'mention') and coalesce(settings.function_version, 1) < 2 then
      return new;
    end if;
    if new.kind = 'share' and coalesce(settings.function_version, 1) < 3 then
      return new;
    end if;
    if new.kind in ('collab_invite', 'collab_accepted', 'announcement') and coalesce(settings.function_version, 1) < 4 then
      return new;
    end if;
    if settings.push_url is not null and to_regproc('net.http_post') is not null then
      execute 'select net.http_post(url := $1, body := $2, headers := $3)'
        using settings.push_url,
              jsonb_build_object('id', new.id),
              jsonb_build_object('Content-Type', 'application/json', 'x-yv-hook', settings.hook_secret);
    end if;
  exception when others then
    null;
  end;
  return new;
end;
$$;
revoke all on function public.yv_on_notification_push() from public, anon, authenticated;

notify pgrst, 'reload schema';
