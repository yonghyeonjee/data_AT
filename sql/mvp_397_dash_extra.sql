/* mvp_397 — 판매 대시보드 첫 화면 요약에 쓰는 자료 (2026-12-18)
   매입(DPS 매입현황명세서) · 장려금(DPS 수취내역 채권차감) · 사원 목표(DPS 사원별목표/실적) 를 담는 표와 올리는 함수,
   그리고 대시보드가 한 번에 읽는 묶음(core.f_dash_extra) · 기간 매입 상세(core.f_dash_buy).
   금액: dps.purchase_line 은 DPS 화면 그대로 VAT 제외 → 대시보드로 나갈 때 × 1.1 (VAT 포함 · 판매와 같은 기준)
   값(사람 이름·금액)은 이 파일에 넣지 않는다. */

create table if not exists dps.purchase_line (
  ym text not null, seq int not null, buy_date date not null, vendor text, wh text, model text,
  qty numeric not null default 0, unit_price numeric, amount numeric not null default 0,
  po_no text, eo_no text, dn_no text, note text, live boolean not null default true, fetched_at timestamptz not null default now(),
  primary key (ym, seq));
create index if not exists purchase_line_date on dps.purchase_line (buy_date) where live;
create table if not exists dps.purchase_fetch (
  ym text primary key, date_from date, date_to date, lines int, amount numeric, fetched_at timestamptz not null default now(), uploaded_by uuid);
/* 줄을 아직 못 받은 달의 합계 (첨부 자료 등) — 줄이 들어오면 줄이 이긴다 */
create table if not exists dps.purchase_month (
  ym text primary key, amount numeric not null, qty numeric, upto date, src text, updated_at timestamptz not null default now());
create table if not exists dps.rebate_month (
  ym text primary key, gross numeric, discount numeric, rebate numeric, plus numeric, net numeric, upto date, src text, fetched_at timestamptz not null default now());
create table if not exists dps.staff_target (
  ym text not null, staff_code text not null, staff_name text, staff_group text, target numeric, actual numeric, src text, fetched_at timestamptz not null default now(),
  primary key (ym, staff_code));
create table if not exists core.dash_extra (id boolean primary key default true check (id), sig text, data jsonb, built_at timestamptz);
create table if not exists core.dash_pnl_month (ym text primary key, amt numeric, cost numeric, inc numeric, fee numeric, built_at timestamptz not null default now());
alter table dps.purchase_line enable row level security;
alter table dps.purchase_fetch enable row level security;
alter table dps.purchase_month enable row level security;
alter table dps.rebate_month enable row level security;
alter table dps.staff_target enable row level security;
alter table core.dash_extra enable row level security;
alter table core.dash_pnl_month enable row level security;

/* 매입 줄 — 한 달을 통째로 바꿔 올린다(같은 번호는 덮고, 줄 수가 줄면 남는 번호는 live=false) */
create or replace function public.fn_dps_purchase_upsert(p_ym text, p_from date, p_to date, p_rows jsonb, p_total numeric default null)
 returns jsonb language plpgsql security definer set search_path to 'pg_catalog','public' as $function$
declare v_n int; v_amt numeric;
begin
  if core.f_role() not in ('admin','uploader') then raise exception 'DPS 적재는 관리자만 가능합니다' using errcode = '42501'; end if;
  if p_ym !~ '^\d{4}-\d{2}$' or to_char(p_from,'YYYY-MM') <> p_ym or to_char(p_to,'YYYY-MM') <> p_ym then raise exception '달이 올바르지 않습니다'; end if;
  if jsonb_typeof(p_rows) <> 'array' then raise exception 'p_rows 는 배열이어야 합니다'; end if;
  select count(*), coalesce(sum((r->>'amount')::numeric),0) into v_n, v_amt from jsonb_array_elements(p_rows) r;
  if v_n = 0 and exists (select 1 from dps.purchase_line where ym = p_ym and live) then raise exception '받은 매입 줄이 없습니다 · 먼저 있던 자료를 그대로 둡니다'; end if;
  if p_total is not null and abs(p_total - v_amt) > 1 then raise exception '매입 합계가 화면과 다릅니다: 화면 % / 줄 %', p_total, v_amt; end if;
  if exists (select 1 from jsonb_array_elements(p_rows) r where (r->>'buy_date')::date not between p_from and p_to) then raise exception '기간 밖 줄이 있습니다'; end if;
  insert into dps.purchase_line as t (ym, seq, buy_date, vendor, wh, model, qty, unit_price, amount, po_no, eo_no, dn_no, note, live, fetched_at)
  select p_ym, o::int, (r->>'buy_date')::date, r->>'vendor', r->>'wh', upper(trim(r->>'model')), coalesce((r->>'qty')::numeric,0), (r->>'unit_price')::numeric,
         coalesce((r->>'amount')::numeric,0), r->>'po_no', r->>'eo_no', r->>'dn_no', r->>'note', true, now()
    from jsonb_array_elements(p_rows) with ordinality x(r,o)
  on conflict (ym, seq) do update set buy_date=excluded.buy_date, vendor=excluded.vendor, wh=excluded.wh, model=excluded.model, qty=excluded.qty,
    unit_price=excluded.unit_price, amount=excluded.amount, po_no=excluded.po_no, eo_no=excluded.eo_no, dn_no=excluded.dn_no, note=excluded.note, live=true, fetched_at=now();
  update dps.purchase_line set live = false where ym = p_ym and seq > v_n and live;
  insert into dps.purchase_fetch (ym, date_from, date_to, lines, amount, fetched_at, uploaded_by) values (p_ym, p_from, p_to, v_n, v_amt, now(), auth.uid())
  on conflict (ym) do update set date_from=excluded.date_from, date_to=excluded.date_to, lines=excluded.lines, amount=excluded.amount, fetched_at=now(), uploaded_by=excluded.uploaded_by;
  return jsonb_build_object('ym', p_ym, 'lines', v_n, 'amount', v_amt);
end $function$;

/* 장려금 — 달마다 한 줄 [{ym,gross,discount,rebate,plus,net,upto}] */
create or replace function public.fn_dps_rebate_upsert(p_rows jsonb)
 returns jsonb language plpgsql security definer set search_path to 'pg_catalog','public' as $function$
declare v_n int;
begin
  if core.f_role() not in ('admin','uploader') then raise exception 'DPS 적재는 관리자만 가능합니다' using errcode = '42501'; end if;
  insert into dps.rebate_month (ym, gross, discount, rebate, plus, net, upto, src, fetched_at)
  select r->>'ym', (r->>'gross')::numeric, (r->>'discount')::numeric, (r->>'rebate')::numeric, (r->>'plus')::numeric, (r->>'net')::numeric, (r->>'upto')::date, 'dps', now()
    from jsonb_array_elements(p_rows) r where r->>'ym' ~ '^\d{4}-\d{2}$' and (r->>'rebate') is not null
  on conflict (ym) do update set gross=excluded.gross, discount=excluded.discount, rebate=excluded.rebate, plus=excluded.plus, net=excluded.net, upto=excluded.upto, src='dps', fetched_at=now();
  get diagnostics v_n = row_count;
  return jsonb_build_object('months', v_n);
end $function$;

/* 사원 목표 — [{ym,staff_code,staff_name,staff_group,target,actual}] */
create or replace function public.fn_dps_target_upsert(p_rows jsonb)
 returns jsonb language plpgsql security definer set search_path to 'pg_catalog','public' as $function$
declare v_n int;
begin
  if core.f_role() not in ('admin','uploader') then raise exception 'DPS 적재는 관리자만 가능합니다' using errcode = '42501'; end if;
  insert into dps.staff_target (ym, staff_code, staff_name, staff_group, target, actual, src, fetched_at)
  select distinct on (r->>'ym', r->>'staff_code') r->>'ym', r->>'staff_code', r->>'staff_name', r->>'staff_group', (r->>'target')::numeric, (r->>'actual')::numeric, 'dps', now()
    from jsonb_array_elements(p_rows) r where r->>'ym' ~ '^\d{4}-\d{2}$' and coalesce(r->>'staff_code','') <> ''
  on conflict (ym, staff_code) do update set staff_name=excluded.staff_name, staff_group=excluded.staff_group, target=excluded.target, actual=excluded.actual, src='dps', fetched_at=now();
  get diagnostics v_n = row_count;
  return jsonb_build_object('rows', v_n);
end $function$;

/* 대시보드 묶음 — 달마다 손익은 무거워서(한 해 7초) 미리 구워 둔 core.dash_pnl_month 를 읽는다 */
create or replace function core.f_dash_extra_build()
 returns jsonb language sql stable set search_path to 'pg_catalog','public' as $function$
with base as (select date '2024-10-01' d0),
mc as (select model, core.f_category(model, model) cat from (select distinct upper(trim(model)) model from dps.perf_line union select distinct model from dps.purchase_line where live) z),
pl as (select l.perf_date d, l.staff_name nm, mc.cat, l.qty, l.amount, l.profit from dps.perf_line l left join mc on mc.model = upper(trim(l.model))),
bl as (select b.buy_date d, mc.cat, b.qty, b.amount * 1.1 amt from dps.purchase_line b left join mc on mc.model = b.model where b.live),
cats as (select cat, row_number() over (order by cat) - 1 ci from (select coalesce(cat,'기타') cat from pl union select coalesce(cat,'기타') from bl) z),
nm as (select nm, row_number() over (order by nm) - 1 si from (select distinct nm from pl) z)
select jsonb_build_object(
  'base', (select d0 from base),
  'cats', (select jsonb_agg(cat order by ci) from cats),
  'names', (select jsonb_agg(nm order by si) from nm),
  'store', (select jsonb_agg(exists (select 1 from core.staff s where s.name = nm.nm and s.dept = '매장') order by si) from nm),
  'perf', (select jsonb_agg(jsonb_build_array(di, si, a, p) order by di, si) from (select pl.d - base.d0 di, nm.si, round(sum(pl.amount)) a, round(sum(pl.profit)) p from pl join nm on nm.nm = pl.nm cross join base group by 1, 2) z),   /* [일, 사원, 실적, 판매이익] */
  'sale', (select jsonb_agg(jsonb_build_array(di, ci, q, a) order by di, ci) from (select pl.d - base.d0 di, c.ci, sum(pl.qty) q, round(sum(pl.amount)) a from pl join cats c on c.cat = coalesce(pl.cat,'기타') cross join base group by 1, 2) z),   /* DPS 전체 판매 [일, 품목, 수량, 금액] */
  'buy', (select jsonb_agg(jsonb_build_array(di, ci, q, a) order by di, ci) from (select bl.d - base.d0 di, c.ci, sum(bl.qty) q, round(sum(bl.amt)) a from bl join cats c on c.cat = coalesce(bl.cat,'기타') cross join base group by 1, 2) z),   /* 매입 [일, 품목, 수량, 금액(VAT 포함)] */
  'buy_m', (select jsonb_agg(jsonb_build_array(f.ym, f.date_to, true) order by f.ym) from dps.purchase_fetch f),
  'buy_t', (select jsonb_agg(jsonb_build_array(m.ym, round(m.amount * 1.1), m.qty, m.upto) order by m.ym) from dps.purchase_month m where not exists (select 1 from dps.purchase_fetch f where f.ym = m.ym)),   /* 줄이 없는 달의 합계 */
  'buy_at', (select to_char(max(fetched_at) at time zone 'Asia/Seoul','MM-DD HH24:MI') from dps.purchase_fetch),
  'rebate', (select jsonb_agg(jsonb_build_array(ym, gross, discount, rebate, plus, net, upto) order by ym) from dps.rebate_month),
  'target', (select jsonb_agg(jsonb_build_array(ym, staff_name, target) order by ym, staff_name) from dps.staff_target where target > 0),
  'pnl', (select jsonb_agg(jsonb_build_array(ym, round(amt), round(cost), round(inc), round(fee)) order by ym) from core.dash_pnl_month));
$function$;

/* 달마다 손익 굽기 — p_all 이면 2024-10 부터, 아니면 지난달·이번 달 */
create or replace function core.f_dash_pnl_month_build(p_all boolean default false)
 returns int language plpgsql security definer set search_path to 'pg_catalog','public' as $function$
declare d date := (now() at time zone 'Asia/Seoul')::date; j jsonb; n int; k int; v_to date; v_m date;
begin
  j := core.f_dash_pnl_ledger(case when p_all then date '2024-10-01' else (date_trunc('month', d) - interval '1 month')::date end, d);
  insert into core.dash_pnl_month (ym, amt, cost, inc, fee, built_at)
  select m->>0, (m->>1)::numeric, (m->>2)::numeric, (m->>3)::numeric, coalesce((m->>4)::numeric,0), now() from jsonb_array_elements(coalesce(j->'months','[]'::jsonb)) m
  on conflict (ym) do update set amt=excluded.amt, cost=excluded.cost, inc=excluded.inc, fee=excluded.fee, built_at=now();
  get diagnostics n = row_count;
  /* 'YYYY-MM@' = 앞 달 · 작년 같은 달의 1일 ~ 오늘과 같은 날 — 안 끝난 달을 같은 날까지끼리 비교하는 데 쓴다 */
  foreach k in array array[1,12] loop
    v_m := (date_trunc('month', d) - make_interval(months => k))::date; v_to := (d - make_interval(months => k))::date;
    j := core.f_dash_pnl_ledger(v_m, v_to);
    insert into core.dash_pnl_month (ym, amt, cost, inc, fee, built_at)
    select to_char(v_m,'YYYY-MM')||'@', (t->>'amt')::numeric, (t->>'cost')::numeric, (t->>'inc')::numeric, coalesce((t->>'fee')::numeric,0), now() from (select j->'tot' t) z
    on conflict (ym) do update set amt=excluded.amt, cost=excluded.cost, inc=excluded.inc, fee=excluded.fee, built_at=now();
  end loop;
  return n;
end $function$;

/* 10분마다 — 자료가 바뀌었거나 한 시간이 지났으면 다시 굽는다 · 하루 한 번(새벽 4시대)은 전체 달 손익까지 */
create or replace function core.f_dash_extra_tick(p_force boolean default false)
 returns text language plpgsql security definer set search_path to 'pg_catalog','public' as $function$
declare v_sig text; v_old record; v_kst timestamp := now() at time zone 'Asia/Seoul';
begin
  if not pg_try_advisory_xact_lock(7212396) then return 'busy'; end if;
  select concat_ws('|', (select max(id) from dps.perf_fetch), (select max(fetched_at) from dps.purchase_fetch), (select max(updated_at) from dps.purchase_month),
                   (select max(fetched_at) from dps.rebate_month), (select max(fetched_at) from dps.staff_target), to_char(v_kst,'YYYY-MM-DD HH24')) into v_sig;
  select sig, built_at into v_old from core.dash_extra where id;
  if not p_force and v_old.sig = v_sig then return 'same'; end if;
  perform core.f_dash_pnl_month_build(p_force or to_char(v_kst,'HH24') = '04' or not exists (select 1 from core.dash_pnl_month));
  insert into core.dash_extra (id, sig, data, built_at) values (true, v_sig, core.f_dash_extra_build(), now())
  on conflict (id) do update set sig=excluded.sig, data=excluded.data, built_at=now();
  return 'built';
end $function$;

create or replace function core.f_dash_extra() returns jsonb language sql stable set search_path to 'pg_catalog','public' as $function$
  select data || jsonb_build_object('built', to_char(built_at at time zone 'Asia/Seoul','MM-DD HH24:MI')) from core.dash_extra where id $function$;

/* 고른 기간 매입 상세 — 모델별(그 기간 판매와 나란히) · 구매처 · 창고 · 날짜 */
create or replace function core.f_dash_buy(p_from date, p_to date)
 returns jsonb language sql stable set search_path to 'pg_catalog','public' as $function$
with b as (select buy_date, coalesce(nullif(vendor,''),'(구매처 없음)') vendor, coalesce(nullif(wh,''),'-') wh, model, qty, unit_price * 1.1 up, amount * 1.1 amt from dps.purchase_line where live and buy_date between p_from and p_to),
bm as (select model, sum(qty) q, sum(amt) a, min(up) filter (where qty > 0) mn, max(up) filter (where qty > 0) mx,
              (array_agg(up order by buy_date desc, amt desc) filter (where qty > 0))[1] lastp, max(buy_date) filter (where qty > 0) lastd from b group by model),
s as (select upper(trim(model)) model, sum(qty) q, sum(amount) a from dps.perf_line where perf_date between p_from and p_to group by 1),
m as (select coalesce(bm.model, s.model) model, coalesce(bm.q,0) q, coalesce(bm.a,0) a, bm.mn, bm.mx, bm.lastp, bm.lastd, coalesce(s.q,0) sq, coalesce(s.a,0) sa from bm full join s on s.model = bm.model)
select jsonb_build_object('from', p_from, 'to', p_to,
  'tot', (select jsonb_build_array(round(coalesce(sum(amt),0)), coalesce(sum(qty),0), count(*), count(distinct model)) from b),
  'models', (select jsonb_agg(jsonb_build_array(model, core.f_category(model, model), q, round(a), round(lastp), round(mn), round(mx), lastd, sq, round(sa)) order by a desc, sa desc) from (select * from m where q <> 0 or a <> 0 order by a desc, sa desc limit 600) z),
  'vendors', (select jsonb_agg(jsonb_build_array(vendor, q, round(a)) order by a desc) from (select vendor, sum(qty) q, sum(amt) a from b group by 1) z),
  'whs', (select jsonb_agg(jsonb_build_array(wh, q, round(a)) order by a desc) from (select wh, sum(qty) q, sum(amt) a from b group by 1) z),
  'days', (select jsonb_agg(jsonb_build_array(buy_date, q, round(a)) order by buy_date) from (select buy_date, sum(qty) q, sum(amt) a from b group by 1) z)) $function$;

create or replace function public.fn_dash_extra() returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog','public' as $function$
begin if core.f_role() = 'anon' then raise exception '권한이 없습니다' using errcode = '42501'; end if; return core.f_dash_extra(); end $function$;
create or replace function public.fn_dash_extra_pub(p_pw text) returns jsonb language plpgsql security definer set search_path to 'pg_catalog','public' as $function$
begin if not core.f_api_ok('dash_share', p_pw) then raise exception 'unauthorized' using errcode = '42501'; end if; return core.f_dash_extra(); end $function$;
create or replace function public.fn_dash_buy(p_from date, p_to date) returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog','public' as $function$
begin if core.f_role() = 'anon' then raise exception '권한이 없습니다' using errcode = '42501'; end if; return core.f_dash_buy(p_from, p_to); end $function$;
create or replace function public.fn_dash_buy_pub(p_pw text, p_from date, p_to date) returns jsonb language plpgsql security definer set search_path to 'pg_catalog','public' as $function$
begin if not core.f_api_ok('dash_share', p_pw) then raise exception 'unauthorized' using errcode = '42501'; end if; return core.f_dash_buy(p_from, p_to); end $function$;

revoke all on function public.fn_dps_purchase_upsert(text,date,date,jsonb,numeric), public.fn_dps_rebate_upsert(jsonb), public.fn_dps_target_upsert(jsonb), public.fn_dash_extra(), public.fn_dash_buy(date,date) from public, anon;
grant execute on function public.fn_dps_purchase_upsert(text,date,date,jsonb,numeric), public.fn_dps_rebate_upsert(jsonb), public.fn_dps_target_upsert(jsonb), public.fn_dash_extra(), public.fn_dash_buy(date,date) to authenticated;
grant execute on function public.fn_dash_extra_pub(text), public.fn_dash_buy_pub(text,date,date) to anon, authenticated;
revoke all on function core.f_dash_extra_build(), core.f_dash_pnl_month_build(boolean), core.f_dash_extra_tick(boolean), core.f_dash_extra(), core.f_dash_buy(date,date) from public, anon, authenticated;

select cron.schedule('dash-extra', '*/10 * * * *', 'select core.f_dash_extra_tick();');
