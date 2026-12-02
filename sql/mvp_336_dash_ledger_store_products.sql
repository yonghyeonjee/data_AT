-- mvp_336 (2026-12-03) — 매출 대시보드 원장 기준 상품에 매장(DPS 실적) 판매 포함
--
-- 사용자: "왜 온라인만 봐" → "넣어"
--   전엔 원장 기준 상품(products · pcells)이 온라인(샵링커·고도몰·스마트스토어)과 VMS(이카운트) 주문만 읽었다 (mvp_300 · mvp_321).
--   매장(시흥) 매출은 채널 칸에는 DPS 실적(매장 사원)으로 들어가는데 상품 목록에서는 빠져 있었다.
--
-- 바뀌는 것 (core.f_dash_payload · p_mode = 'ledger' 일 때만)
--   1. _sl — 매장 사원(core.staff dept '매장')의 dps.perf_line 을 실적일 × 판매번호 × 모델번호로 모은다.
--      모델번호는 core.f_model_no 로 정리(예: CLT-K515S/TND → CLT-K515S) — 온라인에서 같은 모델이 팔렸으면 한 줄로 합쳐진다.
--   2. _pr(상품 목록) — 온라인·VMS 주문 + _sl 을 모델번호로 합쳐 순위를 매긴다. 원장 기준은 상위 1,000종(전엔 400종 —
--      매장 모델이 들어오면 전체 기간(2024-10~)에서 온라인 소모품이 400위 밖으로 밀려 사라지므로 넓혔다). DPS·수기입력 기준은 400종 그대로.
--   3. pcells — 매장 줄은 채널 '매장(시흥)' 아래에 [일, 채널, 상품, 수량, 매출, 환불]. DPS 기준과 같은 셈법:
--      판매번호 × 모델 순액이 양수면 매출, 음수면 환불.
--   채널 매출(cells)·주문 수·고객·사원 실적 등 상품 밖의 값은 건드리지 않는다. DPS 기준·수기입력 기준 결과도 그대로.
--
-- 적용 때 같은 실행 안에서 확인한 것 (2026-11 한 달 · 어긋나면 예외로 전부 되돌림)
--   · DPS 기준·수기입력 기준: 상품 밖 값 같음 · 상품 셀(일 × 채널 × 모델 × 수량·매출·환불) 같음
--   · 원장 기준: 상품 밖 값 같음 · 매장(시흥) 밖 채널의 상품 셀 같음
--   · 원장 기준 매장(시흥) 상품 셀 순액 합 = 매장 사원 DPS 실적 합
--
-- 화면: dash/index.html · dash/test — 제목 "상위 상품 · 모델번호 (온라인·VMS 주문)" → "상위 상품 · 모델번호"
-- 캐시: 지우지 않고 core.f_dash_mark_dirty(true) 로만 갱신.

do $mvp$
declare
  v_def text; v_new text; n int;
  b_l jsonb; b_d jsonb; b_m jsonb; a_l jsonb; a_d jsonb; a_m jsonb;
  x jsonb; y jsonb; v_store numeric; v_cells numeric;
  q_norm constant text := $q$ select coalesce(jsonb_agg(z.x order by z.x), '[]'::jsonb) from (
      select jsonb_build_array(c->0, $1->'channels'->((c->>1)::int)->>'name', $1->'products'->((c->>2)::int)->>0, c->3, c->4, c->5) x
        from jsonb_array_elements($1->'pcells') c
       where $2 or ($1->'channels'->((c->>1)::int)->>'name') is distinct from '매장(시흥)') z $q$;
begin
  select pg_get_functiondef(p.oid) into v_def from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace
   where ns.nspname = 'core' and p.proname = 'f_dash_payload';
  if position('mvp_336' in v_def) > 0 then raise exception '이미 적용됨 (mvp_336)'; end if;

  b_l := core.f_dash_payload('2026-11-01'::date, '2026-11-30'::date, 'ledger')::jsonb;
  b_d := core.f_dash_payload('2026-11-01'::date, '2026-11-30'::date, 'dps')::jsonb;
  b_m := core.f_dash_payload('2026-11-01'::date, '2026-11-30'::date, 'manual')::jsonb;

  v_new := v_def;

  -- 1) _sl 을 _pr 앞에
  n := (length(v_new) - length(replace(v_new, 'create temp table if not exists _pr (pi int, model text, name text, cat text, tot numeric) on commit drop;', ''))) / length('create temp table if not exists _pr (pi int, model text, name text, cat text, tot numeric) on commit drop;');
  if n <> 1 then raise exception '_pr 선언 % 곳', n; end if;
  v_new := replace(v_new, 'create temp table if not exists _pr (pi int, model text, name text, cat text, tot numeric) on commit drop;',
    $s$/* mvp_336 — 원장 기준 상품에 매장(DPS 실적 · 매장 사원) 포함: 실적 줄을 실적일 × 판매번호 × 모델번호(f_model_no 정리)로 미리 모은다 */
  create temp table if not exists _sl (d date, sale_no text, model text, cat text, q numeric, amt numeric) on commit drop;
  truncate _sl;
  insert into _sl
  select l.perf_date, l.sale_no, x.m, coalesce(core.f_category(x.m, x.m), '기타'), sum(l.qty), sum(l.amount)
    from dps.perf_line l
   cross join lateral (select coalesce(core.f_model_no(null, l.model, null, l.model, null), nullif(l.model,''), '(품목 없음)') m) x
   where p_mode = 'ledger' and l.perf_date between p_from and p_to
     and exists (select 1 from core.staff st where st.name = l.staff_name and st.dept = '매장')
   group by 1, 2, 3, 4;

  create temp table if not exists _pr (pi int, model text, name text, cat text, tot numeric) on commit drop;$s$);

  -- 2) _pr — 모델번호로 합치고(같은 모델이 온라인·매장 양쪽에 있으면 한 줄) 원장 기준은 1,000종
  n := (length(v_new) - length(replace(v_new, 'select row_number() over (order by tot desc) - 1, model, name, cat, tot from (', ''))) / length('select row_number() over (order by tot desc) - 1, model, name, cat, tot from (');
  if n <> 1 then raise exception '_pr 머리 % 곳', n; end if;
  v_new := replace(v_new, 'select row_number() over (order by tot desc) - 1, model, name, cat, tot from (',
    'select row_number() over (order by tot desc) - 1, model, name, cat, tot from (select model, (array_agg(name order by tot desc))[1] name, (array_agg(cat order by tot desc))[1] cat, sum(tot) tot from (');
  n := (length(v_new) - length(replace(v_new, 'order by 4 desc limit 400) t;', ''))) / length('order by 4 desc limit 400) t;');
  if n <> 1 then raise exception '_pr 꼬리 % 곳', n; end if;
  v_new := replace(v_new, 'order by 4 desc limit 400) t;',
    $s$union all   /* mvp_336 — 원장 기준: 매장 사원 DPS 실적 */
    select s.model, '', max(s.cat), sum(s.amt) from _sl s group by 1
    ) u group by model order by 4 desc limit case when p_mode = 'ledger' then 1000 else 400 end) t;$s$);

  -- 3) pcells — 매장 줄
  n := (length(v_new) - length(replace(v_new, 'group by 1, 2, 3, 4) y group by 1, 2, 3) t),', ''))) / length('group by 1, 2, 3, 4) y group by 1, 2, 3) t),');
  if n <> 1 then raise exception 'pcells 꼬리 % 곳', n; end if;
  v_new := replace(v_new, 'group by 1, 2, 3, 4) y group by 1, 2, 3) t),',
    $s$group by 1, 2, 3, 4) y group by 1, 2, 3
        union all   /* mvp_336 — 원장 기준: 매장 사원 DPS 실적 줄 · 판매번호 × 모델 순액 양수 = 매출, 음수 = 환불 */
        select (s.d - p_from), c.ci, p.pi, sum(s.q), sum(greatest(s.amt, 0)), sum(greatest(-s.amt, 0))
          from _sl s join _pr p on p.model = s.model join _ch c on c.name = '매장(시흥)'
         group by 1, 2, 3) t),$s$);

  execute v_new;

  a_l := core.f_dash_payload('2026-11-01'::date, '2026-11-30'::date, 'ledger')::jsonb;
  a_d := core.f_dash_payload('2026-11-01'::date, '2026-11-30'::date, 'dps')::jsonb;
  a_m := core.f_dash_payload('2026-11-01'::date, '2026-11-30'::date, 'manual')::jsonb;

  if (b_d - 'products' - 'pcells') is distinct from (a_d - 'products' - 'pcells') then raise exception 'DPS 기준: 상품 밖 값이 달라짐'; end if;
  if (b_m - 'products' - 'pcells') is distinct from (a_m - 'products' - 'pcells') then raise exception '수기입력 기준: 상품 밖 값이 달라짐'; end if;
  if (b_l - 'products' - 'pcells') is distinct from (a_l - 'products' - 'pcells') then raise exception '원장 기준: 상품 밖 값이 달라짐'; end if;
  execute q_norm into x using b_d, true;  execute q_norm into y using a_d, true;
  if x is distinct from y then raise exception 'DPS 기준: 상품 셀이 달라짐'; end if;
  execute q_norm into x using b_m, true;  execute q_norm into y using a_m, true;
  if x is distinct from y then raise exception '수기입력 기준: 상품 셀이 달라짐'; end if;
  execute q_norm into x using b_l, false; execute q_norm into y using a_l, false;
  if x is distinct from y then raise exception '원장 기준: 매장 밖 채널의 상품 셀이 달라짐 (전 % 줄 · 후 % 줄)', jsonb_array_length(x), jsonb_array_length(y); end if;

  select sum(l.amount) into v_store from dps.perf_line l
   where l.perf_date between '2026-11-01' and '2026-11-30'
     and exists (select 1 from core.staff st where st.name = l.staff_name and st.dept = '매장');
  select sum((c->>4)::numeric - (c->>5)::numeric) into v_cells from jsonb_array_elements(a_l->'pcells') c
   where a_l->'channels'->((c->>1)::int)->>'name' = '매장(시흥)';
  if v_cells is null or abs(v_cells - v_store) > 1000 then raise exception '원장 기준 매장 상품 순액 % ≠ 매장 사원 DPS 실적 %', v_cells, v_store; end if;

  raise notice 'mvp_336 적용 · 11월 원장 상품 % → %종 · 매장 상품 순액 %', jsonb_array_length(b_l->'products'), jsonb_array_length(a_l->'products'), v_cells;
end $mvp$;

select core.f_dash_mark_dirty(true);
