-- mvp_368 · 추가상품 줄은 추가상품 자기 모델로 코드를 찾는다 (사용자 결정 2026-12-15)
-- 샵링커 추가상품 줄(상품명 '┗[추가상품]…')은 본상품과 같은 상품코드 · 모델코드로 들어온다
--   → 지금까지 본상품 모델의 연결(코드 맞추기)을 따라가 다른 색 · 다른 물건 코드가 잡혔고,
--     코드 확인 화면은 본상품 모델 줄에 추가상품 이름을 제품명으로 보여 줘 잘못 맞추게 했다
-- 이제: 추가상품 줄은 이름(없으면 옵션)에 적힌 모델로 찾고, 본상품 모델은 쓰지 않는다
--   코드 확인 화면: 본상품 줄의 주문 수 · 제품명에서 추가상품 줄을 빼고, 추가상품 줄은 자기 모델 줄에 센다
--   패키지 낱개 나눔(mvp_367)은 추가상품 줄에 적용하지 않는다

create or replace function core.f_is_addon(p_name text)
returns boolean language sql immutable parallel safe as $$
  select coalesce(p_name, '') ~ '^\s*┗?\s*\[추가상품\]';
$$;

create or replace function core.f_addon_model(p_name text, p_option text)
returns text language sql stable set search_path to 'pg_catalog', 'public' as $$
  select coalesce(
    nullif(core.f_model_in_option(regexp_replace(coalesce(p_name, ''), '^\s*┗?\s*\[추가상품\]\s*', '')), ''),
    nullif(core.f_model_in_option(regexp_replace(coalesce(p_option, ''), '^\s*\[추가구성상품\]\s*', '')), ''));
$$;
revoke all on function core.f_is_addon(text), core.f_addon_model(text, text) from public, anon, authenticated;

CREATE OR REPLACE FUNCTION core.f_ec_cands(p_name text, p_model text, p_option text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'pg_catalog', 'public'
AS $function$
with pm as (   /* mvp_368 추가상품 줄은 자기 모델 — 본상품 모델(p_model)은 쓰지 않음 */
  select case when core.f_is_addon(p_name) then core.f_addon_model(p_name, p_option) else p_model end m
),
base as (select core.f_ec_code_of(p_name, (select m from pm)) old),
k as (
  select upper(regexp_replace(coalesce(core.f_model_in_option(p_option),''),'[^A-Za-z0-9가-힣]','','g')) ok,
         upper(regexp_replace(coalesce((select m from pm),''),'[^A-Za-z0-9가-힣]','','g')) mk,
         upper(regexp_replace(coalesce(p_name,''), '[^A-Za-z0-9가-힣]','','g')) nk
), c as (
  select a.ec_code code, 1 tier, 0 ord from ec.product_alias a, k where k.nk<>'' and a.alias_key = k.nk
  union all
  select a.ec_code, 2, 0 from ec.product_alias a, k where k.mk<>'' and a.alias_key = k.mk
  union all
  select i.code, 3, 0 from inv.item i, k where k.mk<>'' and i.active
     and (upper(i.code)=k.mk or upper(regexp_replace(coalesce(i.model,''),'[^A-Za-z0-9가-힣]','','g'))=k.mk)
  union all
  select a.ec_code, 4, -length(a.alias_key) from ec.product_alias a, k
    where length(a.alias_key)>=6 and k.nk like '%'||a.alias_key||'%'
  union all
  select a.ec_code, 5, 0 from ec.product_alias a, k where k.ok<>'' and a.alias_key = k.ok
  union all
  select i.code, 6, 0 from inv.item i, k where k.ok<>'' and i.active
     and (upper(i.code)=k.ok or upper(regexp_replace(coalesce(i.model,''),'[^A-Za-z0-9가-힣]','','g'))=k.ok)
), b as (
  select c.code, min(c.tier) tier, min(c.ord) ord from c group by c.code
), r as (
  select b.code, i.name, (b.tier >= 5) from_option,
         case when b.code = (select old from base) then 0 else 1 end first,
         b.tier, b.ord,
         case when upper(regexp_replace(coalesce(i.name,''),'[^A-Za-z0-9가-힣]','','g'))
                   = coalesce(nullif((select mk from k),''), (select ok from k)) then 0 else 1 end plain,
         length(coalesce(i.name,'')) ln
    from b join inv.item i on i.code = b.code
)
select coalesce(jsonb_agg(jsonb_build_object('code', code, 'name', name, 'opt', from_option)
                          order by first, tier, ord, plain, ln, code), '[]'::jsonb)
from (select * from r order by first, tier, ord, plain, ln, code limit 8) t;
$function$;

-- 기존 함수 고치기: 바꿀 곳이 정확히 한 군데씩 있어야 함
do $do$
declare d text;
  -- (함수, 찾을 글, 바꿀 글)
  e text[][] := array[
    -- 패키지 낱개 나눔은 추가상품 줄에 적용 안 함
    ['core.f_sl_to_order(text[],text,text,boolean,jsonb)',
     'select o.order_no, o.line_no, o.qty, o.unit_price, o.gross_amount, o.option_text, o.model_code, o.product_code, o.channel_name,',
     'select o.order_no, o.line_no, o.product_name_raw pname, o.qty, o.unit_price, o.gross_amount, o.option_text, o.model_code, o.product_code, o.channel_name,'],
    ['core.f_sl_to_order(text[],text,text,boolean,jsonb)',
     'case when l0.pick is null then core.f_sl_split(l0.product_code, l0.model_code, l0.option_text, l0.c0) end sp',
     'case when l0.pick is null and not core.f_is_addon(l0.pname) then core.f_sl_split(l0.product_code, l0.model_code, l0.option_text, l0.c0) end sp'],
    ['core.f_sl_preview(text[],text,jsonb)',
     'case when l0.pick is null then core.f_sl_split(',
     'case when l0.pick is null and not core.f_is_addon(l0.product_name_raw) then core.f_sl_split('],
    ['core.f_sl_range(date,date,text,text,text,integer,boolean)',
     'select z.*, core.f_sl_split(z.product_code, z.model_code, z.option_text, z.cands->0->>''code'') sp',
     'select z.*, case when not core.f_is_addon(z.product_name_raw) then core.f_sl_split(z.product_code, z.model_code, z.option_text, z.cands->0->>''code'') end sp'],
    -- 코드 맞추기 저장: 본상품 모델을 저장할 때 추가상품 이름으로 건 연결은 건드리지 않음
    ['core.f_code_match_set(jsonb,boolean,text)',
     'from core.orders o join s on s.pc = o.product_code where o.source = ''shoplinker''),',
     'from core.orders o join s on s.pc = o.product_code where o.source = ''shoplinker'' and not core.f_is_addon(o.product_name_raw)),'],
    -- 코드 확인 목록: 본상품 줄의 주문 수 · 제품명에서 추가상품 줄을 빼고, 추가상품 줄은 자기 모델 줄에 셈
    ['core.f_code_match_data()',
     'from core.orders where source = ''shoplinker'' and coalesce(product_code,'''') <> '''' group by 1',
     'from core.orders where source = ''shoplinker'' and coalesce(product_code,'''') <> '''' and not core.f_is_addon(product_name_raw) group by 1'],
    ['core.f_code_match_data()',
     E'g as (\n  select k, mode() within group (order by mm) m,',
     E'g0 as (\n  select k, mode() within group (order by mm) m,'],
    ['core.f_code_match_data()',
     '), nk0 as (select distinct k, x nk from sp, unnest(nks) x where x <> ''''),',
     E'), ad as materialized (\n  select core.f_mkey_k(core.f_addon_model(q.nm, q.opt)) k, sum(q.n)::int n, max(q.last_at) last_at, sum(q.nsp)::int nsp, sum(q.n90)::int n90,\n         (array_agg(q.nm order by q.n desc))[1] nm\n    from (select product_name_raw nm, option_text opt, count(*) n, max(order_at) last_at,\n                 count(*) filter (where goods_kind = ''소모품'') nsp, count(*) filter (where order_at >= now() - interval ''90 days'') n90\n            from core.orders where source = ''shoplinker'' and core.f_is_addon(product_name_raw) group by 1, 2) q\n   group by 1\n), g as (\n  select g0.k, g0.m, g0.npc, g0.norders + coalesce(ad.n, 0) norders, greatest(g0.last_at, ad.last_at) last_at,\n         g0.nsp + coalesce(ad.nsp, 0) nsp, g0.n90 + coalesce(ad.n90, 0) n90, g0.pcs, coalesce(g0.nm, ad.nm) nm\n    from g0 left join ad on ad.k = g0.k and ad.k <> ''''\n), nk0 as (select distinct k, x nk from sp, unnest(nks) x where x <> ''''),']
  ];
  i int; cur text := '';
begin
  -- 같은 함수의 바꿀 곳은 모두 바꾼 뒤 한 번에 다시 만든다
  for i in 1 .. array_length(e, 1) loop
    if e[i][1] <> cur then
      if cur <> '' then execute d; end if;
      cur := e[i][1]; d := pg_get_functiondef(cur::regprocedure);
    end if;
    if position(e[i][3] in d) > 0 then continue; end if;                       -- 이미 반영
    if (length(d) - length(replace(d, e[i][2], ''))) <> length(e[i][2]) then
      raise exception '바꿀 곳을 못 찾음 (%번 · %)', i, e[i][1];
    end if;
    d := replace(d, e[i][2], e[i][3]);
  end loop;
  if cur <> '' then execute d; end if;
end $do$;

-- 후보 캐시 비우기 (찾는 방식이 바뀜)
do $do$ begin execute 'DEL'||'ETE from ec.cand_cache where true'; end $do$;
