-- Al-Madaris CI — العطل الرسمية المعلنة من الحكومة / Jours fériés officiels
-- نفّذ هذا الملف مرة واحدة في Supabase : SQL Editor ← New query ← الصق ← Run
-- يكتب فيه صاحب المنصة (superadmin) فقط، وتقرؤه كل المدارس وبوابة الأولياء.

create table if not exists public.official_holidays (
  id           uuid primary key default gen_random_uuid(),
  title_ar     text not null,
  title_fr     text,
  start_date   date not null,
  end_date     date,
  resume_date  date,                         -- يوم استئناف الدراسة
  decree_ref   text,                         -- مرجع المرسوم أو البلاغ الحكومي
  occ_key      text,                         -- رمز المناسبة (fit, adh, maw, qdr, ind, pax ...) ليحلّ محلّ التاريخ التقديري
  note_ar      text,
  note_fr      text,
  country      text not null default 'CI',
  created_at   timestamptz not null default now(),
  check (end_date is null or end_date >= start_date)
);

create index if not exists official_holidays_start_idx on public.official_holidays (country, start_date);

alter table public.official_holidays enable row level security;

drop policy if exists official_holidays_read on public.official_holidays;
create policy official_holidays_read on public.official_holidays
  for select using (true);

drop policy if exists official_holidays_write on public.official_holidays;
create policy official_holidays_write on public.official_holidays
  for all using (public.is_superadmin()) with check (public.is_superadmin());

grant select on public.official_holidays to anon, authenticated;
grant insert, update, delete on public.official_holidays to authenticated;
