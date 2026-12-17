-- mvp_386 · 이카운트 명령 줄의 거래처 = 이카운트 거래처명 (2026-12-17)
--
-- 왜: 새 기본 모양(mvp_383) 전표는 거래처가 '오픈마켓'(AT0000074330) 하나다. 그런데 명령 줄(core.f_ec_cmd_row)의
--   queue.cust 는 대기열의 구매자 이름이라, 확장이 지우기 전에 하는 '같은 전표인지' 비교(거래처 · 수량 · 금액)가
--   "거래처 오픈마켓 ≠ 11번가 주문" 으로 멈췄다 (수정 명령 #17 · 전표 20261208-38).
-- 무엇: queue.cust = 그 줄의 거래처 코드로 찾은 이카운트 거래처명(ec.customer.name) — 없을 때만 예전 값.
--   · 새 모양: 오픈마켓 · 예전 모양(몰 코드): 11번가 · SSG … = 이카운트 목록의 거래처명 칸과 같은 값
--   · 구매자 이름이 확장으로 나가지 않는다 (확장 화면은 이 값을 보이지 않았다 — 비교에만 썼다)
-- 확장은 고치지 않아도 된다 (비교식 그대로 · 0.5.2 의 채널/거래유형 보조 비교도 그대로).
-- 되돌리기: core.fn_src_backup 의 tag 'before mvp_386'.

do $outer$
declare v_src text; v_args text;
  a1 text := $a$'cust', q.cust_name,$a$;
  b1 text := $b$'cust', coalesce((select ecu.name from ec.customer ecu where ecu.code = q.cust_code), q.cust_name),$b$;
begin
  select p.prosrc, pg_get_function_arguments(p.oid) into v_src, v_args
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace and n.nspname = 'core'
   where p.proname = 'f_ec_cmd_row';
  if (length(v_src) - length(replace(v_src, a1, ''))) / length(a1) <> 1 then raise exception 'cust 지점이 1개가 아닙니다'; end if;
  insert into core.fn_src_backup (fn, args, tag, src) values ('core.f_ec_cmd_row', v_args, 'before mvp_386', v_src);
  execute format('create or replace function core.f_ec_cmd_row(%s) returns jsonb
                  language sql stable security definer
                  set search_path to ''pg_catalog'',''public'' as %L', v_args, replace(v_src, a1, b1));
end $outer$;
