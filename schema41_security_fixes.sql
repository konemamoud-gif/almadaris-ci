-- Al-Madaris CI — schema41 : إصلاحات الأمان والنسخ الاحتياطية والانتقال إلى سنة جديدة وتواريخ السنة الدراسية
-- نفّذه مرة واحدة في Supabase : SQL Editor ← New query ← الصق الملف كله ← Run
-- كل شيء داخل معاملة واحدة: إن فشل سطر واحد لا يتغير شيء في القاعدة.

begin;

-- ═════════════════════════════════════════════════════════════════════
-- ١) الأمان: منع استدعاء الدوال الداخلية من خارج المنصة
--    (تبقى تعمل داخل الدوال الأخرى والمهام المجدولة كما هي)
-- ═════════════════════════════════════════════════════════════════════
revoke execute on function public.make_backup(uuid, text) from public, anon, authenticated;
revoke execute on function public.run_auto_backups() from public, anon, authenticated;
revoke execute on function public.notify(uuid, uuid[], text, text, text, text, uuid, uuid, boolean) from public, anon, authenticated;
revoke execute on function public.parent_fail(text) from public, anon, authenticated;
revoke execute on function public.parent_auth(text, text) from public, anon, authenticated;
revoke execute on function public.parent_portal_core(text, text) from public, anon, authenticated;

-- رمز وليّ الأمر (PIN) بمولّد عشوائي مشفّر بدل random()
create or replace function public.gen_pin()
 returns text
 language sql
 volatile
 set search_path to 'public', 'extensions'
as $function$
  select string_agg(substr('ABCDEFGHJKMNPQRSTUVWXYZ23456789', 1 + (get_byte(x.b, g.i) % 31), 1), '' order by g.i)
    from (select extensions.gen_random_bytes(8) as b) x, generate_series(0, 7) as g(i)
$function$;
revoke execute on function public.gen_pin() from public, anon, authenticated;

-- ═════════════════════════════════════════════════════════════════════
-- ٢) تاريخ واحد لبداية السنة الدراسية ونهايتها في كل المنصة
--    بداية السنة 1 أغسطس (لتدخل رسوم التسجيل)، ونهايتها 31 يوليو
-- ═════════════════════════════════════════════════════════════════════
create or replace function public.year_start(y text) returns date
 language sql immutable as $$ select (left(y,4) || '-08-01')::date $$;
create or replace function public.year_end(y text) returns date
 language sql immutable as $$ select ((left(y,4)::int + 1) || '-07-31')::date $$;

do $do$
declare d text;
begin
  -- لوحة المدير العام: كانت تبدأ 1 سبتمبر فتسقط دفعات التسجيل في أغسطس، وتنتهي 31 أغسطس فتتداخل مع السنة التالية
  d := pg_get_functiondef('public.dg_dashboard(text,uuid,uuid,text,integer,date,date)'::regprocedure);
  if position('public.year_start' in d) = 0 then
  if position($x$f := coalesce(p_from, (left(y,4) || '-09-01')::date);$x$ in d) = 0 then raise exception 'dg_dashboard: نص غير متوقع'; end if;
  d := replace(d, $x$f := coalesce(p_from, (left(y,4) || '-09-01')::date);$x$, $x$f := coalesce(p_from, public.year_start(y));$x$);
  d := replace(d, $x$t := coalesce(p_to, ((left(y,4)::int + 1) || '-08-31')::date);$x$, $x$t := coalesce(p_to, public.year_end(y));$x$);
  d := replace(d, $x$(left(y,4) || '-08-01')::date$x$, $x$public.year_start(y)$x$);
  execute d;
  end if;

  -- بوابة الأولياء: الغياب كان يُحسب من 15 أغسطس
  d := pg_get_functiondef('public.parent_portal_core(text,text)'::regprocedure);
  if position('public.year_start' in d) = 0 then
  if position($x$y0 := (left(y,4) || '-08-15')::date;$x$ in d) = 0 then raise exception 'parent_portal_core: نص غير متوقع'; end if;
  d := replace(d, $x$y0 := (left(y,4) || '-08-15')::date;$x$, $x$y0 := public.year_start(y);$x$);
  execute d;
  end if;

  d := pg_get_functiondef('public.parent_portal(text,text)'::regprocedure);
  if position('public.year_start' in d) = 0 then
  if position($x$inc_date >= (left(y,4) || '-08-15')::date$x$ in d) = 0 then raise exception 'parent_portal: نص غير متوقع'; end if;
  d := replace(d, $x$inc_date >= (left(y,4) || '-08-15')::date$x$, $x$inc_date >= public.year_start(y)$x$);
  execute d;
  end if;
end $do$;

-- execute يعيد إنشاء الدالة فتبقى صلاحياتها؛ نعيد منع parent_portal_core للتأكيد
revoke execute on function public.parent_portal_core(text, text) from public, anon, authenticated;

-- ═════════════════════════════════════════════════════════════════════
-- ٣) النسخ الاحتياطية: إضافة الأقسام وأعضائها والتسجيل في قسم ثانٍ
--    الترتيب مهم للاسترجاع: الأقسام قبل الفصول، والأعضاء بعد الموظفين، والتسجيل الثاني بعد التلاميذ
--    (رموز الأولياء لا تُنسخ عمدًا لأنها أسرار، وتستطيع المدرسة توليدها من جديد)
-- ═════════════════════════════════════════════════════════════════════
create or replace function public.restore_tables()
 returns text[]
 language sql
 immutable
as $function$
  select array['departments','classes','subjects','staff','department_members','students','student_classes','teaching','evaluations','grades','fee_items','discounts',
               'payments','expenses','attendance','documents','enrollments','remarks','exams','exam_slots','timetable',
               'messages','books','book_moves','staff_pay','staff_advances','payslips','incidents','staff_attendance',
               'lessons','student_health','events']
$function$;

-- الاسترجاع: معرفة المفتاح الأساسي لأي جدول جديد من القاعدة نفسها بدل افتراض 'id'
do $do$
declare d text;
begin
  d := pg_get_functiondef('public.restore_rows(text,jsonb)'::regprocedure);
  if position('indisprimary' in d) = 0 then
  if position($x$when p_table = 'student_health' then 'student_id' else 'id' end;$x$ in d) = 0 then raise exception 'restore_rows: نص غير متوقع'; end if;
  d := replace(d, $x$when p_table = 'student_health' then 'student_id' else 'id' end;$x$,
    $x$when p_table = 'student_health' then 'student_id'
        else coalesce((select a.attname::text from pg_index ix join pg_attribute a on a.attrelid = ix.indrelid and a.attnum = ix.indkey[0]
                        where ix.indrelid = to_regclass('public.' || p_table) and ix.indisprimary and ix.indnatts = 1), 'id') end;$x$);
  execute d;
  end if;
end $do$;

-- ═════════════════════════════════════════════════════════════════════
-- ٤) الانتقال إلى سنة جديدة: معالجة التلاميذ المسجلين في قسم ثانٍ (student_classes)
--    راسب ← ينتقل تسجيله الثاني إلى الفصل نفسه في السنة الجديدة
--    ناجح ← يُحذف تسجيله الثاني القديم (تختار المدرسة فصله الجديد في القسم الثاني)
--    منقطع أو متخرج ← يُحذف تسجيله الثاني
-- ═════════════════════════════════════════════════════════════════════
create or replace function public.rollover_year(p_from text, p_to text, p_moves jsonb)
 returns json
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare iid uuid := public.my_institution(); m jsonb; st students%rowtype; oc classes%rowtype;
        nc uuid; d text; n_p int := 0; n_r int := 0; n_l int := 0; n_x int := 0; x record; xc uuid;
begin
  if not public.is_school_admin() or iid is null then raise exception 'NOT_ALLOWED'; end if;
  if not public.school_is_active(iid) then raise exception 'SCHOOL_INACTIVE'; end if;
  if p_from !~ '^\d{4}-\d{4}$' or p_to !~ '^\d{4}-\d{4}$' or p_to <= p_from then raise exception 'BAD_YEAR'; end if;
  if (select current_year from institutions where id = iid) <> p_from then raise exception 'BAD_YEAR'; end if;

  -- نسخ كل فصول السنة المنتهية (حتى الفارغة)
  insert into classes (institution_id, school_year, cycle, level, track, section, capacity)
  select institution_id, p_to, cycle, level, track, section, capacity
    from classes where institution_id = iid and school_year = p_from
  on conflict (institution_id, school_year, cycle, level, track, section) do nothing;

  for m in select * from jsonb_array_elements(coalesce(p_moves, '[]'::jsonb)) loop
    d := m->>'d';
    if d not in ('promoted','repeat','left','graduated') then raise exception 'BAD_DECISION'; end if;
    select * into st from students where id = (m->>'s')::uuid and institution_id = iid and status = 'active';
    if not found then continue; end if;
    select * into oc from classes where id = st.class_id and institution_id = iid and school_year = p_from;
    if not found then continue; end if;      -- التلميذ ليس في فصل من السنة المنتهية

    insert into enrollments (institution_id, student_id, school_year, class_id, decision, average, was_repeater)
    values (iid, st.id, p_from, oc.id, d, nullif(m->>'avg','')::numeric, st.is_repeater)
    on conflict (student_id, school_year) do update
      set class_id = excluded.class_id, decision = excluded.decision, average = excluded.average;

    if d in ('promoted','repeat') then
      if (m->>'cy') not in ('mat','pri','col','lyc','uni') or coalesce(m->>'lv','') = '' then raise exception 'BAD_TARGET'; end if;
      insert into classes (institution_id, school_year, cycle, level, track, section, capacity)
      values (iid, p_to, m->>'cy', m->>'lv', coalesce(m->>'tr', oc.track), coalesce(m->>'sec', oc.section), oc.capacity)
      on conflict (institution_id, school_year, cycle, level, track, section) do nothing;
      select id into nc from classes where institution_id = iid and school_year = p_to and cycle = m->>'cy'
         and level = m->>'lv' and track = coalesce(m->>'tr', oc.track) and section = coalesce(m->>'sec', oc.section);
      update students set class_id = nc, is_repeater = (d = 'repeat') where id = st.id;
      if d = 'promoted' then n_p := n_p + 1; else n_r := n_r + 1; end if;
    else
      update students set status = 'left', left_on = current_date,
             left_reason = case when d = 'graduated' then 'Fin de cycle (diplômé)' else 'Fin d''année scolaire' end
       where id = st.id;
      n_l := n_l + 1;
    end if;

    -- التسجيل في قسم ثانٍ (إن وُجد جدوله)
    if to_regclass('public.student_classes') is not null then
      for x in select sc.id, c.cycle, c.level, c.track, c.section
                 from student_classes sc join classes c on c.id = sc.class_id
                where sc.student_id = st.id and c.school_year = p_from loop
        xc := null;
        if d = 'repeat' then
          select id into xc from classes where institution_id = iid and school_year = p_to
             and cycle = x.cycle and level = x.level and track = x.track and section = x.section;
        end if;
        if xc is not null then
          begin
            update student_classes set class_id = xc where id = x.id;
          exception when others then
            delete from student_classes where id = x.id; n_x := n_x + 1;
          end;
        else
          delete from student_classes where id = x.id; n_x := n_x + 1;
        end if;
      end loop;
    end if;
  end loop;

  update institutions set current_year = p_to where id = iid;
  return json_build_object('promoted', n_p, 'repeat', n_r, 'left', n_l, 'second_removed', n_x);
end $function$;

commit;

-- ═════════════════════════════════════════════════════════════════════
-- تحقق: يجب أن يكون العمود anon_can_call = false في كل الأسطر
-- ═════════════════════════════════════════════════════════════════════
select p.proname, has_function_privilege('anon', p.oid, 'execute') as anon_can_call
  from pg_proc p
 where p.pronamespace = 'public'::regnamespace
   and p.proname in ('make_backup','run_auto_backups','notify','parent_fail','parent_auth','parent_portal_core','gen_pin')
 order by 1;
