-- mvp_378 — 이카운트 전표 명령: 대기열에 없는 전표를 지우거나 고칠 때는 거래처명을 같이 받는다 (2026-12-16)
-- 확장이 명령을 저절로 처리하게 되면서(0.4.0), 데이터센터 기록이 없는 전표는 비교할 것이 없어
-- 전표 번호를 잘못 적으면 엉뚱한 고객 전표가 지워질 수 있다.
-- → payload.expect.cust(이카운트 거래처명 앞부분)를 꼭 받고, 확장은 그 값과 목록의 거래처명이 다르면 멈춘다.
-- 본문은 다시 쓰지 않고 지점 한 곳만 치환한다.
do $outer$
declare v_src text; v_args text; v_old text; v_new text;
begin
  select p.prosrc, pg_get_function_arguments(p.oid) into v_src, v_args
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace and n.nspname = 'public'
   where p.proname = 'fn_store_ec_cmd_add';
  v_old := $x$    if found then v_qid := q.id; end if;$x$;
  v_new := $x$    if found then v_qid := q.id; end if;
    if v_qid is null and v_kind in ('remove','edit')
       and coalesce(btrim(p_data #>> '{payload,expect,cust}'), '') = '' then
      raise exception '데이터센터 주문서에 없는 전표입니다 — 지우거나 고칠 전표의 이카운트 거래처명을 같이 적어 주세요 (확장이 목록의 거래처명과 맞는지 보고 처리합니다)';
    end if;$x$;
  if (length(v_src) - length(replace(v_src, v_old, ''))) / length(v_old) <> 1 then raise exception '지점 수가 1 이 아님'; end if;
  insert into core.fn_src_backup (fn, args, tag, src) values ('public.fn_store_ec_cmd_add', v_args, 'before mvp_378', v_src);
  execute format('create or replace function public.fn_store_ec_cmd_add(%s) returns jsonb
                  language plpgsql volatile security definer
                  set search_path to ''pg_catalog'',''public'' as %L', v_args, replace(v_src, v_old, v_new));
end $outer$;
revoke all on function public.fn_store_ec_cmd_add(text, jsonb) from public;
grant execute on function public.fn_store_ec_cmd_add(text, jsonb) to anon, authenticated;
