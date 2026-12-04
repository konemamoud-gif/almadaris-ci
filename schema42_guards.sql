-- Al-Madaris CI — schema42 : حماية الحقول الحساسة من التعديل المباشر
-- نفّذه مرة واحدة في Supabase : SQL Editor ← New query ← الصق ← Run  (يمكن تنفيذه أكثر من مرة)
--
-- القاعدة: الطلبات التي تأتي مباشرة من المتصفح (الدور authenticated أو anon) لا تستطيع تغيير هذه الحقول.
-- الدوال الداخلية للمنصة (SECURITY DEFINER) وحساب Super Admin يبقى لهم التعديل كما هو.

begin;

-- ١) الملف الشخصي: كان أي مستخدم يستطيع أن يجعل نفسه superadmin أو ينقل نفسه إلى مدرسة أخرى
create or replace function public.profiles_guard() returns trigger
 language plpgsql set search_path to 'public' as $function$
begin
  if current_user in ('authenticated','anon') and not public.is_superadmin() then
    new.id := old.id;
    new.role := old.role;
    new.institution_id := old.institution_id;
  end if;
  return new;
end $function$;
drop trigger if exists zz_profiles_guard on public.profiles;
create trigger zz_profiles_guard before update on public.profiles
  for each row execute function public.profiles_guard();

-- ٢) المدرسة: كان مالك المدرسة يستطيع تمديد اشتراكه أو تفعيل مدرسته الموقوفة بنفسه
create or replace function public.institutions_guard() returns trigger
 language plpgsql set search_path to 'public' as $function$
begin
  if current_user in ('authenticated','anon') and not public.is_superadmin() then
    new.id := old.id;
    new.code := old.code;
    new.owner_id := old.owner_id;
    new.status := old.status;
    new.trial_end := old.trial_end;
    new.paid_until := old.paid_until;
  end if;
  return new;
end $function$;
drop trigger if exists zz_institutions_guard on public.institutions;
create trigger zz_institutions_guard before update on public.institutions
  for each row execute function public.institutions_guard();

-- ٣) الدفعات والمصاريف: بعد التسجيل لا يُسمح إلا بالإلغاء (مع سببه)، لا بتغيير المبلغ أو التاريخ أو التلميذ
create or replace function public.money_row_guard() returns trigger
 language plpgsql set search_path to 'public' as $function$
declare keep text[] := array['cancelled','cancelled_reason','updated_at'];
begin
  if current_user in ('authenticated','anon') and not public.is_superadmin()
     and (to_jsonb(new) - keep) is distinct from (to_jsonb(old) - keep) then
    raise exception 'ROW_LOCKED';
  end if;
  return new;
end $function$;
drop trigger if exists zz_payments_guard on public.payments;
create trigger zz_payments_guard before update on public.payments
  for each row execute function public.money_row_guard();
drop trigger if exists zz_expenses_guard on public.expenses;
create trigger zz_expenses_guard before update on public.expenses
  for each row execute function public.money_row_guard();

revoke execute on function public.profiles_guard() from public, anon, authenticated;
revoke execute on function public.institutions_guard() from public, anon, authenticated;
revoke execute on function public.money_row_guard() from public, anon, authenticated;

commit;

-- تحقق: يجب أن تظهر 4 أسطر
select event_object_table as "table", trigger_name from information_schema.triggers
 where trigger_name in ('zz_profiles_guard','zz_institutions_guard','zz_payments_guard','zz_expenses_guard')
 order by 1;
