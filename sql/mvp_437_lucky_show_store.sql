-- mvp_437 추첨 발표 화면(/lucky/?show=draw) — 관리자 로그인 브라우저 또는 담당자 화면(store) 로그인 브라우저만
-- mvp_436 은 관리자만이었다. 담당자 신원은 store 와 같은 core.f_staff 로 확인:
--   x-dc-session 헤더(이름+비밀번호 로그인 세션) 또는 p_code(담당자 코드 · 이 기기에 저장된 값)
--   둘 다 없으면 core.f_staff 를 부르지 않는다 (빈 코드로 잠금 횟수가 올라가지 않게)
-- f_staff 가 잠금 기록을 쓰므로 volatile.

drop function if exists public.fn_lucky_show(integer);

create or replace function public.fn_lucky_show(p_event integer default null, p_code text default null)
returns jsonb
language plpgsql
volatile security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare v int := coalesce(p_event, ev.f_cur()); v_who text;
begin
  if core.f_role() = 'admin' then
    v_who := 'admin';
  elsif core.f_store_tok() is not null or nullif(btrim(coalesce(p_code,'')), '') is not null then
    v_who := core.f_staff(p_code);   -- 실패하면 f_staff 가 알림 문구로 멈춤
  end if;
  if v_who is null then
    raise exception '추첨 발표 화면은 관리자 화면 또는 담당자 화면에 로그인한 브라우저에서만 열 수 있습니다' using errcode = '42501';
  end if;
  if v is null then return jsonb_build_object('ok', false, 'error', '진행 중인 이벤트가 없습니다'); end if;
  return jsonb_build_object('ok', true, 'event', ev.f_pub(v));
end $function$;

revoke all on function public.fn_lucky_show(integer, text) from public;
grant execute on function public.fn_lucky_show(integer, text) to anon, authenticated;
