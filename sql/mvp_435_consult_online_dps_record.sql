-- mvp_435 온라인 문의 → DPS 판매 : 상담 줄에 기록 · 상담 현황 구매·구매율에 넣음 (2026-12-22)
-- 사용자: "이러한 온라인 문의 - 판매완료건은 명확하게 표기되고 그 판매율까지 명확하게 기록되어야해 ·
--          dps에서 문의한 사람이 구매자던 인수자던 있을 거아냐"
--
-- 1) crm.consult 에 dps_sale_no · dps_sale_date · dps_match('구매자'|'인수자') · dps_amount · dps_linked_at
-- 2) core.f_consult_link_dps_online(p_days) — 온라인 문의(폼 · 매장에서 '온라인 보고 왔다' · 매장 범위)의 마지막 줄 중
--    아직 판매로 안 잡힌 것에, 같은 고객(고객키 · 휴대폰 뒤 8자리)이 DPS 판매 전표(판매 · 0원 초과 · 소모품 대량 제외)에
--    구매자 또는 인수자로 있는 가장 이른 판매(문의 하루 전 ~ 180일 뒤)를 적는다. 상담 결과(result)는 바꾸지 않는다
--    — 그래서 '전표 미확인'에 뜨지 않는다. 같은 숫자 8개 번호는 같은 사람으로 보지 않는다.
--    core.f_consult_link_sales 가 끝날 때 같이 돈다 (DPS 올린 뒤 · 상담 저장 뒤 등 기존 호출 그대로).
-- 3) core.f_consult_stats — mvp_434 의 즉석 계산을 이 기록으로 바꾸고, 구매(bought)에 넣는다.
--    dps_bought 는 그중 'DPS 에서 확인' 건수(설명용) · 금액은 DPS 판매 금액 · 제품은 DPS 모델.
-- 4) fn_store_sale_consults — 줄에 dps(판매번호·날짜·구매자/인수자·금액·모델) · 거르개 'dps' · counts.dps
-- 되돌리기: update crm.consult set dps_sale_no=null, dps_sale_date=null, dps_match=null, dps_amount=null, dps_linked_at=null;

alter table crm.consult
  add column if not exists dps_sale_no text,
  add column if not exists dps_sale_date date,
  add column if not exists dps_match text,
  add column if not exists dps_amount numeric,
  add column if not exists dps_linked_at timestamptz;
comment on column crm.consult.dps_sale_no is 'mvp_435 온라인 문의 고객이 DPS 판매(구매자 또는 인수자)에 있으면 그 판매번호 — core.f_consult_link_dps_online';
create index if not exists ix_consult_dps_sale on crm.consult (dps_sale_no) where dps_sale_no is not null;

create or replace function core.f_consult_link_dps_online(p_days integer default 400)
returns integer language plpgsql security definer set search_path to 'pg_catalog', 'public' as $f$
declare n int;
begin
  with recursive chain as (
    select r.id root_id, r.id cur_id, r.superseded_by nxt, 1 depth from crm.consult r
     where not exists (select 1 from crm.consult x where x.superseded_by = r.id)
       and r.consult_at > now() - make_interval(days => p_days)
    union all
    select c0.root_id, n2.id, n2.superseded_by, c0.depth + 1 from chain c0 join crm.consult n2 on n2.id = c0.nxt where c0.depth < 20
  ), lead as (
    select root_id, cur_id final_id from chain where nxt is null
  ), k as (
    select k.id, (r.consult_at at time zone 'Asia/Seoul')::date d,
           array_remove(array[r.buyer_key, k.buyer_key], null) keys,
           array_remove(array[r.phone_m8, k.phone_m8], null) m8s
      from lead l join crm.consult r on r.id = l.root_id join crm.consult k on k.id = l.final_id
     where r.deleted_at is null and k.deleted_at is null and r.hidden_at is null and k.hidden_at is null
       and k.dps_sale_no is null
       and not (k.result = '구매완료' or k.linked_order_id is not null)
       and core.f_consult_scope(r.channel_code, r.source) = 'store'
       and not (r.source = 'store' and not core.f_consult_online_said(r.channel_code, r.channel_etc, r.inflow_route))
  ), junk as (
    select array(select pii.f_mac8(repeat(i::text, 8)) from generate_series(0, 9) i) a
  ), m as (
    select distinct on (k.id) k.id kid, s.sale_no, s.sale_date, s.amount,
           case when s.buyer_key = any(k.keys) or s.buyer_phone_m8 = any(k.m8s) then '구매자' else '인수자' end how
      from k cross join junk j
      join dps.sale s on s.doc_type = '판매' and s.amount > 0 and coalesce(s.channel, '') <> 'DPS 소모품(대량)'
                     and s.sale_date between k.d - 1 and k.d + 180
                     and (s.buyer_key = any(k.keys)
                          or (not (k.m8s && j.a) and (s.buyer_phone_m8 = any(k.m8s) or s.receiver_phone_m8 = any(k.m8s))))
     order by k.id, s.sale_date, s.sale_no
  )
  update crm.consult c
     set dps_sale_no = m.sale_no, dps_sale_date = m.sale_date, dps_match = m.how, dps_amount = m.amount, dps_linked_at = now()
    from m where c.id = m.kid and c.dps_sale_no is null;
  get diagnostics n = row_count;
  return n;
end $f$;
revoke all on function core.f_consult_link_dps_online(integer) from public, anon, authenticated;

do $mig$
declare d text; n0 int; i int; j int;
begin
  -- 2) f_consult_link_sales 끝에서 같이 돌기
  d := pg_get_functiondef('core.f_consult_link_sales(integer)'::regprocedure);
  if position('f_consult_link_dps_online' in d) = 0 then
    if position($a$return jsonb_build_object('consult_linked', n);$a$ in d) = 0 then raise exception 'mvp_435: link_sales return 자리 없음'; end if;
    d := replace(d, $a$return jsonb_build_object('consult_linked', n);$a$,
                    $a$return jsonb_build_object('consult_linked', n, 'online_dps', core.f_consult_link_dps_online(p_days));   /* mvp_435 */$a$);
    execute d;
  end if;

  -- 3) f_consult_stats
  d := pg_get_functiondef('core.f_consult_stats(text,date,date,text,boolean,text)'::regprocedure);
  if position('k.dps_sale_no' in d) > 0 then raise notice 'mvp_435 stats already'; return; end if;
  n0 := length(d);
  -- 구매 = 상담 판매완료 · 이어진 판매 · DPS 에서 확인
  d := replace(d, $a$(k.result = '구매완료' or k.linked_order_id is not null)$a$,
                  $a$(k.result = '구매완료' or k.linked_order_id is not null or k.dps_sale_no is not null)$a$);
  -- dps_b (mvp_434 즉석 계산) → 기록
  i := position('/* mvp_434 온라인 문의 고객이' in d);
  j := position(' dps_b,' in d);
  if i = 0 or j = 0 or j < i then raise exception 'mvp_435: dps_b 자리 없음'; end if;
  d := left(d, i - 1)
       || $a$/* mvp_435 온라인 문의 고객이 DPS 판매(구매자·인수자)에 있다는 기록 — 상담 결과는 판매 전 */
           (k.dps_sale_no is not null and not (k.result = '구매완료' or k.linked_order_id is not null))$a$
       || substr(d, j);
  -- 금액 = DPS 판매 금액 · 제품 = DPS 모델
  if position($a$k.expected_amount, 0) else 0 end amount$a$ in d) = 0 then raise exception 'mvp_435: amount 자리 없음'; end if;
  d := replace(d, $a$k.expected_amount, 0) else 0 end amount$a$,
                  $a$case when k.linked_order_id is null and k.dps_sale_no is not null then k.dps_amount end, k.expected_amount, 0) else 0 end amount$a$);
  if position($a$nullif(btrim(k.purchase_item),''), nullif(btrim(k.interest_model_code),'')$a$ in d) = 0 then raise exception 'mvp_435: product 자리 없음'; end if;
  d := replace(d, $a$nullif(btrim(k.purchase_item),''), nullif(btrim(k.interest_model_code),'')$a$,
                  $a$nullif(btrim(k.purchase_item),''), (select string_agg(distinct si.model, ', ') from dps.sale_item si where si.sale_no = k.dps_sale_no), nullif(btrim(k.interest_model_code),'')$a$);
  -- 구매일 기준 줄도 소모품 대량 전표는 빼기
  d := replace(d, $a$where s.doc_type = '판매' and s.amount > 0 and s.sale_date between v_from and v_to$a$,
                  $a$where s.doc_type = '판매' and s.amount > 0 and coalesce(s.channel, '') <> 'DPS 소모품(대량)' and s.sale_date between v_from and v_to$a$);
  if (length(d) - length(replace(d, 'dps_sale_no', ''))) / 11 < 8 then raise exception 'mvp_435: stats 바꿀 자리를 다 못 찾음'; end if;
  execute d;

  -- 4) fn_store_sale_consults
  d := pg_get_functiondef('public.fn_store_sale_consults(text,text,date,date,text,text,integer,integer,text)'::regprocedure);
  if position('dps_sale_no' in d) = 0 then
    n0 := length(d);
    d := replace(d, $a$'amt', count(*) filter (where st = 'other' and coalesce(expected_amount,0) > 0 and linked_order_id is null),$a$,
                    $a$'amt', count(*) filter (where st = 'other' and coalesce(expected_amount,0) > 0 and linked_order_id is null), 'dps', count(*) filter (where dps_sale_no is not null),$a$);
    d := replace(d, $a$or (v_st = 'amt' and st = 'other' and coalesce(expected_amount,0) > 0 and linked_order_id is null)$a$,
                    $a$or (v_st = 'amt' and st = 'other' and coalesce(expected_amount,0) > 0 and linked_order_id is null) or (v_st = 'dps' and dps_sale_no is not null)$a$);
    d := replace(d, $a$'expected', k.expected_amount,$a$,
                    $a$'expected', k.expected_amount,
        'dps', case when k.dps_sale_no is not null then jsonb_build_object('no', k.dps_sale_no, 'at', k.dps_sale_date, 'match', k.dps_match, 'amount', k.dps_amount,
                    'product', (select string_agg(distinct si.model, ', ') from dps.sale_item si where si.sale_no = k.dps_sale_no)) end,$a$);
    if length(d) - n0 < 300 then raise exception 'mvp_435: sale_consults 변경이 너무 적음 (%)', length(d) - n0; end if;
    execute d;
  end if;
end $mig$;

select core.f_consult_link_dps_online(400);
