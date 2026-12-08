-- mvp_357 — 상담센터 코드 확인 화면: 이카운트로 보낼 목록 (읽기 전용)
-- core.f_code_push_ec() 를 상담센터 담당자 로그인으로 볼 수 있게 감쌈 (fn_store_* 방식: anon 호출 가능, 함수 안에서 담당자 확인)
-- 약 0.9초 (anon 3초 한도 안)
create or replace function public.fn_store_code_push_ec(p_code text default null)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public' as $$
declare v_me text := core.f_staff(p_code);
begin
  if v_me is null then raise exception '상담센터에 로그인해야 볼 수 있습니다' using errcode = '42501'; end if;
  return core.f_code_push_ec();
end $$;
revoke all on function public.fn_store_code_push_ec(text) from public;
grant execute on function public.fn_store_code_push_ec(text) to anon, authenticated;
