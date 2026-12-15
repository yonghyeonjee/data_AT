-- mvp_371 코드 맞추기 줄에서 샵링커 모델명을 바로 고침 — 바꾼 이름에 연결 이어 주기를 순서와 상관없게
--
-- mvp_370 은 바꿀 모델명을 등록하는 그 순간의 연결만 새 이름에 넣었다.
-- 모델명을 먼저 바꾸고(예: … 4색 패키지 → … 4색 세트) 나서 낱개 코드를 등록해도 이어지도록
-- 이어 주기를 함수(core.f_sl_rename_carry)로 빼서 코드 저장(코드 하나 · 낱개 여러 개) 때마다 부른다.
-- 코드 맞추기 화면에는 등록된 바꿀 모델명(rn)을 같이 내려 준다.

create or replace function core.f_sl_rename_carry(p_k text, p_by text)
returns text language plpgsql set search_path to 'pg_catalog', 'public' as $function$
declare v_r core.sl_model_rename; v_nk text; v_pp jsonb; v_codes text[]; v_code text; v_carry text := null;
begin
  select * into v_r from core.sl_model_rename t where t.k = p_k;
  if not found then return null; end if;
  v_nk := core.f_mkey_k(v_r.new_model);
  if coalesce(v_nk, '') = '' or v_nk = p_k then return null; end if;

  v_pp := core.f_pkg_parts(v_r.model);
  if v_pp is not null and not exists (select 1 from jsonb_array_elements(v_pp) x where coalesce(x->>'code', '') = '') then
    -- 낱개 여러 개 (담당자 등록 · 저절로 뽑힌 것 모두) → 새 이름에는 등록한 것으로
    select array_agg(x->>'code' order by o) into v_codes from jsonb_array_elements(v_pp) with ordinality t(x, o);
    if not exists (select 1 from core.code_match_pkg p where p.k = v_nk and p.codes = v_codes) then
      insert into core.code_match_pkg as p (k, model, codes, by_user, at) values (v_nk, v_r.new_model, v_codes, p_by, now())
      on conflict (k) do update set model = excluded.model, codes = excluded.codes, by_user = excluded.by_user, at = now();
      insert into core.code_match_pkg_log (k, model, codes, by_user) values (v_nk, v_r.new_model, v_codes, p_by);
    end if;
    v_carry := array_to_string(v_codes, '+');
  else
    select case when count(distinct a.ec_code) = 1 then min(a.ec_code) end into v_code from ec.product_alias a where a.alias_key = p_k;
    if v_code is null then
      select m.code into v_code from core.code_match_mark m where m.k = p_k and m.code is not null and m.code !~ '\+';
    end if;
    if v_code is not null and exists (select 1 from inv.item i where i.code = v_code and i.active) then
      perform core.f_code_match_set(jsonb_build_array(jsonb_build_object('model', v_r.new_model, 'code', v_code)), false, p_by);
      if exists (select 1 from core.code_match_pkg p where p.k = p_k and coalesce(array_length(p.codes, 1), 0) = 0)
         or core.f_pkg_parts(v_r.new_model) is not null then      -- 코드 하나로 저장한 모델 · 새 이름도 나누지 않음
        insert into core.code_match_pkg as p (k, model, codes, by_user, at) values (v_nk, v_r.new_model, '{}', p_by, now())
        on conflict (k) do update set model = excluded.model, codes = '{}', by_user = excluded.by_user, at = now();
      end if;
      v_carry := v_code;
    end if;
  end if;
  if v_carry is not null then
    insert into core.code_match_mark as m (k, model, view, code, by_user, at, edited, sug)
    select v_nk, v_r.new_model, o.view, v_carry, coalesce(o.by_user, p_by), coalesce(o.at, now()), coalesce(o.edited, false), o.sug
      from (select 1) one left join core.code_match_mark o on o.k = p_k
    on conflict (k) do update set model = excluded.model, code = excluded.code, by_user = excluded.by_user, at = excluded.at,
      edited = excluded.edited;
  end if;
  return v_carry;
end $function$;
revoke all on function core.f_sl_rename_carry(text, text) from public, anon, authenticated;

-- 샵링커 모델명 바꿈 등록 · 지움 (이어 주기는 위 함수로)
create or replace function public.fn_store_code_rename_set(p_code text, p_model text, p_new text)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public' as $function$
declare v_me text := core.f_staff(p_code); v_m text := btrim(coalesce(p_model, ''));
        v_new text := btrim(regexp_replace(coalesce(p_new, ''), '\s+', ' ', 'g'));
        v_k text; v_nk text;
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
  return jsonb_build_object('k', v_k, 'new', v_new, 'carry', core.f_sl_rename_carry(v_k, v_me));
end $function$;

-- 코드 하나 저장 — 끝에 바꾼 이름으로 이어 주기 (나머지는 mvp_370 그대로)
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
    perform core.f_sl_rename_carry(t.k, v_me)
       from core.sl_model_rename t
      where t.k in (select core.f_mkey_k(r->>'model') from jsonb_array_elements(v_res->'rows') r where (r->>'ok')::boolean);
  end if;
  return v_res;
end $function$;

-- 낱개 코드 여러 개 저장 — 끝에 바꾼 이름으로 이어 주기 (나머지는 mvp_370 그대로)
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
  perform core.f_sl_rename_carry(v_k, v_me);
  return jsonb_build_object('k', v_k, 'parts', core.f_pkg_parts(v_m));
end $function$;

-- 코드 맞추기 화면 자료 — 등록된 바꿀 샵링커 모델명(rn) 추가
create or replace function public.fn_store_code_match(p_code text default null)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public' as $function$
declare v_me text := core.f_staff(p_code); v_d jsonb;
begin
  if v_me is null then raise exception '상담센터에 로그인해야 볼 수 있습니다' using errcode = '42501'; end if;
  v_d := core.f_code_match_data();
  return jsonb_build_object('me', v_me, 'd', v_d, 'g', core.f_code_match_guess(v_d),
    'im', (select coalesce(jsonb_object_agg(code, jsonb_build_array(coalesce(model, ''), coalesce(name, ''))), '{}'::jsonb)
             from inv.item where active and not coalesce(excluded, false)),
    'nx', (select coalesce(jsonb_object_agg(k, jsonb_build_array(by_user, to_char(at at time zone 'Asia/Seoul', 'YYYY-MM-DD'))), '{}'::jsonb)
             from core.sl_model_noorder),
    'mk', (select coalesce(jsonb_object_agg(k, jsonb_build_array(view, code, by_user,
                     to_char(at at time zone 'Asia/Seoul', 'MM-DD HH24:MI'), rc, rc_note, rc_by,
                     rc_done_by, to_char(rc_done_at at time zone 'Asia/Seoul', 'MM-DD HH24:MI'))), '{}'::jsonb)
             from core.code_match_mark),
    'rn', (select coalesce(jsonb_object_agg(k, jsonb_build_array(new_model, by_user,
                     to_char(at at time zone 'Asia/Seoul', 'MM-DD HH24:MI'))), '{}'::jsonb)
             from core.sl_model_rename),
    'nw', core.f_code_new_suggest());
end $function$;
