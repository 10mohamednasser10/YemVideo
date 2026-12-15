-- YemVideo: subscriptions saved online, with notifications for new subscribers and new posts.
-- Run this once in the Supabase SQL Editor. It is safe to run again.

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
