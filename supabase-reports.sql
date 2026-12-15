-- YemVideo: reports sent from the "Report" item in a video's menu.
-- Run this once in the Supabase SQL Editor. It is safe to run again.
-- To read the reports: Supabase > Table Editor > yv_reports.

-- ---------- Reports ----------
create table if not exists public.yv_reports (
  id uuid primary key default gen_random_uuid(),
  reporter uuid not null references auth.users (id) on delete cascade,
  content text not null check (char_length(content) between 1 and 300),
  reason text not null check (char_length(reason) between 1 and 60),
  created_at timestamptz not null default now(),
  unique (reporter, content)
);

alter table public.yv_reports enable row level security;

-- A logged-in person can send a report in their own name and see only their own.
-- Nobody using the app can read other people's reports, change one or delete one.
drop policy if exists "yv_reports_insert_own" on public.yv_reports;
create policy "yv_reports_insert_own" on public.yv_reports
  for insert to authenticated with check (auth.uid() = reporter);

drop policy if exists "yv_reports_read_own" on public.yv_reports;
create policy "yv_reports_read_own" on public.yv_reports
  for select to authenticated using (auth.uid() = reporter);

revoke all on public.yv_reports from anon, authenticated;
grant select on public.yv_reports to authenticated;
grant insert (reporter, content, reason) on public.yv_reports to authenticated;

notify pgrst, 'reload schema';
