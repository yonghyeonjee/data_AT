/* mvp_408 — DPS 구매만 있고 상담이 없던 구매를 구매일 상담(판매완료)으로 (2026-12-21 · 적용 기록)

   "이런거 왜 상담내역 안 넣어놨어 · 구매날로 · 11월~12월 20일까지"
   mvp_403 의 dps_only_backfill(10-26~11-30 · 고객당 한 줄 116건)에 이어, 2026-11-01 ~ 12-20 을 고객 x 구매일 단위로.
   결과 68건 (11월 11건 9명 · 12월 57건 56명) · core.consult_bulk_log tag 'bulk_20261221b' kind 'dps_buyday_backfill'.
   이미 적용됨 — 다시 돌리면 'already applied' 로 멈춘다. temp 표 정리 문장은 MCP 제한 때문에 execute 로 쪼개 보냈다.
   되돌리기: 그 tag 의 consult_id 줄(crm.consult)과 pii.field (src 'crm.consult', k = consult_id) 를 지운다. */
do $$
declare v_tag text := 'bulk_20261221b'; n_c int; n_i int; n_off int;
begin
  if exists (select 1 from core.consult_bulk_log where tag = v_tag) then raise exception 'already applied'; end if;
  create temp table _bf2 as
  with o as (
    select o.id, o.buyer_key, (o.order_at at time zone 'Asia/Seoul')::date d, o.order_at, o.net_amount, o.handler, o.sale_kind, o.product_name_raw, o.buyer_name_raw, o.category
      from core.orders o where o.source = 'dps' and not coalesce(o.is_test,false) and nullif(btrim(o.buyer_key),'') is not null
       and o.order_at >= '2026-11-01 00:00+09' and o.order_at < '2026-12-21 00:00+09'
  ), g as (
    select buyer_key, d, array_agg(id) ids, string_agg(distinct category, ', ') filter (where net_amount > 0 and category is not null) cats
      from o group by 1,2 having sum(net_amount) > 0
  ), f as (
    select distinct on (o.buyer_key, o.d) o.buyer_key, o.d, o.id oid, o.order_at, o.handler, o.sale_kind, o.product_name_raw, o.buyer_name_raw
      from o where o.net_amount > 0 and nullif(btrim(o.handler),'') is not null
     order by o.buyer_key, o.d, o.net_amount desc, o.id
  )
  select f.*, g.cats, cu.id cust_id, cu.name cname, cu.phone cphone, cu.phone_mac, cu.phone_m8,
         row_number() over (order by f.order_at, f.oid) rn
    from g join f using (buyer_key, d) join crm.customer cu on cu.buyer_key = g.buyer_key
   where coalesce(cu.name,'') !~* '^DP'
     and not exists (select 1 from crm.consult c where c.linked_order_id = any(g.ids))
     and not exists (select 1 from crm.consult c where (c.buyer_key = g.buyer_key or (cu.phone_m8 is not null and c.phone_m8 = cu.phone_m8))
                        and (c.consult_at at time zone 'Asia/Seoul')::date between g.d - 1 and g.d + 1);
  select count(*) into n_c from _bf2;

  alter table crm.consult disable trigger user;
  with ins as (
    insert into crm.consult (source, source_ref, consult_at, handler, customer_name, phone, phone_mac, phone_m8, buyer_key,
        channel_code, type_code, type_codes, method, interest_category, result, sale_kind, linked_order_id, purchase_item, content, notes, raw_payload, updated_at)
    select 'store', 'DPS'||to_char(d,'YYMMDD')||'-B'||lpad(rn::text,4,'0'), order_at, handler,
           coalesce(nullif(btrim(cname),''), nullif(btrim(buyer_name_raw),'')), cphone, phone_mac, phone_m8, buyer_key,
           'store_visit', 'product', array['product'], '대면', cats, '구매완료',
           case when sale_kind in ('일시불','구독','직판') then sale_kind end, oid, left(product_name_raw,120),
           'DPS 판매만 있고 상담 기록이 없던 구매 (2026-12-21 일괄 등록 · 구매일 기준)',
           '상담 기록 없이 DPS 판매만 있던 구매 — 일괄 등록 12-21 (구매일 기준) / DPS 판매 '||to_char(d,'YYYY-MM-DD')||' 에 이어짐',
           jsonb_build_object('backfill','dps_only','at','2026-12-21','rule','buy_day'), order_at
      from _bf2 returning id, buyer_key, consult_at
  )
  insert into core.consult_bulk_log (tag, kind, consult_id, old, new)
  select v_tag, 'dps_buyday_backfill', id, null, jsonb_build_object('buyer_key', buyer_key, 'day', to_char(consult_at at time zone 'Asia/Seoul','YYYY-MM-DD')) from ins;
  get diagnostics n_i = row_count;
  alter table crm.consult enable trigger user;

  insert into pii.field (src, k, f, enc, mac, last4, mac8, at)
  select 'crm.consult', l.consult_id::text, 'phone', pf.enc, pf.mac, pf.last4, pf.mac8, now()
    from core.consult_bulk_log l join crm.consult c on c.id = l.consult_id join crm.customer cu on cu.buyer_key = c.buyer_key
    join pii.field pf on pf.src = 'crm.customer' and pf.k = cu.id::text and pf.f = 'phone'
   where l.tag = v_tag and l.kind = 'dps_buyday_backfill'
  on conflict (src, k, f) do nothing;
  select count(*) into n_off from pg_trigger where tgrelid = 'crm.consult'::regclass and not tgisinternal and tgenabled::text <> 'O';
  if n_i <> n_c or n_off > 0 then raise exception 'mismatch cand % ins % trig_off %', n_c, n_i, n_off; end if;
end $$;
