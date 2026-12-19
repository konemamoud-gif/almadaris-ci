-- Al-Madaris CI — schema44 : تاريخ نهاية العمل للموظفين (لشهادة العمل)
-- نفّذه مرة واحدة في Supabase : SQL Editor ← New query ← الصق ← Run  (يمكن تنفيذه أكثر من مرة)
alter table public.staff add column if not exists left_on date;
alter table public.staff drop constraint if exists staff_left_on_after_hire;
alter table public.staff add constraint staff_left_on_after_hire
  check (left_on is null or hire_date is null or left_on >= hire_date);
