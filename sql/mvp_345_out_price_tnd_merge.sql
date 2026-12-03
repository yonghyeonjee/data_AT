-- mvp_345 (2026-12-03) — 출고가: 모델번호 끝의 /TND 는 같은 제품으로 합쳐 본다
--
-- 사용자: "이거 TND 있는거 없는거 같은 제품이야 TND는 정제해서 보자"
--   가격시뮬(price_sim)에 CLT-C501S 와 CLT-C501S/TND 처럼 둘 다 있는 모델이 41개 → 출고가 입력 화면에 두 줄로 나와 두 번 넣게 됨
--   (박은지 님이 넣은 184개 중 41쌍이 이렇게 두 번 들어감 · 값은 41쌍 모두 같음)
--
-- 1. core.f_mkey(모델) = 대문자 · 끝의 /TND 뗌 — 출고가 직접 입력(dps.price_manual)의 키
-- 2. price_manual 정리: /TND 줄은 뗀 모델로 (같은 모델이 이미 있으면 /TND 줄을 지움 — 값이 같음)
-- 3. 저장(f_price_manual_set · f_price_manual_bulk)도 /TND 를 떼고 저장
-- 4. 목록(fn_store_out_list · fn_pnl_out_list · fn_prod_price_list)은 /TND 있는·없는 모델을 한 줄로, 판매 수량·매출은 합쳐서
-- 5. 대시보드 손익(f_dash_pnl) · 가격표 메이커(fn_store_out_lookup)도 /TND 를 떼고 출고가를 찾음

create or replace function core.f_mkey(p text) returns text language sql immutable parallel safe as
$$ select upper(regexp_replace(trim(coalesce(p, '')), '/TND$', '', 'i')) $$;

-- 2. 기존 값 정리
delete from dps.price_manual t
 where t.model like '%/TND' and exists (select 1 from dps.price_manual b where b.model = core.f_mkey(t.model));
update dps.price_manual set model = core.f_mkey(model) where model like '%/TND';

-- 3. 저장
create or replace function core.f_price_manual_set(p_model text, p_out bigint, p_memo text, p_by text)
returns jsonb language plpgsql security definer set search_path to 'core', 'dps', 'public' as $$
declare v_m text := core.f_mkey(p_model);
begin
  if v_m = '' then raise exception '모델번호가 없습니다'; end if;
  if p_out is not null and p_out < 0 then raise exception '출고가는 0 이상으로 넣어 주세요'; end if;
  if p_out is null then
    delete from dps.price_manual where model = v_m;
  else
    insert into dps.price_manual (model, out_price, memo, updated_at, updated_by)
    values (v_m, p_out, nullif(trim(p_memo), ''), now(), p_by)
    on conflict (model) do update set out_price = excluded.out_price, memo = excluded.memo, updated_at = now(), updated_by = excluded.updated_by;
  end if;
  return jsonb_build_object('ok', true, 'model', v_m, 'by', p_by, 'at', to_char(now() at time zone 'Asia/Seoul', 'MM-DD HH24:MI'));
end $$;
revoke all on function core.f_price_manual_set(text, bigint, text, text) from public, anon, authenticated;

create or replace function core.f_price_manual_bulk(p_rows jsonb, p_by text)
returns jsonb language plpgsql security definer set search_path to 'core', 'dps', 'public' as $$
declare v_n int; v_un jsonb; v_bad int;
begin
  if jsonb_typeof(coalesce(p_rows, '[]'::jsonb)) <> 'array' then raise exception '줄 목록이 아닙니다'; end if;
  if jsonb_array_length(coalesce(p_rows, '[]'::jsonb)) > 3000 then raise exception '한 번에 3,000줄까지 넣을 수 있습니다'; end if;
  create temp table if not exists _ob (m text primary key, o bigint, memo text) on commit drop;
  truncate _ob;
  insert into _ob (m, o, memo)
  select distinct on (m) m, o, memo from (
    select core.f_mkey(regexp_replace(coalesce(r->>'m', ''), '\s', '', 'g')) m,
           round(nullif(regexp_replace(coalesce(r->>'o', ''), '[^0-9.]', '', 'g'), '')::numeric)::bigint o,
           nullif(trim(r->>'memo'), '') memo, ord
      from jsonb_array_elements(p_rows) with ordinality t(r, ord)) x
   where m <> '' and o is not null and o >= 0
   order by m, ord desc;
  select count(*) into v_bad from jsonb_array_elements(p_rows) r where nullif(regexp_replace(coalesce(r->>'o', ''), '[^0-9.]', '', 'g'), '') is null;
  select coalesce(jsonb_agg(m order by m), '[]'::jsonb) into v_un from _ob b
   where not exists (select 1 from dps.product_price p where upper(p.matnr) in (b.m, b.m || '/TND'))
     and not exists (select 1 from dps.price_sim s where s.model in (b.m, b.m || '/TND'));
  insert into dps.price_manual as t (model, out_price, memo, updated_at, updated_by)
  select b.m, b.o, b.memo, now(), p_by from _ob b
   where not (to_jsonb(b.m) <@ v_un)
  on conflict (model) do update set out_price = excluded.out_price, memo = coalesce(excluded.memo, t.memo), updated_at = now(), updated_by = excluded.updated_by;
  get diagnostics v_n = row_count;
  return jsonb_build_object('saved', v_n, 'unknown', v_un, 'no_price', v_bad, 'by', p_by);
end $$;
revoke all on function core.f_price_manual_bulk(jsonb, text) from public, anon, authenticated;

-- 5. 대시보드 손익: 판매 모델에서 /TND 를 떼고 출고가 찾기
do $$
declare d text := pg_get_functiondef('core.f_dash_pnl(date,date)'::regprocedure); o text := d;
begin
  d := replace(d, 'left join dps.price_manual pm on pm.model = l.m)', 'left join dps.price_manual pm on pm.model = core.f_mkey(l.m))');
  if d = o then raise exception 'f_dash_pnl 바꿀 자리를 못 찾음'; end if;
  execute d;
end $$;

-- 4. 상담센터 › 출고가 입력 — /TND 합친 한 줄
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
    'rows', (select coalesce(jsonb_agg(jsonb_build_array(s.k, core.f_pnl_cat(s.k, pp.matkl_name), pp.maktx, s.found, s.out_net, null,
                     pm.out_price, pm.memo, to_char(pm.updated_at at time zone 'Asia/Seoul', 'MM-DD HH24:MI'), pm.updated_by,
                     coalesce(l.q, 0), coalesce(l.a, 0)) order by coalesce(l.a, 0) desc, s.k), '[]'::jsonb)
               from (select distinct on (core.f_mkey(ps.model)) core.f_mkey(ps.model) k, ps.found, out_net from dps.price_sim ps   -- found 는 plpgsql 예약 변수라 ps. 를 붙임
                      where ps.month = v_mo order by core.f_mkey(ps.model), (ps.out_net is null), (ps.model like '%/TND')) s
               left join dps.price_manual pm on pm.model = s.k
               left join lateral (select matkl_name, maktx from dps.product_price p where upper(p.matnr) in (s.k, s.k || '/TND')
                                   order by (matkl_name is null), (upper(p.matnr) like '%/TND') limit 1) pp on true
               left join (select core.f_mkey(model) m, sum(qty) q, sum(amount) a from dps.perf_line
                           where perf_date >= v_mo and perf_date < (v_mo + interval '1 month')::date group by 1) l on l.m = s.k));
end $$;

-- 관리자 손익 설정 › 상품 공급가 데이터 — /TND 합친 한 줄
create or replace function public.fn_pnl_out_list(p_month date)
returns jsonb language plpgsql stable security definer set search_path to 'public', 'core', 'dps' as $$
declare v_mo date := date_trunc('month', p_month)::date;
begin
  if core.f_role() <> 'admin' then raise exception '권한이 없습니다' using errcode = '42501'; end if;
  return jsonb_build_object('month', to_char(v_mo, 'YYYY-MM'),
    'rows', (select coalesce(jsonb_agg(jsonb_build_array(s.k, core.f_pnl_cat(s.k, pp.matkl_name), s.found, s.price_out, s.out_net, s.supply_net, s.incentive,
                      pm.out_price, pm.memo, s.sim_at, coalesce(l.q, 0), coalesce(l.a, 0), coalesce(l.c, 0), s.reason,
                      to_char(pm.updated_at at time zone 'Asia/Seoul', 'MM-DD HH24:MI'), pm.updated_by) order by coalesce(l.a, 0) desc, s.k), '[]'::jsonb)
               from (select distinct on (core.f_mkey(ps.model)) core.f_mkey(ps.model) k, ps.found, price_out, out_net, supply_net, incentive, sim_at, reason
                       from dps.price_sim ps where ps.month = v_mo order by core.f_mkey(ps.model), (ps.out_net is null), (ps.model like '%/TND')) s
               left join dps.price_manual pm on pm.model = s.k
               left join lateral (select matkl_name from dps.product_price p where upper(p.matnr) in (s.k, s.k || '/TND')
                                   order by (matkl_name is null), (upper(p.matnr) like '%/TND') limit 1) pp on true
               left join (select core.f_mkey(model) m, sum(qty) q, sum(amount) a, sum(cost) c from dps.perf_line
                           where perf_date >= v_mo and perf_date < (v_mo + interval '1 month')::date group by 1) l on l.m = s.k));
end $$;

-- 관리자 상품 › 상품 출고가 — /TND 합친 한 줄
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
      select core.f_mkey(p.matnr) m, p.matkl_name, p.maktx, p.price_out, p.sim_out_net, p.sim_incentive, p.sim_at, p.last_seen, p.price_changed_at,
             (upper(p.matnr) like '%/TND') tnd
        from dps.product_price p
       where (v_q is null or upper(p.matnr) like '%'||v_q||'%' or upper(coalesce(p.maktx, '')) like '%'||v_q||'%')
         and (v_k = 'all' or p.sim_out_net is not null or exists (select 1 from dps.price_manual x where x.model = core.f_mkey(p.matnr))
              or (v_k = 'sub' and exists (select 1 from sp where sp.m = upper(p.matnr))))
      union all
      select pm.model, null, null, null, null, null, null, null, null, false from dps.price_manual pm
       where not exists (select 1 from dps.product_price p where upper(p.matnr) in (pm.model, pm.model || '/TND'))
         and (v_q is null or pm.model like '%'||v_q||'%')),
    j as (
      select distinct on (b.m) b.*, core.f_pnl_cat(b.m, b.matkl_name) cat, pm.out_price, pm.memo, pm.updated_at man_at, pm.updated_by man_by,
             coalesce(sp.n, sp2.n) sub_n, coalesce(sp.mn, sp2.mn) sub_min, coalesce(sp.mx, sp2.mx) sub_max, coalesce(sp.ty, sp2.ty) sub_term, coalesce(sp.at, sp2.at) sub_at
        from base b left join dps.price_manual pm on pm.model = b.m left join sp on sp.m = b.m left join sp sp2 on sp2.m = b.m || '/TND'
       order by b.m, (b.sim_out_net is null), b.tnd, (b.matkl_name is null)),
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

-- 가격표 메이커 — /TND 를 떼고 찾기 (돌려주는 키는 물어본 모델번호 그대로)
create or replace function public.fn_store_out_lookup(p_code text, p_models text[])
returns jsonb language plpgsql volatile security definer set search_path to 'public', 'core', 'dps' as $$
declare v_me text := core.f_staff(p_code);
begin
  if v_me is null then raise exception '상담센터에 로그인해야 출고가를 볼 수 있습니다' using errcode = '42501'; end if;
  return (select coalesce(jsonb_object_agg(q.m, jsonb_build_object('o', coalesce(pm.out_price, pp.sim_out_net, pp.price_out),
            's', case when pm.out_price is not null then 'man' when pp.sim_out_net is not null then 'sim' when pp.price_out is not null then 'base' end,
            'at', coalesce(to_char(pm.updated_at at time zone 'Asia/Seoul', 'YYYY-MM-DD'), to_char(pp.sim_at, 'YYYY-MM-DD'), to_char(pp.last_seen, 'YYYY-MM-DD'))))
            filter (where coalesce(pm.out_price, pp.sim_out_net, pp.price_out) is not null), '{}'::jsonb)
            from (select distinct upper(trim(x)) m, core.f_mkey(x) k from unnest(coalesce(p_models, '{}')) x where nullif(trim(x), '') is not null limit 2000) q
            left join dps.price_manual pm on pm.model = q.k
            left join lateral (select price_out, sim_out_net, sim_at, last_seen from dps.product_price p where upper(p.matnr) in (q.k, q.k || '/TND')
                                order by (sim_out_net is null), (price_out is null), (upper(p.matnr) = q.m) desc limit 1) pp on true);
end $$;
