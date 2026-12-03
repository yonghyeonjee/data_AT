-- mvp_339 (2026-12-03) — 공급가 직접 입력 → 출고가 직접 입력 (모델별 한 값) · 상품 출고가 메뉴 · 가격표 메이커 출고가
--
-- 사용자: "에누리 반영후 출고가만 있게 하고 출고가 직접 입력으로 바꾸자" · "관리자 상품에도 동일한 메뉴를 또 넣어줘 상품에 대해서만"
--         "출고가가 있으면 store/tag 에서 불러다가 쓸 수도" · 희망 이익율 → 예상판매가 = 에누리 반영후 출고가 / (1 - 희망이익율)
--
-- 바뀌는 것
--   1. dps.price_manual (모델별 출고가 직접 입력, VAT 포함 1개 값) — 달과 상관없이 그 모델 손익 원가 = 출고가 × 수량
--      (예전 dps.price_sim.manual_supply 는 넣은 값이 0개라 옮길 것 없음 · 칸은 남겨 둠)
--   2. core.f_dash_pnl — manual_supply × 1.1 대신 price_manual.out_price
--   3. 새 함수: fn_pnl_out_list / fn_pnl_out_set (관리자 손익 설정) · fn_prod_price_list (관리자 상품 › 상품 출고가)
--              fn_store_out_list / fn_store_out_save (상담센터 출고가 입력) · fn_store_out_lookup (가격표 메이커)
--   4. 예전 함수(fn_pnl_price_list/set · fn_store_supply_list/save)는 본 화면이 바뀔 때까지 같은 표를 공급가로 환산해 읽고 쓴다
--   5. 출고가 = 직접 입력 > DPS 가격시뮬 에누리 반영후 출고가 > DPS 출고가(에누리 전)

create table if not exists dps.price_manual (
  model      text primary key,
  out_price  bigint not null check (out_price >= 0),
  memo       text,
  updated_at timestamptz not null default now(),
  updated_by text
);
alter table dps.price_manual enable row level security;

-- 공통 저장 (null = 지움)
create or replace function core.f_price_manual_set(p_model text, p_out bigint, p_memo text, p_by text)
returns jsonb language plpgsql security definer set search_path to 'core', 'dps', 'public' as $$
declare v_m text := upper(trim(p_model));
begin
  if v_m is null or v_m = '' then raise exception '모델번호가 없습니다'; end if;
  if p_out is not null and p_out < 0 then raise exception '출고가는 0 이상으로 넣어 주세요'; end if;
  if p_out is null then
    delete from dps.price_manual where model = v_m;
  else
    insert into dps.price_manual (model, out_price, memo, updated_at, updated_by)
    values (v_m, p_out, nullif(trim(p_memo), ''), now(), p_by)
    on conflict (model) do update set out_price = excluded.out_price, memo = excluded.memo, updated_at = now(), updated_by = excluded.updated_by;
  end if;
  return jsonb_build_object('ok', true, 'by', p_by, 'at', to_char(now() at time zone 'Asia/Seoul', 'MM-DD HH24:MI'));
end $$;
revoke all on function core.f_price_manual_set(text, bigint, text, text) from public, anon, authenticated;

-- 대시보드 손익: 직접 입력 출고가 × 수량
do $$
declare d text := pg_get_functiondef('core.f_dash_pnl(date,date)'::regprocedure); o text := d;
begin
  d := replace(d, 's.manual_supply, pp.sim_out_net', 'pm.out_price manual_out, pp.sim_out_net');
  d := replace(d, 'left join dps.price_sim s on s.month = l.mo and s.model = l.m)', 'left join dps.price_sim s on s.month = l.mo and s.model = l.m
             left join dps.price_manual pm on pm.model = l.m)');
  d := replace(d, 'case when x.manual_supply is not null then round(x.manual_supply * 1.1 * x.qty) else x.cost end cost', 'case when x.manual_out is not null then round(x.manual_out * x.qty) else x.cost end cost');
  d := replace(d, '(x.manual_supply is not null) man', '(x.manual_out is not null) man');
  if d = o or position('manual_supply' in d) > 0 or position('price_manual' in d) = 0 then raise exception 'f_dash_pnl 바꿀 자리를 못 찾음'; end if;
  execute d;
end $$;

-- ── 관리자 손익 설정 › 상품 공급가 데이터 (달별 판매 모델) ──
-- rows: [모델, 품목, 조회됨, 출고가, 에누리후 출고가, 에누리후 공급가, 장려금, 출고가 직접 입력, 메모, 조회일, 수량, 매출, DPS 원가, 사유, 넣은 때, 넣은 사람]
create or replace function public.fn_pnl_out_list(p_month date)
returns jsonb language plpgsql stable security definer set search_path to 'public', 'core', 'dps' as $$
declare v_mo date := date_trunc('month', p_month)::date;
begin
  if core.f_role() <> 'admin' then raise exception '권한이 없습니다' using errcode = '42501'; end if;
  return jsonb_build_object('month', to_char(v_mo, 'YYYY-MM'),
    'rows', (select coalesce(jsonb_agg(jsonb_build_array(s.model, core.f_pnl_cat(s.model, pp.matkl_name), s.found, s.price_out, s.out_net, s.supply_net, s.incentive,
                      pm.out_price, pm.memo, s.sim_at, coalesce(l.q, 0), coalesce(l.a, 0), coalesce(l.c, 0), s.reason,
                      to_char(pm.updated_at at time zone 'Asia/Seoul', 'MM-DD HH24:MI'), pm.updated_by) order by coalesce(l.a, 0) desc, s.model), '[]'::jsonb)
               from dps.price_sim s
               left join dps.price_manual pm on pm.model = s.model
               left join lateral (select matkl_name from dps.product_price p where upper(p.matnr) = s.model order by (matkl_name is null) limit 1) pp on true
               left join (select upper(model) m, sum(qty) q, sum(amount) a, sum(cost) c from dps.perf_line
                           where perf_date >= v_mo and perf_date < (v_mo + interval '1 month')::date group by 1) l on l.m = s.model
              where s.month = v_mo));
end $$;

create or replace function public.fn_pnl_out_set(p_model text, p_out bigint, p_memo text default null)
returns jsonb language plpgsql security definer set search_path to 'public', 'core', 'dps' as $$
begin
  if core.f_role() <> 'admin' then raise exception '권한이 없습니다' using errcode = '42501'; end if;
  return core.f_price_manual_set(p_model, p_out, p_memo, 'admin');
end $$;

-- ── 관리자 상품 › 상품 출고가 (모델 전체 · 찾기) ──
-- p_kind: '' 가격 자료 있는 모델(가격시뮬·직접 입력) · man 직접 입력 · cons 소모품·필터 · sub 구독 요금 있는 모델 · all 전체(찾기 필수)
create or replace function public.fn_prod_price_list(p_q text default null, p_kind text default '', p_limit int default 100, p_offset int default 0)
returns jsonb language plpgsql stable security definer set search_path to 'public', 'core', 'dps' as $$
declare v_q text := nullif(upper(trim(coalesce(p_q, ''))), ''); v_k text := coalesce(p_kind, '');
begin
  if core.f_role() <> 'admin' then raise exception '권한이 없습니다' using errcode = '42501'; end if;
  if v_k = 'all' and v_q is null then raise exception '전체에서는 모델번호나 상품명을 넣어 찾아 주세요'; end if;
  return (
    with sp as (select upper(model_code) m, count(*) n, min(monthly_fee) mn, max(monthly_fee) mx, max(term_years) ty,
                       max(updated_at) at from sub.plan group by 1),
    base as (
      select upper(p.matnr) m, p.matkl_name, p.maktx, p.price_out, p.sim_out_net, p.sim_incentive, p.sim_at, p.last_seen, p.price_changed_at
        from dps.product_price p
       where (v_q is null or upper(p.matnr) like '%'||v_q||'%' or upper(coalesce(p.maktx, '')) like '%'||v_q||'%')
         and (v_k = 'all' or p.sim_out_net is not null or exists (select 1 from dps.price_manual x where x.model = upper(p.matnr))
              or (v_k = 'sub' and exists (select 1 from sp where sp.m = upper(p.matnr))))
      union
      select pm.model, null, null, null, null, null, null, null, null from dps.price_manual pm
       where not exists (select 1 from dps.product_price p where upper(p.matnr) = pm.model)
         and (v_q is null or pm.model like '%'||v_q||'%')),
    j as (
      select distinct on (b.m) b.*, core.f_pnl_cat(b.m, b.matkl_name) cat, pm.out_price, pm.memo, pm.updated_at man_at, pm.updated_by man_by,
             sp.n sub_n, sp.mn sub_min, sp.mx sub_max, sp.ty sub_term, sp.at sub_at
        from base b left join dps.price_manual pm on pm.model = b.m left join sp on sp.m = b.m
       order by b.m, (b.sim_out_net is null), (b.matkl_name is null)),
    f as (select * from j
           where (v_k <> 'man' or out_price is not null)
             and (v_k <> 'cons' or cat in ('프린터 소모품', '편의소모품', '필터'))
             and (v_k <> 'sub' or sub_n is not null))
    select jsonb_build_object(
      'total', (select count(*) from f),
      'man', (select count(*) from dps.price_manual),
      'sim_at', (select to_char(max(sim_at), 'YYYY-MM-DD') from dps.product_price),
      'rows', (select coalesce(jsonb_agg(jsonb_build_object(
                  'model', m, 'cat', cat, 'name', maktx, 'out', price_out, 'net', sim_out_net, 'inc', sim_incentive,
                  'sim_at', to_char(sim_at, 'YYYY-MM-DD'), 'seen', to_char(last_seen, 'YYYY-MM-DD'),
                  'chg', to_char(price_changed_at at time zone 'Asia/Seoul', 'YYYY-MM-DD'),
                  'man', out_price, 'memo', memo, 'man_at', to_char(man_at at time zone 'Asia/Seoul', 'YYYY-MM-DD HH24:MI'), 'man_by', man_by,
                  'sub_n', sub_n, 'sub_min', round(sub_min), 'sub_max', round(sub_max), 'sub_term', sub_term,
                  'sub_at', to_char(sub_at at time zone 'Asia/Seoul', 'YYYY-MM-DD'))
                  order by (out_price is null), (sim_out_net is null), m), '[]'::jsonb)
               from (select * from f order by (out_price is null), (sim_out_net is null), m limit least(greatest(p_limit, 1), 500) offset greatest(p_offset, 0)) z)));
end $$;

-- ── 상담센터 › 출고가 입력 ──
-- rows: [모델, 품목, 상품명, 조회됨, 에누리후 출고가, (비움), 출고가 직접 입력, 메모, 넣은 때, 넣은 사람, 수량, 매출]
create or replace function public.fn_store_out_list(p_code text, p_month date default null)
returns jsonb language plpgsql volatile security definer set search_path to 'public', 'core', 'dps' as $$
declare v_me text := core.f_staff(p_code); v_mo date;
begin
  if v_me is null or not (core.f_has_perm(v_me, 'supply') or core.f_staff_is_mgr(v_me)) then
    raise exception '출고가 입력 권한이 없습니다' using errcode = '42501'; end if;
  v_mo := coalesce(date_trunc('month', p_month)::date, (select max(month) from dps.price_sim));
  return jsonb_build_object(
    'me', v_me,
    'months', (select coalesce(jsonb_agg(to_char(m, 'YYYY-MM') order by m desc), '[]'::jsonb) from (select distinct month m from dps.price_sim) x),
    'month', to_char(v_mo, 'YYYY-MM'),
    'rows', (select coalesce(jsonb_agg(jsonb_build_array(s.model, core.f_pnl_cat(s.model, pp.matkl_name), pp.maktx, s.found, s.out_net, null,
                     pm.out_price, pm.memo, to_char(pm.updated_at at time zone 'Asia/Seoul', 'MM-DD HH24:MI'), pm.updated_by,
                     coalesce(l.q, 0), coalesce(l.a, 0)) order by coalesce(l.a, 0) desc, s.model), '[]'::jsonb)
               from dps.price_sim s
               left join dps.price_manual pm on pm.model = s.model
               left join lateral (select matkl_name, maktx from dps.product_price p where upper(p.matnr) = s.model order by (matkl_name is null) limit 1) pp on true
               left join (select upper(model) m, sum(qty) q, sum(amount) a from dps.perf_line
                           where perf_date >= v_mo and perf_date < (v_mo + interval '1 month')::date group by 1) l on l.m = s.model
              where s.month = v_mo));
end $$;

create or replace function public.fn_store_out_save(p_code text, p_model text, p_out bigint, p_memo text default null)
returns jsonb language plpgsql security definer set search_path to 'public', 'core', 'dps' as $$
declare v_me text := core.f_staff(p_code);
begin
  if v_me is null or not (core.f_has_perm(v_me, 'supply') or core.f_staff_is_mgr(v_me)) then
    raise exception '출고가 입력 권한이 없습니다' using errcode = '42501'; end if;
  return core.f_price_manual_set(p_model, p_out, p_memo, v_me);
end $$;

-- ── 가격표 메이커(/store/tag) — 모델별 출고가 {MODEL: {o, s: man|sim|base, at}} · 로그인한 직원만 ──
create or replace function public.fn_store_out_lookup(p_code text, p_models text[])
returns jsonb language plpgsql volatile security definer set search_path to 'public', 'core', 'dps' as $$
declare v_me text := core.f_staff(p_code);
begin
  if v_me is null then raise exception '상담센터에 로그인해야 출고가를 볼 수 있습니다' using errcode = '42501'; end if;
  return (select coalesce(jsonb_object_agg(q.m, jsonb_build_object('o', coalesce(pm.out_price, pp.sim_out_net, pp.price_out),
            's', case when pm.out_price is not null then 'man' when pp.sim_out_net is not null then 'sim' when pp.price_out is not null then 'base' end,
            'at', coalesce(to_char(pm.updated_at at time zone 'Asia/Seoul', 'YYYY-MM-DD'), to_char(pp.sim_at, 'YYYY-MM-DD'), to_char(pp.last_seen, 'YYYY-MM-DD'))))
            filter (where coalesce(pm.out_price, pp.sim_out_net, pp.price_out) is not null), '{}'::jsonb)
            from (select distinct upper(trim(x)) m from unnest(coalesce(p_models, '{}')) x where nullif(trim(x), '') is not null limit 2000) q
            left join dps.price_manual pm on pm.model = q.m
            left join lateral (select price_out, sim_out_net, sim_at, last_seen from dps.product_price p where upper(p.matnr) = q.m
                                order by (sim_out_net is null), (price_out is null) limit 1) pp on true);
end $$;

-- ── 예전 함수 — 본 화면이 바뀔 때까지 같은 표를 공급가(VAT 별도)로 환산 ──
create or replace function public.fn_pnl_price_list(p_month date)
returns jsonb language plpgsql stable security definer set search_path to 'public', 'core', 'dps' as $$
declare j jsonb := public.fn_pnl_out_list(p_month);
begin
  return jsonb_set(j, '{rows}', (select coalesce(jsonb_agg(case when r->7 = 'null'::jsonb then r else jsonb_set(r, '{7}', to_jsonb(round((r->>7)::numeric / 1.1))) end order by o), '[]'::jsonb)
                                   from jsonb_array_elements(j->'rows') with ordinality t(r, o)));
end $$;
create or replace function public.fn_pnl_price_set(p_month date, p_model text, p_manual_supply bigint, p_memo text default null)
returns jsonb language plpgsql security definer set search_path to 'public', 'core', 'dps' as $$
begin
  if core.f_role() <> 'admin' then raise exception '권한이 없습니다' using errcode = '42501'; end if;
  return core.f_price_manual_set(p_model, case when p_manual_supply is null then null else round(p_manual_supply * 1.1)::bigint end, p_memo, 'admin');
end $$;
create or replace function public.fn_store_supply_list(p_code text, p_month date default null)
returns jsonb language plpgsql volatile security definer set search_path to 'public', 'core', 'dps' as $$
declare j jsonb := public.fn_store_out_list(p_code, p_month);
begin
  return jsonb_set(j, '{rows}', (select coalesce(jsonb_agg(jsonb_set(jsonb_set(r, '{5}', coalesce(to_jsonb(round((r->>4)::numeric / 1.1)), 'null'::jsonb)),
                                     '{6}', coalesce(to_jsonb(round((r->>6)::numeric / 1.1)), 'null'::jsonb)) order by o), '[]'::jsonb)
                                   from jsonb_array_elements(j->'rows') with ordinality t(r, o)));
end $$;
create or replace function public.fn_store_supply_save(p_code text, p_month date, p_model text, p_manual_supply bigint, p_memo text default null)
returns jsonb language plpgsql security definer set search_path to 'public', 'core', 'dps' as $$
begin
  return public.fn_store_out_save(p_code, p_model, case when p_manual_supply is null then null else round(p_manual_supply * 1.1)::bigint end, p_memo);
end $$;

revoke all on function public.fn_pnl_out_list(date), public.fn_pnl_out_set(text, bigint, text), public.fn_prod_price_list(text, text, int, int),
                       public.fn_store_out_list(text, date), public.fn_store_out_save(text, text, bigint, text), public.fn_store_out_lookup(text, text[]) from public;
grant execute on function public.fn_pnl_out_list(date), public.fn_pnl_out_set(text, bigint, text), public.fn_prod_price_list(text, text, int, int) to authenticated;
grant execute on function public.fn_store_out_list(text, date), public.fn_store_out_save(text, text, bigint, text), public.fn_store_out_lookup(text, text[]) to anon, authenticated;

-- 권한 이름도 출고가로
update core.perm_def set label = '소모품 출고가 입력',
       note = '소모품·필터 1개당 출고가(VAT 포함)를 넣는 화면 — 대시보드 손익 원가 = 출고가 × 수량. 관리자 콘솔 [손익 설정]·[상품 출고가]와 같은 값'
 where code = 'supply';

-- 관리자 메뉴: 상품 › 상품 출고가 (테스트 화면 먼저)
insert into core.menu_item (code, group_code, label, sort, state, envs)
values ('pprice', 'inv', '상품 출고가', 35, 'on', array['test'])
on conflict (code) do update set group_code = excluded.group_code, label = excluded.label, sort = excluded.sort, state = excluded.state, envs = excluded.envs;
