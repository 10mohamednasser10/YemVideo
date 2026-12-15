-- YemVideo: shows why phone notifications are or are not being sent.
-- Run it in the Supabase SQL Editor and look at the table of results. It changes nothing
-- and shows no secret keys.
drop table if exists yv_push_report;
create temp table yv_push_report (step int, what text, result text);

do $$
declare
  last_reply record;
begin
  insert into yv_push_report
    select 1, 'Address the database sends to', coalesce(push_url, 'missing') from public.yv_push_private;
  insert into yv_push_report
    select 2, 'Signing key made by the function', case when vapid_public is not null then 'yes' else 'NO - the function has never answered' end
    from public.yv_push_private;
  insert into yv_push_report
    select 3, 'Phones registered for push', count(*)::text from public.yv_push_subscriptions;
  insert into yv_push_report
    select 4, 'Notifications made in the last 24 hours', count(*)::text from public.yv_notifications where created_at > now() - interval '1 day';
  insert into yv_push_report
    select 5, 'Push trigger on notifications', case when exists (
      select 1 from pg_trigger where tgname = 'yv_on_notification_push' and not tgisinternal) then 'yes' else 'NO - run supabase-push.sql' end;
  insert into yv_push_report
    select 6, 'Database can make web requests (pg_net)', case when exists (
      select 1 from pg_extension where extname = 'pg_net') then 'yes' else 'NO - turn on pg_net under Database > Extensions' end;
  if exists (select 1 from pg_extension where extname = 'pg_net') then
    begin
      for last_reply in execute
        'select status_code, timed_out, error_msg, left(content::text, 160) as said, created
           from net._http_response order by created desc limit 5'
      loop
        insert into yv_push_report values (7, 'Reply from the function at ' || to_char(last_reply.created, 'YYYY-MM-DD HH24:MI:SS'),
          coalesce(last_reply.status_code::text, 'no answer') || ' ' ||
          coalesce(last_reply.error_msg, '') || ' ' || coalesce(last_reply.said, ''));
      end loop;
      if not exists (select 1 from yv_push_report where step = 7) then
        insert into yv_push_report values (7, 'Replies from the function', 'none recorded (they are kept for a few hours only)');
      end if;
    exception when others then
      insert into yv_push_report values (7, 'Replies from the function', 'could not be read: ' || sqlerrm);
    end;
  end if;
end $$;

select what || ' => ' || result as report from yv_push_report order by step, what desc;
