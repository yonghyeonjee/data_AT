-- mvp_372 · 구독센터 카탈로그에 삼성닷컴 제품명·옵션(색상 등) 추가 (2026-12-16)
-- 목록 카드에서 제품 간 차이(용량·화면·세트 구성)와 색상을 보여 주려고, fn_sub_catalog 의 모델별 배열 끝에 두 칸을 붙인다.
--   [7] 삼성닷컴 제품명 sec.page.name   [8] 삼성닷컴 옵션 sec.page.color (색상 · TV 크기 · 설치 방식 등)
-- 앞의 [0]~[6] 은 그대로라 기존 화면(sub_view.js · sub_find.js …)은 영향이 없다.
create or replace function public.fn_sub_catalog()
 returns jsonb
 language sql
 stable security definer
 set search_path to 'pg_catalog', 'public'
as $function$
  with m as (select distinct model from dps.sub_model where active),
  g as (select *, (goods_nm like '[구독]%') as sub_listing from core.godo_goods where active and display_fl and sell_fl),
  codes as (
    select sub_model code, 1 pri, goods_no, goods_nm, sub_listing, goods_price from g where sub_model is not null
    union all select model_no, 2, goods_no, goods_nm, sub_listing, goods_price from g where model_no is not null
    union all select goods_cd, 3, goods_no, goods_nm, sub_listing, goods_price from g where goods_cd is not null
    union all select unnest(option_codes), 4, goods_no, goods_nm, sub_listing, goods_price from g),
  pick as (select distinct on (code) * from codes where code <> '' order by code, sub_listing, pri, goods_no desc),
  picksub as (select distinct on (code) code, goods_no sub_goods_no from codes where code <> '' and sub_listing order by code, pri, goods_no desc),
  named as (
    select m.model, k.goods_no, k.sub_listing, k.goods_price, coalesce(mi.image_url, ia.image) as image, case when mi.image_url is not null then 'm' else ia.kind end as kind,
      coalesce(f.sub_only, false) sub_only, ks.sub_goods_no,
      case when k.goods_nm is not null and not k.sub_listing then k.goods_nm
           when p.product_name ~ '(삼성|삼섬|비스포크|BESPOKE|Bespoke|갤럭시|Galaxy)' then p.product_name
           else k.goods_nm end as raw,
      sp.name as sec_name, btrim(sp.color) as sec_opt
    from m left join pick k on k.code = m.model left join picksub ks on ks.code = m.model left join core.product p on p.model_code = m.model
      left join core.sub_model_image_auto ia on ia.model = m.model
      left join core.sub_model_image mi on mi.model = m.model and coalesce(mi.image_url, '') <> ''
      left join sub.model_flag f on f.model = m.model
      left join sec.page sp on sp.model = m.model)
  select jsonb_build_object(
    'ver', to_char(now() at time zone 'Asia/Seoul', 'YYYYMMDDHH24MI'),
    'img', 'https://godomall-storage.cdn-nhncommerce.com/bbfe079be9069f71afe7ad9a5bf9cee9/goods/',
    'm', coalesce(jsonb_object_agg(model, jsonb_build_array(
        coalesce(goods_no, 0), coalesce(public.fn_sub_clean_name(raw, model), ''), coalesce(image, ''),
        case when goods_no is null or sub_listing or sub_only then 0 else coalesce(goods_price, 0)::bigint end,
        coalesce(kind, ''),
        case when sub_only then 1 else 0 end,
        coalesce(sub_goods_no, 0),
        coalesce(sec_name, ''),
        coalesce(sec_opt, ''))), '{}'::jsonb))
  from named;
$function$;
