-- mvp_361 (2026-12-09) — 대시보드 구독 비중 [사원별] 보기용: core.f_dash_subc 에 'staff' 추가
--   staff = [일(신청일 - p_from), 사원 이름, 건, 총구독료] · 해지완료 제외 · 올인원
--   사원 이름 = dps.perf_line 에서 같은 사원코드의 최근 이름(구독계약조회 이름은 가려져 있어 사원별 실적 이름과 맞춘다)
CREATE OR REPLACE FUNCTION core.f_dash_subc(p_from date, p_to date)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'pg_catalog', 'public'
AS $function$
with c as (select case status when '접수' then 0 when '구독' then 1 when '해지완료' then 2 else 3 end st, apply_date, contract_date,
                  coalesce(total_fee,0) tot, coalesce(product_fee,0) prod, coalesce(monthly_fee,0) mon, staff_code, staff_name
             from dps.sub_contract where kind = 'allinone'),
r as (select (contract_date - p_from) di, 0 b, st, count(*) n, sum(tot) tot, sum(prod) prod, sum(mon) mon from c where contract_date between p_from and p_to group by 1, 3
      union all
      select (apply_date - p_from), 1, st, count(*), sum(tot), sum(prod), sum(mon) from c where apply_date between p_from and p_to group by 1, 3),
g as (select (changed_on - p_from) di, case when new_status = '구독' then 0 when new_status = '해지완료' then 1 else 2 end k, count(*) n
        from dps.sub_contract_change where kind = 'allinone' and change = 'status' and changed_on between p_from and p_to group by 1, 2),
sc as (select distinct staff_code from c where apply_date between p_from and p_to and st <> 2 and staff_code is not null),
nm as (select sc.staff_code, (select l.staff_name from dps.perf_line l where l.staff_code = sc.staff_code order by l.perf_date desc limit 1) nm from sc),
s as (select (c.apply_date - p_from) di, coalesce(nm.nm, c.staff_name, '미확인') nm, count(*) n, sum(c.tot) tot
        from c left join nm on nm.staff_code = c.staff_code
       where c.apply_date between p_from and p_to and c.st <> 2 group by 1, 2)
select jsonb_build_object(
  'st', jsonb_build_array('접수','구독','해지완료','기타'),
  'rows', coalesce((select jsonb_agg(jsonb_build_array(di, b, st, n, round(tot), round(prod), round(mon)) order by di, b, st) from r), '[]'::jsonb),
  'chg', coalesce((select jsonb_agg(jsonb_build_array(di, k, n) order by di, k) from g), '[]'::jsonb),
  'staff', coalesce((select jsonb_agg(jsonb_build_array(di, nm, n, round(tot)) order by di, nm) from s), '[]'::jsonb),
  'full_from', (select min(date_from) from dps.sub_contract_fetch),
  'chg_from', (select min(changed_on) from dps.sub_contract_change where kind = 'allinone'),
  'fetched', (select to_char(max(started_at) at time zone 'Asia/Seoul', 'MM-DD HH24:MI') from dps.sub_contract_fetch),
  'direct_at', (select to_char(max(at) at time zone 'Asia/Seoul', 'MM-DD HH24:MI') from core.direct_pull_log where ok))
$function$;
