-- schema46: صفحة التحقق من البطاقة تعرض مدة عمل الموظف السابق
-- verify_card : renvoie hire_date / left_on pour le personnel ; photo affichée aussi pour un ancien membre
CREATE OR REPLACE FUNCTION public.verify_card(p_token text)
 RETURNS json
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare tk text := upper(trim(regexp_replace(coalesce(p_token,''), '^AMC:', '', 'i')));
        st students%rowtype; f staff%rowtype; c classes%rowtype; i institutions%rowtype; ok boolean;
begin
  if tk !~ '^[A-Z0-9]{6,20}$' then return json_build_object('ok', false); end if;
  select * into st from students where card_token = tk;
  if found then
    select * into i from institutions where id = st.institution_id;
    select * into c from classes where id = st.class_id;
    ok := st.status = 'active' and public.school_is_active(i.id);
    return json_build_object('ok', true, 'kind', 'stu', 'valid', ok,
      'status', st.status, 'name_ar', trim(st.last_name_ar || ' ' || st.first_name_ar), 'name_fr', st.full_name_fr,
      'code', st.code, 'gender', st.gender,
      'photo', case when ok and i.card_photo then st.photo_path end,
      'class', case when c.id is null then null else json_build_object('cycle', c.cycle, 'level', c.level, 'track', c.track,
                     'section', c.section, 'school_year', c.school_year) end,
      'school', json_build_object('logo', i.logo_path, 'name_ar', i.name_ar, 'name_fr', i.name_fr, 'city', i.city, 'phone', i.phone, 'code', i.code),
      'year', i.current_year);
  end if;
  select * into f from staff where card_token = tk;
  if found then
    select * into i from institutions where id = f.institution_id;
    ok := f.status = 'active' and public.school_is_active(i.id);
    return json_build_object('ok', true, 'kind', 'stf', 'valid', ok,
      'status', f.status, 'name_ar', f.full_name_ar, 'name_fr', f.full_name_fr, 'code', f.staff_number,
      'position', f.position, 'staff_type', f.staff_type, 'gender', f.gender,
      'hire_date', f.hire_date, 'left_on', f.left_on,
      'photo', case when (ok or (f.status = 'left' and public.school_is_active(i.id))) and i.card_photo then f.photo_path end,
      'school', json_build_object('logo', i.logo_path, 'name_ar', i.name_ar, 'name_fr', i.name_fr, 'city', i.city, 'phone', i.phone, 'code', i.code),
      'year', i.current_year);
  end if;
  return json_build_object('ok', false);
end $function$;
