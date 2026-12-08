-- mvp_355 — 코드 확인 화면: 이카운트 품목 모델명 표시용 목록(im) 추가
-- im = { 품목코드: [모델, 품목명] } (사용 중 · 제외 아님). 화면은 '이카운트 코드 - 모델명' 칸과 입력한 코드 미리보기에 사용.
create or replace function public.fn_store_code_match(p_code text default null)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public' as $$
declare v_me text := core.f_staff(p_code); v_d jsonb;
begin
  if v_me is null then raise exception '상담센터에 로그인해야 볼 수 있습니다' using errcode = '42501'; end if;
  v_d := core.f_code_match_data();
  return jsonb_build_object('me', v_me, 'd', v_d, 'g', core.f_code_match_guess(v_d),
    'im', (select coalesce(jsonb_object_agg(code, jsonb_build_array(coalesce(model, ''), coalesce(name, ''))), '{}'::jsonb)
             from inv.item where active and not coalesce(excluded, false)));
end $$;
