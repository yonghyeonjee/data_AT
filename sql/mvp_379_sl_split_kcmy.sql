-- mvp_379 — 샵링커 세트 주문: 옵션 'CLT-KCMY515S세트' · 'INK-KCMY610 4색세트' 를 세트로 푼다 (2026-12-16)
-- core.f_sl_split 은 옵션에 세트 구성품 하나만 적혀 있으면(예: '토너/ CLT-K506S (검정)') 그 낱개 줄로 본다.
-- 옛 규칙은 옵션의 기호를 다 지우고 '%Y515S%' 처럼 찾아서 'KCMY515S' 안의 'Y515S' 를 노랑 하나로 읽었다
--   → 4색 세트 주문이 노랑 토너 한 줄(후보 여럿 → 자동 전송은 건너뜀)이 됐다.
-- 새 규칙: 구성품 코드 앞이 글자·숫자가 아니거나(줄 처음 · '-' · '/' · 빈칸) 그 구성품의 앞말(CLT·INK·MLT)일 때만 맞음.
-- 400일 주문 옵션 135가지 대조: 바뀌는 것은 KCMY 세트 옵션 7가지뿐(전부 낱개 1 → 세트로 풀림).
-- 본문은 다시 쓰지 않고 지점 한 곳만 치환한다.
do $outer$
declare v_src text; v_args text; v_old text; v_new text;
begin
  select p.prosrc, pg_get_function_arguments(p.oid) into v_src, v_args
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace and n.nspname = 'core'
   where p.proname = 'f_sl_split';
  v_old := $x$     where v_opt like '%' || upper(regexp_replace(regexp_replace(e->>'part', '^[A-Za-z]+-', ''), '[^A-Za-z0-9]', '', 'g')) || '%';$x$;
  v_new := $x$     where upper(coalesce(p_option, '')) ~ ('(^|[^A-Z0-9]|' || coalesce(upper(substring(e->>'part' from '^([A-Za-z]+)-')), '^') || ')'
                   || upper(regexp_replace(regexp_replace(e->>'part', '^[A-Za-z]+-', ''), '[^A-Za-z0-9]', '', 'g')));$x$;
  if (length(v_src) - length(replace(v_src, v_old, ''))) / length(v_old) <> 1 then raise exception '지점 수가 1 이 아님'; end if;
  insert into core.fn_src_backup (fn, args, tag, src) values ('core.f_sl_split', v_args, 'before mvp_379', v_src);
  execute format('create or replace function core.f_sl_split(%s) returns jsonb
                  language plpgsql stable
                  set search_path to ''pg_catalog'',''public'' as %L', v_args, replace(v_src, v_old, v_new));
end $outer$;
