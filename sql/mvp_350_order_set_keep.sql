-- mvp_350 — 이카운트에 있는 세트 품목은 주문서에 세트 코드 그대로 (사용자 결정 2026-12-08)
-- · inv.item.ec_seen_at : 이카운트 품목 조회(f_ec_product_sync)에서 마지막으로 본 때
-- · f_order_submit : 세트 품목이 최근 품목 조회에 나온 코드면 주문서 줄은 세트 코드 한 줄,
--   데이터센터 재고(inv.movement)와 재고 부족 확인은 지금처럼 구성품 낱개 기준.
--   최근 품목 조회에 없는 세트(데이터센터에서만 만든 세트)는 지금처럼 구성품으로 풀어 보낸다.

alter table inv.item add column if not exists ec_seen_at timestamptz;
comment on column inv.item.ec_seen_at is '이카운트 품목 조회(f_ec_product_sync)에서 마지막으로 본 때';

-- 마지막 품목 조회에서 갱신된 품목 = 이카운트에 있는 품목
update inv.item set ec_seen_at = updated_at
 where ec_seen_at is null
   and updated_at >= (select max(at) from ec.sync_log where kind = 'product' and ok) - interval '1 hour';

create or replace function core.f_item_in_ec(p_code text)
returns boolean language sql stable set search_path to 'pg_catalog', 'public' as $$
  select coalesce((select it.ec_seen_at >= (select max(at) from ec.sync_log where kind = 'product' and ok) - interval '1 day'
                     from inv.item it where it.code = p_code), false);
$$;
revoke all on function core.f_item_in_ec(text) from public, anon, authenticated;

CREATE OR REPLACE FUNCTION core.f_ec_product_sync(p_by text DEFAULT 'system'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare r jsonb; res jsonb; n int := 0; n_new int := 0; v_t timestamptz := clock_timestamp(); v_cd text;
begin
  res := core.f_ec_call('product', '{}'::jsonb);
  if not coalesce((res->>'ok')::boolean,false) then
    insert into ec.sync_log (kind, ok, detail, by_who) values ('product', false, jsonb_build_object('message', res->>'message'), p_by);
    raise exception '품목 조회 실패: %', coalesce(nullif(res->>'message',''),'응답 오류');
  end if;
  for r in select value from jsonb_array_elements(res#>'{data,Data,Result}') loop
    v_cd := btrim(coalesce(r->>'PROD_CD',''));
    if v_cd = '' then continue; end if;
    if not exists (select 1 from inv.item where code = v_cd) then n_new := n_new + 1; end if;
    insert into inv.item (code, name, spec, unit, category, item_type, track, safety_qty, cost, cost_vat, barcode, updated_at, ec_seen_at)
    values (v_cd,
            coalesce(nullif(btrim(r->>'PROD_DES'),''), v_cd),
            nullif(btrim(r->>'SIZE_DES'),''),
            coalesce(nullif(btrim(r->>'UNIT'),''), 'EA'),
            nullif(btrim(r->>'CLASS_CD'),''),
            nullif(btrim(r->>'PROD_TYPE'),''),
            coalesce(r->>'BAL_FLAG','1') = '1',
            coalesce(nullif(r->>'SAFE_QTY','')::numeric, 0),
            nullif(nullif(r->>'IN_PRICE','')::numeric, 0),
            coalesce(r->>'IN_PRICE_VAT','0') = '1',
            nullif(btrim(r->>'BAR_CODE'),''),
            now(), now())
    on conflict (code) do update set
      name = excluded.name, spec = coalesce(excluded.spec, inv.item.spec), unit = excluded.unit,
      category = coalesce(excluded.category, inv.item.category), item_type = excluded.item_type,
      track = excluded.track, safety_qty = excluded.safety_qty,
      cost = coalesce(excluded.cost, inv.item.cost), cost_vat = excluded.cost_vat,
      barcode = coalesce(excluded.barcode, inv.item.barcode), updated_at = now(), ec_seen_at = now();
    n := n + 1;
  end loop;
  -- 시트에서 만든 품목의 모델명은 유지하되, 비어 있으면 이카운트 상품명에서 모델을 뽑아 채운다
  update inv.item set model = coalesce(model,
      (regexp_match(upper(name), '\y([A-Z]{2,5}-[A-Z0-9]{2,}(?:/[A-Z0-9]{2,})?)\y'))[1])
   where model is null;
  insert into ec.sync_log (kind, ok, detail, ms, by_who)
  values ('product', true, jsonb_build_object('items', n, 'new', n_new),
          extract(milliseconds from clock_timestamp()-v_t)::int, p_by);
  return jsonb_build_object('ok', true, 'items', n, 'new', n_new);
end $function$;

CREATE OR REPLACE FUNCTION core.f_order_submit(p_data jsonb, p_by text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare v_id bigint; r jsonb; i int := 0; v_code text; v_qty numeric; v_wh text; v_date date; v_lines jsonb; v_exp jsonb := '[]'::jsonb;
        v_mv jsonb := '[]'::jsonb;
        v_short jsonb := '[]'::jsonb; v_cur numeric; v_price numeric; v_tot numeric; v_sup numeric; v_vat numeric; v_ns boolean;
        c record; v_ctot numeric; v_cqty numeric; v_rem numeric; v_comp jsonb; v_lt numeric; v_keep boolean;
begin
  v_wh   := coalesce(nullif(btrim(p_data->>'wh_code'),''), '00001');
  v_date := coalesce(nullif(btrim(p_data->>'io_date'),'')::date, (now() at time zone 'Asia/Seoul')::date);
  v_lines := coalesce(p_data->'lines', '[]'::jsonb);
  if jsonb_array_length(v_lines) = 0 then raise exception '품목을 한 줄 이상 넣으세요'; end if;
  if not exists (select 1 from ec.warehouse where code = v_wh and active) then raise exception '창고가 없습니다: %', v_wh; end if;

  -- 세트: 재고(v_mv)는 구성품으로 푼다. 세트 금액은 구성품 수량 비율로 나누고, 나머지는 첫 구성품에 붙여 합계가 같게 한다.
  -- 주문서 줄(v_exp)은 이카운트에 있는 세트면 세트 코드 그대로, 없는 세트면 구성품 줄.
  for r in select value from jsonb_array_elements(v_lines) loop
    v_code := upper(btrim(coalesce(r->>'item_code','')));
    v_qty  := nullif(btrim(coalesce(r->>'qty','')),'')::numeric;
    if v_code = '' then raise exception '품목코드가 빈 줄이 있습니다 (%)', coalesce(r->>'item_name','?'); end if;
    if v_qty is null or v_qty <= 0 then raise exception '% : 수량은 0보다 커야 합니다', v_code; end if;
    if not exists (select 1 from inv.item where code = v_code and active) then raise exception '없는 품목입니다: %', v_code; end if;
    if exists (select 1 from inv.item_set s where s.set_code = v_code) then
      v_price := nullif(regexp_replace(coalesce(r->>'unit_price',''),'[^0-9.-]','','g'),'')::numeric;
      v_ctot := coalesce(nullif(regexp_replace(coalesce(r->>'line_total',''),'[^0-9.-]','','g'),'')::numeric,
                         case when v_price is null then null else round(v_price * v_qty) end);
      select sum(qty) into v_cqty from inv.item_set where set_code = v_code;
      v_rem := v_ctot; v_comp := '[]'::jsonb;
      for c in select s.comp_code, s.qty from inv.item_set s where s.set_code = v_code order by s.comp_code loop
        v_lt := case when v_ctot is null then null else round(v_ctot * c.qty / v_cqty) end;
        v_comp := v_comp || jsonb_build_object('item_code', c.comp_code, 'qty', c.qty * v_qty,
                    'line_total', v_lt, 'remark', left(coalesce(nullif(r->>'remark',''),'')||' [세트 '||v_code||']', 100),
                    'no_stock', coalesce((r->>'no_stock')::boolean,false), 'set_code', v_code);
        if v_ctot is not null then v_rem := v_rem - v_lt; end if;
      end loop;
      if v_ctot is not null and v_rem <> 0 then
        v_comp := jsonb_set(v_comp, '{0,line_total}', to_jsonb(((v_comp->0->>'line_total')::numeric) + v_rem));
      end if;
      v_mv := v_mv || v_comp;
      v_keep := core.f_item_in_ec(v_code);
      if v_keep then v_exp := v_exp || r; else v_exp := v_exp || v_comp; end if;
    else
      v_exp := v_exp || r;
      v_mv := v_mv || r;
    end if;
  end loop;
  v_lines := v_exp;

  for r in select value from jsonb_array_elements(v_mv) loop
    v_code := upper(btrim(coalesce(r->>'item_code','')));
    v_qty  := nullif(btrim(coalesce(r->>'qty','')),'')::numeric;
    if not exists (select 1 from inv.item where code = v_code and active) then raise exception '없는 품목입니다: %', v_code; end if;
    select no_stock into v_ns from inv.item where code = v_code;
    if v_ns or coalesce((r->>'no_stock')::boolean,false) then continue; end if;
    select coalesce(sum(qty_signed),0) into v_cur from inv.v_ledger where item_code = v_code and warehouse = v_wh;
    if v_cur < v_qty then v_short := v_short || jsonb_build_object('item', v_code, 'have', v_cur, 'need', v_qty); end if;
  end loop;
  if jsonb_array_length(v_short) > 0 and not coalesce((p_data->>'allow_negative')::boolean, false) then
    return jsonb_build_object('ok', false, 'shortage', v_short);
  end if;

  insert into ec.order_queue (created_by, origin, io_date, channel, order_no, cust_code, cust_name, wh_code,
                              emp_code, deal_type, kind_code, handler, phone, addr, due_date, remark, status, stock_applied, order_ref)
  values (p_by, coalesce(nullif(p_data->>'origin',''),'online'), v_date, nullif(btrim(p_data->>'channel'),''),
          nullif(btrim(p_data->>'order_no'),''), nullif(btrim(p_data->>'cust_code'),''), nullif(btrim(p_data->>'cust_name'),''),
          v_wh, nullif(btrim(p_data->>'emp_code'),''), nullif(btrim(p_data->>'deal_type'),''), nullif(btrim(p_data->>'kind_code'),''),
          nullif(btrim(p_data->>'handler'),''),
          nullif(btrim(p_data->>'phone'),''), nullif(btrim(p_data->>'addr'),''), nullif(btrim(p_data->>'due_date'),'')::date,
          nullif(btrim(p_data->>'remark'),''), 'ready', true, nullif(btrim(p_data->>'order_ref'),''))
  returning id into v_id;

  -- 주문서 줄
  for r in select value from jsonb_array_elements(v_lines) loop
    i := i + 1;
    v_code := upper(btrim(r->>'item_code'));
    v_qty  := (r->>'qty')::numeric;
    v_tot := nullif(regexp_replace(coalesce(r->>'line_total',''),'[^0-9.-]','','g'),'')::numeric;
    v_price := nullif(regexp_replace(coalesce(r->>'unit_price',''),'[^0-9.-]','','g'),'')::numeric;
    if v_tot is not null then v_price := round(v_tot / v_qty); else v_tot := case when v_price is null then null else round(v_price * v_qty) end; end if;
    v_sup := nullif(regexp_replace(coalesce(r->>'supply_amt',''),'[^0-9.-]','','g'),'')::numeric;
    v_vat := nullif(regexp_replace(coalesce(r->>'vat_amt',''),'[^0-9.-]','','g'),'')::numeric;
    if v_tot is not null and v_sup is null then v_sup := round(v_tot / 1.1); end if;
    if v_tot is not null and v_vat is null then v_vat := v_tot - v_sup; end if;
    insert into ec.order_queue_line (queue_id, line_no, item_code, item_name, qty, unit_price, supply_amt, vat_amt, remark)
    values (v_id, i, v_code, coalesce(nullif(btrim(r->>'item_name'),''), (select name from inv.item where code = v_code)), v_qty,
            v_price, v_sup, v_vat, nullif(btrim(r->>'remark'),''));
  end loop;

  -- 데이터센터 재고 (세트는 구성품 낱개)
  for r in select value from jsonb_array_elements(v_mv) loop
    v_code := upper(btrim(r->>'item_code'));
    v_qty  := (r->>'qty')::numeric;
    v_tot := nullif(regexp_replace(coalesce(r->>'line_total',''),'[^0-9.-]','','g'),'')::numeric;
    v_price := nullif(regexp_replace(coalesce(r->>'unit_price',''),'[^0-9.-]','','g'),'')::numeric;
    if v_tot is not null then v_price := round(v_tot / v_qty); end if;
    select no_stock into v_ns from inv.item where code = v_code;
    if not (v_ns or coalesce((r->>'no_stock')::boolean,false)) then
      insert into inv.movement (moved_at, kind, item_code, warehouse, qty, unit_cost, ref_type, ref_no, note, created_by)
      values ((v_date::timestamp + interval '12 hours') at time zone 'Asia/Seoul', 'out', v_code, v_wh, v_qty,
              v_price, 'order', v_id::text,
              coalesce(nullif(btrim(p_data->>'channel'),'')||' ', '') || coalesce(nullif(btrim(p_data->>'order_no'),''),'주문 '||v_id)
                || case when r ? 'set_code' then ' (세트 '||(r->>'set_code')||')' else '' end, p_by);
    end if;
  end loop;
  return jsonb_build_object('ok', true, 'id', v_id, 'lines', i, 'shortage', v_short);
end $function$;
