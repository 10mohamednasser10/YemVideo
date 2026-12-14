-- YemVideo: adds real view counts to a project that is already set up. Nothing is erased.
-- Supabase -> SQL Editor -> New query -> paste this whole file -> Run.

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

notify pgrst, 'reload schema';
