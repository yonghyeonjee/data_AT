-- mvp_367 · 샵링커 패키지 주문을 낱개 코드로 (사용자 결정 2026-12-15)
-- 샵링커 모델이 여러 낱개 모델(4색 패키지 · CLT-K…/C…/M…/Y… · INK-M…/C…)인데 이카운트에 패키지 코드가 없으면
--   주문서 줄을 낱개 코드 n줄로 나누고 금액은 주문 금액 1/n (나머지는 첫 줄) · 이카운트 등록 단가가 아니라 주문 금액 기준
--   나눈 줄은 order_queue_line.split_of 에 '낱개 1/4 · 모델' 표시 → 화면이 다른 바탕색으로
-- 이카운트에 패키지 코드가 있으면(세트 품목 · 이름에 패키지/세트) 지금처럼 그대로
-- 추가상품 줄(첫 후보가 낱개 코드가 아닌 줄) · 옵션에 낱개 모델 하나만 적힌 줄은 나누지 않음
-- 이카운트 전송(f_order_body)은 이미 줄의 단가 · 공급가 · 부가세를 보내므로 바꿀 것 없음

alter table ec.order_queue_line add column if not exists split_of text;
comment on column ec.order_queue_line.split_of is '주문 금액을 나눈 줄 — 낱개 1/n · 모델 (패키지 낱개) 또는 세트 코드 (이카운트에 없는 세트를 구성품으로)';

create or replace function core.f_is_pkg_item(p_code text)
returns boolean language sql stable set search_path to 'pg_catalog', 'public' as $$
  select exists (select 1 from inv.item_set s where s.set_code = p_code)
      or exists (select 1 from inv.item i where i.code = p_code and i.name ~* '(패키지|세트|\(SET\)|1\+1)');
$$;

-- 모델이 낱개 여럿이고 이카운트에 패키지 코드가 없으면 [{part, mult, code, name}] · 아니면 null
create or replace function core.f_pkg_parts(p_model text)
returns jsonb language plpgsql stable set search_path to 'pg_catalog', 'public' as $$
declare v_m text := btrim(coalesce(p_model, '')); v_k text; v_c0 text; v_out jsonb;
begin
  if v_m = '' then return null; end if;
  if (select count(distinct part) from core.f_model_parts(v_m)) < 2 then return null; end if;
  v_k := upper(regexp_replace(v_m, '[^A-Za-z0-9가-힣]', '', 'g'));
  -- 패키지 코드가 있으면 그대로: 첫 후보 · 모델 별칭(코드 맞추기) · 품목 모델 · 품목명이 패키지 품목
  v_c0 := core.f_ec_cands_cached(null, v_m, null)->0->>'code';
  if v_c0 is not null and core.f_is_pkg_item(v_c0) then return null; end if;
  if exists (select 1 from ec.product_alias a where a.alias_key = v_k and core.f_is_pkg_item(a.ec_code)) then return null; end if;
  if exists (select 1 from inv.item i
              where i.active and not coalesce(i.excluded, false)
                and (i.name ~* '(패키지|세트|\(SET\)|1\+1)' or exists (select 1 from inv.item_set s where s.set_code = i.code))
                and (upper(regexp_replace(coalesce(i.model, ''), '[^A-Za-z0-9가-힣]', '', 'g')) = v_k
                  or upper(regexp_replace(coalesce(i.name, ''),  '[^A-Za-z0-9가-힣]', '', 'g')) = v_k)) then return null; end if;
  -- 낱개 코드: 품목 자체 모델이 그 낱개 모델인 것(/TND 포함) 먼저 — 모델 별칭은 코드 맞추기에서 다른 색으로 바뀔 수 있음
  --   같은 모델 품목이 여럿이면 후보 · 별칭이 가리키는 것 → 없으면 코드 순 · 품목이 없으면 패키지 아닌 첫 후보 → 별칭
  select jsonb_agg(jsonb_build_object('part', p.part, 'mult', p.mult, 'code', c.code, 'name', i.name) order by p.lo)
    into v_out
    from core.f_model_parts(v_m) p
    cross join lateral (select coalesce(
        (select it.code from inv.item it
          where it.active and not coalesce(it.excluded, false) and it.model ilike p.part || '%'
            and core.f_mkey_k(it.model) = core.f_mkey_k(p.part) and not core.f_is_pkg_item(it.code)
          order by (exists (select 1 from ec.product_alias a where a.ec_code = it.code
                             and a.alias_key = upper(regexp_replace(p.part, '[^A-Za-z0-9가-힣]', '', 'g')))) desc, it.code limit 1),
        (select e.x->>'code' from jsonb_array_elements(core.f_ec_cands_cached(null, p.part, null)) with ordinality e(x, o)
          where not core.f_is_pkg_item(e.x->>'code') order by e.o limit 1),
        (select a.ec_code from ec.product_alias a
          where a.alias_key = upper(regexp_replace(p.part, '[^A-Za-z0-9가-힣]', '', 'g')) and not core.f_is_pkg_item(a.ec_code) order by a.ec_code limit 1)) code) c
    left join inv.item i on i.code = c.code;
  return v_out;
end $$;

-- 샵링커 주문 한 줄을 낱개로 나눌지: {model, parts} 또는 null
create or replace function core.f_sl_split(p_pc text, p_model text, p_option text, p_code0 text)
returns jsonb language plpgsql stable set search_path to 'pg_catalog', 'public' as $$
declare v_m text; v_pp jsonb; v_opt text; v_hit int; v_known boolean := true;
begin
  v_m := (select s.model_norm from core.sl_product_model s
           where s.product_code = p_pc and s.model_norm is not null order by s.model_norm limit 1);
  if v_m is null then v_known := false; v_m := nullif(btrim(coalesce(p_model, '')), ''); end if;
  v_pp := core.f_pkg_parts(v_m);
  if v_pp is null then return null; end if;
  -- 샵링커 모델표에 없는 상품(주문의 모델 글자만 있는 경우)은 낱개 코드를 다 찾았을 때만 나눔
  if not v_known and exists (select 1 from jsonb_array_elements(v_pp) e where e->>'code' is null) then return null; end if;
  -- 첫 후보가 낱개 코드 중 하나이거나 후보가 없을 때만 (추가상품 · 다른 물건 줄은 그대로)
  if p_code0 is not null and not exists (select 1 from jsonb_array_elements(v_pp) e where e->>'code' = p_code0) then return null; end if;
  -- 옵션에 낱개 모델이 하나만 적힌 줄(한 색만 고른 주문)은 그대로
  v_opt := upper(regexp_replace(coalesce(p_option, ''), '[^A-Za-z0-9]', '', 'g'));
  if v_opt <> '' then
    select count(*) into v_hit from jsonb_array_elements(v_pp) e
     where v_opt like '%' || upper(regexp_replace(regexp_replace(e->>'part', '^[A-Za-z]+-', ''), '[^A-Za-z0-9]', '', 'g')) || '%';
    if v_hit = 1 then return null; end if;
  end if;
  return jsonb_build_object('model', v_m, 'parts', v_pp);
end $$;

-- 나눈 줄: 수량 = 주문 수량 × 구성 수량 · 금액 = 주문 금액 × 구성 수량 / 합 (나머지는 첫 줄)
create or replace function core.f_sl_split_lines(p_sp jsonb, p_qty numeric, p_total numeric)
returns table(ord int, code text, name text, qty numeric, line_total numeric, tag text)
language sql immutable set search_path to 'pg_catalog', 'public' as $$
  with e as (
    select t.o::int ord, t.e->>'code' code, t.e->>'name' name, coalesce((t.e->>'mult')::numeric, 1) mult
      from jsonb_array_elements(p_sp->'parts') with ordinality t(e, o)
  ), s as (select e.*, sum(mult) over () tm, count(*) over () n from e),
  r as (select s.*, case when p_total is null then null else round(p_total * s.mult / s.tm) end lt from s)
  select r.ord, r.code, r.name, coalesce(p_qty, 1) * r.mult,
         case when p_total is null then null when r.ord = 1 then r.lt + (p_total - sum(r.lt) over ()) else r.lt end,
         '낱개 ' || r.ord || '/' || r.n || ' · ' || coalesce(p_sp->>'model', '')
    from r order by r.ord;
$$;

create or replace function core.f_sl_eff_n(p_cands jsonb, p_sp jsonb)
returns int language sql immutable as $$
  select case when p_sp is null then jsonb_array_length(coalesce(p_cands, '[]'::jsonb))
              when exists (select 1 from jsonb_array_elements(p_sp->'parts') e where e->>'code' is null) then 0 else 1 end;
$$;
create or replace function core.f_sl_eff_code(p_cands jsonb, p_sp jsonb)
returns text language sql immutable as $$
  select case when p_sp is null then p_cands->0->>'code'
              when exists (select 1 from jsonb_array_elements(p_sp->'parts') e where e->>'code' is null) then null
              else p_sp->'parts'->0->>'code' end;
$$;
revoke all on function core.f_is_pkg_item(text), core.f_pkg_parts(text), core.f_sl_split(text,text,text,text),
  core.f_sl_split_lines(jsonb,numeric,numeric), core.f_sl_eff_n(jsonb,jsonb), core.f_sl_eff_code(jsonb,jsonb) from public, anon, authenticated;

-- 코드 확인 화면: 낱개로 나뉘는 샵링커 모델 → {k: [{part, code, name}]} (화면이 목록을 연 뒤 따로 부름)
create or replace function public.fn_store_code_pkg(p_code text default null)
 returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public'
as $function$
declare v_me text := core.f_staff(p_code);
begin
  if v_me is null then raise exception '상담센터에 로그인해야 볼 수 있습니다' using errcode = '42501'; end if;
  return (select coalesce(jsonb_object_agg(q.k, q.pp), '{}'::jsonb)
            from (select core.f_mkey_k(m.model) k, core.f_pkg_parts(m.model) pp
                    from (select min(model_norm) model from core.sl_product_model
                           where model_norm is not null and (model_norm ~ '패키지$' or model_norm ~ '/')
                           group by core.f_mkey_k(model_norm)) m) q
           where q.pp is not null);
end $function$;
revoke all on function public.fn_store_code_pkg(text) from public;
grant execute on function public.fn_store_code_pkg(text) to anon, authenticated;

-- ── 주문서 만들기 ──
CREATE OR REPLACE FUNCTION core.f_sl_to_order(p_order_nos text[], p_wh text, p_by text, p_allow_neg boolean DEFAULT false, p_picks jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare r record; v_res jsonb; ok int := 0; skip jsonb := '[]'::jsonb; made bigint[] := '{}';
        v_batch text := 'SL-' || to_char(now() at time zone 'Asia/Seoul','YYMMDD-HH24MISS') || '-' || left(coalesce(p_by,'?'),6);
        v_fee_on boolean; v_fee_item text; v_emp text; v_handler text; v_today date;
        v_fee jsonb; v_lines jsonb; v_cc text;
begin
  v_fee_on   := coalesce((select value from core.app_setting where key='sl_fee_on'),'on') = 'on';
  v_fee_item := coalesce((select value from core.app_setting where key='sl_fee_item'),'AS-00076');
  v_emp      := nullif((select value from core.app_setting where key='sl_emp_code'),'');
  v_handler  := nullif((select value from core.app_setting where key='sl_handler'),'');
  v_today    := (now() at time zone 'Asia/Seoul')::date;
  if v_fee_on and not exists (select 1 from inv.item where code = v_fee_item and active) then
    raise exception '운송료 품목(%)이 없습니다. 관리자 품목에서 등록하거나 sl_fee_on 을 끄세요', v_fee_item;
  end if;

  for r in
    with l0 as (
      select o.order_no, o.line_no, o.qty, o.unit_price, o.gross_amount, o.option_text, o.model_code, o.product_code, o.channel_name,
             o.buyer_name_raw, o.channel_account, o.order_at, o.shipped_at, o.goods_kind, o.alt_order_no, o.source_ref,
             (o.shipped_at is not null or o.tracking_no is not null or coalesce(o.status,'') in ('송장전송완료','배송중','배송완료','구매확정','구매결정','교환완료')) shipped,
             nullif(p_picks->>(o.order_no||'#'||o.line_no),'') pick,
             core.f_ec_cands_cached(o.product_name_raw, o.model_code, o.option_text)->0->>'code' c0
        from core.orders o
       where o.source='shoplinker' and o.order_no = any(p_order_nos) and coalesce(o.refund_amount,0)=0
         and not core.f_sl_noorder_line(o.product_code, o.model_code, o.option_text)   /* mvp_360 발행 안함 */
    ), l1 as (
      select l0.*, case when l0.pick is null then core.f_sl_split(l0.product_code, l0.model_code, l0.option_text, l0.c0) end sp from l0
    ), l as (
      /* 보통 줄 */
      select l1.*, 0 sub, coalesce(l1.pick, l1.c0) code, l1.qty eqty,
             case when coalesce(l1.gross_amount,0) > 0 then round(l1.gross_amount / greatest(l1.qty,1)) else l1.unit_price end eprice,
             case when coalesce(l1.gross_amount,0) > 0 then l1.gross_amount end etotal, null::text split_of
        from l1 where l1.sp is null
      union all
      /* 패키지 낱개 줄 (mvp_367) — 주문 금액 1/n */
      select l1.*, x.ord, x.code, x.qty,
             case when x.line_total is null or x.qty = 0 then null else round(x.line_total / x.qty) end, x.line_total, x.tag
        from l1 cross join lateral core.f_sl_split_lines(l1.sp, l1.qty,
               case when coalesce(l1.gross_amount,0) > 0 then l1.gross_amount
                    when l1.unit_price is not null then l1.unit_price * coalesce(l1.qty,1) end) x
       where l1.sp is not null
    )
    select l.order_no, max(l.channel_name) ch, max(l.buyer_name_raw) buyer, max(l.channel_account) acct, bool_or(l.shipped) shipped,
           max(coalesce(l.alt_order_no, l.source_ref)) alt,
           (coalesce(max(l.shipped_at), max(l.order_at)) at time zone 'Asia/Seoul')::date io_date,
           (max(l.order_at) at time zone 'Asia/Seoul')::date ord_date,
           jsonb_agg(jsonb_strip_nulls(jsonb_build_object('item_code', l.code, 'qty', l.eqty,
                                        'unit_price', l.eprice,
                                        'line_total', l.etotal,
                                        'no_stock', (l.goods_kind = '대물'),
                                        'split_of', l.split_of,
                                        'remark', left(l.order_no,100))) order by l.line_no, l.sub) lines,
           count(*) filter (where l.code is null) miss
      from l group by l.order_no
  loop
    if r.miss > 0 then skip := skip || jsonb_build_object('order_no', r.order_no, 'reason', '품목을 못 정한 줄 '||r.miss||'개'); continue; end if;
    if not r.shipped and coalesce((select value from core.app_setting where key='sl_require_ship'),'on') = 'on' then
      skip := skip || jsonb_build_object('order_no', r.order_no, 'reason', '미발송 (송장 없음) — 발송 후에 올립니다'); continue; end if;
    if exists (select 1 from ec.order_queue q where q.order_no = r.order_no and q.status <> 'void') then
      skip := skip || jsonb_build_object('order_no', r.order_no, 'reason', '이미 주문서로 만들었습니다'); continue; end if;
    if core.f_ec_slip_of(r.order_no, r.alt) is not null then
      skip := skip || jsonb_build_object('order_no', r.order_no, 'reason', '이카운트에 이미 등록된 주문 (주문서 현황 업로드 기준)'); continue; end if;

    /* 거래처 코드는 이카운트에 등록된 것만 (mvp_153) — 샵링커 쇼핑몰 계정(거래처 코드표 KEY3/KEY2) 우선, 없으면 채널명. 둘 다 없으면 만들지 않는다 */
    v_cc := coalesce((select cc.cust_code from ec.channel_cust cc where cc.account is not null and cc.account = r.acct limit 1),
                     (select cc.cust_code from ec.channel_cust cc where cc.channel = r.ch limit 1));
    if v_cc is null then
      skip := skip || jsonb_build_object('order_no', r.order_no, 'reason', '이카운트 거래처 코드 없음 — 채널 '||coalesce(r.ch,'?')||' · 계정 '||coalesce(r.acct,'?')||' 이 거래처 코드표에 없습니다 (이카운트에 등록된 코드를 관리자 › 거래처 코드표에 넣어야 합니다)');
      continue;
    end if;
    v_fee   := core.f_sl_fee(r.order_no);
    v_lines := r.lines;
    if v_fee_on and coalesce((v_fee->>'fee')::numeric,0) > 0 then
      v_lines := v_lines || jsonb_build_array(jsonb_build_object(
        'item_code', v_fee_item, 'qty', 1,
        'line_total', (v_fee->>'fee')::numeric,
        'unit_price', (v_fee->>'fee')::numeric,
        'no_stock', true,
        'remark', left(r.order_no,100)));
    end if;

    v_res := core.f_order_submit(jsonb_build_object(
      'origin','online', 'io_date', r.io_date, 'wh_code', p_wh, 'channel', r.ch,
      'order_no', r.order_no,
      'order_ref', r.alt,
      'cust_name', r.buyer,
      'cust_code', v_cc,
      'deal_type', (select c.deal_type from ec.customer c where c.code = v_cc),
      'emp_code', coalesce(v_emp, (select c.handler from ec.customer c where c.code = v_cc)),
      'handler', v_handler,
      'remark', to_char(r.ord_date,'FMMM')||'월 주문건',   /* 주문일의 월 — 이카운트 특이사항으로 간다 (mvp_150) */
      'allow_negative', p_allow_neg, 'lines', v_lines), p_by);
    if coalesce((v_res->>'ok')::boolean,false) then
      ok := ok + 1; made := made || (v_res->>'id')::bigint;
      update ec.order_queue set batch_id = v_batch where id = (v_res->>'id')::bigint;
    else skip := skip || jsonb_build_object('order_no', r.order_no, 'reason', '재고 부족', 'shortage', v_res->'shortage'); end if;
  end loop;
  return jsonb_build_object('ok', ok > 0, 'made', ok, 'ids', to_jsonb(made), 'skipped', skip, 'batch_id', case when ok > 0 then v_batch end);
end $function$;

-- ── 주문서 미리보기 ──
CREATE OR REPLACE FUNCTION core.f_sl_preview(p_order_nos text[], p_wh text DEFAULT '00001'::text, p_picks jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare v jsonb; v_fee_on boolean; v_fee_item text; v_emp text; v_handler text; v_fee_name text;
begin
  v_fee_on   := coalesce((select value from core.app_setting where key='sl_fee_on'),'on') = 'on';
  v_fee_item := coalesce((select value from core.app_setting where key='sl_fee_item'),'AS-00076');
  v_emp      := nullif((select value from core.app_setting where key='sl_emp_code'),'');
  v_handler  := nullif((select value from core.app_setting where key='sl_handler'),'');
  select name into v_fee_name from inv.item where code = v_fee_item;
  drop table if exists pg_temp._pvl;
  create temp table _pvl on commit drop as
    select o.order_no, o.line_no, o.product_name_raw, o.model_code, o.option_text, o.product_code,
           o.qty, o.unit_price, o.gross_amount, o.channel_name, o.buyer_name_raw, o.order_at, o.alt_order_no,
           core.f_sl_model(o.model_code, o.option_text) model_eff,
           core.f_ec_cands_cached(o.product_name_raw, o.model_code, o.option_text) cands,
           (f.j->>'fee')::numeric fee_amt, (f.j->>'trk')::int fee_trk, (f.j->>'known')::boolean fee_known, f.j->>'type' fee_type
      from core.orders o
      cross join lateral (select core.f_sl_fee(o.order_no) j) f
     where o.source='shoplinker' and o.order_no = any(p_order_nos) and coalesce(o.refund_amount,0)=0;
  with l0 as (
    select p.*, nullif(p_picks->>(p.order_no||'#'||p.line_no),'') pick from _pvl p
  ), l1 as (
    select l0.*, case when l0.pick is null then core.f_sl_split(l0.product_code, l0.model_code, l0.option_text, l0.cands->0->>'code') end sp from l0
  ), l as (
    select l1.*, 0 sub, coalesce(l1.pick, l1.cands->0->>'code') code, l1.qty eqty, l1.unit_price eprice,
           coalesce(l1.gross_amount, coalesce(l1.qty,0)*coalesce(l1.unit_price,0)) eamt, null::text split_of,
           jsonb_array_length(l1.cands) en
      from l1 where l1.sp is null
    union all
    select l1.*, x.ord, x.code, x.qty,
           case when x.line_total is null or x.qty = 0 then null else round(x.line_total / x.qty) end, x.line_total, x.tag,
           case when x.code is null then 0 else 1 end
      from l1 cross join lateral core.f_sl_split_lines(l1.sp, l1.qty,
             case when coalesce(l1.gross_amount,0) > 0 then l1.gross_amount else coalesce(l1.qty,0)*coalesce(l1.unit_price,0) end) x
     where l1.sp is not null
  ), x as (
    select l.*, i.name item_name,
           coalesce((select sum(v.qty_signed) from inv.v_ledger v where v.item_code = l.code and v.warehouse = p_wh), 0) have
      from l left join inv.item i on i.code = l.code
  )
  select jsonb_build_object(
    'wh', p_wh, 'wh_name', (select name from ec.warehouse where code = p_wh),
    'emp_code', v_emp, 'handler', v_handler, 'fee_item', case when v_fee_on then v_fee_item end,
    'slips', (select coalesce(jsonb_agg(s order by s->>'order_no'), '[]'::jsonb) from (
       select jsonb_build_object(
         'order_no', order_no, 'io_date', (max(order_at) at time zone 'Asia/Seoul')::date,
         'channel', max(channel_name), 'cust_name', max(buyer_name_raw),
         'order_ref', max(alt_order_no),
         'cust_code', (select cc.cust_code from ec.channel_cust cc where cc.channel = max(x.channel_name) limit 1),
         'emp_code', v_emp, 'handler', v_handler,
         'remark', to_char(max(order_at) at time zone 'Asia/Seoul','FMMM')||'월 주문건 / '
                   || to_char((now() at time zone 'Asia/Seoul')::date,'YYYY-MM-DD'),
         'ship_fee',  max(fee_amt), 'trk_n', max(fee_trk), 'fee_known', bool_or(fee_known), 'fee_type', max(fee_type),
         'already', exists (select 1 from ec.order_queue q where q.order_no = x.order_no and q.status <> 'void'),
         'amount', sum(eamt) + case when v_fee_on then coalesce(max(fee_amt),0) else 0 end,
         'lines', jsonb_agg(jsonb_build_object(
             'line', line_no, 'sub', sub, 'product', product_name_raw, 'option', option_text,
             'model', model_code, 'model_eff', model_eff, 'item_code', code, 'item_name', item_name,
             'qty', eqty, 'unit_price', eprice, 'amount', eamt,
             'have', have, 'short', (code is not null and have < eqty),
             'remark', order_no, 'split', split_of,
             'cands', cands, 'n_cand', en,
             'picked', p_picks ? (order_no||'#'||line_no)) order by line_no, sub)
           || case when v_fee_on and coalesce(max(fee_amt),0) > 0
                   then jsonb_build_array(jsonb_build_object(
                          'line', 99, 'product', '배송비 (운송장 '||max(fee_trk)||'건)',
                          'item_code', v_fee_item, 'item_name', v_fee_name,
                          'qty', 1, 'unit_price', max(fee_amt), 'amount', max(fee_amt),
                          'have', 0, 'short', false, 'remark', x.order_no, 'n_cand', 1, 'fee', true))
                   else '[]'::jsonb end,
         'n_lines', count(*), 'n_miss', count(*) filter (where code is null),
         'n_ambig', count(*) filter (where en > 1 and not (p_picks ? (order_no||'#'||line_no))),
         'n_short', count(*) filter (where code is not null and have < eqty)) s
       from x group by order_no) q),
    'n_slips', (select count(distinct order_no) from x), 'n_lines', (select count(*) from x),
    'fee_total', (select coalesce(sum(fee_amt),0) from (select distinct order_no, fee_amt from x) f),
    'fee_unknown', (select count(*) from (select distinct order_no, fee_known from x) f where not fee_known),
    'n_miss',  (select count(*) from x where code is null),
    'n_ambig', (select count(*) from x where en > 1 and not (p_picks ? (order_no||'#'||line_no))),
    'n_short', (select count(*) from x where code is not null and have < eqty)) into v;
  return v;
end $function$;

-- ── 주문 목록 (f_sl_range) · 주문서 넣기 (f_order_submit) — 지금 정의에서 필요한 곳만 바꿈 ──
do $do$
declare d text; o text;
begin
  -- f_sl_range: 줄에 product_code · 낱개 split · 코드/후보 수를 낱개 기준으로
  d := pg_get_functiondef('core.f_sl_range(date,date,text,text,text,integer,boolean)'::regprocedure); o := d;
  d := replace(d, 'o.product_name_raw, o.model_code, o.option_text, o.qty, o.unit_price,',
                  'o.product_name_raw, o.model_code, o.option_text, o.product_code, o.qty, o.unit_price,');
  d := replace(d, E'    select d.product_name_raw, d.model_code, d.option_text,\n           core.f_ec_cands_cached(d.product_name_raw, d.model_code, d.option_text) cands,\n           core.f_sl_model(d.model_code, d.option_text) model_eff\n      from (select distinct product_name_raw, model_code, option_text from _sll) d;',
                  E'    select z.*, core.f_sl_split(z.product_code, z.model_code, z.option_text, z.cands->0->>''code'') sp   /* mvp_367 패키지 낱개 */\n      from (select d.product_name_raw, d.model_code, d.option_text, d.product_code,\n           core.f_ec_cands_cached(d.product_name_raw, d.model_code, d.option_text) cands,\n           core.f_sl_model(d.model_code, d.option_text) model_eff\n      from (select distinct product_name_raw, model_code, option_text, product_code from _sll) d) z;');
  d := replace(d, E'                 and c.option_text is not distinct from l.option_text',
                  E'                 and c.option_text is not distinct from l.option_text\n                 and c.product_code is not distinct from l.product_code');
  d := replace(d, E'''item_code'', c.cands->0->>''code'', ''item_name'', c.cands->0->>''name'',\n              ''cands'', c.cands, ''n_cand'', jsonb_array_length(c.cands))',
                  E'''item_code'', core.f_sl_eff_code(c.cands, c.sp), ''item_name'', case when c.sp is null then c.cands->0->>''name'' else c.sp->>''model'' end,\n              ''cands'', c.cands, ''n_cand'', core.f_sl_eff_n(c.cands, c.sp), ''split'', c.sp)');
  d := replace(d, E'count(*) filter (where jsonb_array_length(c.cands) > 0)::int mapped,\n           count(*) filter (where jsonb_array_length(c.cands) > 1)::int ambig,',
                  E'count(*) filter (where core.f_sl_eff_n(c.cands, c.sp) > 0)::int mapped,\n           count(*) filter (where core.f_sl_eff_n(c.cands, c.sp) > 1)::int ambig,');
  if (length(d) - length(o)) < 200 or position('f_sl_split(z.product_code' in d) = 0 or position('c.product_code is not distinct' in d) = 0
     or position('f_sl_eff_code(c.cands, c.sp)' in d) = 0 or position('f_sl_eff_n(c.cands, c.sp) > 0' in d) = 0
     or position('o.option_text, o.product_code, o.qty' in d) = 0 then
    raise exception 'f_sl_range 바꿀 곳을 다 찾지 못함';
  end if;
  execute d;

  -- f_order_submit: 줄에 split_of 저장 · 이카운트에 없는 세트를 구성품으로 나눈 줄도 표시
  d := pg_get_functiondef('core.f_order_submit(jsonb,text)'::regprocedure); o := d;
  d := replace(d, '''no_stock'', coalesce((r->>''no_stock'')::boolean,false), ''set_code'', v_code);',
                  '''no_stock'', coalesce((r->>''no_stock'')::boolean,false), ''set_code'', v_code, ''split_of'', ''세트 ''||v_code);');
  d := replace(d, 'insert into ec.order_queue_line (queue_id, line_no, item_code, item_name, qty, unit_price, supply_amt, vat_amt, remark)',
                  'insert into ec.order_queue_line (queue_id, line_no, item_code, item_name, qty, unit_price, supply_amt, vat_amt, remark, split_of)');
  d := replace(d, 'v_price, v_sup, v_vat, nullif(btrim(r->>''remark''),''''));',
                  'v_price, v_sup, v_vat, nullif(btrim(r->>''remark''),''''), nullif(btrim(coalesce(r->>''split_of'','''')),''''));');
  if position('''split_of'', ''세트 ''||v_code' in d) = 0 or position('remark, split_of)' in d) = 0
     or position('nullif(btrim(coalesce(r->>''split_of''' in d) = 0 then
    raise exception 'f_order_submit 바꿀 곳을 다 찾지 못함';
  end if;
  execute d;
end $do$;

-- 관리자 주문서 목록: 줄에 split (나눈 줄 표시) · mvp_367b 로 따로 반영
do $do$
declare d text;
begin
  d := pg_get_functiondef('public.fn_order_queue(text,text,text,integer,integer)'::regprocedure);
  if position('''split'',l.split_of' in d) = 0 then
    d := replace(d, '''qty'',l.qty,''price'',l.unit_price) order by l.line_no', '''qty'',l.qty,''price'',l.unit_price,''split'',l.split_of) order by l.line_no');
    if position('''split'',l.split_of' in d) = 0 then raise exception 'fn_order_queue 바꿀 곳을 찾지 못함'; end if;
    execute d;
  end if;
end $do$;
