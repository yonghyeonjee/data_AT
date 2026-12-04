-- mvp_348 · 2026-12-04 · v458 — 원장 기준 손익 (원장 매출 − DPS 매입가) · fn_dash_pnl / fn_dash_pnl_pub 에 p_basis (기본 'dps')
-- DB 적용됨 (MCP). 옛 판은 fn_dash_pnl_old347 · fn_dash_pnl_pub_old347 로 이름만 비켜 권한을 뺐다 — SQL 편집기에서 지울 것.
-- 12/1~3 확인: 원장 매출 9,703만(온라인만 — 매장 DPS 실적 12월분 아직 미업로드) · 11월 1.8초 · 9~11월 2.2초

create or replace function core.f_dash_pnl_ledger(p_from date, p_to date) returns jsonb
language sql stable security definer set search_path to 'pg_catalog','public' as $fn$
  /* mvp_348 — 원장 기준 손익: 매출 = 원장(매장 = 매장 사원 DPS 실적 · 온라인 = 샵링커·고도몰·스마트스토어 주문 순매출)
     매입 = DPS 매입가 — 매장 줄은 실적의 판매 당시 에누리 반영후 출고가 · 온라인 줄은 모델 단가(직접 넣은 공급가 → 그 달 DPS 실적 평균 단가 → 기간 평균 → 가격시뮬 에누리후 출고가) × 수량
     직판(시트 일 합계)은 모델이 없어 매입을 알 수 없으므로 손익에서 빼고 tot.direct_amt 로만 알린다 */
  with
  st as (
    select date_trunc('month', l.perf_date)::date mo, core.f_mkey(l.model) k, coalesce(l.qty, 0)::numeric qty, coalesce(l.amount, 0)::numeric amt,
           coalesce(l.cost, 0)::numeric cost_dps, '매장(시흥)'::text ch, false onl
      from dps.perf_line l
     where l.perf_date between p_from and p_to and l.model is not null
       and exists (select 1 from core.staff s where s.name = l.staff_name and s.dept = '매장')),
  o0 as (
    select date_trunc('month', (o.order_at at time zone 'Asia/Seoul'))::date mo, core.f_channel_norm(o.channel_name) ch,
           coalesce(sm.model_norm, core.f_model_no(o.model_key, o.model_code, o.option_text, o.product_name_raw, ma.model_no)) m,
           coalesce(o.qty, 1) qty, coalesce(o.gross_amount, 0) g, coalesce(o.gross_amount, 0) - coalesce(o.refund_amount, 0) net
      from core.orders_live o
      left join core.model_alias ma on ma.product_code = o.product_code
      left join core.sl_product_model sm on sm.product_code = o.product_code and o.source = 'shoplinker'
     where o.source in ('shoplinker','godo','godo_hist','smartstore')
       and (o.order_at at time zone 'Asia/Seoul')::date between p_from and p_to),
  onl as (
    select o0.mo, core.f_mkey(coalesce(mp.part, o0.m, '(모델 미확인)')) k,
           case when o0.net <= 0 then 0 else o0.qty * coalesce(mp.mult, 1) end qty,
           case when mp.part is null then o0.net else round(o0.net * mp.hi) - round(o0.net * mp.lo) end amt,
           null::numeric cost_dps, o0.ch, true onl
      from o0 left join lateral core.f_model_parts(o0.m) mp on o0.m ~ '(패키지|EA)$|/[KCMY][0-9]'),
  l as (select * from st union all select * from onl),
  uc as (select date_trunc('month', perf_date)::date mo, core.f_mkey(model) k, sum(cost) / sum(qty) u
           from dps.perf_line where perf_date between date_trunc('month', p_from)::date and p_to and model is not null and qty > 0 and cost > 0
          group by 1, 2),
  ua as (select k, sum(u) / count(*) u from uc group by k),
  pp as (select distinct on (core.f_mkey(matnr)) core.f_mkey(matnr) k, matkl_name, sim_incentive, sim_out_net
           from dps.product_price order by core.f_mkey(matnr), (matkl_name is null), sim_at desc nulls last),
  ps as (select distinct on (month, core.f_mkey(model)) month, core.f_mkey(model) k, found, incentive
           from dps.price_sim where month between date_trunc('month', p_from)::date and p_to order by month, core.f_mkey(model), found desc),
  x as (
    select l.*, core.f_pnl_cat(l.k, pp.matkl_name) cat, pm.out_price manual_out, pp.sim_out_net,
           coalesce(case when ps.found then ps.incentive end, pp.sim_incentive) inc_unit, (ps.k is not null) simmed,
           coalesce(pm.out_price, uc.u, ua.u, pp.sim_out_net) unit
      from l left join pp on pp.k = l.k
             left join ps on ps.month = l.mo and ps.k = l.k
             left join dps.price_manual pm on pm.model = l.k
             left join uc on uc.mo = l.mo and uc.k = l.k and l.onl
             left join ua on ua.k = l.k and l.onl),
  ya as (
    select x.mo, x.k m, x.ch, x.cat, x.qty, x.amt, x.sim_out_net, x.onl,
           case when x.manual_out is not null then round(x.manual_out * x.qty) when x.onl then round(coalesce(x.unit, 0) * x.qty) else x.cost_dps end cost,
           coalesce(x.cost_dps, round(coalesce(x.unit, 0) * x.qty)) cost_dps,
           (x.onl and x.unit is null and x.qty <> 0) nocost,
           round(coalesce(x.inc_unit, 0) * x.qty) inc, (x.manual_out is not null) man, x.simmed,
           x.cat in ('프린터 소모품', '편의소모품', '필터') cons,
           round(x.amt * coalesce(f1.rate + f1.card_rate, f0.rate + f0.card_rate, 0) / 100) fee
      from x left join core.pnl_fee f1 on f1.channel = x.ch and f1.cat = x.cat
             left join core.pnl_fee f0 on f0.channel = x.ch and f0.cat = ''),
  y as (select * from ya where not nocost),
  chn as (select ch, row_number() over (order by sum(amt) desc) - 1 ci, sum(qty) q, sum(amt) a, sum(cost) c, sum(inc) i, count(distinct m) nm, sum(fee) f from y group by ch)
  select jsonb_build_object(
    'basis', 'ledger', 'from', p_from, 'to', p_to,
    'fetched', (select to_char(max(fetched_at) at time zone 'Asia/Seoul', 'YYYY-MM-DD HH24:MI') from dps.perf_line where perf_date between p_from and p_to),
    'sim_at', (select max(sim_at) from dps.price_sim where month between date_trunc('month', p_from)::date and p_to),
    'tot', (select jsonb_build_object('amt', coalesce(sum(amt),0), 'cost', coalesce(sum(cost),0), 'cost_dps', coalesce(sum(cost_dps),0), 'inc', coalesce(sum(inc),0), 'fee', coalesce(sum(fee),0),
                    'lines', count(*), 'man_models', count(distinct m) filter (where man), 'nosim_amt', coalesce(sum(amt) filter (where not simmed),0),
                    'n_models', count(distinct m), 'n_rows', count(distinct (ch, m)),
                    'store_amt', coalesce(sum(amt) filter (where not onl),0), 'online_amt', coalesce(sum(amt) filter (where onl),0),
                    'nocost_amt', (select coalesce(sum(amt),0) from ya where nocost), 'nocost_models', (select count(distinct m) from ya where nocost),
                    'direct_amt', (select coalesce(sum(sales - refund),0) from core.v_direct_daily where handler <> 'test' and biz_date between p_from and p_to)) from y),
    'months', (select coalesce(jsonb_agg(jsonb_build_array(to_char(mo, 'YYYY-MM'), a, c, i, f) order by mo), '[]'::jsonb)
                 from (select mo, sum(amt) a, sum(cost) c, sum(inc) i, sum(fee) f from y group by mo) q),
    'cats', (select coalesce(jsonb_agg(jsonb_build_array(cat, cons, q, a, c, i, cd, f) order by a desc), '[]'::jsonb)
               from (select cat, bool_or(cons) cons, sum(qty) q, sum(amt) a, sum(cost) c, sum(inc) i, sum(cost_dps) cd, sum(fee) f from y group by cat) q),
    'chans', (select coalesce(jsonb_agg(jsonb_build_array(chn.ch, q, a, c, i, nm, f,
                       (select string_agg(distinct fe.note, ' · ') from core.pnl_fee fe where fe.channel = chn.ch)) order by ci), '[]'::jsonb) from chn),
    /* 매입가를 못 찾은 온라인 줄 — 손익 합계에서 빼고 [채널, 모델, 수량, 매출] 로만 */
    'nocost', (select coalesce(jsonb_agg(jsonb_build_array(ch, m, q, a) order by a desc), '[]'::jsonb)
                 from (select ch, m, sum(qty) q, sum(amt) a from ya where nocost group by 1, 2) q),
    'rows', (select coalesce(jsonb_agg(jsonb_build_array(ci, m, cat, q, a, c, i, man, so, f) order by abs(a) desc), '[]'::jsonb)
               from (select chn.ci, y.m, min(y.cat) cat, sum(y.qty) q, sum(y.amt) a, sum(y.cost) c, sum(y.inc) i, bool_or(y.man) man, max(y.sim_out_net) so, sum(y.fee) f
                       from y join chn on chn.ch = y.ch group by chn.ci, y.m
                      order by abs(sum(y.amt)) desc limit 5000) q))
$fn$;
revoke all on function core.f_dash_pnl_ledger(date, date) from public, anon, authenticated;

alter function public.fn_dash_pnl(date, date) rename to fn_dash_pnl_old347;
alter function public.fn_dash_pnl_pub(text, date, date) rename to fn_dash_pnl_pub_old347;
revoke all on function public.fn_dash_pnl_old347(date, date) from public, anon, authenticated;
revoke all on function public.fn_dash_pnl_pub_old347(text, date, date) from public, anon, authenticated;

create function public.fn_dash_pnl(p_from date, p_to date, p_basis text default 'dps') returns jsonb
language plpgsql stable security definer set search_path to 'pg_catalog','public' as $$
begin
  if core.f_role() = 'anon' then raise exception '권한이 없습니다' using errcode = '42501'; end if;
  if p_basis = 'ledger' then return core.f_dash_pnl_ledger(p_from, p_to); end if;
  return core.f_dash_pnl(p_from, p_to);
end $$;
create function public.fn_dash_pnl_pub(p_pw text, p_from date, p_to date, p_basis text default 'dps') returns jsonb
language plpgsql volatile security definer set search_path to 'pg_catalog','public' as $$
begin
  if not core.f_api_ok('dash_share', p_pw) then raise exception 'unauthorized' using errcode = '42501'; end if;
  if p_basis = 'ledger' then return core.f_dash_pnl_ledger(p_from, p_to); end if;
  return core.f_dash_pnl(p_from, p_to);
end $$;
revoke all on function public.fn_dash_pnl(date, date, text) from public, anon;
grant execute on function public.fn_dash_pnl(date, date, text) to authenticated;
revoke all on function public.fn_dash_pnl_pub(text, date, date, text) from public;
grant execute on function public.fn_dash_pnl_pub(text, date, date, text) to anon, authenticated;
notify pgrst, 'reload schema';
