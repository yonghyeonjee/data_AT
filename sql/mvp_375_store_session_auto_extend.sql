-- mvp_375 · 2026-12-16 · 담당자 로그인 — 쓰는 동안 자동 연장 · 로그인 뒤 최대 12시간 (DB 에 적용됨 · 기록용)
-- 사용자: "세션을 나가서 다시 들어가야하나? 너무 자주 비밀번호를 입력한다는 의견이 잇어" → "네, 자동 연장"
-- 화면(store.html · quote)이 조작이 있을 때 5분에 한 번 fn_store_extend 를 부른다. 끝없이 이어지지 않게 상한을 넣었다.
-- 원본: core.fn_src_backup tag = 'before mvp_375'
create or replace function public.fn_store_extend()
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'pg_catalog', 'public'
as $function$
declare v_me text; v_sid bigint; v_exp timestamptz; v_cap timestamptz; v_want timestamptz; v_capped boolean;
begin
  if core.f_store_tok() is null then raise exception '[RELOGIN] 로그인이 필요합니다' using errcode='28000'; end if;
  v_me := core.f_staff(''); v_sid := nullif(current_setting('dc.sid', true),'')::bigint;
  v_want := now() + coalesce((select value::int from core.app_setting where key='store_session_min'),60) * interval '1 minute';
  /* mvp_375: 쓰는 동안 화면이 저절로 부른다 — 끝없이 이어지지 않게 로그인한 뒤 store_session_hours(12) 시간까지만. 줄어들지는 않는다 */
  select created_at + coalesce((select value::int from core.app_setting where key='store_session_hours'),12) * interval '1 hour'
    into v_cap from core.staff_session where id = v_sid;
  v_capped := v_cap is not null and v_want > v_cap;
  update core.staff_session set expires_at = greatest(expires_at, least(v_want, coalesce(v_cap, v_want))) where id = v_sid
    returning expires_at into v_exp;
  return jsonb_build_object('me', v_me, 'expires_at', v_exp, 'capped', v_capped, 'cap_at', v_cap);
end $function$;
-- 되돌림 시험(2026-12-16): 로그인 1시간 · 30분 남음 → 120분 · capped false / 로그인 11.5시간 · 10분 남음 → 30분 · capped true / 로그인 11.5시간 · 60분 남음 → 60분(줄지 않음) · capped true
-- 상한을 바꾸려면: update core.app_setting set value='12' where key='store_session_hours';
