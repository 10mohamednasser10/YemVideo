-- YemVideo: achievements (badges).
-- Run this once in Supabase: SQL Editor > New query > paste > Run. Running it again is safe.
-- It adds no tables. A badge is never stored and nobody can give one to themselves:
-- each time the app asks, the database counts the channel's public videos and cuts and
-- its subscribers, and works out the badges from those counts.
--   Beginner         an account exists
--   Rising Creator   5 public videos or cuts
--   Active Creator   25 public videos or cuts
--   Popular Creator  100 subscribers
--   Elite Creator    1,000 subscribers
--   Legend           10,000 subscribers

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
