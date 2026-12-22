-- mvp_429 · 2026-12-22 · 대시보드 묶음(core.f_dash_extra_build)에 사원구분 · 매장 판매 몫
-- DPS 사원별목표/실적 화면과 같은 칸(사원구분 정규사원/기타 · 유형별 매장/기타)을 대시보드 사원 표에 그리려고.
-- 부분 치환 2곳 (원본 core.fn_src_backup tag 'before mvp_428' — 번호가 다른 세션과 겹쳐 파일은 429).
--  ① 'grp' = names 와 같은 순서의 사원구분 (dps.perf_line.staff_group 가장 최근 값 · 없으면 '')
--  ② perf 줄 [일, 사원, 실적, 판매이익] → [일, 사원, 실적, 판매이익, 매장 몫]
--     매장 몫 = 그 실적 줄의 판매번호가 dps.sale.is_store 인 금액 (DPS 의 '유형별 판매실적 매장' 과 같은지는 대조 전)
-- 화면 dash/index.html v636 가 읽는다 (옛 화면은 다섯째 값·grp 를 무시).
do $outer$
declare v_src text; o1 text; n1 text; o2 text; n2 text; o0 text; n0 text;
begin
  select p.prosrc into v_src from pg_proc p join pg_namespace n on n.oid=p.pronamespace and n.nspname='core' where p.proname='f_dash_extra_build';
  o0 := $q$'perf', (select jsonb_agg(jsonb_build_array(di, si, a, p)$q$;
  n0 := $q$'grp', (select jsonb_agg(coalesce((select l.staff_group from dps.perf_line l where l.staff_name = nm.nm order by l.perf_date desc limit 1),'') order by si) from nm),
  $q$ || o0;
  o1 := $q$pl as (select l.perf_date d, l.staff_name nm, mc.cat, l.qty, l.amount, l.profit from dps.perf_line l left join mc on mc.model = upper(trim(l.model))),$q$;
  n1 := $q$pl as (select l.perf_date d, l.staff_name nm, mc.cat, l.qty, l.amount, l.profit, coalesce(s.is_store, false) st from dps.perf_line l left join mc on mc.model = upper(trim(l.model)) left join dps.sale s on s.sale_no = l.sale_no),$q$;
  o2 := $q$jsonb_build_array(di, si, a, p) order by di, si) from (select pl.d - base.d0 di, nm.si, round(sum(pl.amount)) a, round(sum(pl.profit)) p from pl$q$;
  n2 := $q$jsonb_build_array(di, si, a, p, m) order by di, si) from (select pl.d - base.d0 di, nm.si, round(sum(pl.amount)) a, round(sum(pl.profit)) p, round(sum(case when pl.st then pl.amount else 0 end)) m from pl$q$;
  insert into core.fn_src_backup(fn, tag, src) values ('core.f_dash_extra_build','before mvp_428', v_src);
  v_src := replace(replace(replace(v_src, o0, n0), o1, n1), o2, n2);
  execute format('create or replace function core.f_dash_extra_build() returns jsonb language sql stable set search_path to ''pg_catalog'',''public'' as %L', v_src);
end $outer$;
update core.dash_extra set data = core.f_dash_extra_build(), built_at = now() where id;
