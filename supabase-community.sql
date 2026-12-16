-- YemVideo: community posts (text, pictures, polls), channel community messages, playlists,
-- and sending a video to a friend. Adds to a project that is already set up. Nothing is erased.
-- Run supabase-comments.sql first if you have not yet.
-- Supabase -> SQL Editor -> New query -> paste this whole file -> Run.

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

-- ---------- Phone notifications ----------
-- "X sent you a video" is only pushed to phones once the newest push function code is
-- deployed (it knows the wording). Until then it still appears in the bell.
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
