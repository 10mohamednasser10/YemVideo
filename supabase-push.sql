-- YemVideo: adds push notifications to a project that is already set up. Nothing is erased.
-- Supabase -> SQL Editor -> New query -> paste this whole file -> Run.
-- Then deploy the yv-push function (see README).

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

notify pgrst, 'reload schema';
