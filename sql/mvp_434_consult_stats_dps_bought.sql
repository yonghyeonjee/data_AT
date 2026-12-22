-- mvp_434 상담 현황 : 온라인 문의 고객이 DPS 판매에 있으면 구매로 (2026-12-22)
-- 사용자: "온라인으로 문의 들어온 고객정보가 dps에 있으면 온라인으로 구매한거잖아 · 그렇게 표기해 ·
--          지난 달이나 과거에 문의한 고객일 수 있잖아"
--
-- core.f_consult_stats 에 새 칸만 더한다 (기존 숫자 bought 는 그대로 — 화면이 더해서 보여 준다).
--   dps_bought : 온라인 문의(폼 · 매장에서 '온라인 보고 왔다') 중 아직 구매로 안 잡혔는데
--                같은 고객(고객키 · 휴대폰 뒤 8자리 — DPS 구매자 또는 인수자)이
--                문의일 하루 전 ~ 180일 뒤 DPS 판매 전표(판매 · 0원 초과)에 있는 건.
--                total · periods · channels · handlers · src(online) 에 들어간다. 매장 외(B2B·VMS) 문의는 보지 않는다.
--   dps_sales  : 구매일 기준 — 고른 기간의 DPS 판매 중, 판매일 180일 전 ~ 하루 뒤 사이에 온라인 문의를 했던 고객의 판매.
--                n 판매 수 · cust 고객 수 · amount 금액 · same 그 기간 안에 문의 · earlier 기간 전(지난달 이전) 문의.
-- 같은 숫자 8개(00000000 …) 번호는 같은 사람으로 보지 않는다 (mvp_247 과 같은 규칙).

create index if not exists ix_sale_receiver_phone_m8 on dps.sale (receiver_phone_m8) where receiver_phone_m8 is not null;

do $mig$
declare d text := pg_get_functiondef('core.f_consult_stats(text,date,date,text,boolean,text)'::regprocedure);
        n0 int := length(d);
        junk constant text := 'array(select pii.f_mac8(repeat(i::text,8)) from generate_series(0,9) i)';
begin
  if position('dps_bought' in d) > 0 then raise notice 'mvp_434 already applied'; return; end if;

  -- 1) 줄마다 dps_b
  d := replace(d, $a$core.f_consult_scope(r.channel_code, r.source) scope,$a$,
$a$core.f_consult_scope(r.channel_code, r.source) scope,
           /* mvp_434 온라인 문의 고객이 DPS 판매에 있으면 구매 (아직 구매로 안 잡힌 것만) */
           coalesce(core.f_consult_scope(r.channel_code, r.source) = 'store'
             and not (r.source = 'store' and not core.f_consult_online_said(r.channel_code, r.channel_etc, r.inflow_route))
             and not (k.result = '구매완료' or k.linked_order_id is not null)
             and ((select min(s.sale_date) from dps.sale s where s.buyer_key in (r.buyer_key, k.buyer_key) and s.doc_type = '판매' and s.amount > 0
                    and s.sale_date >= (r.consult_at at time zone 'Asia/Seoul')::date - 1) <= (r.consult_at at time zone 'Asia/Seoul')::date + 180
               or (coalesce(r.phone_m8, k.phone_m8) <> all($a$ || junk || $a$) and (
                  (select min(s.sale_date) from dps.sale s where s.buyer_phone_m8 in (r.phone_m8, k.phone_m8) and s.doc_type = '판매' and s.amount > 0
                    and s.sale_date >= (r.consult_at at time zone 'Asia/Seoul')::date - 1) <= (r.consult_at at time zone 'Asia/Seoul')::date + 180
               or (select min(s.sale_date) from dps.sale s where s.receiver_phone_m8 in (r.phone_m8, k.phone_m8) and s.doc_type = '판매' and s.amount > 0
                    and s.sale_date >= (r.consult_at at time zone 'Asia/Seoul')::date - 1) <= (r.consult_at at time zone 'Asia/Seoul')::date + 180))), false) dps_b,$a$);

  -- 2) 묶음마다 dps_bought (agg · chp · cha · hd)
  d := replace(d, $a$count(distinct cust) filter (where quoted) quoted, coalesce(sum(qamt), 0) qamount$a$,
                  $a$count(distinct cust) filter (where quoted) quoted, coalesce(sum(qamt), 0) qamount, count(*) filter (where dps_b) dps_bought$a$);
  d := replace(d, $a$count(*) filter (where cs.vs and cs.bought) said_bought$a$,
                  $a$count(*) filter (where cs.vs and cs.bought) said_bought, count(*) filter (where cs.dps_b) dps_bought$a$);
  d := replace(d, $a$'said_bought', said_bought,$a$, $a$'said_bought', said_bought, 'dps_bought', dps_bought,$a$);
  d := replace(d, $a$'qamount', sum(qamount),$a$, $a$'qamount', sum(qamount), 'dps_bought', sum(dps_bought),$a$);
  d := replace(d, $a$'qamount', qamount,$a$, $a$'qamount', qamount, 'dps_bought', dps_bought,$a$);

  -- 3) 구매일 기준 dps_sales
  d := replace(d, $a$'deleted_n', ($a$,
$a$'dps_sales', (with oc as (   /* 온라인 문의 (매장 범위) — 고른 기간 180일 전부터 */
                    select (c2.consult_at at time zone 'Asia/Seoul')::date d, c2.buyer_key, c2.phone_m8 from crm.consult c2
                     where c2.deleted_at is null and c2.hidden_at is null
                       and c2.consult_at >= ((v_from - 180)::timestamp at time zone 'Asia/Seoul')
                       and c2.consult_at <  ((v_to + 2)::timestamp at time zone 'Asia/Seoul')
                       and core.f_consult_scope(c2.channel_code, c2.source) = 'store'
                       and not (c2.source = 'store' and not core.f_consult_online_said(c2.channel_code, c2.channel_etc, c2.inflow_route))
                       and (p_handler is null or p_handler = '' or c2.handler = p_handler)
                  ), ss as (
                    select s.sale_no, s.sale_date, s.buyer_key, s.amount, s.buyer_phone_m8, s.receiver_phone_m8 from dps.sale s
                     where s.doc_type = '판매' and s.amount > 0 and s.sale_date between v_from and v_to
                       and (p_scope is null or p_scope = '' or p_scope = 'store')
                  ), hit as (
                    select ss.sale_no, oc.d from ss join oc on oc.buyer_key = ss.buyer_key and oc.d between ss.sale_date - 180 and ss.sale_date + 1
                    union all
                    select ss.sale_no, oc.d from ss join oc on oc.phone_m8 = ss.buyer_phone_m8 and oc.phone_m8 <> all($a$ || junk || $a$) and oc.d between ss.sale_date - 180 and ss.sale_date + 1
                    union all
                    select ss.sale_no, oc.d from ss join oc on oc.phone_m8 = ss.receiver_phone_m8 and oc.phone_m8 <> all($a$ || junk || $a$) and oc.d between ss.sale_date - 180 and ss.sale_date + 1
                  ), z as (
                    select ss.sale_no, ss.buyer_key, ss.amount, max(hit.d) inq_d from hit join ss using (sale_no)
                     group by 1, 2, 3
                  )
                  select jsonb_build_object('n', count(*), 'cust', count(distinct coalesce(z.buyer_key, z.sale_no)), 'amount', coalesce(sum(z.amount), 0),
                    'same', count(*) filter (where z.inq_d >= v_from), 'earlier', count(*) filter (where z.inq_d < v_from)) from z),
    'deleted_n', ($a$);

  if (length(d) - n0) < 2000 or (length(d) - length(replace(d, 'dps_bought', ''))) / 10 < 12 then
    raise exception 'mvp_434: 바꿀 자리를 다 못 찾음 (len +%, dps_bought %)', length(d) - n0, (length(d) - length(replace(d, 'dps_bought', ''))) / 10;
  end if;
  execute d;
end $mig$;
