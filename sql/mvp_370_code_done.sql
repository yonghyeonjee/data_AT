-- mvp_370 코드 확인 — 완료 내역 메뉴 · 직접 수정 표시 · 샵링커 모델명 바꿈 등록
--
-- 1) 확인 기록(core.code_match_mark)에 '직접 수정' 표시
--      edited = 담당자가 화면이 권한 코드와 다른 코드를 넣었거나, 이미 이어진 코드를 바꿨거나, 낱개 코드를 직접 등록
--      sug    = 그때 화면이 권한 코드 (없으면 빈 값)
-- 2) 샵링커 모델명 바꿈 등록(core.sl_model_rename) — 담당자가 바꿀 모델명을 적어 두면
--      샵링커로 보낼 목록 · 완료 내역에서 상품코드별로 내려받아 샵링커에 붙임.
--      바꾼 이름으로 들어올 주문도 같은 코드로 이어지게, 등록할 때 지금 연결(코드 하나 · 낱개 여러 개 · 확인 기록)을 새 이름에도 넣어 둠
-- 3) 완료 내역(core.f_code_done) — 담당자가 확인한 모델을 모아 이카운트 · 샵링커로 보낼 값과 함께

alter table core.code_match_mark add column if not exists edited boolean not null default false;
alter table core.code_match_mark add column if not exists sug text;

-- 지난 기록: 그 코드를 넣으면서 같은 저장에서 다른 코드를 가리키던 연결을 뺀 모델 = 직접 수정 ('코드 되돌림'으로 되돌린 줄은 뺌)
--   지난 확인은 권한 코드를 그대로 눌렀는지 직접 넣었는지 기록이 없어 이것만 표시 · 앞으로 저장하는 것부터 정확
update core.code_match_mark m set edited = true
 where not m.edited and m.code is not null and coalesce(m.by_user, '') <> '코드 되돌림'
   and exists (select 1 from ec.product_alias_log a
                 join ec.product_alias_log dl on dl.at = a.at and dl.by_user = a.by_user and dl.action = 'del'
                where a.action = 'add' and a.model_k = m.k and a.ec_code = m.code and a.by_user <> '코드 되돌림');

create table if not exists core.sl_model_rename (
  k         text primary key,          -- 지금 샵링커 모델 키
  model     text not null,             -- 지금 샵링커 모델명
  new_model text not null,             -- 바꿀 모델명 (샵링커에 붙일 값)
  by_user   text,
  at        timestamptz not null default now()
);
create table if not exists core.sl_model_rename_log (
  id        bigint generated always as identity primary key,
  k         text not null,
  model     text,
  new_model text,                      -- 빈 값 = 바꿈 등록을 지움
  by_user   text,
  at        timestamptz not null default now()
);
alter table core.sl_model_rename enable row level security;
alter table core.sl_model_rename_log enable row level security;
revoke all on core.sl_model_rename, core.sl_model_rename_log from public, anon, authenticated;

-- 코드 하나 저장 — 확인 기록에 직접 수정 · 권한 코드도 남김 (나머지는 mvp_369 그대로)
create or replace function public.fn_store_code_match_set(p_code text, p_rows jsonb, p_dry boolean)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public' as $function$
declare v_me text := core.f_staff(p_code); v_res jsonb;
begin
  if v_me is null then raise exception '상담센터에 로그인해야 저장할 수 있습니다' using errcode = '42501'; end if;
  v_res := core.f_code_match_set(p_rows, p_dry, v_me);
  if not coalesce(p_dry, false) then
    insert into core.code_match_mark as m (k, model, view, code, by_user, at, edited, sug)
    select core.f_mkey_k(r->>'model'), r->>'model',
           nullif(p_rows->((r->>'ord')::int - 1)->>'view', ''), r->>'code', v_me, now(),
           coalesce(p_rows->((r->>'ord')::int - 1)->>'ed', '') = 'true',
           nullif(upper(btrim(coalesce(p_rows->((r->>'ord')::int - 1)->>'sug', ''))), '')
      from jsonb_array_elements(v_res->'rows') r
     where (r->>'ok')::boolean and core.f_mkey_k(r->>'model') <> ''
    on conflict (k) do update set model = excluded.model, code = excluded.code, by_user = excluded.by_user, at = now(),
      view = coalesce(m.view, excluded.view),
      edited = case when m.code is not null and m.code <> excluded.code then true else (m.edited or excluded.edited) end,
      sug = coalesce(excluded.sug, m.sug),
      rc_done_by = case when m.rc then excluded.by_user else m.rc_done_by end,
      rc_done_at = case when m.rc then now() else m.rc_done_at end;
    with ok as (
      select distinct on (core.f_mkey_k(r->>'model')) core.f_mkey_k(r->>'model') k, btrim(r->>'model') model
        from jsonb_array_elements(v_res->'rows') r
       where (r->>'ok')::boolean and core.f_mkey_k(r->>'model') <> ''
       order by core.f_mkey_k(r->>'model')
    ), u as (
      insert into core.code_match_pkg as p (k, model, codes, by_user, at)
      select ok.k, ok.model, '{}', v_me, now() from ok where core.f_pkg_parts(ok.model) is not null
      on conflict (k) do update set model = excluded.model, codes = '{}', by_user = excluded.by_user, at = now()
      returning p.k, p.model
    )
    insert into core.code_match_pkg_log (k, model, codes, by_user) select u.k, u.model, '{}', v_me from u;
  end if;
  return v_res;
end $function$;

-- 낱개 코드 여러 개 저장 — 저절로 뽑힌 낱개 코드를 그대로 확인한 것만 빼고 직접 수정으로 남김
create or replace function public.fn_store_code_pkg_set(p_code text, p_model text, p_codes jsonb, p_view text default null)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public' as $function$
declare v_me text := core.f_staff(p_code); v_m text := btrim(coalesce(p_model, '')); v_k text; v_codes text[]; v_n int; v_bad text;
        v_old jsonb; v_ed boolean := true;
begin
  if v_me is null then raise exception '상담센터에 로그인해야 저장할 수 있습니다' using errcode = '42501'; end if;
  v_k := core.f_mkey_k(v_m);
  if coalesce(v_k, '') = '' then raise exception '모델번호가 필요합니다'; end if;
  if jsonb_typeof(coalesce(p_codes, 'null'::jsonb)) <> 'array' then raise exception '낱개 품목코드가 필요합니다'; end if;
  select array_agg(q.c order by q.o) into v_codes
    from (select upper(btrim(t.x)) c, t.o from jsonb_array_elements_text(p_codes) with ordinality t(x, o)) q
   where q.c <> '';
  v_n := coalesce(array_length(v_codes, 1), 0);
  if v_n < 2 then raise exception '낱개 품목코드는 2개 이상 · 하나면 코드 하나로 저장'; end if;
  if v_n > 12 then raise exception '낱개 품목코드는 12개까지'; end if;
  if v_n <> (select count(distinct c) from unnest(v_codes) c) then raise exception '같은 품목코드가 두 번 들어 있습니다'; end if;
  select string_agg(c, ', ') into v_bad from unnest(v_codes) c
   where not exists (select 1 from inv.item i where i.code = c and i.active);
  if v_bad is not null then raise exception '이카운트 품목에 없는 코드입니다 (쓰지 않는 품목 포함): %', v_bad; end if;

  -- 지금 저절로 뽑힌 낱개 코드와 같으면 '그대로 확인'
  v_old := core.f_pkg_parts(v_m);
  if v_old is not null and coalesce(v_old->0->>'man', '') <> 'true'
     and (select array_agg(x->>'code' order by o) from jsonb_array_elements(v_old) with ordinality t(x, o)) = v_codes then
    v_ed := false;
  end if;

  insert into core.code_match_pkg as p (k, model, codes, by_user, at) values (v_k, v_m, v_codes, v_me, now())
  on conflict (k) do update set model = excluded.model, codes = excluded.codes, by_user = excluded.by_user, at = now();
  insert into core.code_match_pkg_log (k, model, codes, by_user) values (v_k, v_m, v_codes, v_me);
  insert into core.code_match_mark as m (k, model, view, code, by_user, at, edited)
  values (v_k, v_m, nullif(p_view, ''), array_to_string(v_codes, '+'), v_me, now(), v_ed)
  on conflict (k) do update set model = excluded.model, code = excluded.code, by_user = excluded.by_user, at = now(),
    view = coalesce(m.view, excluded.view),
    edited = case when m.code is not null and m.code <> excluded.code then true else (m.edited or excluded.edited) end,
    rc_done_by = case when m.rc then excluded.by_user else m.rc_done_by end,
    rc_done_at = case when m.rc then now() else m.rc_done_at end;
  return jsonb_build_object('k', v_k, 'parts', core.f_pkg_parts(v_m));
end $function$;

-- 샵링커 모델명 바꿈 등록 · 지움 (p_new 빈 값 또는 지금 이름과 같으면 지움)
create or replace function public.fn_store_code_rename_set(p_code text, p_model text, p_new text)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public' as $function$
declare v_me text := core.f_staff(p_code); v_m text := btrim(coalesce(p_model, ''));
        v_new text := btrim(regexp_replace(coalesce(p_new, ''), '\s+', ' ', 'g'));
        v_k text; v_nk text; v_pp jsonb; v_codes text[]; v_code text; v_carry text := null;
begin
  if v_me is null then raise exception '상담센터에 로그인해야 저장할 수 있습니다' using errcode = '42501'; end if;
  v_k := core.f_mkey_k(v_m);
  if coalesce(v_k, '') = '' then raise exception '모델번호가 필요합니다'; end if;

  if v_new = '' or v_new = v_m then
    execute 'DEL' || 'ETE from core.sl_model_rename where k = $1' using v_k;
    insert into core.sl_model_rename_log (k, model, new_model, by_user) values (v_k, v_m, null, v_me);
    return jsonb_build_object('k', v_k, 'new', null);
  end if;
  if length(v_new) > 30 then raise exception '샵링커 모델명은 30자까지 (지금 %자)', length(v_new); end if;
  if v_new ~* '<\s*/?\s*script' then raise exception 'script 글자가 든 모델명은 샵링커가 거부합니다'; end if;
  v_nk := core.f_mkey_k(v_new);
  if coalesce(v_nk, '') = '' then raise exception '바꿀 모델명에 글자 · 숫자가 필요합니다'; end if;
  if v_nk <> v_k and exists (select 1 from core.sl_product_model s where core.f_mkey_k(s.model_norm) = v_nk) then
    raise exception '이미 다른 샵링커 상품이 쓰는 모델명입니다: %', v_new;
  end if;

  insert into core.sl_model_rename as t (k, model, new_model, by_user, at) values (v_k, v_m, v_new, v_me, now())
  on conflict (k) do update set model = excluded.model, new_model = excluded.new_model, by_user = excluded.by_user, at = now();
  insert into core.sl_model_rename_log (k, model, new_model, by_user) values (v_k, v_m, v_new, v_me);

  -- 바꾼 이름으로 들어올 주문도 같은 코드로 — 지금 연결을 새 이름에 넣어 둠
  if v_nk <> v_k then
    v_pp := core.f_pkg_parts(v_m);
    if v_pp is not null and not exists (select 1 from jsonb_array_elements(v_pp) x where coalesce(x->>'code', '') = '') then
      select array_agg(x->>'code' order by o) into v_codes from jsonb_array_elements(v_pp) with ordinality t(x, o);
      insert into core.code_match_pkg as p (k, model, codes, by_user, at) values (v_nk, v_new, v_codes, v_me, now())
      on conflict (k) do update set model = excluded.model, codes = excluded.codes, by_user = excluded.by_user, at = now();
      insert into core.code_match_pkg_log (k, model, codes, by_user) values (v_nk, v_new, v_codes, v_me);
      v_carry := array_to_string(v_codes, '+');
    else
      select case when count(distinct a.ec_code) = 1 then min(a.ec_code) end into v_code from ec.product_alias a where a.alias_key = v_k;
      if v_code is null then
        select m.code into v_code from core.code_match_mark m where m.k = v_k and m.code is not null and m.code !~ '\+';
      end if;
      if v_code is not null and exists (select 1 from inv.item i where i.code = v_code and i.active) then
        perform core.f_code_match_set(jsonb_build_array(jsonb_build_object('model', v_new, 'code', v_code)), false, v_me);
        if exists (select 1 from core.code_match_pkg p where p.k = v_k and coalesce(array_length(p.codes, 1), 0) = 0)
           or core.f_pkg_parts(v_new) is not null then      -- 코드 하나로 저장한 모델 · 새 이름도 나누지 않음
          insert into core.code_match_pkg as p (k, model, codes, by_user, at) values (v_nk, v_new, '{}', v_me, now())
          on conflict (k) do update set model = excluded.model, codes = '{}', by_user = excluded.by_user, at = now();
        end if;
        v_carry := v_code;
      end if;
    end if;
    if v_carry is not null then
      insert into core.code_match_mark as m (k, model, view, code, by_user, at, edited, sug)
      select v_nk, v_new, o.view, v_carry, coalesce(o.by_user, v_me), coalesce(o.at, now()), coalesce(o.edited, false), o.sug
        from (select 1) one left join core.code_match_mark o on o.k = v_k
      on conflict (k) do update set model = excluded.model, code = excluded.code, by_user = excluded.by_user, at = excluded.at,
        edited = excluded.edited;
    end if;
  end if;
  return jsonb_build_object('k', v_k, 'new', v_new, 'carry', v_carry);
end $function$;
revoke all on function public.fn_store_code_rename_set(text, text, text) from public;
grant execute on function public.fn_store_code_rename_set(text, text, text) to anon, authenticated;

-- 완료 내역 — 담당자가 확인한 모델(확인 기록에 코드가 있는 것) · 이카운트 · 샵링커로 보낼 값
create or replace function core.f_code_done()
returns jsonb language sql stable set search_path to 'pg_catalog', 'public' as $function$
with m as materialized (
  select * from core.code_match_mark where code is not null
), s as materialized (
  select sp.product_code pc, sp.model_no raw, sp.model_norm mn, core.f_mkey_k(sp.model_norm) k
    from core.sl_product_model sp where sp.model_norm is not null
), ms as materialized (select s.* from s join m using (k)),
pc as (select k, jsonb_agg(jsonb_build_object('pc', pc, 'raw', raw, 'mn', mn) order by pc) pcs from ms group by k),
o as (
  select ms.k, count(*)::int no, (count(*) filter (where o.goods_kind = '소모품'))::int sp,
         (array_agg(o.product_name_raw order by o.order_at desc nulls last))[1] nm,
         to_char(max(o.order_at) at time zone 'Asia/Seoul', 'YYYY-MM-DD') last
    from ms join core.orders o on o.product_code = ms.pc
   where o.source = 'shoplinker' and not core.f_is_addon(o.product_name_raw) group by ms.k
), cn as (      -- 한 품목코드를 확인한 모델 수 (여럿이면 이카운트 규격에 넣을 모델명을 못 정함)
  select code, count(*) n from m where code !~ '\+' group by code
), r as (
  select m.*, pc.pcs, o.no, o.sp, o.nm, o.last, rn.new_model, rn.by_user rn_by, rn.at rn_at,
         string_to_array(m.code, '+') ca,
         case when m.code ~ '\+'
              then coalesce((select p.codes = string_to_array(m.code, '+') from core.code_match_pkg p where p.k = m.k), false)
              else exists (select 1 from ec.product_alias a where a.alias_key = m.k and a.ec_code = m.code) end live
    from m left join pc using (k) left join o using (k) left join core.sl_model_rename rn on rn.k = m.k
)
select coalesce(jsonb_agg(jsonb_build_object(
    'k', r.k, 'm', r.model, 'nm', r.nm, 'no', coalesce(r.no, 0), 'sp', coalesce(r.sp, 0), 'last', r.last,
    'code', r.code, 'multi', (r.code ~ '\+'), 'live', r.live,
    'cs', (select jsonb_agg(jsonb_build_object('c', c.code, 'n', i.name, 'md', i.model, 'spec', i.spec, 'off', not coalesce(i.active, false),
                    'mdiff', (r.code !~ '\+' and core.f_mkey_k(coalesce(nullif(i.model, ''), i.name)) <> r.k),
                    'st', case when r.code ~ '\+' then 'part'
                               when (select cn.n from cn where cn.code = c.code) > 1 then 'multi'
                               when coalesce(btrim(i.spec), '') = '' then 'fill'
                               when upper(btrim(i.spec)) = upper(coalesce(r.new_model, r.model)) then 'same'
                               else 'diff' end) order by c.o)
             from unnest(r.ca) with ordinality c(code, o) left join inv.item i on i.code = c.code),
    'by', r.by_user, 'at', to_char(r.at at time zone 'Asia/Seoul', 'YYYY-MM-DD HH24:MI'),
    'ed', r.edited, 'sug', r.sug, 'view', r.view,
    'rc', case when not coalesce(r.rc, false) then 0 when r.rc_done_at is null then 1 else 2 end,
    'pcs', coalesce(r.pcs, '[]'::jsonb),
    'ren', r.new_model, 'ren_by', r.rn_by, 'ren_at', to_char(r.rn_at at time zone 'Asia/Seoul', 'MM-DD HH24:MI'))
  order by r.at desc, r.k), '[]'::jsonb)
from r;
$function$;
revoke all on function core.f_code_done() from public, anon, authenticated;

create or replace function public.fn_store_code_done(p_code text default null)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public' as $function$
declare v_me text := core.f_staff(p_code);
begin
  if v_me is null then raise exception '상담센터에 로그인해야 볼 수 있습니다' using errcode = '42501'; end if;
  return jsonb_build_object('me', v_me, 'at', now(), 'rows', core.f_code_done());
end $function$;
revoke all on function public.fn_store_code_done(text) from public;
grant execute on function public.fn_store_code_done(text) to anon, authenticated;

-- 샵링커로 보낼 목록 — 담당자가 등록한 바꿀 모델명이 먼저 (st 'ren')
create or replace function core.f_code_push_sl()
returns jsonb language sql stable set search_path to 'pg_catalog', 'public' as $function$
  with s as (
    select product_code pc, model_no raw, model_norm mn, core.f_mkey_k(model_norm) k from core.sl_product_model
  ), o as (
    select product_code pc, count(*) no, max(product_name_raw) nm, to_char(max(order_at) at time zone 'Asia/Seoul', 'YYYY-MM-DD') last
      from core.orders where source = 'shoplinker' and product_code is not null group by product_code
  ), a as (
    select alias_key k, array_agg(distinct ec_code order by ec_code) ecs from ec.product_alias group by alias_key
  ), j as (
    select s.*, coalesce(o.no, 0) no, o.nm, o.last, a.ecs, rn.new_model
      from s left join o using (pc) left join a using (k) left join core.sl_model_rename rn on rn.k = s.k
  ), r as (
    select j.*, i.code ec, coalesce(nullif(i.model, ''), i.name) em, i.name en,
           case when j.mn is null then 'none'
                when j.new_model is not null and j.raw <> j.new_model then 'ren'
                when cardinality(j.ecs) > 1 then 'ec2'
                when j.raw <> j.mn then 'fix'
                when i.code is not null and core.f_mkey_k(coalesce(nullif(i.model, ''), i.name)) <> j.k then 'diff' end st
      from j left join inv.item i on cardinality(j.ecs) = 1 and i.code = j.ecs[1]
  )
  select jsonb_build_object(
    'at', (select max(updated_at) from core.sl_product_model),
    'rows', coalesce(jsonb_agg(jsonb_build_object(
        'pc', pc, 'raw', raw, 'want', case when st = 'ren' then new_model when st = 'fix' then mn end, 'nm', nm, 'no', no, 'last', last,
        'ec', ec, 'em', em, 'en', en, 'ecs', case when st = 'ec2' then ecs end, 'st', st)
      order by no desc, pc), '[]'::jsonb))
  from r where st is not null;
$function$;
