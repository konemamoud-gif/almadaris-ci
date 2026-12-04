-- Al-Madaris CI — schema43 : قفل انتماء كل سجل إلى مدرسته + حذف 3 دوال لا فائدة منها
-- نفّذه مرة واحدة في Supabase : SQL Editor ← New query ← الصق ← Run  (يمكن تنفيذه أكثر من مرة)

begin;

-- ١) بعض صلاحيات التعديل (التلاميذ، التقييمات، الحضور...) لا تتحقق من أن السجل يبقى في المدرسة نفسها بعد التعديل.
--    مثال: موظف السجلات يستطيع تغيير institution_id لتلميذ فيُدخله في مدرسة أخرى.
--    الحل: حارس واحد على كل جدول فيه institution_id يمنع تغييره من المتصفح.
--    (البرنامج لا يغيّر institution_id أبدًا بعد الإنشاء، والدوال الداخلية وحساب Super Admin غير معنيين.)
create or replace function public.lock_institution() returns trigger
 language plpgsql set search_path to 'public' as $function$
begin
  if new.institution_id is distinct from old.institution_id
     and current_user in ('authenticated','anon') and not public.is_superadmin() then
    raise exception 'INSTITUTION_LOCKED';
  end if;
  return new;
end $function$;
revoke execute on function public.lock_institution() from public, anon, authenticated;

do $do$
declare r record; n int := 0;
begin
  for r in select c.table_name from information_schema.columns c
             join information_schema.tables t on t.table_schema = c.table_schema and t.table_name = c.table_name
            where c.table_schema = 'public' and c.column_name = 'institution_id' and t.table_type = 'BASE TABLE'
  loop
    execute format('drop trigger if exists zz_lock_institution on public.%I', r.table_name);
    execute format('create trigger zz_lock_institution before update of institution_id on public.%I
                    for each row execute function public.lock_institution()', r.table_name);
    n := n + 1;
  end loop;
  raise notice 'zz_lock_institution على % جدولًا', n;
end $do$;

-- ٢) دوال لا يستعملها البرنامج ولا أي دالة أو صلاحية: تُحذف (وإن كان شيء يعتمد عليها تُترك ولا يحدث خطأ)
do $do$
declare f text;
begin
  foreach f in array array['public.dept_of_class(uuid)','public.can_manage_class(uuid)','public.stu_in_class(uuid,uuid)'] loop
    begin
      execute 'drop function if exists ' || f;
    exception when dependent_objects_still_exist then
      raise notice 'تُركت % لأن شيئًا يعتمد عليها', f;
    end;
  end loop;
end $do$;

commit;

-- تحقق: عدد الجداول المحمية (يجب أن يكون أكثر من 20)، ثم الدوال المحذوفة (يجب ألا يظهر شيء)
select count(*) as protected_tables from information_schema.triggers where trigger_name = 'zz_lock_institution' and event_manipulation = 'UPDATE';
select proname from pg_proc where pronamespace = 'public'::regnamespace and proname in ('dept_of_class','can_manage_class','stu_in_class');
