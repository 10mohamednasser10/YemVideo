-- YemVideo: YemStudio (the creator dashboard). Adds to a project that is already set up. Nothing is erased.
-- Supabase -> SQL Editor -> New query -> paste this whole file -> Run.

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
