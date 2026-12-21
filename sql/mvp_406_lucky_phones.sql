/* mvp_406 — 행운권 탭 참여 고객 : 번호 전체 보기 토글 (2026-12-21)

   "고객 전화번호 전체를 보는 토글이 있어야해 · 링크 문자에서 고객 번호도 자동으로 입력되면"
   fn_store_lucky_phones(p_code, p_ids) — 화면에 보이는 참여 고객(한 번에 60명까지)의 번호를 한 번에 돌려준다.
   규칙은 줄마다 보는 fn_store_lucky_phone(mvp_405)과 같다 : core.f_store_pii = 비밀번호 재확인(60분) · crm.access_log 'store:lucky_phone'(row_count = 본 사람 수).
   링크 문자의 번호 자동 입력은 화면이 fn_store_lucky_phone 을 부른다 (DB 변경 없음). */
create or replace function public.fn_store_lucky_phones(p_code text, p_ids bigint[])
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'pg_catalog', 'public'
as $function$
declare v_me text := core.f_staff(p_code); v_ids bigint[]; v_out jsonb;
begin
  if v_me is null then raise exception '권한이 없습니다' using errcode='42501'; end if;
  select array_agg(n.id) into v_ids from ev.entrant n where n.id = any((coalesce(p_ids, '{}'::bigint[]))[1:60]);
  if v_ids is null then return jsonb_build_object('phones', '{}'::jsonb); end if;
  perform core.f_store_pii(v_me, 'lucky_phone', array_length(v_ids, 1));   /* 비밀번호 재확인(60분) · 열람 기록 — 한 번에 본 사람 수 */
  select coalesce(jsonb_object_agg(i::text, ev.f_phone(pii.f_get('ev.entrant', i::text, 'phone'))), '{}'::jsonb) into v_out from unnest(v_ids) i;
  return jsonb_build_object('phones', v_out);
end $function$;
revoke all on function public.fn_store_lucky_phones(text, bigint[]) from public;
grant execute on function public.fn_store_lucky_phones(text, bigint[]) to anon, authenticated, service_role;
