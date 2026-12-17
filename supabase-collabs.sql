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
