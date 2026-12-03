-- mvp_341 (2026-12-03) — 상담센터 [수수료 입력] 권한은 박은지만
--
-- 사용자: "박은지만"
--   권한 'fee' 를 박은지에게 켜고, fn_store_fee_get / fn_store_fee_set 에서 점장 권한(f_staff_is_mgr) 우회를 뺀다
--   (지금 활성 직원 모두가 점장 권한이라 우회가 있으면 누구나 저장할 수 있었음)

insert into core.staff_perm (staff_id, perm)
select s.id, 'fee' from core.staff s where s.name = '박은지' and s.active
   and not exists (select 1 from core.staff_perm x where x.staff_id = s.id and x.perm = 'fee');

do $$
declare f text; d text;
begin
  foreach f in array array['public.fn_store_fee_get(text)', 'public.fn_store_fee_set(text,text,text,numeric,numeric,text,boolean)'] loop
    d := pg_get_functiondef(f::regprocedure);
    if position('(core.f_has_perm(v_me, ''fee'') or core.f_staff_is_mgr(v_me))' in d) = 0 then raise exception '자리 못 찾음 %', f; end if;
    d := replace(d, '(core.f_has_perm(v_me, ''fee'') or core.f_staff_is_mgr(v_me))', 'core.f_has_perm(v_me, ''fee'')');
    execute d;
  end loop;
  update core.perm_def set note = note || ' · 권한이 있는 사람만 (점장 권한으로는 안 열림)' where code = 'fee' and note not like '%점장 권한으로는%';
end $$;
