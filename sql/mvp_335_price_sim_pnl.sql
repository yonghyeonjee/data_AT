-- mvp_335 · DPS 가격시뮬(에누리 반영후 출고가·공급가·장려금) → 제품 가격표 + 손익 (2026-12-03)
-- 출처: DPS 판매 수집기 1.2 tools\pricesim (통합재고조회 › 가격시뮬레이션 mm010_0010SimulPop · 직배, 없으면 일반)
--   월마다 그 달 판매 모델을 조회해 dps.price_sim(월, 모델)에 쌓고, 가장 최근 값은 dps.product_price(제품 가격표) sim_* 칸에도 둔다.
-- 손익(core.f_dash_pnl · 공개 RPC fn_dash_pnl, 관리자만):
--   매출·원가 = dps.perf_line(DPS 실적줄 — 원가는 판매 당시 에누리 반영후 출고가, VAT 포함)
--   소모품·필터처럼 계산 방식이 다른 모델은 price_sim.manual_supply(1개당 공급가, VAT 별도 — 엑셀 노란 칸)를 넣으면 원가 = 그 값 × 1.1 × 수량으로 바꾼다
--   장려금 = 그 달 가격시뮬 장려금(없으면 제품 가격표 최근 값) × 수량 — 화면에서 포함/제외를 고른다
-- 대시보드 공유(비밀번호) 화면에는 손익을 싣지 않는다: payload 캐시에 넣지 않고, 관리자 콘솔이 fn_dash_pnl 을 따로 불러 붙인다.

create table if not exists dps.price_sim (
  month         date not null,           -- 판매 월(1일)
  model         text not null,           -- 조회 모델 (판매 표기에서 꼬리표를 뗀 값, 대문자)
  found         boolean not null default false,
  sim_model     text,                    -- 실제로 찾은 모델 (/접미사를 떼고 찾은 경우 다름)
  sim_type      text,                    -- 직배 / 일반
  status        text,                    -- 판매상태
  price_out     bigint,                  -- 출고가 (에누리 전, VAT 포함)
  price_supply  bigint,                  -- 공급가 (에누리 전, VAT 별도)
  out_net       bigint,                  -- 에누리 반영후 출고가 (VAT 포함)
  supply_net    bigint,                  -- 에누리 반영후 공급가 (VAT 별도)
  enuri         bigint,                  -- 에누리 합계
  incentive     bigint,                  -- 장려금 (1개당)
  logistics     bigint,                  -- 물류수수료
  reason        text,                    -- 못 찾은 이유
  sim_at        date,                    -- 조회일 (그날 정책 값)
  manual_supply bigint,                  -- 직접 넣은 1개당 공급가 (VAT 별도) — 소모품·필터 등
  manual_memo   text,
  manual_at     timestamptz,
  updated_at    timestamptz not null default now(),
  primary key (month, model)
);
alter table dps.price_sim enable row level security;
revoke all on dps.price_sim from anon, authenticated;

alter table dps.product_price
  add column if not exists sim_out        bigint,   -- 가격시뮬 출고가 (VAT 포함)
  add column if not exists sim_supply     bigint,   -- 가격시뮬 공급가 (VAT 별도)
  add column if not exists sim_out_net    bigint,   -- 에누리 반영후 출고가 (VAT 포함)
  add column if not exists sim_supply_net bigint,   -- 에누리 반영후 공급가 (VAT 별도)
  add column if not exists sim_incentive  bigint,   -- 장려금
  add column if not exists sim_logistics  bigint,   -- 물류수수료
  add column if not exists sim_type       text,     -- 직배 / 일반
  add column if not exists sim_at         date;     -- 조회일
create index if not exists product_price_upper_idx on dps.product_price (upper(matnr));

-- 수집기 업로드: 한 달치 줄(조회 결과 + 엑셀에 직접 넣은 공급가)을 올린다.
--   manual_supply / manual_memo 키가 있는 줄만 그 칸을 바꾼다 (키가 없으면 그대로 · null 이면 지움)
create or replace function public.fn_price_sim_upsert(p_month date, p_rows jsonb)
returns jsonb language plpgsql security definer set search_path = public, dps, core as $$
#variable_conflict use_column
declare v_mo date := date_trunc('month', p_month)::date; n_up int; n_pp int; n_man int;
begin
  if core.f_role() not in ('admin', 'uploader') then raise exception '권한이 없습니다' using errcode = '42501'; end if;
  with src as (
    select upper(trim(r->>'model')) model, coalesce((r->>'found')::boolean, false) found, r->>'sim_model' sim_model, r->>'sim_type' sim_type, r->>'status' status,
           nullif(r->>'price_out','')::bigint price_out, nullif(r->>'price_supply','')::bigint price_supply,
           nullif(r->>'out_net','')::bigint out_net, nullif(r->>'supply_net','')::bigint supply_net, nullif(r->>'enuri','')::bigint enuri,
           nullif(r->>'incentive','')::bigint incentive, nullif(r->>'logistics','')::bigint logistics, r->>'reason' reason, nullif(r->>'sim_at','')::date sim_at
      from jsonb_array_elements(coalesce(p_rows, '[]'::jsonb)) r
     where nullif(trim(r->>'model'), '') is not null)
  , up as (
  insert into dps.price_sim as t (month, model, found, sim_model, sim_type, status, price_out, price_supply, out_net, supply_net, enuri, incentive, logistics, reason, sim_at)
  select distinct on (model) v_mo, model, found, sim_model, sim_type, status, price_out, price_supply, out_net, supply_net, enuri, incentive, logistics, reason, sim_at
    from src order by model, found desc
  on conflict (month, model) do update set
    found = excluded.found, sim_model = excluded.sim_model, sim_type = excluded.sim_type, status = excluded.status,
    price_out = excluded.price_out, price_supply = excluded.price_supply, out_net = excluded.out_net, supply_net = excluded.supply_net,
    enuri = excluded.enuri, incentive = excluded.incentive, logistics = excluded.logistics, reason = excluded.reason, sim_at = excluded.sim_at,
    updated_at = now()
  returning 1)
  select count(*) into n_up from up;
  -- 직접 넣은 공급가·메모 (키가 있는 줄만)
  with src as (
    select distinct on (upper(trim(r->>'model'))) upper(trim(r->>'model')) model, r ? 'manual_supply' has_man, nullif(r->>'manual_supply','')::bigint manual_supply,
           r ? 'manual_memo' has_memo, nullif(r->>'manual_memo','') manual_memo
      from jsonb_array_elements(coalesce(p_rows, '[]'::jsonb)) r
     where nullif(trim(r->>'model'), '') is not null and (r ? 'manual_supply' or r ? 'manual_memo'))
  update dps.price_sim t set
    manual_at     = case when s.has_man and s.manual_supply is distinct from t.manual_supply then now() else t.manual_at end,
    manual_supply = case when s.has_man then s.manual_supply else t.manual_supply end,
    manual_memo   = case when s.has_memo then s.manual_memo else t.manual_memo end
    from src s where t.month = v_mo and t.model = s.model;

  -- 제품 가격표: 찾은 모델의 가장 최근 조회 값 (없는 모델은 새 줄 — 품목 정보는 비어 있고 다음 가격 수집 때 채워짐)
  insert into dps.product_price as pp (matnr, sim_out, sim_supply, sim_out_net, sim_supply_net, sim_incentive, sim_logistics, sim_type, sim_at)
  select distinct on (coalesce(p.matnr, s.model)) coalesce(p.matnr, s.model), s.price_out, s.price_supply, s.out_net, s.supply_net, s.incentive, s.logistics, s.sim_type, s.sim_at
    from dps.price_sim s left join dps.product_price p on upper(p.matnr) = s.model
   where s.month = v_mo and s.found and s.sim_at is not null
   order by coalesce(p.matnr, s.model), s.sim_at desc
  on conflict (matnr) do update set
    sim_out = excluded.sim_out, sim_supply = excluded.sim_supply, sim_out_net = excluded.sim_out_net, sim_supply_net = excluded.sim_supply_net,
    sim_incentive = excluded.sim_incentive, sim_logistics = excluded.sim_logistics, sim_type = excluded.sim_type, sim_at = excluded.sim_at
   where pp.sim_at is null or excluded.sim_at >= pp.sim_at;
  get diagnostics n_pp = row_count;
  select count(*) into n_man from dps.price_sim where month = v_mo and manual_supply is not null;
  return jsonb_build_object('month', v_mo, 'rows', n_up, 'price_list', n_pp, 'manual', n_man);
end $$;
revoke all on function public.fn_price_sim_upsert(date, jsonb) from public, anon;
grant execute on function public.fn_price_sim_upsert(date, jsonb) to authenticated, service_role;

-- 손익 묶음 이름: 제품 가격표 품목 → 없으면 필터(HAF·CFX) / 분류 없음
create or replace function core.f_pnl_cat(p_model text, p_matkl_name text)
returns text language sql immutable as $$
  select coalesce(nullif(p_matkl_name, ''), case when upper(p_model) ~ '^(HAF|CFX)-' then '필터' else '분류 없음' end)
$$;

create or replace function core.f_dash_pnl(p_from date, p_to date)
returns jsonb language sql stable security definer set search_path = core, dps, public as $$
  with l as (
    select date_trunc('month', perf_date)::date mo, upper(model) m, coalesce(qty, 0) qty, coalesce(amount, 0) amt, coalesce(cost, 0) cost
      from dps.perf_line where perf_date between p_from and p_to and model is not null),
  pp as (select distinct on (upper(matnr)) upper(matnr) m, matkl_name, sim_incentive from dps.product_price order by upper(matnr), (matkl_name is null), sim_at desc nulls last),
  x as (
    select l.*, core.f_pnl_cat(l.m, pp.matkl_name) cat, s.manual_supply,
           coalesce(case when s.found then s.incentive end, pp.sim_incentive) inc_unit, (s.model is not null) simmed
      from l left join pp on pp.m = l.m
             left join dps.price_sim s on s.month = l.mo and s.model = l.m),
  y as (
    select mo, m, cat, qty, amt, cost cost_dps,
           case when manual_supply is not null then round(manual_supply * 1.1 * qty) else cost end cost,
           round(coalesce(inc_unit, 0) * qty) inc, (manual_supply is not null) man, simmed,
           cat in ('프린터 소모품', '편의소모품', '필터') cons
      from x)
  select jsonb_build_object(
    'from', p_from, 'to', p_to,
    'fetched', (select to_char(max(fetched_at) at time zone 'Asia/Seoul', 'YYYY-MM-DD HH24:MI') from dps.perf_line where perf_date between p_from and p_to),
    'sim_at', (select max(sim_at) from dps.price_sim where month between date_trunc('month', p_from)::date and p_to),
    'tot', (select jsonb_build_object('amt', coalesce(sum(amt),0), 'cost', coalesce(sum(cost),0), 'cost_dps', coalesce(sum(cost_dps),0), 'inc', coalesce(sum(inc),0),
                    'lines', count(*), 'man_models', count(distinct m) filter (where man), 'nosim_amt', coalesce(sum(amt) filter (where not simmed),0)) from y),
    'months', (select coalesce(jsonb_agg(jsonb_build_array(to_char(mo, 'YYYY-MM'), a, c, i) order by mo), '[]'::jsonb)
                 from (select mo, sum(amt) a, sum(cost) c, sum(inc) i from y group by mo) q),
    'cats', (select coalesce(jsonb_agg(jsonb_build_array(cat, cons, q, a, c, i, cd) order by a desc), '[]'::jsonb)
               from (select cat, bool_or(cons) cons, sum(qty) q, sum(amt) a, sum(cost) c, sum(inc) i, sum(cost_dps) cd from y group by cat) q),
    'models', (select coalesce(jsonb_agg(jsonb_build_array(m, cat, q, a, c, i, man) order by abs(a) desc), '[]'::jsonb)
                 from (select m, min(cat) cat, sum(qty) q, sum(amt) a, sum(cost) c, sum(inc) i, bool_or(man) man from y group by m
                       order by abs(sum(amt)) desc limit 400) q))
$$;
revoke all on function core.f_dash_pnl(date, date) from public, anon, authenticated;

create or replace function public.fn_dash_pnl(p_from date, p_to date)
returns jsonb language plpgsql stable security definer set search_path = public, core as $$
begin
  if core.f_role() <> 'admin' then raise exception '권한이 없습니다' using errcode = '42501'; end if;
  return core.f_dash_pnl(p_from, p_to);
end $$;
revoke all on function public.fn_dash_pnl(date, date) from public, anon;
grant execute on function public.fn_dash_pnl(date, date) to authenticated;

-- ── mvp_335b (2026-12-03) · 손익에 판매 채널 — "판매 채널, 모델번호별로 더 자세히" ──
-- core.f_dash_pnl 을 아래 판으로 바꿈: 판매번호 × 실적일 → 채널(대시보드 DPS 기준과 같은 규칙) ·
--   'chans' [채널, 수량, 매출, 원가, 장려금, 모델 수] · 'rows' 채널 × 모델 [채널 번호, 모델, 품목, 수량, 매출, 원가, 장려금, 직접입력?, 가격표 에누리후 출고가] (매출 큰 5,000줄까지)
create or replace function core.f_dash_pnl(p_from date, p_to date)
returns jsonb language sql stable security definer set search_path = core, dps, public as $$
  with sc as (
    select l.perf_date d, l.sale_no,
           case when bool_or(l.staff_name like '최지영%' or s.staff_name = '최지영') then '시흥몰'
                when bool_or(exists (select 1 from core.staff st where st.name = l.staff_name and st.dept = '매장'))
                  then case when coalesce(bool_or(s.is_subscription), false) then '매장구독(시흥)' else '매장(시흥)' end
                else coalesce(max(s.channel), 'DPS 채널 미확인') end ch
      from dps.perf_line l left join dps.sale s on s.sale_no = l.sale_no
     where l.perf_date between p_from and p_to group by 1, 2),
  l as (
    select date_trunc('month', l.perf_date)::date mo, upper(l.model) m, coalesce(l.qty, 0) qty, coalesce(l.amount, 0) amt, coalesce(l.cost, 0) cost, sc.ch
      from dps.perf_line l join sc on sc.d = l.perf_date and sc.sale_no = l.sale_no
     where l.perf_date between p_from and p_to and l.model is not null),
  pp as (select distinct on (upper(matnr)) upper(matnr) m, matkl_name, sim_incentive, sim_out_net from dps.product_price order by upper(matnr), (matkl_name is null), sim_at desc nulls last),
  x as (
    select l.*, core.f_pnl_cat(l.m, pp.matkl_name) cat, s.manual_supply, pp.sim_out_net,
           coalesce(case when s.found then s.incentive end, pp.sim_incentive) inc_unit, (s.model is not null) simmed
      from l left join pp on pp.m = l.m
             left join dps.price_sim s on s.month = l.mo and s.model = l.m),
  y as (
    select mo, m, ch, cat, qty, amt, cost cost_dps, sim_out_net,
           case when manual_supply is not null then round(manual_supply * 1.1 * qty) else cost end cost,
           round(coalesce(inc_unit, 0) * qty) inc, (manual_supply is not null) man, simmed,
           cat in ('프린터 소모품', '편의소모품', '필터') cons
      from x),
  chn as (select ch, row_number() over (order by sum(amt) desc) - 1 ci, sum(qty) q, sum(amt) a, sum(cost) c, sum(inc) i, count(distinct m) nm from y group by ch)
  select jsonb_build_object(
    'from', p_from, 'to', p_to,
    'fetched', (select to_char(max(fetched_at) at time zone 'Asia/Seoul', 'YYYY-MM-DD HH24:MI') from dps.perf_line where perf_date between p_from and p_to),
    'sim_at', (select max(sim_at) from dps.price_sim where month between date_trunc('month', p_from)::date and p_to),
    'tot', (select jsonb_build_object('amt', coalesce(sum(amt),0), 'cost', coalesce(sum(cost),0), 'cost_dps', coalesce(sum(cost_dps),0), 'inc', coalesce(sum(inc),0),
                    'lines', count(*), 'man_models', count(distinct m) filter (where man), 'nosim_amt', coalesce(sum(amt) filter (where not simmed),0),
                    'n_models', count(distinct m), 'n_rows', count(distinct (ch, m))) from y),
    'months', (select coalesce(jsonb_agg(jsonb_build_array(to_char(mo, 'YYYY-MM'), a, c, i) order by mo), '[]'::jsonb)
                 from (select mo, sum(amt) a, sum(cost) c, sum(inc) i from y group by mo) q),
    'cats', (select coalesce(jsonb_agg(jsonb_build_array(cat, cons, q, a, c, i, cd) order by a desc), '[]'::jsonb)
               from (select cat, bool_or(cons) cons, sum(qty) q, sum(amt) a, sum(cost) c, sum(inc) i, sum(cost_dps) cd from y group by cat) q),
    'chans', (select coalesce(jsonb_agg(jsonb_build_array(ch, q, a, c, i, nm) order by ci), '[]'::jsonb) from chn),
    'rows', (select coalesce(jsonb_agg(jsonb_build_array(ci, m, cat, q, a, c, i, man, so) order by abs(a) desc), '[]'::jsonb)
               from (select chn.ci, y.m, min(y.cat) cat, sum(y.qty) q, sum(y.amt) a, sum(y.cost) c, sum(y.inc) i, bool_or(y.man) man, max(y.sim_out_net) so
                       from y join chn on chn.ch = y.ch group by chn.ci, y.m
                      order by abs(sum(y.amt)) desc limit 5000) q),
    'models', (select coalesce(jsonb_agg(jsonb_build_array(m, cat, q, a, c, i, man) order by abs(a) desc), '[]'::jsonb)
                 from (select m, min(cat) cat, sum(qty) q, sum(amt) a, sum(cost) c, sum(inc) i, bool_or(man) man from y group by m
                       order by abs(sum(amt)) desc limit 400) q))
$$;
revoke all on function core.f_dash_pnl(date, date) from public, anon, authenticated;

-- ── mvp_335c (2026-12-03) · 손익에 채널·카드 수수료(임시) — "채널별 수수료 및 카드 수수료는 알려진 걸로 임시로" ──
-- 수수료율 출처: 구글 시트 [오픈마켓수수료] 탭의 수수료율 표(계정 정보는 옮기지 않음). 수수료 = 매출(VAT 포함) × 율.
-- cat '' = 그 채널 기본값, cat 이 있으면 그 품목(core.f_pnl_cat 결과)만. 표에 없는 채널은 0%.
-- 임시 가정: 롯데온 = 카테고리 + 연동 2% + 셀러부담 2% · 매장(시흥) = 직판카드 3% · DPS 소모품(대량)·B2B = 직판현금 2% · 매장구독·대표님·E스토어 등 = 0%
create table if not exists core.pnl_fee (
  channel text not null, cat text not null default '', rate numeric not null, note text,
  updated_at timestamptz default now(), primary key (channel, cat));
alter table core.pnl_fee enable row level security;

insert into core.pnl_fee (channel, cat, rate, note) values
  ('11번가', '', 11.000, '11번가 카테고리 9% + 네이버연동 2%'),
  ('11번가', 'SBS', 9.000, '11번가 카테고리 7% + 네이버연동 2%'),
  ('11번가', '김치냉장고', 9.000, '11번가 카테고리 7% + 네이버연동 2%'),
  ('11번가', '드럼', 9.000, '11번가 카테고리 7% + 네이버연동 2%'),
  ('11번가', '모니터', 9.000, '11번가 카테고리 7% + 네이버연동 2%'),
  ('11번가', '에어컨', 9.000, '11번가 카테고리 7% + 네이버연동 2%'),
  ('11번가', '와인냉장고', 9.000, '11번가 카테고리 7% + 네이버연동 2%'),
  ('11번가', '일반냉장고', 9.000, '11번가 카테고리 7% + 네이버연동 2%'),
  ('11번가', '일반세탁기', 9.000, '11번가 카테고리 7% + 네이버연동 2%'),
  ('11번가', '프린터', 9.000, '11번가 카테고리 7% + 네이버연동 2%'),
  ('AT몰', '', 3.800, '고도몰 3.80%'),
  ('B2B', '', 2.000, '직판현금 2% 를 임시 적용'),
  ('DPS 소모품(대량)', '', 2.000, '직판현금 2% 를 임시 적용'),
  ('P몰', '', 3.800, '고도몰 3.80%'),
  ('SK스토아', '', 15.000, 'SK스토아 전체 15%'),
  ('SSG', '', 11.000, 'SSG 전체 11%'),
  ('S몰', '', 3.800, '고도몰 3.80%'),
  ('롯데온', '', 17.000, '롯데온 카테고리 13% + 연동 2% + 셀러부담 2%'),
  ('롯데온', 'HHP', 15.000, '롯데온 카테고리 11% + 연동 2% + 셀러부담 2%'),
  ('롯데온', 'LED TV', 15.000, '롯데온 카테고리 11% + 연동 2% + 셀러부담 2%'),
  ('롯데온', 'PC', 15.000, '롯데온 카테고리 11% + 연동 2% + 셀러부담 2%'),
  ('롯데온', 'SBS', 15.000, '롯데온 카테고리 11% + 연동 2% + 셀러부담 2%'),
  ('롯데온', '김치냉장고', 15.000, '롯데온 카테고리 11% + 연동 2% + 셀러부담 2%'),
  ('롯데온', '드럼', 15.000, '롯데온 카테고리 11% + 연동 2% + 셀러부담 2%'),
  ('롯데온', '모니터', 15.000, '롯데온 카테고리 11% + 연동 2% + 셀러부담 2%'),
  ('롯데온', '일반냉장고', 15.000, '롯데온 카테고리 11% + 연동 2% + 셀러부담 2%'),
  ('롯데온', '일반세탁기', 15.000, '롯데온 카테고리 11% + 연동 2% + 셀러부담 2%'),
  ('롯데온', '프린터', 15.000, '롯데온 카테고리 11% + 연동 2% + 셀러부담 2%'),
  ('매장(시흥)', '', 3.000, '카드 수수료 — 직판카드 3% 를 임시 적용'),
  ('시흥몰', '', 3.800, '고도몰 3.80%'),
  ('옥션', '', 11.000, 'G/옥션 9% + 2'),
  ('옥션', 'PC', 9.000, 'G/옥션 7% + 2'),
  ('옥션', '모니터', 9.000, 'G/옥션 7% + 2'),
  ('옥션', '프린터', 9.000, 'G/옥션 7% + 2'),
  ('지마켓', '', 11.000, 'G/옥션 9% + 2'),
  ('지마켓', 'PC', 9.000, 'G/옥션 7% + 2'),
  ('지마켓', '모니터', 9.000, 'G/옥션 7% + 2'),
  ('지마켓', '프린터', 9.000, 'G/옥션 7% + 2'),
  ('직판', '', 3.000, '직판카드 3%'),
  ('쿠팡', '', 8.580, '쿠팡 기본 8.58%'),
  ('쿠팡', 'CTV 기타', 6.380, '쿠팡 카테고리 6.38%'),
  ('쿠팡', 'LED TV', 6.380, '쿠팡 카테고리 6.38%'),
  ('쿠팡', 'PC', 5.500, '쿠팡 컴퓨터·태블릿 5.50%'),
  ('쿠팡', 'SBS', 6.380, '쿠팡 카테고리 6.38%'),
  ('쿠팡', '김치냉장고', 6.380, '쿠팡 카테고리 6.38%'),
  ('쿠팡', '드럼', 6.380, '쿠팡 카테고리 6.38%'),
  ('쿠팡', '모니터', 4.950, '쿠팡 모니터 4.95%'),
  ('쿠팡', '에어컨', 6.380, '쿠팡 카테고리 6.38%'),
  ('쿠팡', '와인냉장고', 6.380, '쿠팡 카테고리 6.38%'),
  ('쿠팡', '일반냉장고', 6.380, '쿠팡 카테고리 6.38%'),
  ('쿠팡', '일반세탁기', 6.380, '쿠팡 카테고리 6.38%'),
  ('쿠팡', '프린터', 6.380, '쿠팡 카테고리 6.38%'),
  ('쿠팡이츠', '', 10.780, '쿠팡이츠 10.78%'),
  ('토스쇼핑', '', 12.100, '토스 전체 12.10%'),
  ('현대홈쇼핑', '', 14.000, 'H몰 14%')
on conflict (channel, cat) do update set rate = excluded.rate, note = excluded.note, updated_at = now();

-- 반환: tot.fee · months[..,f] · cats[..,cd,f] · chans[ch,q,a,c,i,nm,f,note] · rows[ci,m,cat,q,a,c,i,man,so,f]
create or replace function core.f_dash_pnl(p_from date, p_to date)
 returns jsonb language sql stable security definer set search_path to 'core', 'dps', 'public'
as $function$
  with sc as (
    select l.perf_date d, l.sale_no,
           case when bool_or(l.staff_name like '최지영%' or s.staff_name = '최지영') then '시흥몰'
                when bool_or(exists (select 1 from core.staff st where st.name = l.staff_name and st.dept = '매장'))
                  then case when coalesce(bool_or(s.is_subscription), false) then '매장구독(시흥)' else '매장(시흥)' end
                else coalesce(max(s.channel), 'DPS 채널 미확인') end ch
      from dps.perf_line l left join dps.sale s on s.sale_no = l.sale_no
     where l.perf_date between p_from and p_to group by 1, 2),
  l as (
    select date_trunc('month', l.perf_date)::date mo, upper(l.model) m, coalesce(l.qty, 0) qty, coalesce(l.amount, 0) amt, coalesce(l.cost, 0) cost, sc.ch
      from dps.perf_line l join sc on sc.d = l.perf_date and sc.sale_no = l.sale_no
     where l.perf_date between p_from and p_to and l.model is not null),
  pp as (select distinct on (upper(matnr)) upper(matnr) m, matkl_name, sim_incentive, sim_out_net from dps.product_price order by upper(matnr), (matkl_name is null), sim_at desc nulls last),
  x as (
    select l.*, core.f_pnl_cat(l.m, pp.matkl_name) cat, s.manual_supply, pp.sim_out_net,
           coalesce(case when s.found then s.incentive end, pp.sim_incentive) inc_unit, (s.model is not null) simmed
      from l left join pp on pp.m = l.m
             left join dps.price_sim s on s.month = l.mo and s.model = l.m),
  y as (
    select x.mo, x.m, x.ch, x.cat, x.qty, x.amt, x.cost cost_dps, x.sim_out_net,
           case when x.manual_supply is not null then round(x.manual_supply * 1.1 * x.qty) else x.cost end cost,
           round(coalesce(x.inc_unit, 0) * x.qty) inc, (x.manual_supply is not null) man, x.simmed,
           x.cat in ('프린터 소모품', '편의소모품', '필터') cons,
           round(x.amt * coalesce(f1.rate, f0.rate, 0) / 100) fee
      from x left join core.pnl_fee f1 on f1.channel = x.ch and f1.cat = x.cat
             left join core.pnl_fee f0 on f0.channel = x.ch and f0.cat = ''),
  chn as (select ch, row_number() over (order by sum(amt) desc) - 1 ci, sum(qty) q, sum(amt) a, sum(cost) c, sum(inc) i, count(distinct m) nm, sum(fee) f from y group by ch)
  select jsonb_build_object(
    'from', p_from, 'to', p_to,
    'fetched', (select to_char(max(fetched_at) at time zone 'Asia/Seoul', 'YYYY-MM-DD HH24:MI') from dps.perf_line where perf_date between p_from and p_to),
    'sim_at', (select max(sim_at) from dps.price_sim where month between date_trunc('month', p_from)::date and p_to),
    'tot', (select jsonb_build_object('amt', coalesce(sum(amt),0), 'cost', coalesce(sum(cost),0), 'cost_dps', coalesce(sum(cost_dps),0), 'inc', coalesce(sum(inc),0), 'fee', coalesce(sum(fee),0),
                    'lines', count(*), 'man_models', count(distinct m) filter (where man), 'nosim_amt', coalesce(sum(amt) filter (where not simmed),0),
                    'n_models', count(distinct m), 'n_rows', count(distinct (ch, m))) from y),
    'months', (select coalesce(jsonb_agg(jsonb_build_array(to_char(mo, 'YYYY-MM'), a, c, i, f) order by mo), '[]'::jsonb)
                 from (select mo, sum(amt) a, sum(cost) c, sum(inc) i, sum(fee) f from y group by mo) q),
    'cats', (select coalesce(jsonb_agg(jsonb_build_array(cat, cons, q, a, c, i, cd, f) order by a desc), '[]'::jsonb)
               from (select cat, bool_or(cons) cons, sum(qty) q, sum(amt) a, sum(cost) c, sum(inc) i, sum(cost_dps) cd, sum(fee) f from y group by cat) q),
    'chans', (select coalesce(jsonb_agg(jsonb_build_array(chn.ch, q, a, c, i, nm, f,
                       (select string_agg(distinct fe.note, ' · ') from core.pnl_fee fe where fe.channel = chn.ch)) order by ci), '[]'::jsonb) from chn),
    'rows', (select coalesce(jsonb_agg(jsonb_build_array(ci, m, cat, q, a, c, i, man, so, f) order by abs(a) desc), '[]'::jsonb)
               from (select chn.ci, y.m, min(y.cat) cat, sum(y.qty) q, sum(y.amt) a, sum(y.cost) c, sum(y.inc) i, bool_or(y.man) man, max(y.sim_out_net) so, sum(y.fee) f
                       from y join chn on chn.ch = y.ch group by chn.ci, y.m
                      order by abs(sum(y.amt)) desc limit 5000) q))
$function$;

-- ── mvp_335d (2026-12-03) · 손익을 대시보드와 같은 범위로 — 사용자 승인 ("외부 모두 동일하게" → 공유 화면·비관리자 계정에도 열기) ──
-- 대시보드 본체(fn_dash_payload / fn_dash_payload_pub)와 같은 규칙: 로그인 계정 전부 · 공유 화면은 dash_share 비밀번호
create or replace function public.fn_dash_pnl(p_from date, p_to date)
 returns jsonb language plpgsql stable security definer set search_path to 'public', 'core'
as $function$
begin
  if core.f_role() = 'anon' then raise exception '권한이 없습니다' using errcode = '42501'; end if;
  return core.f_dash_pnl(p_from, p_to);
end $function$;

create or replace function public.fn_dash_pnl_pub(p_pw text, p_from date, p_to date)
 returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public'
as $function$
begin
  if not core.f_api_ok('dash_share', p_pw) then raise exception 'unauthorized' using errcode = '42501'; end if;
  return core.f_dash_pnl(p_from, p_to);
end $function$;

revoke all on function public.fn_dash_pnl_pub(text, date, date) from public;
grant execute on function public.fn_dash_pnl_pub(text, date, date) to anon, authenticated, service_role;

-- ── mvp_335e (2026-12-03) · 손익 설정 화면(관리자 콘솔 › 대시보드 › 손익 설정) — 채널 수수료 · 카드 수수료 · 제품가(가격시뮬) · 관리자 전용 ──
alter table core.pnl_fee add column if not exists card_rate numeric not null default 0;
alter table core.pnl_fee add column if not exists updated_by text;
-- 카드 수수료로 넣었던 값은 카드 칸으로
update core.pnl_fee set card_rate = rate, rate = 0, note = '직판카드 3% 를 임시 적용' where channel in ('매장(시흥)', '직판') and cat = '' and card_rate = 0 and rate = 3;

-- 손익 계산: 수수료 = 매출 × (채널 수수료율 + 카드 수수료율) — core.f_dash_pnl 의 fee 식만 바꿈
do $$ declare d text := pg_get_functiondef('core.f_dash_pnl(date,date)'::regprocedure);
begin
  if position('f1.card_rate' in d) = 0 then
    execute replace(d, 'coalesce(f1.rate, f0.rate, 0)', 'coalesce(f1.rate + f1.card_rate, f0.rate + f0.card_rate, 0)');
  end if;
end $$;

-- 수집기 엑셀의 빈 노란 칸이 화면에서 넣은 공급가를 지우지 않게 (지우기는 설정 화면에서) — fn_price_sim_upsert 의 두 줄만 바꿈
do $$ declare d text := pg_get_functiondef('public.fn_price_sim_upsert(date,jsonb)'::regprocedure);
begin
  if position('coalesce(s.manual_supply, t.manual_supply)' in d) = 0 then
    execute replace(replace(d,
      'manual_supply = case when s.has_man then s.manual_supply else t.manual_supply end',
      'manual_supply = case when s.has_man then coalesce(s.manual_supply, t.manual_supply) else t.manual_supply end'),
      'manual_at     = case when s.has_man and s.manual_supply is distinct from t.manual_supply then now() else t.manual_at end',
      'manual_at     = case when s.has_man and s.manual_supply is not null and s.manual_supply is distinct from t.manual_supply then now() else t.manual_at end');
  end if;
end $$;

create or replace function public.fn_pnl_set_get()
 returns jsonb language plpgsql stable security definer set search_path to 'public', 'core', 'dps'
as $function$
begin
  if core.f_role() <> 'admin' then raise exception '권한이 없습니다' using errcode = '42501'; end if;
  return jsonb_build_object(
    'fees', (select coalesce(jsonb_agg(jsonb_build_object('channel', channel, 'cat', cat, 'rate', rate, 'card_rate', card_rate, 'note', note,
                      'at', to_char(updated_at at time zone 'Asia/Seoul', 'YYYY-MM-DD HH24:MI'), 'by', updated_by) order by channel, cat), '[]'::jsonb) from core.pnl_fee),
    'channels', (select coalesce(jsonb_agg(c order by c), '[]'::jsonb) from (
                   select channel c from core.pnl_fee union select channel from dps.sale where channel is not null
                   union select unnest(array['시흥몰', '매장(시흥)', '매장구독(시흥)', 'DPS 채널 미확인'])) q),
    'cats', (select coalesce(jsonb_agg(c order by c), '[]'::jsonb) from (
               select distinct matkl_name c from dps.product_price where nullif(matkl_name, '') is not null union select '필터' union select '분류 없음') q),
    'months', (select coalesce(jsonb_agg(to_char(month, 'YYYY-MM') order by month desc), '[]'::jsonb) from (select distinct month from dps.price_sim) q));
end $function$;

create or replace function public.fn_pnl_fee_set(p_channel text, p_cat text, p_rate numeric, p_card_rate numeric, p_note text default null, p_delete boolean default false)
 returns jsonb language plpgsql security definer set search_path to 'public', 'core'
as $function$
declare v_ch text := nullif(trim(p_channel), ''); v_cat text := coalesce(trim(p_cat), '');
begin
  if core.f_role() <> 'admin' then raise exception '권한이 없습니다' using errcode = '42501'; end if;
  if v_ch is null then raise exception '판매 채널을 넣어 주세요'; end if;
  if p_delete then delete from core.pnl_fee where channel = v_ch and cat = v_cat; return jsonb_build_object('ok', true, 'deleted', true); end if;
  if coalesce(p_rate, 0) < 0 or coalesce(p_rate, 0) > 100 or coalesce(p_card_rate, 0) < 0 or coalesce(p_card_rate, 0) > 100 then raise exception '수수료율은 0~100 사이로 넣어 주세요'; end if;
  insert into core.pnl_fee as t (channel, cat, rate, card_rate, note, updated_at, updated_by)
  values (v_ch, v_cat, coalesce(p_rate, 0), coalesce(p_card_rate, 0), nullif(trim(p_note), ''), now(), (select email from auth.users where id = auth.uid()))
  on conflict (channel, cat) do update set rate = excluded.rate, card_rate = excluded.card_rate, note = excluded.note, updated_at = now(), updated_by = excluded.updated_by;
  return jsonb_build_object('ok', true);
end $function$;

-- rows: [모델, 품목, 조회됨, 출고가, 에누리 반영후 출고가, 에누리 반영후 공급가, 장려금, 공급가 직접 입력, 메모, 조회일, 그 달 수량, 매출, DPS 원가, 조회 안 된 까닭]
create or replace function public.fn_pnl_price_list(p_month date)
 returns jsonb language plpgsql stable security definer set search_path to 'public', 'core', 'dps'
as $function$
declare v_mo date := date_trunc('month', p_month)::date;
begin
  if core.f_role() <> 'admin' then raise exception '권한이 없습니다' using errcode = '42501'; end if;
  return jsonb_build_object('month', to_char(v_mo, 'YYYY-MM'),
    'rows', (select coalesce(jsonb_agg(jsonb_build_array(s.model, core.f_pnl_cat(s.model, pp.matkl_name), s.found, s.price_out, s.out_net, s.supply_net, s.incentive,
                      s.manual_supply, s.manual_memo, s.sim_at, coalesce(l.q, 0), coalesce(l.a, 0), coalesce(l.c, 0), s.reason) order by coalesce(l.a, 0) desc, s.model), '[]'::jsonb)
               from dps.price_sim s
               left join lateral (select matkl_name from dps.product_price p where upper(p.matnr) = s.model order by (matkl_name is null) limit 1) pp on true
               left join (select upper(model) m, sum(qty) q, sum(amount) a, sum(cost) c from dps.perf_line
                           where perf_date >= v_mo and perf_date < (v_mo + interval '1 month')::date group by 1) l on l.m = s.model
              where s.month = v_mo));
end $function$;

create or replace function public.fn_pnl_price_set(p_month date, p_model text, p_manual_supply bigint, p_memo text default null)
 returns jsonb language plpgsql security definer set search_path to 'public', 'core', 'dps'
as $function$
declare v_mo date := date_trunc('month', p_month)::date; n int;
begin
  if core.f_role() <> 'admin' then raise exception '권한이 없습니다' using errcode = '42501'; end if;
  if p_manual_supply is not null and p_manual_supply < 0 then raise exception '공급가는 0 이상으로 넣어 주세요'; end if;
  update dps.price_sim set manual_supply = p_manual_supply, manual_memo = nullif(trim(p_memo), ''), manual_at = now()
   where month = v_mo and model = upper(trim(p_model));
  get diagnostics n = row_count;
  if n = 0 then raise exception '그 달에 없는 모델입니다'; end if;
  return jsonb_build_object('ok', true);
end $function$;

revoke all on function public.fn_pnl_set_get() from public, anon;
revoke all on function public.fn_pnl_fee_set(text, text, numeric, numeric, text, boolean) from public, anon;
revoke all on function public.fn_pnl_price_list(date) from public, anon;
revoke all on function public.fn_pnl_price_set(date, text, bigint, text) from public, anon;
grant execute on function public.fn_pnl_set_get(), public.fn_pnl_fee_set(text, text, numeric, numeric, text, boolean), public.fn_pnl_price_list(date), public.fn_pnl_price_set(date, text, bigint, text) to authenticated, service_role;

-- ── mvp_335f (2026-12-03) · 사이드바 대시보드 묶음에 [손익 설정] 메뉴 (화면 코드 pnlset) ──
insert into core.menu_item (code, group_code, label, sort, state, note)
values ('pnlset', 'dashboard', '손익 설정', 40, 'on', '채널 수수료 · 카드 수수료 · 제품가 데이터 (관리자)')
on conflict (code) do update set group_code = excluded.group_code, label = excluded.label, sort = excluded.sort, state = excluded.state, note = excluded.note, updated_at = now();
