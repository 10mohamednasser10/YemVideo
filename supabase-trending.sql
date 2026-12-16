-- YemVideo: YemTrending and discovery.
-- Run this once in Supabase: SQL Editor > New query > paste > Run. Running it again is safe.
-- It adds no tables. It adds one function that reads totals that already exist:
--   * which videos and cuts got the most views, likes and comments in the last 7 days
--   * which channels have the most subscribers, and which gained the most in the last 14 days
--   * for the person asking (only for them): what they liked and watched, and who they subscribe to,
--     so the app can recommend more of the same.
-- It never gives out who watched or liked what, only totals.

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

notify pgrst, 'reload schema';
