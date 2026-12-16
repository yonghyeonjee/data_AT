-- mvp_373 · 2026-12-16 · 가짜 번호 규칙에서 010-1 대역 풀기 + 배정 순번 되돌림 (DB 적용됨 · 기록용)
-- 사용자: "일단 1로 시작하는건 풀어놔 · 배정 다시 송희봉 프로님부터로"
-- 1) core.f_phone_fake — 010 바로 뒤 0 · 1 을 막던 것을 0 만 막게 (실제 고객 번호 010-15xx 가 구독 문의 폼에서 막힘).
--    원문은 core.fn_src_backup tag 'before 2026-12-16 010-1 open'. 페이지(고도몰 service/SamSungSubscription.html 의
--    window.samSubPhoneCheck)도 같은 날 같은 규칙으로 고쳐 저장했다.
--    확인: 010-1584-4489 · 010-1212-1212 통과 / 010-1234-1234 · 010-1111-1111 · 010-1234-5678 · 010-0584-4489 막힘.
do $outer$
declare v_def text;
  o1 text := $s$left(t, 1) in ('0', '1')$s$;
  n1 text := $s$left(t, 1) = '0'$s$;
begin
  select pg_get_functiondef(p.oid) into v_def
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'core' and p.proname = 'f_phone_fake';
  if position(o1 in v_def) = 0 then raise exception '지점 없음 (이미 적용됨)'; end if;
  execute replace(v_def, o1, n1);
end $outer$;

-- 2) 배정 순번 — 12-16 15:24 테스트 접수(#1670 · 숨김)가 순번을 한 칸 돌려 마지막 배정이 송희봉이 됐다.
--    마지막 배정을 이수혁(그 전 실제 배정 #1665)으로 되돌려 다음 = 송희봉. 순서표는 건드리지 않았다.
--    확인: 되돌림 시험 core.f_assign_next('default') = 송희봉.
insert into core.assign_pool_log (by_user, by_role, scope, before_names, after_names, kind)
select 'claude session (사용자 지시)', 'dev', 'default', array[coalesce(s.last_staff, '(없음)')], array['이수혁'], 'cursor'
  from core.assign_state s where s.scope = 'default';
update core.assign_state set last_staff = '이수혁', last_at = now() where scope = 'default';
