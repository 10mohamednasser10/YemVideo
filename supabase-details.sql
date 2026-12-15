-- YemVideo: the settings chosen on the "Add details" page when uploading a video
-- (visibility, audience, description, location, paid promotion, comments, AI use, tags).
-- Run this once in the Supabase SQL Editor. It is safe to run again.

-- ---------- Video details ----------
alter table public.yv_posts add column if not exists visibility text not null default 'public';
alter table public.yv_posts add column if not exists description text;
alter table public.yv_posts add column if not exists location text;
alter table public.yv_posts add column if not exists for_kids boolean not null default false;
alter table public.yv_posts add column if not exists paid boolean not null default false;
alter table public.yv_posts add column if not exists comments_off boolean not null default false;
alter table public.yv_posts add column if not exists ai_content boolean not null default false;
alter table public.yv_posts add column if not exists tags text;

alter table public.yv_posts drop constraint if exists yv_posts_details_check;
alter table public.yv_posts add constraint yv_posts_details_check check (
  visibility in ('public', 'unlisted', 'private')
  and (description is null or char_length(description) <= 2000)
  and (location is null or char_length(location) <= 80)
  and (tags is null or char_length(tags) <= 200)
);

-- A private post can be read by its owner only. Public and unlisted posts by everyone
-- (an unlisted one is simply not shown on Home; whoever has its link can watch it).
drop policy if exists "yv_posts_read" on public.yv_posts;
create policy "yv_posts_read" on public.yv_posts
  for select using (visibility <> 'private' or owner = (select auth.uid()));

-- No comments on a video whose owner turned them off or marked it as made for kids,
-- and none from other people on a private video.
create or replace function public.yv_check_comment()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  post_kind text := split_part(new.content, ':', 1);
  who text := split_part(new.content, ':', 2);
  post public.yv_posts%rowtype;
begin
  if post_kind not in ('video', 'cut') or who !~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$' then
    return new;
  end if;
  select * into post from public.yv_posts p
    where p.owner = who::uuid and p.kind = post_kind and p.local_id = substr(new.content, char_length(post_kind) + 39)
    limit 1;
  if found and (post.comments_off or post.for_kids or (post.visibility = 'private' and post.owner <> new.user_id)) then
    raise exception 'yv_comments_off' using errcode = 'check_violation';
  end if;
  return new;
end;
$$;

revoke all on function public.yv_check_comment() from public, anon, authenticated;

drop trigger if exists yv_check_comment on public.yv_comments;
create trigger yv_check_comment before insert on public.yv_comments
  for each row execute function public.yv_check_comment();

notify pgrst, 'reload schema';
