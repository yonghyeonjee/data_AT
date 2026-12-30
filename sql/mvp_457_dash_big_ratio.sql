/* mvp_457 (2026-12-30) — 대시보드 일반 : 구독 비율은 대물만
   "대시보드에서 구독, 일반 비율은 그 토너 이런걸 빼야해 · 구독에는 A/R 일반 대물만 들어가는거야"
   구독은 대물만 되므로 비율의 일반 쪽도 대물(core.f_goods_kind = '대물')만 센다: 토너·잉크 / 필터·소모품 / 리모컨·액세서리 / 기타(A4 · 케이블 · 임시 전표 AA2P 등)는 뺀다.
   매출 금액은 그대로 두고 비율 계산에만 쓴다. fn_dash_extra 묶음에 'big' 칸을 더한다(기존 칸 그대로).
   big.ch = 채널 이름 · big.rows = [2024-10-01 부터 며칠째, 채널 번호, 매출, 환불]
   '매장(시흥)' = 매장 사원 DPS 판매 기준 · '매장(시흥)|rev' = DPS 매출 기준 · 나머지 = 온라인(샵링커 원장)
   되돌리기: core.f_dash_extra_tick 의 || jsonb_build_object('big', …) 만 빼면 된다(화면은 big 이 없으면 전 방식). */
create or replace function core.f_dash_big()
 returns jsonb
 language sql
 stable
 set search_path to 'pg_catalog', 'public'
as $function$
with mc as (select model, core.f_goods_kind(core.f_category(model, model)) k from (select distinct model from dps.perf_line union select distinct model from dps.perf_line_rev) z),
st as (select name from core.staff where dept = '매장'),
raw as (
  select (o.order_at at time zone 'Asia/Seoul')::date d, core.f_channel_norm(o.channel_name) ch, sum(o.gross_amount) g, sum(coalesce(o.refund_amount,0)) r
    from core.orders_live o
   where o.source in ('shoplinker','godo','godo_hist','smartstore') and o.order_at >= '2024-10-01 00:00+09'
     and core.f_goods_kind(coalesce(o.category,'기타')) = '대물' group by 1, 2
  union all
  select d, '매장(시흥)', sum(greatest(n,0)), sum(greatest(-n,0)) from (
    select l.perf_date d, l.sale_no, sum(l.amount) n from dps.perf_line l join mc on mc.model = l.model and mc.k = '대물'
     where l.perf_date >= date '2024-10-01' and l.staff_name in (select name from st) group by 1, 2) x group by 1
  union all
  select d, '매장(시흥)|rev', sum(greatest(n,0)), sum(greatest(-n,0)) from (
    select l.perf_date d, l.sale_no, sum(l.amount) n from dps.perf_line_rev l join mc on mc.model = l.model and mc.k = '대물'
     where l.perf_date >= date '2024-10-01' and l.staff_name in (select name from st) group by 1, 2) x group by 1),
c as (select ch, row_number() over (order by ch) - 1 ci from (select distinct ch from raw where ch is not null) z)
select jsonb_build_object(
  'ch', coalesce((select jsonb_agg(ch order by ci) from c), '[]'::jsonb),
  'rows', coalesce((select jsonb_agg(jsonb_build_array(raw.d - date '2024-10-01', c.ci, round(raw.g), round(raw.r)) order by raw.d, c.ci) from raw join c on c.ch = raw.ch), '[]'::jsonb))
$function$;
revoke all on function core.f_dash_big() from public;

create or replace function core.f_dash_extra_tick(p_force boolean default false)
 returns text
 language plpgsql
 security definer
 set search_path to 'pg_catalog', 'public'
as $function$
declare v_sig text; v_old record; v_kst timestamp := now() at time zone 'Asia/Seoul';
begin
  if not pg_try_advisory_xact_lock(7212396) then return 'busy'; end if;
  select concat_ws('|', (select max(id) from dps.perf_fetch), (select max(fetched_at) from dps.purchase_fetch), (select max(updated_at) from dps.purchase_month),
                   (select max(fetched_at) from dps.rebate_month), (select max(fetched_at) from dps.staff_target), (select max(fetched_at) from dps.perf_type_month), (select max(fetched_at) from dps.perf_screen_month), (select max(fetched_at) from dps.perf_line_rev), to_char(v_kst,'YYYY-MM-DD HH24')) into v_sig;
  select sig, built_at into v_old from core.dash_extra where id;
  if not p_force and v_old.sig = v_sig then return 'same'; end if;
  perform core.f_dash_pnl_month_build(p_force or to_char(v_kst,'HH24') = '04' or not exists (select 1 from core.dash_pnl_month));
  insert into core.dash_extra (id, sig, data, built_at) values (true, v_sig, core.f_dash_extra_build() || jsonb_build_object('big', core.f_dash_big()) /* mvp_457 */, now())
  on conflict (id) do update set sig=excluded.sig, data=excluded.data, built_at=now();
  return 'built';
end $function$;
