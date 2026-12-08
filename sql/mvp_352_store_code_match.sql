-- mvp_352 — 상담센터(store) › 코드 확인 페이지(/store/code/)용 함수
-- 담당자 세션(core.f_staff)으로 확인. store 페이지는 공개 키 + 세션 헤더로 부르므로 anon 실행은 열어 두고 함수 안에서 막는다(fn_pop_* 와 같은 방식).
-- · fn_store_code_match(p_code)                → {me, d: f_code_match_data, g: f_code_match_guess}
-- · fn_store_code_match_set(p_code, p_rows, p_dry) → f_code_match_set (기록의 '누가' = 담당자 이름)

create or replace function public.fn_store_code_match(p_code text default null)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public' as $$
declare v_me text := core.f_staff(p_code);
begin
  if v_me is null then raise exception '상담센터에 로그인해야 볼 수 있습니다' using errcode = '42501'; end if;
  return jsonb_build_object('me', v_me, 'd', core.f_code_match_data(), 'g', core.f_code_match_guess());
end $$;

create or replace function public.fn_store_code_match_set(p_code text, p_rows jsonb, p_dry boolean)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public' as $$
declare v_me text := core.f_staff(p_code);
begin
  if v_me is null then raise exception '상담센터에 로그인해야 저장할 수 있습니다' using errcode = '42501'; end if;
  return core.f_code_match_set(p_rows, p_dry, v_me);
end $$;

revoke all on function public.fn_store_code_match(text) from public;
revoke all on function public.fn_store_code_match_set(text, jsonb, boolean) from public;
grant execute on function public.fn_store_code_match(text) to anon, authenticated;
grant execute on function public.fn_store_code_match_set(text, jsonb, boolean) to anon, authenticated;
