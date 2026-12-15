-- mvp_369 코드 확인 화면에서 한 모델에 낱개 품목코드 여러 개 등록
--
-- 지금까지 낱개 나눔(mvp_367)은 모델명 모양(… 4색 패키지 · A/B/C)에서 저절로 뽑은 것만 됐다.
-- 담당자가 코드 확인 화면에서 한 샵링커 모델에 이카운트 낱개 코드 2개 이상을 직접 등록하면
-- 그 모델의 주문은 등록한 코드대로 낱개 줄로 나뉜다 (금액은 주문 금액을 줄 수로 나눔).
--   codes 2개 이상 = 담당자가 등록한 낱개 코드 · 저절로 뽑은 것보다 먼저
--   codes 빈 값    = 담당자가 코드 하나로 저장 · 저절로 나누지 않음

create table if not exists core.code_match_pkg (
  k       text primary key,
  model   text not null,
  codes   text[] not null default '{}',
  by_user text,
  at      timestamptz not null default now()
);
create table if not exists core.code_match_pkg_log (
  id      bigint generated always as identity primary key,
  k       text not null,
  model   text,
  codes   text[],
  by_user text,
  at      timestamptz not null default now()
);
alter table core.code_match_pkg enable row level security;
alter table core.code_match_pkg_log enable row level security;
revoke all on core.code_match_pkg, core.code_match_pkg_log from public, anon, authenticated;

-- 낱개 구성 — 담당자 등록이 있으면 그것, 없으면 모델명에서 뽑기 (뒤쪽은 mvp_367 그대로)
create or replace function core.f_pkg_parts(p_model text)
returns jsonb language plpgsql stable set search_path to 'pg_catalog', 'public' as $function$
declare v_m text := btrim(coalesce(p_model, '')); v_k text; v_c0 text; v_out jsonb; v_man core.code_match_pkg;
begin
  if v_m = '' then return null; end if;
  select * into v_man from core.code_match_pkg m where m.k = core.f_mkey_k(v_m);
  if found then
    if coalesce(array_length(v_man.codes, 1), 0) < 2 then return null; end if;      -- 코드 하나로 저장한 모델
    return (select jsonb_agg(jsonb_build_object(
                'part', nullif(regexp_replace(coalesce(i.model, ''), '/TND$', '', 'i'), ''), 'mult', 1,
                'code', c.code, 'name', i.name, 'man', true, 'by', v_man.by_user,
                'at', to_char(v_man.at at time zone 'Asia/Seoul', 'MM-DD HH24:MI')) order by c.o)
              from unnest(v_man.codes) with ordinality c(code, o) left join inv.item i on i.code = c.code);
  end if;
  if (select count(distinct part) from core.f_model_parts(v_m)) < 2 then return null; end if;
  v_k := upper(regexp_replace(v_m, '[^A-Za-z0-9가-힣]', '', 'g'));
  v_c0 := core.f_ec_cands_cached(null, v_m, null)->0->>'code';
  if v_c0 is not null and core.f_is_pkg_item(v_c0) then return null; end if;
  if exists (select 1 from ec.product_alias a where a.alias_key = v_k and core.f_is_pkg_item(a.ec_code)) then return null; end if;
  if exists (select 1 from inv.item i
              where i.active and not coalesce(i.excluded, false)
                and (i.name ~* '(패키지|세트|\(SET\)|1\+1)' or exists (select 1 from inv.item_set s where s.set_code = i.code))
                and (upper(regexp_replace(coalesce(i.model, ''), '[^A-Za-z0-9가-힣]', '', 'g')) = v_k
                  or upper(regexp_replace(coalesce(i.name, ''),  '[^A-Za-z0-9가-힣]', '', 'g')) = v_k)) then return null; end if;
  select jsonb_agg(jsonb_build_object('part', p.part, 'mult', p.mult, 'code', c.code, 'name', i.name) order by p.lo)
    into v_out
    from core.f_model_parts(v_m) p
    cross join lateral (select coalesce(
        (select it.code from inv.item it
          where it.active and not coalesce(it.excluded, false) and it.model ilike p.part || '%'
            and core.f_mkey_k(it.model) = core.f_mkey_k(p.part) and not core.f_is_pkg_item(it.code)
          order by (exists (select 1 from ec.product_alias a where a.ec_code = it.code
                             and a.alias_key = upper(regexp_replace(p.part, '[^A-Za-z0-9가-힣]', '', 'g')))) desc, it.code limit 1),
        (select e.x->>'code' from jsonb_array_elements(core.f_ec_cands_cached(null, p.part, null)) with ordinality e(x, o)
          where not core.f_is_pkg_item(e.x->>'code') order by e.o limit 1),
        (select a.ec_code from ec.product_alias a
          where a.alias_key = upper(regexp_replace(p.part, '[^A-Za-z0-9가-힣]', '', 'g')) and not core.f_is_pkg_item(a.ec_code) order by a.ec_code limit 1)) code) c
    left join inv.item i on i.code = c.code;
  return v_out;
end $function$;

-- 담당자가 등록한 낱개는 그 모델의 첫 후보 코드와 상관없이 나눔
do $do$
declare d text := pg_get_functiondef('core.f_sl_split(text,text,text,text)'::regprocedure);
  f text := 'if p_code0 is not null and not exists (select 1 from jsonb_array_elements(v_pp) e where e->>''code'' = p_code0) then return null; end if;';
  t text := 'if coalesce(v_pp->0->>''man'', '''') <> ''true'' and p_code0 is not null and not exists (select 1 from jsonb_array_elements(v_pp) e where e->>''code'' = p_code0) then return null; end if;';
begin
  if position(t in d) > 0 then return; end if;
  if (length(d) - length(replace(d, f, ''))) <> length(f) then raise exception '바꿀 곳을 못 찾음 (f_sl_split)'; end if;
  execute replace(d, f, t);
end $do$;

-- 코드 확인 화면 — 낱개로 나뉘는 모델 (저절로 뽑은 것 + 담당자 등록)
create or replace function public.fn_store_code_pkg(p_code text default null)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public' as $function$
declare v_me text := core.f_staff(p_code);
begin
  if v_me is null then raise exception '상담센터에 로그인해야 볼 수 있습니다' using errcode = '42501'; end if;
  return (select coalesce(jsonb_object_agg(q.k, q.pp), '{}'::jsonb)
            from (select m.k, core.f_pkg_parts(m.model) pp
                    from (select core.f_mkey_k(model_norm) k, min(model_norm) model from core.sl_product_model
                           where model_norm is not null and (model_norm ~ '패키지$' or model_norm ~ '/')
                             and core.f_mkey_k(model_norm) not in (select k from core.code_match_pkg)
                           group by 1
                          union all
                          select k, model from core.code_match_pkg where coalesce(array_length(codes, 1), 0) >= 2) m) q
           where q.pp is not null);
end $function$;

-- 낱개 코드 여러 개 등록
create or replace function public.fn_store_code_pkg_set(p_code text, p_model text, p_codes jsonb, p_view text default null)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public' as $function$
declare v_me text := core.f_staff(p_code); v_m text := btrim(coalesce(p_model, '')); v_k text; v_codes text[]; v_n int; v_bad text;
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

  insert into core.code_match_pkg as p (k, model, codes, by_user, at) values (v_k, v_m, v_codes, v_me, now())
  on conflict (k) do update set model = excluded.model, codes = excluded.codes, by_user = excluded.by_user, at = now();
  insert into core.code_match_pkg_log (k, model, codes, by_user) values (v_k, v_m, v_codes, v_me);
  insert into core.code_match_mark as m (k, model, view, code, by_user, at)
  values (v_k, v_m, nullif(p_view, ''), array_to_string(v_codes, '+'), v_me, now())
  on conflict (k) do update set model = excluded.model, code = excluded.code, by_user = excluded.by_user, at = now(),
    view = coalesce(m.view, excluded.view),
    rc_done_by = case when m.rc then excluded.by_user else m.rc_done_by end,
    rc_done_at = case when m.rc then now() else m.rc_done_at end;
  return jsonb_build_object('k', v_k, 'parts', core.f_pkg_parts(v_m));
end $function$;
revoke all on function public.fn_store_code_pkg_set(text, text, jsonb, text) from public;
grant execute on function public.fn_store_code_pkg_set(text, text, jsonb, text) to anon, authenticated;

-- 코드 하나로 저장하면 그 모델은 낱개로 나누지 않음 (담당자 등록 · 저절로 뽑은 것 모두)
create or replace function public.fn_store_code_match_set(p_code text, p_rows jsonb, p_dry boolean)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public' as $function$
declare v_me text := core.f_staff(p_code); v_res jsonb;
begin
  if v_me is null then raise exception '상담센터에 로그인해야 저장할 수 있습니다' using errcode = '42501'; end if;
  v_res := core.f_code_match_set(p_rows, p_dry, v_me);
  if not coalesce(p_dry, false) then
    insert into core.code_match_mark as m (k, model, view, code, by_user, at)
    select core.f_mkey_k(r->>'model'), r->>'model',
           nullif(p_rows->((r->>'ord')::int - 1)->>'view', ''), r->>'code', v_me, now()
      from jsonb_array_elements(v_res->'rows') r
     where (r->>'ok')::boolean and core.f_mkey_k(r->>'model') <> ''
    on conflict (k) do update set model = excluded.model, code = excluded.code, by_user = excluded.by_user, at = now(),
      view = coalesce(m.view, excluded.view),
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
