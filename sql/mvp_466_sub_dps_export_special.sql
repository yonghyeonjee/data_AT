-- mvp_466 (2027-01-01) 구독 요금표 내보내기에 DPS 특정기간 할인(할인율 % · 개월) 칸 추가
--   배경: 2027-01 삼세페 '7개월 50% 할인'은 가전 전체가 아니라 DPS 구독모델조회에 모델별로 붙어 있다
--         (2027-01-01 08:48 수집분: 요금제 3,466줄 · 50% · 7개월 / 냉장고 · 오디오 · 갤럭시 북·탭 0 / 청소기 10모델 전부)
--   items 원소 11번째 = [special_rate, special_months] (없으면 null) — tools/sub/build_sub.mjs 가 요금표 파일의 sp 로 넣고 sub_tab.js calc 가 읽는다
--   앞 10칸은 그대로라 예전 build_sub.mjs 도 그대로 돈다
create or replace function public.fn_sub_dps_export()
 returns jsonb
 language sql
 stable security definer
 set search_path to 'pg_catalog', 'public'
as $function$
  with f as (select fetch_id, finished_at, rows from dps.sub_model_fetch where finished_at is not null order by finished_at desc limit 1),
       a as (select * from dps.sub_model where active)
  select jsonb_build_object(
    'fetch_id',   (select fetch_id from f),
    'fetched_at', (select finished_at from f),
    'fetch_rows', (select rows from f),
    'rows',       (select count(*) from a),
    'models',     (select count(distinct model) from a),
    'items',      coalesce((select jsonb_agg(jsonb_build_array(model, category, seg, term_months, service, visit_cycle, total_fee, monthly_fee,
                      exists(select 1 from jsonb_array_elements(prepay) e where coalesce((e->>'ratio')::int, 0) > 0),
                      case when coalesce(product_fee, 0) > 0 and product_fee < total_fee then product_fee end,
                      case when coalesce(nullif(vals->>'special_rate','')::numeric, 0) > 0 and coalesce(nullif(vals->>'special_months','')::numeric, 0) > 0
                           then jsonb_build_array(nullif(vals->>'special_rate','')::numeric, nullif(vals->>'special_months','')::numeric) end) order by row_no, model, term_months, service, visit_cycle)
                    from a), '[]'::jsonb));
$function$;
