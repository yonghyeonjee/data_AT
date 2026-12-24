-- mvp_443 · 2026-12-24 · 상담 현황 집계에 가망 고객 유입 경로(paths) 추가  (v686)
-- "상담 대시보드에서 가망 고객이 어떤 경로로 유입되었는지 · 외부채널 - 내부채널로"
--
-- core.f_consult_stats 를 부분 치환(3곳 · 각 지점 1개 확인 · 원본은 core.fn_src_backup tag 'before mvp_443')
--   ① CTE c  : via = 처음 들어온 문의의 raw_payload.pageUrl 에서 src= · from= 값을 'src/from' 으로 (둘 다 없으면 null)
--   ② CTE pth: 유입처(ch) · 유입경로(route) · via · 매장 입력(st_in) 별 문의 · 진행 중(open) · 보류(hold) · 구매
--   ③ 출력 키 paths: [{ch, r, via, st, total, open, hold, bought}]
-- 기존 routes 키는 그대로. 외부/내부 채널 분류는 화면(admin.html cdPathExt · cdPathIn)에서 한다.
-- DB 에는 이미 적용됨 — 이 파일은 기록용.

do $outer$
declare v_src text; v_args text; v_new text;
  a1 text := $a$coalesce(nullif(btrim(r.inflow_route),''),'(경로 없음)') route,$a$;
  b1 text := $b$coalesce(nullif(btrim(r.inflow_route),''),'(경로 없음)') route,
           /* mvp_443 폼 주소(pageUrl)의 src · from = 우리 몰 안 어느 자리에서 폼으로 왔나 ('src/from' · 둘 다 없으면 null) */
           nullif(coalesce(lower(substring(coalesce(r.raw_payload->>'pageUrl','') from '[?&]src=([^&#]+)')),'') || '/' ||
                  coalesce(lower(substring(coalesce(r.raw_payload->>'pageUrl','') from '[?&]from=([^&#]+)')),''), '/') via,$b$;
  a2 text := $a$from cs group by ch, route$a$;
  b2 text := $b$from cs group by ch, route
  ), pth as (   /* mvp_443 가망 고객 유입 경로 — 유입처 · 유입경로 · 몰 안 자리별 문의 · 진행 중 · 보류 · 구매 */
    select ch, route, via, st_in, count(*) total, count(*) filter (where bucket='open') open,
           count(*) filter (where bucket='hold') hold, count(*) filter (where bought) bought
      from cs group by ch, route, via, st_in$b$;
  a3 text := $a$'dps_sales', (with oc as ($a$;
  b3 text := $b$'paths', (select coalesce(jsonb_agg(jsonb_build_object('ch', ch, 'r', route, 'via', via, 'st', st_in, 'total', total,
                 'open', open, 'hold', hold, 'bought', bought) order by total desc), '[]'::jsonb) from pth),
    'dps_sales', (with oc as ($b$;
begin
  select p.prosrc, pg_get_function_arguments(p.oid) into v_src, v_args
    from pg_proc p join pg_namespace n on n.oid=p.pronamespace and n.nspname='core' where p.proname='f_consult_stats';
  if position('pth as (' in v_src) > 0 then raise exception 'already patched'; end if;
  if (length(v_src) - length(replace(v_src, a1, ''))) / length(a1) <> 1 then raise exception 'a1 count'; end if;
  if (length(v_src) - length(replace(v_src, a2, ''))) / length(a2) <> 1 then raise exception 'a2 count'; end if;
  if (length(v_src) - length(replace(v_src, a3, ''))) / length(a3) <> 1 then raise exception 'a3 count'; end if;
  insert into core.fn_src_backup(fn, args, tag, src) values ('core.f_consult_stats', v_args, 'before mvp_443', v_src);
  v_new := replace(replace(replace(v_src, a1, b1), a2, b2), a3, b3);
  execute format('create or replace function core.f_consult_stats(%s) returns jsonb language plpgsql stable security definer set search_path to ''pg_catalog'',''public'' as %L', v_args, v_new);
end $outer$;

-- 확인 (2026-12-01 ~ 12-24): paths 의 open+hold 합 59 = total.open 58 + total.hold 1 · total 합 165 = total.total
