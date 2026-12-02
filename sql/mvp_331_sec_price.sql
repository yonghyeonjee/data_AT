-- mvp_331 삼성닷컴 제품 주소·가격·포인트 (스키마 sec) — 기획: 프로젝트 문서 「삼성닷컴-주소·가격·포인트-수집-기획」
--
-- 무엇: 삼성닷컴 분류 목록(/sec/cxhr/pf/goodsList)에서 모델마다 상품번호·판매/구독 주소·정가·판매가·공용 쿠폰 할인·적립 포인트를 받아 쌓는다.
--   sec.page        모델 ↔ 삼성닷컴 주소 연결표 (모델 1행 · 판매 주소 · 구독 주소 · 상품번호 · 분류 · 사진 · 특장점 · 대표 모델/색상)
--   sec.price       모델별 최신 가격 1행 (정가 · 판매가 · 쿠폰 할인액(원본 값만 보관) · 적립 포인트)
--   sec.price_hist  판매가·쿠폰·정가가 바뀐 날만 1행
--   sec.category    분류 번호(dispClsfNo) 목록과 마지막 확인 결과
--   sec.watch       관심 모델 중 DB 에 따로 없는 것 (매장 진열 재고 등) — 구독 활성·고도몰 상품은 뷰가 알아서 넣는다
--   sec.fetch_log   수집 1회 기록
-- 구독 월 요금은 넣지 않는다: 삼성닷컴 화면 값 = dps.sub_model (본사 DPS) 과 같음을 확인 (RS84DB5602CW 6년 무상수리 43,010원).
--
-- 함수
--   fn_sec_upsert(p_rows, p_cats, p_meta, p_key)  수집기 전용 (service_role 또는 API 키 'sec_price')
--   fn_sec_watch_targets(p_key)                   관심 모델 중 분류 목록에서 못 찾은 것 → 수집기가 판매 페이지로 보충
--   fn_sec_lookup(p_models)                       화면용 읽기 (공개 정보라 anon 허용 · 한 번에 400개까지)
-- 뷰
--   sec.v_watch      관심 모델 (구독 활성 + 고도몰 상품 + sec.watch)
--   sec.v_compare    관심 모델 한 줄 비교: DPS 본사가 · 삼성닷컴 정가/판매가/포인트 · 고도몰 판매가 · 구독 최저 월 요금
--
-- 기존 표(dps.*, sub.*, core.*)는 읽기만 하고 바꾸지 않는다.

create schema if not exists sec;

create table if not exists sec.category(
  disp_no     text primary key,              -- 분류 번호 (예 36010000 = 냉장고)
  slug        text,                          -- 분류 주소 이름 (refrigerators)
  name        text,
  n_sale      int,                           -- 마지막 확인 때 일반 목록 제품 수
  n_subs      int,                           -- 마지막 확인 때 구독 목록 제품 수
  checked_at  timestamptz not null default now());

create table if not exists sec.page(
  model       text primary key,              -- 대문자 모델번호
  goods_id    text,                          -- 삼성닷컴 상품번호 G00…
  name        text,
  disp_no     text,
  cat         text,                          -- 분류 주소 이름
  url_sale    text,                          -- /sec/ 뒤 경로 (예 refrigerators/side-by-side-rs84db5602cw-d2c/RS84DB5602CW/)
  url_subs    text,                          -- 구독 상품 경로 (ai-subs-…/…/모델/)
  rep_model   text,                          -- 색상 옵션 형제면 대표 모델 (목록에 대표만 나오고 형제는 goodsOptStr 로 온다)
  color       text,
  sale_stat   text,                          -- saleStatCd (12 = 판매중 표시 · 일부는 '정보 확인만 가능')
  image       text,
  usp         jsonb,                         -- 특장점 줄 (uspDescList)
  src         text not null default 'list',  -- list · list-subs · page
  first_seen  date not null default current_date,
  last_seen   date not null default current_date,
  updated_at  timestamptz not null default now());
create index if not exists sec_page_goods on sec.page(goods_id);

create table if not exists sec.price(
  model         text primary key,
  goods_id      text,
  price_org     bigint,                      -- 정가 (priceStr 3번째 칸)
  price_sale    bigint,                      -- 판매가 (salePrice · JSON-LD offers.price)
  cp_dc         bigint not null default 0,   -- 공용 쿠폰 할인액 (cpAllDcAmt)
  point         int,                         -- 일반 구매 적립 멤버십 포인트 (membershipPoint)
  sale_stat     text,
  src           text not null default 'list',
  fetched_at    timestamptz not null default now(),
  changed_at    timestamptz not null default now());

create table if not exists sec.price_hist(
  id          bigserial primary key,
  model       text not null,
  changed_at  timestamptz not null default now(),
  old_org bigint, new_org bigint, old_sale bigint, new_sale bigint);
create index if not exists sec_price_hist_model on sec.price_hist(model, changed_at desc);

create table if not exists sec.watch(
  model       text primary key,
  why         text not null default '진열',  -- 진열 · 행사 · 기타
  note        text,
  updated_at  timestamptz not null default now());

create table if not exists sec.fetch_log(
  id          bigserial primary key,
  started_at  timestamptz, finished_at timestamptz not null default now(),
  n_cat int, n_rows int, n_new int, n_changed int, n_watch_miss int,
  note text, by_who text);

alter table sec.category enable row level security;
alter table sec.page enable row level security;
alter table sec.price enable row level security;
alter table sec.price_hist enable row level security;
alter table sec.watch enable row level security;
alter table sec.fetch_log enable row level security;
revoke all on all tables in schema sec from public, anon, authenticated;

-- 관심 모델: 구독 활성 + 고도몰 상품(활성) + sec.watch
create or replace view sec.v_watch as
  select m, string_agg(distinct why, ',') why from (
    select upper(model) m, '구독' why from dps.sub_model where active
    union all
    select upper(btrim(coalesce(nullif(model_no,''), goods_cd))), '고도몰' from core.godo_goods
     where active and coalesce(nullif(model_no,''), goods_cd) ~ '^[A-Za-z0-9][A-Za-z0-9/-]{5,}$'
    union all
    select upper(model), why from sec.watch) x
  group by m;

-- 한 줄 비교
create or replace view sec.v_compare as
  select w.m model, w.why,
         pg.name, pg.cat, pg.url_sale, pg.url_subs, pg.goods_id,
         p.price_org, p.price_sale, p.cp_dc, p.point, p.sale_stat, p.fetched_at,
         dp.price_fair dps_price,
         gg.goods_price godo_price,
         sm.min_monthly sub_min_monthly
    from sec.v_watch w
    left join sec.page pg on pg.model = w.m
    left join sec.price p on p.model = w.m
    left join dps.product_price dp on upper(dp.matnr) = w.m
    left join lateral (select min(g.goods_price) goods_price from core.godo_goods g
                        where g.active and upper(btrim(coalesce(nullif(g.model_no,''), g.goods_cd))) = w.m) gg on true
    left join lateral (select min(s.monthly_fee) min_monthly from dps.sub_model s where s.active and upper(s.model) = w.m) sm on true;
revoke all on sec.v_watch, sec.v_compare from public, anon, authenticated;

-- 수집기 인증: 서비스 롤 또는 API 키 'sec_price'
create or replace function sec.f_api_ok(p_key text) returns boolean
language sql stable security definer set search_path to 'pg_catalog','public' as $$
  select coalesce(current_setting('request.jwt.claims', true)::jsonb->>'role','') = 'service_role'
      or (coalesce(p_key,'') <> '' and core.f_api_ok('sec_price', p_key));
$$;

-- 저장: p_rows = [{model, goods_id, name, disp_no, cat, url_sale, url_subs, rep_model, color, sale_stat, image, usp,
--                   price_org, price_sale, cp_dc, point, src}]
--        p_cats = [{disp_no, slug, name, n_sale, n_subs}] · p_meta = {started_at, n_watch_miss, note}
create or replace function public.fn_sec_upsert(p_rows jsonb, p_cats jsonb default '[]', p_meta jsonb default '{}', p_key text default null)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','public' as $$
declare v_new int := 0; v_chg int := 0; v_n int := 0; v_by text; v_m jsonb;
begin
  if not sec.f_api_ok(p_key) then raise exception '키가 맞지 않습니다' using errcode = '42501'; end if;
  v_by := case when coalesce(current_setting('request.jwt.claims', true)::jsonb->>'role','') = 'service_role' then 'github-actions' else 'api:sec_price' end;

  insert into sec.category(disp_no, slug, name, n_sale, n_subs, checked_at)
  select c->>'disp_no', c->>'slug', c->>'name', (c->>'n_sale')::int, (c->>'n_subs')::int, now()
    from jsonb_array_elements(coalesce(p_cats,'[]')) c where coalesce(c->>'disp_no','') <> ''
  on conflict (disp_no) do update set slug = excluded.slug, name = coalesce(excluded.name, sec.category.name),
    n_sale = excluded.n_sale, n_subs = excluded.n_subs, checked_at = now();

  -- 들어온 줄 정리 + 같은 모델이 여러 번 오면(일반·구독 목록 둘 다) 하나로 — 판매 주소·구독 주소는 있는 것끼리 합친다
  -- (임시 표 대신 jsonb 변수: MCP execute_sql 은 임시 표 문장의 특정 낱말에서 끊긴다 · CLAUDE.md 함정)
  with r as (
    select upper(btrim(x->>'model')) model, nullif(x->>'goods_id','') goods_id, nullif(x->>'name','') name,
           nullif(x->>'disp_no','') disp_no, nullif(x->>'cat','') cat, nullif(x->>'url_sale','') url_sale, nullif(x->>'url_subs','') url_subs,
           nullif(upper(x->>'rep_model'),'') rep_model, nullif(x->>'color','') color, nullif(x->>'sale_stat','') sale_stat,
           nullif(x->>'image','') image, case when jsonb_typeof(x->'usp') = 'array' then x->'usp' end usp,
           nullif(x->>'price_org','')::bigint price_org, nullif(x->>'price_sale','')::bigint price_sale,
           coalesce(nullif(x->>'cp_dc','')::bigint, 0) cp_dc, nullif(x->>'point','')::int point, coalesce(nullif(x->>'src',''), 'list') src
      from jsonb_array_elements(coalesce(p_rows,'[]')) x
     where upper(btrim(coalesce(x->>'model',''))) ~ '^[A-Z0-9][A-Z0-9/-]{3,40}$'),
  g as (
    select model,
         (array_agg(goods_id order by (src = 'list') desc, rep_model nulls first) filter (where goods_id is not null))[1] goods_id,
         (array_agg(name order by (src = 'list') desc) filter (where name is not null))[1] name,
         (array_agg(disp_no) filter (where disp_no is not null))[1] disp_no,
         (array_agg(cat) filter (where cat is not null))[1] cat,
         (array_agg(url_sale) filter (where url_sale is not null))[1] url_sale,
         (array_agg(url_subs) filter (where url_subs is not null))[1] url_subs,
         (array_agg(rep_model) filter (where rep_model is not null))[1] rep_model,
         (array_agg(color) filter (where color is not null))[1] color,
         (array_agg(sale_stat order by (src = 'list') desc) filter (where sale_stat is not null))[1] sale_stat,
         (array_agg(image) filter (where image is not null))[1] image,
         (array_agg(usp) filter (where usp is not null))[1] usp,
         (array_agg(price_org order by (src = 'list') desc) filter (where price_sale is not null))[1] price_org,
         (array_agg(price_sale order by (src = 'list') desc) filter (where price_sale is not null))[1] price_sale,
         (array_agg(cp_dc order by (src = 'list') desc) filter (where price_sale is not null))[1] cp_dc,
         (array_agg(point order by (src = 'list') desc) filter (where price_sale is not null))[1] point,
         min(src) src, count(*) n
      from r group by model)
  select coalesce(jsonb_agg(to_jsonb(g) - 'n'), '[]'), coalesce(sum(g.n), 0) into v_m, v_n from g;

  insert into sec.page as t(model, goods_id, name, disp_no, cat, url_sale, url_subs, rep_model, color, sale_stat, image, usp, src, first_seen, last_seen, updated_at)
  select model, goods_id, name, disp_no, cat, url_sale, url_subs, rep_model, color, sale_stat, image, usp, src, current_date, current_date, now() from jsonb_to_recordset(v_m) as m(model text, goods_id text, name text, disp_no text, cat text, url_sale text, url_subs text, rep_model text, color text, sale_stat text, image text, usp jsonb, price_org bigint, price_sale bigint, cp_dc bigint, point int, src text)
  on conflict (model) do update set
    goods_id = coalesce(excluded.goods_id, t.goods_id), name = coalesce(excluded.name, t.name),
    disp_no = coalesce(excluded.disp_no, t.disp_no), cat = coalesce(excluded.cat, t.cat),
    url_sale = coalesce(excluded.url_sale, t.url_sale), url_subs = coalesce(excluded.url_subs, t.url_subs),
    rep_model = excluded.rep_model, color = coalesce(excluded.color, t.color), sale_stat = coalesce(excluded.sale_stat, t.sale_stat),
    image = coalesce(excluded.image, t.image), usp = coalesce(excluded.usp, t.usp), src = excluded.src,
    last_seen = current_date, updated_at = now();

  -- 바뀐 가격 이력 (처음 보는 모델은 이력 없이 넣기만)
  insert into sec.price_hist(model, old_org, new_org, old_sale, new_sale)
  select m.model, p.price_org, m.price_org, p.price_sale, m.price_sale
    from jsonb_to_recordset(v_m) as m(model text, goods_id text, name text, disp_no text, cat text, url_sale text, url_subs text, rep_model text, color text, sale_stat text, image text, usp jsonb, price_org bigint, price_sale bigint, cp_dc bigint, point int, src text) join sec.price p on p.model = m.model
   where m.price_sale is not null
     and (p.price_sale is distinct from m.price_sale or p.cp_dc is distinct from m.cp_dc or p.price_org is distinct from m.price_org);
  get diagnostics v_chg = row_count;

  select count(*) into v_new from jsonb_to_recordset(v_m) as m(model text, goods_id text, name text, disp_no text, cat text, url_sale text, url_subs text, rep_model text, color text, sale_stat text, image text, usp jsonb, price_org bigint, price_sale bigint, cp_dc bigint, point int, src text) where m.price_sale is not null and not exists (select 1 from sec.price p where p.model = m.model);

  insert into sec.price as t(model, goods_id, price_org, price_sale, cp_dc, point, sale_stat, src, fetched_at, changed_at)
  select model, goods_id, price_org, price_sale, cp_dc, point, sale_stat, src, now(), now() from jsonb_to_recordset(v_m) as m(model text, goods_id text, name text, disp_no text, cat text, url_sale text, url_subs text, rep_model text, color text, sale_stat text, image text, usp jsonb, price_org bigint, price_sale bigint, cp_dc bigint, point int, src text) where price_sale is not null
  on conflict (model) do update set
    goods_id = coalesce(excluded.goods_id, t.goods_id), price_org = excluded.price_org, price_sale = excluded.price_sale,
    cp_dc = excluded.cp_dc, point = excluded.point, sale_stat = excluded.sale_stat, src = excluded.src, fetched_at = now(),
    changed_at = case when t.price_sale is distinct from excluded.price_sale or t.cp_dc is distinct from excluded.cp_dc
                        or t.price_org is distinct from excluded.price_org then now() else t.changed_at end;

  insert into sec.fetch_log(started_at, n_cat, n_rows, n_new, n_changed, n_watch_miss, note, by_who)
  values (nullif(p_meta->>'started_at','')::timestamptz, jsonb_array_length(coalesce(p_cats,'[]')), v_n, v_new, v_chg,
          nullif(p_meta->>'n_watch_miss','')::int, p_meta->>'note', v_by);

  return jsonb_build_object('rows', v_n, 'models', jsonb_array_length(v_m), 'new', v_new, 'changed', v_chg);
end $$;

-- 관심 모델 중 이번 분류 목록에서 못 찾은 것(마지막 확인이 오늘이 아닌 것) — 수집기가 판매 페이지로 보충
create or replace function public.fn_sec_watch_targets(p_key text default null)
returns table(model text, why text, url_sale text)
language plpgsql stable security definer set search_path to 'pg_catalog','public' as $$
begin
  if not sec.f_api_ok(p_key) then raise exception '키가 맞지 않습니다' using errcode = '42501'; end if;
  return query
    select w.m, w.why, pg.url_sale from sec.v_watch w left join sec.page pg on pg.model = w.m
     where pg.model is null or pg.last_seen < current_date
     order by (w.why like '%진열%') desc, w.m;
end $$;

-- 화면용: 모델 → 삼성닷컴 주소·가격 (공개 정보)
create or replace function public.fn_sec_lookup(p_models text[])
returns jsonb language sql stable security definer set search_path to 'pg_catalog','public' as $$
  select coalesce(jsonb_object_agg(pg.model, jsonb_build_object(
           'url', case when pg.url_sale is not null then 'https://www.samsung.com/sec/' || pg.url_sale end,
           'subs', case when pg.url_subs is not null then 'https://www.samsung.com/sec/' || pg.url_subs end,
           'goods', pg.goods_id, 'name', pg.name, 'img', pg.image, 'usp', pg.usp, 'rep', pg.rep_model,
           'org', p.price_org, 'sale', p.price_sale, 'cp', p.cp_dc, 'point', p.point,
           'stat', coalesce(p.sale_stat, pg.sale_stat), 'at', p.fetched_at, 'seen', pg.last_seen)), '{}'::jsonb)
    from sec.page pg left join sec.price p on p.model = pg.model
   where pg.model = any (select upper(btrim(x)) from unnest(coalesce(p_models, '{}')) x limit 400);
$$;

revoke all on function public.fn_sec_upsert(jsonb, jsonb, jsonb, text), public.fn_sec_watch_targets(text), public.fn_sec_lookup(text[]) from public;
grant execute on function public.fn_sec_upsert(jsonb, jsonb, jsonb, text), public.fn_sec_watch_targets(text) to anon, authenticated, service_role;
grant execute on function public.fn_sec_lookup(text[]) to anon, authenticated, service_role;


-- 매장 진열 모델 (12/1 DPS 진열재고 260개) — 구독·고도몰에 없는 것도 매일 받도록
insert into sec.watch(model, why) values
('52-M1000S','진열'),
('62-B1000S','진열'),
('9519S','진열'),
('AF60F17D11WN','진열'),
('AF60F17D1QBX','진열'),
('AF70F17D24IN','진열'),
('AF70F17D2QBX','진열'),
('AF90H17D01BX','진열'),
('AF90H17D27GN','진열'),
('AF90H19D0PBX','진열'),
('AF90H19D35EN','진열'),
('AF90H19D35WN','진열'),
('AFR-BC9F','진열'),
('AFR-TC9D','진열'),
('AP70F06103RTD','진열'),
('AP90H03193UGD','진열'),
('AP90H10163EDD','진열'),
('AP90H10198UDD','진열'),
('AR06C9150HNQ','진열'),
('AR06D1150HZN','진열'),
('AR60F06D1A0Q','진열'),
('AR60F07D11WNKO','진열'),
('AR60F07D11WXKO','진열'),
('AR70H06D1A1Q','진열'),
('ARR-WK8F','진열'),
('AT-S1000RD','진열'),
('AX033DB990EGD','진열'),
('AX053CB870HND','진열'),
('AX100DB900EDD','진열'),
('AX106CB860SLD','진열'),
('BKB-0512S','진열'),
('BKB-3A01D','진열'),
('BL162FKR','진열'),
('BXEB1240-A','진열'),
('BXET2001-A','진열'),
('CBS-OV10G','진열'),
('CC80H63E1HS','진열'),
('CC80H63U1HS','진열'),
('CC99F63G1DS','진열'),
('CC99F63U1DS','진열'),
('CC99H63I1D','진열'),
('CH-G301FW','진열'),
('CHB2400W','진열'),
('CMW-BF230B','진열'),
('CMW-BF232W','진열'),
('CRH-RPK0682B','진열'),
('CRH-TWS0620W','진열'),
('CRP-FHTS0610FB','진열'),
('CRP-FHTS1010FB','진열'),
('CRP-HUF10BS','진열'),
('CRP-HVB06BS','진열'),
('CRP-LHTR0610FW','진열'),
('CRPLHTR0610FGW','진열'),
('CRPNHTR0610FGW','진열'),
('CRPPHTR0610FWS','진열'),
('CRS25T950005','진열'),
('CRT-OPXD0630-J','진열'),
('CRT-OPXD1030-J','진열'),
('CRT-OUPDKB0610','진열'),
('CRT-RPD0610T-J','진열'),
('CRT-RPD1010T-J','진열'),
('CRT-RPK1040I','진열'),
('DF80H24R1D','진열'),
('DF90H24R4B','진열'),
('DM970AGA-LC71G','진열'),
('DSB-DN/JY-W','진열'),
('DV10BB8440GB','진열'),
('DV90F20ABS','진열'),
('DV90F20ABY','진열'),
('DV90F22BBS','진열'),
('DV90F22BBT','진열'),
('DV90F22CDT','진열'),
('DV90F22CDY','진열'),
('DW30FB305CE0','진열'),
('DW30FB305CW0','진열'),
('DW80F73Y1FEW','진열'),
('DW90F79P1U01','진열'),
('DW90F79P1UAP','진열'),
('EF-DX625UBKGKR','진열'),
('EF-DX840UBKGKR','진열'),
('EF-DX935UJKGKR','진열'),
('EI-T5600BBEGKR','진열'),
('EI-T5600BWEGKR','진열'),
('ET-SNL32SPEGKR','진열'),
('ET-SNL33LMEGKR','진열'),
('ET-SNL33LNEGKR','진열'),
('ET-SVL33LBEGKR','진열'),
('ET-SVL33LMEGKR','진열'),
('ET-SVL33LNEGKR','진열'),
('FPC-1412YAF2','진열'),
('FPC-1458YAF2','진열'),
('FRC-1438NB2','진열'),
('FRC-1438XAF2','진열'),
('FV6872K0','진열'),
('GC-4100SS','진열'),
('GP-FPR640AMLYK','진열'),
('H-201-BBFA04','진열'),
('HA-MNS-S43-BK','진열'),
('HA-MNS-S43-WH','진열'),
('HA-MNS-STAND-BK','진열'),
('HA-MTS2S32BLK','진열'),
('HA-MTS2S32WHT','진열'),
('HA-MTS2S43BLK','진열'),
('HA-MTS2S43WHT','진열'),
('HW-LS60D/KR','진열'),
('HW-Q800D/KR','진열'),
('HW-Q930F/KR','진열'),
('J-CRH-OWZD0640','진열'),
('JS-7100','진열'),
('KI270DKR','진열'),
('KMR75RH85AFXKR','진열'),
('KMR75RH9GAFXKR','진열'),
('KMR85RH85AFXKR','진열'),
('KMR85RH95AFXKR','진열'),
('KMR85RH9GAFXKR','진열'),
('KQ100QNH80FXKR','진열'),
('KQ42SF9EAEXKR','진열'),
('KQ65SH85AEXKR','진열'),
('KQ75LSH03WFXKR','진열'),
('KQ77SH90AFXKR','진열'),
('KQ83SH90AEXKR','진열'),
('KQ85QNH80AFXKR','진열'),
('KU27LSFM7AXXKR','진열'),
('KU43MH70AFXKR','진열'),
('KU55MH80AFXKR','진열'),
('KU75UH8000FXKR','진열'),
('KU85MH80AFXKR','진열'),
('LS24D306GAKXKR','진열'),
('LS27D396GAKXKR','진열'),
('LS27FG530EKXKR','진열'),
('LS32FM1E3UKXKR','진열'),
('LS32FM502EKXKR','진열'),
('LS32FM702UKXKR','진열'),
('LS43FM1E3UKXKR','진열'),
('LS43FM702UKXKR','진열'),
('M2-H400','진열'),
('MC6001A','진열'),
('MR-220025','진열'),
('NT740VJK-KC38G','진열'),
('NT750XGL-XL51G','진열'),
('NT750XHD-KC51G','진열'),
('NT760VJG-KC51G','진열'),
('NT940XGK-KC51S','진열'),
('NT940XJG-KL72S','진열'),
('NT960QHA-KC71G','진열'),
('NT960UJH-XD72Y','진열'),
('NT960XHA-KC51G','진열'),
('NT960XHA-KC71G','진열'),
('NT960XJG-KC51G','진열'),
('NZ-BW60R1K','진열'),
('NZ63DB503CFT','진열'),
('NZ63DB553CFT','진열'),
('RA-F17DBB35','진열'),
('RA-K23DAA01','진열'),
('RA-K27DBB01','진열'),
('RA-K27DMM01','진열'),
('RA-K27DUU01','진열'),
('RA-K31DMB39','진열'),
('RA-K58CMU','진열'),
('RA-M17DAA01','진열'),
('RA-M17DAA35','진열'),
('RA-R23DAA01','진열'),
('RA-R23DAAW6','진열'),
('RBRPF6031BDNBI','진열'),
('RK70F49F1DD','진열'),
('RK80F42C2W','진열'),
('RK80F42E2A','진열'),
('RK80F49E1A','진열'),
('RK80F58B1A','진열'),
('RM70F64Q1A','진열'),
('RM70F90Q2ZG','진열'),
('RM70F90R2ZD','진열'),
('RM70F91R1A','진열'),
('RM80F64L2X','진열'),
('RM80F91H1X','진열'),
('RM80F91K1A','진열'),
('RM80F91L1A','진열'),
('RM90H64P2W','진열'),
('RP13C1022Z1','진열'),
('RP22C3111S9','진열'),
('RQ33DB74B1AP','진열'),
('RQ33DG71G1S9','진열'),
('RQ34C7935AP','진열'),
('RR40C7985AP','진열'),
('RS84DB5602CW','진열'),
('RTR-20H01N','진열'),
('RTR-30Y01N','진열'),
('RTR-W3202N','진열'),
('RZ24C59G0AP','진열'),
('RZ34C7855AP','진열'),
('SEH-F600LSS','진열'),
('SEH-F700HLW','진열'),
('SEH-S600C','진열'),
('SKK-NWG','진열'),
('SKK-SRV','진열'),
('SL-C515W/HYP','진열'),
('SL-C565W/HYP','진열'),
('SL-M2035W','진열'),
('SL-M2085FW','진열'),
('SL-M2085W','진열'),
('SL-T1685W','진열'),
('SM-A185NZKAKOO','진열'),
('SM-A376NLVAKOO','진열'),
('SM-F776NLIAKOO','진열'),
('SM-F776NZKAKOO','진열'),
('SM-F776NZWAKOO','진열'),
('SM-F971NLVPKOO','진열'),
('SM-F971NZKPKOO','진열'),
('SM-F971NZWPKOO','진열'),
('SM-F976NZKPKOO','진열'),
('SM-F976NZVPKOO','진열'),
('SM-F976NZWPKOO','진열'),
('SM-L340NZEAKOO','진열'),
('SM-L340NZKAKOO','진열'),
('SM-L350NZKAKOO','진열'),
('SM-L350NZSAKOO','진열'),
('SM-L715NZKAKOO','진열'),
('SM-L715NZSAKOO','진열'),
('SM-R540NZKAKOO','진열'),
('SM-R640NZWAKOO','진열'),
('SM-S741NLGWKOO','진열'),
('SM-S937NZSBKOO','진열'),
('SM-S942NZWEKOO','진열'),
('SM-S947NLBAKOO','진열'),
('SM-S948NLBBKOO','진열'),
('SM-S948NZKBKOO','진열'),
('SM-S948NZVBKOO','진열'),
('SM-S948NZWBKOO','진열'),
('SM-U600NZKAKOO','진열'),
('SM-X230NZALKOO','진열'),
('SM-X520NZAAKOO','진열'),
('SM-X620NLBAKOO','진열'),
('SM-X620NZAAKOO','진열'),
('SM-X730NZAAKOO','진열'),
('SM-X840NZAAKOO','진열'),
('SM-X940NZAAKOO','진열'),
('SM-X940NZSAKOO','진열'),
('SMX-T45NEV','진열'),
('TO92KR','진열'),
('VK-HF40DY','진열'),
('VR80F01ADG','진열'),
('VR80F01ADH','진열'),
('VR90F01SAG','진열'),
('VS70H18GXG','진열'),
('VS90F40CSG','진열'),
('VS90F40CSK','진열'),
('WA23A8377KV','진열'),
('WA25B8377KV','진열'),
('WA80F19SKB','진열'),
('WA80F19SKW','진열'),
('WD90H25AHS','진열'),
('WD90H25BHW','진열'),
('WD90H25BHY','진열'),
('WF90F25ABS','진열'),
('WF90F25ABY','진열'),
('WF90F25ADT','진열'),
('WF90F25ADY','진열'),
('WF90F25BBS','진열'),
('WF90F25BBT','진열'),
('WW13BB844DGB','진열')
on conflict do nothing;
