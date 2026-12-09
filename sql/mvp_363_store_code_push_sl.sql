-- mvp_363 · 상담센터 /store/code '샵링커로 보낼 목록' (읽기 전용)
-- 샵링커 상품 마스터(core.sl_product_model, 상품코드 → 모델명) 중 손볼 상품코드만:
--   fix  = 표기 정리: 모델명에 /TND · 띄어쓰기 · 소문자 등이 섞여 정리된 모델명(model_norm)과 다름 → 정리된 값 제안
--   diff = 코드 맞추기로 이어진 이카운트 품목의 모델명(없으면 품목명)과 모델 글자가 다름(오타 · 다른 표기) → 직접 판단
--   none = 모델명 대신 '상품상세참조' 같은 글이 들어 있어 모델을 알 수 없음 → 직접 입력
--   ec2  = 같은 샵링커 모델이 이카운트 코드 두 개 이상에 이어짐 → 샵링커가 아니라 이카운트 중복 코드 정리 대상
-- 이미 들어온 주문은 고치지 않음(주문서 만들 때 매핑으로 처리). 샵링커에 올리는 일은 사람이 함.

create or replace function core.f_code_push_sl()
returns jsonb language sql stable set search_path to 'pg_catalog', 'public' as $$
  with s as (
    select product_code pc, model_no raw, model_norm mn, core.f_mkey_k(model_norm) k from core.sl_product_model
  ), o as (
    select product_code pc, count(*) no, max(product_name_raw) nm, to_char(max(order_at) at time zone 'Asia/Seoul', 'YYYY-MM-DD') last
      from core.orders where source = 'shoplinker' and product_code is not null group by product_code
  ), a as (
    select alias_key k, array_agg(distinct ec_code order by ec_code) ecs from ec.product_alias group by alias_key
  ), j as (
    select s.*, coalesce(o.no, 0) no, o.nm, o.last, a.ecs from s left join o using (pc) left join a using (k)
  ), r as (
    select j.*, i.code ec, coalesce(nullif(i.model, ''), i.name) em, i.name en,
           case when j.mn is null then 'none'
                when cardinality(j.ecs) > 1 then 'ec2'
                when j.raw <> j.mn then 'fix'
                when i.code is not null and core.f_mkey_k(coalesce(nullif(i.model, ''), i.name)) <> j.k then 'diff' end st
      from j left join inv.item i on cardinality(j.ecs) = 1 and i.code = j.ecs[1]
  )
  select jsonb_build_object(
    'at', (select max(updated_at) from core.sl_product_model),
    'rows', coalesce(jsonb_agg(jsonb_build_object(
        'pc', pc, 'raw', raw, 'want', case when st = 'fix' then mn end, 'nm', nm, 'no', no, 'last', last,
        'ec', ec, 'em', em, 'en', en, 'ecs', case when st = 'ec2' then ecs end, 'st', st)
      order by no desc, pc), '[]'::jsonb))
  from r where st is not null;
$$;
revoke all on function core.f_code_push_sl() from public, anon, authenticated;

create or replace function public.fn_store_code_push_sl(p_code text)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public' as $$
declare v_me text := core.f_staff(p_code);
begin
  if v_me is null then raise exception '상담센터에 로그인해야 볼 수 있습니다' using errcode = '42501'; end if;
  return core.f_code_push_sl();
end $$;
revoke all on function public.fn_store_code_push_sl(text) from public;
grant execute on function public.fn_store_code_push_sl(text) to anon, authenticated;
