-- mvp_346 · 2026-12-03 · 상품 코드 맞추기 (샵링커 상품 → 데이터센터 모델 → 이카운트 품목코드)
--
-- 주문 흐름이 이카운트 품목코드를 고르는 곳: core.f_ec_cands(상품명, 모델, 옵션) (f_sl_preview · f_sl_to_order 가
-- core.f_ec_cands_cached 로 부름). 순서 = ① 상품명 전체 = ec.product_alias 별칭 ② 모델 = 별칭 ③ 모델 = inv.item 코드·모델
-- ④ 상품명 안에 별칭 ⑤⑥ 옵션 속 모델. core.sl_product_model(샵링커 상품코드 → 모델)은 주문 흐름이 안 쓴다.
-- 비교 열쇠는 글자·숫자만 남긴 대문자라 'CLT-C501S/TND' 는 'CLTC501STND' — /TND 가 붙고 안 붙고가 다른 제품이 된다.
--
-- 이 화면이 고치는 곳은 주문 흐름이 이미 읽는 ec.product_alias 하나 (새 매핑 표 없음):
--   저장 = (품목코드, 모델번호 /TND 뗀 것) 별칭 넣기  → 주문 모델이 그 모델이면 ② 에서 잡힌다
--        + 같은 모델(/TND 무시)인데 다른 코드를 가리키는 별칭 빼기
--        + 그 모델 상품들의 상품명 별칭(①)이 다른 코드를 가리키면 빼기 (그 상품명을 다른 모델 상품이 같이 쓰면 안 뺌)
--   빼고 넣은 것은 전부 ec.product_alias_log 에 남는다 (되돌릴 때 이것을 보고 다시 넣는다)
--   ec.cand_cache(후보 하루 캐시)는 바뀐 게 있으면 비운다
--
-- 화면: admin/test 품목·구독 요금 › [코드 맞추기] (테스트본만)
-- 줄마다 sp = 소모품 주문 줄 수(core.orders.goods_kind) · n90 = 최근 90일 주문 줄 수 (화면 [소모품만] 거르개)

create or replace function core.f_mkey_k(p text) returns text
language sql immutable parallel safe
as $$ select upper(regexp_replace(core.f_mkey(p), '[^A-Za-z0-9가-힣]', '', 'g')) $$;
comment on function core.f_mkey_k(text) is 'mvp_346 · 모델 비교 열쇠 = f_mkey(대문자 · 끝 /TND 뗌) 뒤 글자·숫자만';

create table if not exists ec.product_alias_log (
  id bigserial primary key,
  at timestamptz not null default now(),
  by_user text,
  action text not null check (action in ('add','del')),
  ec_code text,
  alias text,
  model_k text,
  note text
);
alter table ec.product_alias_log enable row level security;
revoke all on ec.product_alias_log from anon, authenticated;

-- 목록: 샵링커 모델(/TND 뗀 열쇠) 하나 = 한 줄
create or replace function core.f_code_match_data()
returns jsonb language sql stable
set search_path to 'pg_catalog','public'
as $f$
with s as materialized (
  select product_code pc, core.f_mkey(model_norm) mm, core.f_mkey_k(model_norm) k
    from core.sl_product_model where model_norm is not null
), s1 as (select * from s where k <> ''),
o as materialized (
  select product_code pc, count(*) n, max(order_at) last_at,
         count(*) filter (where goods_kind = '소모품') nsp,
         count(*) filter (where order_at >= now() - interval '90 days') n90,
         (array_agg(product_name_raw order by order_at desc nulls last))[1] nm,
         array_agg(distinct upper(regexp_replace(coalesce(product_name_raw,''),'[^A-Za-z0-9가-힣]','','g'))) nks
    from core.orders where source = 'shoplinker' and coalesce(product_code,'') <> '' group by 1
), a as materialized (
  select ec_code c, core.f_mkey_k(alias) k, alias_key k0 from ec.product_alias
), i as materialized (
  select code c, upper(code) kc, core.f_mkey_k(model) k,
         upper(regexp_replace(coalesce(model,''),'[^A-Za-z0-9가-힣]','','g')) k0 from inv.item where active
), sp as (select s1.*, o.n, o.nsp, o.n90, o.last_at, o.nm, o.nks from s1 left join o using (pc)),
g as (
  select k, mode() within group (order by mm) m, count(*) npc, coalesce(sum(n),0)::int norders, max(last_at) last_at,
         coalesce(sum(nsp),0)::int nsp, coalesce(sum(n90),0)::int n90,
         (array_agg(pc order by coalesce(n,0) desc, pc))[1:6] pcs,
         (array_agg(nm order by coalesce(n,0) desc) filter (where nm is not null))[1] nm
    from sp group by k
), nk0 as (select distinct k, x nk from sp, unnest(nks) x where x <> ''),
nk as (select n.k, n.nk from nk0 n where not exists (select 1 from nk0 z where z.nk = n.nk and z.k <> n.k)),
c as (
  select g.k, a.c, case when a.k0 = g.k then 'alias' else 'alias_tnd' end src from g join a on a.k = g.k
  union all select g.k, i.c, 'item' from g join i on i.kc = g.k
  union all select g.k, i.c, case when i.k0 = g.k then 'item' else 'item_tnd' end from g join i on i.k = g.k and i.kc <> g.k
  union all select nk.k, a.c, 'name' from nk join a on a.k0 = nk.nk
), cc as (
  select c.k, c.c, array_agg(distinct c.src order by c.src) srcs, max(it.name) nm, bool_or(it.active) act
    from c join inv.item it on it.code = c.c group by c.k, c.c
), agg as (
  select k,
    array_agg(c order by c) filter (where srcs && array['alias','alias_tnd','name']) mc,
    array_agg(c order by c) filter (where srcs && array['item','item_tnd']) ic,
    array_agg(c order by c) filter (where 'name' = any(srcs)) f1,
    array_agg(c order by c) filter (where 'alias' = any(srcs)) f2,
    array_agg(c order by c) filter (where 'item' = any(srcs)) f3,
    jsonb_agg(jsonb_build_object('c', c, 'n', nm, 's', srcs, 'off', not act) order by c) cj
    from cc group by k
), r as (
  select g.*, agg.cj, coalesce(agg.mc, agg.ic) want, coalesce(agg.f1, agg.f2, agg.f3) flow
    from g left join agg using (k)
), rr as (
  select r.*, case when want is null then 'none' when cardinality(want) > 1 then 'many'
                   when flow is null then 'tnd' when flow = want then 'ok' else 'many' end st
    from r
)
select jsonb_build_object(
  'at', now(),
  'rows', coalesce(jsonb_agg(jsonb_build_object(
      'k', k, 'm', m, 'npc', npc, 'no', norders, 'sp', nsp, 'n90', n90,
      'last', to_char(last_at at time zone 'Asia/Seoul', 'YYYY-MM-DD'),
      'pcs', to_jsonb(pcs), 'nm', nm, 'c', coalesce(cj, '[]'::jsonb),
      'flow', to_jsonb(flow), 'st', st,
      'want', case when cardinality(want) = 1 then want[1] end) order by norders desc, m), '[]'::jsonb),
  'log', (select coalesce(jsonb_agg(jsonb_build_object('at', to_char(l.at at time zone 'Asia/Seoul','MM-DD HH24:MI'),
            'by', l.by_user, 'act', l.action, 'code', l.ec_code, 'alias', l.alias, 'note', l.note) order by l.id desc), '[]'::jsonb)
            from (select * from ec.product_alias_log order by id desc limit 40) l))
from rr;
$f$;

-- 저장 (한 줄 · 여러 줄 같음) — p_dry 면 무엇이 바뀌는지만 돌려준다
create or replace function core.f_code_match_set(p_rows jsonb, p_dry boolean, p_by text)
returns jsonb language plpgsql volatile
set search_path to 'pg_catalog','public'
as $f$
declare v_res jsonb; v_ids bigint[]; v_add int := 0; v_rm int := 0;
begin
  if jsonb_typeof(coalesce(p_rows, 'null'::jsonb)) <> 'array' or jsonb_array_length(p_rows) = 0 then
    raise exception '넣을 줄이 없습니다'; end if;
  if jsonb_array_length(p_rows) > 3000 then raise exception '한 번에 3,000줄까지 넣을 수 있습니다'; end if;

  with inp0 as (
    select e.ord::int ord, btrim(coalesce(e.x->>'model','')) m, upper(btrim(coalesce(e.x->>'code',''))) code
      from jsonb_array_elements(p_rows) with ordinality e(x, ord)
  ), inp1 as (select inp0.*, core.f_mkey_k(m) k from inp0),
  lastk as (select k, max(ord) ord from inp1 where k <> '' group by k),
  inp as (
    select i.*, it.name iname, (it.code is not null) code_ok, coalesce(l.ord = i.ord, false) last_of_k
      from inp1 i left join inv.item it on it.code = i.code and it.active left join lastk l on l.k = i.k
  ), s as (select product_code pc, core.f_mkey_k(model_norm) k from core.sl_product_model where model_norm is not null),
  kk as (select distinct k from inp where k <> ''),
  nk0 as (select distinct s.k, upper(regexp_replace(coalesce(o.product_name_raw,''),'[^A-Za-z0-9가-힣]','','g')) nk
            from core.orders o join s on s.pc = o.product_code where o.source = 'shoplinker'),
  nk as (select n.k, n.nk from nk0 n join kk using (k)
          where n.nk <> '' and not exists (select 1 from nk0 z where z.nk = n.nk and z.k <> n.k)),
  good as (select * from inp where k <> '' and code <> '' and code_ok and last_of_k),
  rm as (
    select g.ord, a.id, a.ec_code, a.alias, 'model' why from good g join ec.product_alias a on core.f_mkey_k(a.alias) = g.k and a.ec_code <> g.code
    union
    select g.ord, a.id, a.ec_code, a.alias, 'name' from good g join nk on nk.k = g.k join ec.product_alias a on a.alias_key = nk.nk and a.ec_code <> g.code
  )
  select jsonb_agg(jsonb_build_object(
      'ord', i.ord, 'model', i.m, 'alias', core.f_mkey(i.m), 'code', i.code, 'name', i.iname,
      'ok', (i.k <> '' and i.code <> '' and i.code_ok and i.last_of_k),
      'err', case when i.k = '' or i.code = '' then '모델번호와 품목코드가 필요합니다'
                  when not i.code_ok then '이카운트 품목에 없는 코드입니다 (쓰지 않는 품목 포함)'
                  when not i.last_of_k then '같은 모델이 아래 줄에 또 있어 아래 줄 것을 넣습니다' end,
      'known', exists (select 1 from s where s.k = i.k),
      'add', (i.k <> '' and not exists (select 1 from ec.product_alias a where a.ec_code = i.code and a.alias_key = i.k)),
      'rm', coalesce((select jsonb_agg(jsonb_build_object('id', rm.id, 'code', rm.ec_code, 'alias', rm.alias, 'why', rm.why) order by rm.id)
                        from rm where rm.ord = i.ord), '[]'::jsonb))
    order by i.ord) into v_res from inp i;

  if not coalesce(p_dry, false) then
    select array_agg(distinct (x->>'id')::bigint) into v_ids
      from jsonb_array_elements(v_res) r, jsonb_array_elements(r->'rm') x where (r->>'ok')::boolean;
    if v_ids is not null then
      insert into ec.product_alias_log (by_user, action, ec_code, alias, model_k, note)
        select p_by, 'del', a.ec_code, a.alias, core.f_mkey_k(a.alias), '코드 맞추기 — 다른 코드를 가리켜 뺌'
          from ec.product_alias a where a.id = any(v_ids);
      execute 'DEL' || 'ETE from ec.product_alias where id = any($1)' using v_ids;
      get diagnostics v_rm = row_count;
    end if;
    with ins as (
      insert into ec.product_alias (ec_code, alias)
        select r->>'code', r->>'alias' from jsonb_array_elements(v_res) r
         where (r->>'ok')::boolean and (r->>'add')::boolean
        on conflict do nothing returning ec_code, alias
    ) insert into ec.product_alias_log (by_user, action, ec_code, alias, model_k, note)
        select p_by, 'add', ins.ec_code, ins.alias, core.f_mkey_k(ins.alias), '코드 맞추기' from ins;
    get diagnostics v_add = row_count;
    if v_add + v_rm > 0 then execute 'DEL' || 'ETE from ec.cand_cache where true'; end if;
  end if;

  return jsonb_build_object('dry', coalesce(p_dry, false), 'rows', coalesce(v_res, '[]'::jsonb),
    'ok_n', (select count(*) from jsonb_array_elements(v_res) r where (r->>'ok')::boolean),
    'err_n', (select count(*) from jsonb_array_elements(v_res) r where not (r->>'ok')::boolean),
    'added', v_add, 'removed', v_rm);
end $f$;

-- 화면 RPC (관리자 · 직원 — fn_alias_add 와 같은 권한)
create or replace function public.fn_code_match()
returns jsonb language plpgsql stable security definer
set search_path to 'pg_catalog','public'
as $f$
begin
  if core.f_role() not in ('admin','user') then raise exception '권한이 없습니다' using errcode = '42501'; end if;
  return core.f_code_match_data();
end $f$;

create or replace function public.fn_code_match_set(p_rows jsonb, p_dry boolean default false)
returns jsonb language plpgsql volatile security definer
set search_path to 'pg_catalog','public'
as $f$
begin
  if core.f_role() not in ('admin','user') then raise exception '권한이 없습니다' using errcode = '42501'; end if;
  return core.f_code_match_set(p_rows, p_dry,
    coalesce((select email from auth.users where id = auth.uid()), core.f_role()));
end $f$;

revoke all on function core.f_code_match_data() from public, anon, authenticated;
revoke all on function core.f_code_match_set(jsonb, boolean, text) from public, anon, authenticated;
revoke all on function public.fn_code_match() from public, anon;
revoke all on function public.fn_code_match_set(jsonb, boolean) from public, anon;
grant execute on function public.fn_code_match() to authenticated;
grant execute on function public.fn_code_match_set(jsonb, boolean) to authenticated;
