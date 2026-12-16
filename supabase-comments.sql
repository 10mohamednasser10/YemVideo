-- YemVideo: comment replies, likes on comments, pinned comments and @mentions.
-- Adds to a project that is already set up. Nothing is erased.
-- Supabase -> SQL Editor -> New query -> paste this whole file -> Run.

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
