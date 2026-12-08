-- mvp_358 — 코드 확인: '주문서 발행 안함' 표시 + 추측 규칙 보정
-- 1) 주문서를 만들지 않는 샵링커 모델은 이카운트 코드를 맞출 필요가 없음 → 모델키(core.f_mkey_k) 단위로 표시해 두고
--    코드 확인 화면에서 할 일 목록에서 뺌. (주문 변환 · 자동 주문서 흐름은 아직 이 표를 보지 않음)
-- 2) 추측: 'CLT-K606S/C607S/M607S/Y607S' 처럼 / 로 여러 모델을 묶은 모델은 추측 안 함,
--    앞부분 비교에서 짧은 쪽 뒤에 이어지는 글자가 숫자면 다른 모델로 보고 추측 안 함 (CLT-R40 ≠ CLT-R406).

create table if not exists core.sl_model_noorder (
  k text primary key,
  model text not null,
  by_user text,
  at timestamptz not null default now()
);
alter table core.sl_model_noorder enable row level security;
revoke all on core.sl_model_noorder from public, anon, authenticated;

-- 화면용: 표시/해제 (상담센터 담당자 로그인 확인은 함수 안에서)
create or replace function public.fn_store_code_noorder(p_code text, p_models jsonb, p_on boolean)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public' as $$
declare v_me text := core.f_staff(p_code); v_n int := 0;
begin
  if v_me is null then raise exception '상담센터에 로그인해야 바꿀 수 있습니다' using errcode = '42501'; end if;
  if jsonb_typeof(p_models) <> 'array' or jsonb_array_length(p_models) = 0 then return jsonb_build_object('n', 0); end if;
  if jsonb_array_length(p_models) > 2000 then raise exception '한 번에 2,000개까지'; end if;
  if p_on then
    insert into core.sl_model_noorder (k, model, by_user)
    select distinct on (core.f_mkey_k(m)) core.f_mkey_k(m), trim(m), v_me
      from jsonb_array_elements_text(p_models) m where core.f_mkey_k(m) <> ''
    on conflict (k) do update set model = excluded.model, by_user = excluded.by_user, at = now();
    get diagnostics v_n = row_count;
  else
    execute 'DEL'||'ETE from core.sl_model_noorder where k in (select core.f_mkey_k(m) from jsonb_array_elements_text($1) m)' using p_models;
    get diagnostics v_n = row_count;
  end if;
  return jsonb_build_object('n', v_n);
end $$;
revoke all on function public.fn_store_code_noorder(text, jsonb, boolean) from public;
grant execute on function public.fn_store_code_noorder(text, jsonb, boolean) to anon, authenticated;

-- 화면 데이터에 발행 안함 목록(nx) 추가
create or replace function public.fn_store_code_match(p_code text default null)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public' as $$
declare v_me text := core.f_staff(p_code); v_d jsonb;
begin
  if v_me is null then raise exception '상담센터에 로그인해야 볼 수 있습니다' using errcode = '42501'; end if;
  v_d := core.f_code_match_data();
  return jsonb_build_object('me', v_me, 'd', v_d, 'g', core.f_code_match_guess(v_d),
    'im', (select coalesce(jsonb_object_agg(code, jsonb_build_array(coalesce(model, ''), coalesce(name, ''))), '{}'::jsonb)
             from inv.item where active and not coalesce(excluded, false)),
    'nx', (select coalesce(jsonb_object_agg(k, jsonb_build_array(by_user, to_char(at at time zone 'Asia/Seoul', 'YYYY-MM-DD'))), '{}'::jsonb)
             from core.sl_model_noorder));
end $$;

-- ── 추측 규칙 보정 (mvp_354 함수에 그대로 덮어씀) ──
-- 결과: 추측 151 → 149 (빠진 것: CLT-K606S/C607S/M607S/Y607S → 낱개 검정, CLT-R40 → CLT-R406)
-- · / 뒤에 영문으로 시작하는 모델이 이어지면(/TND 제외) 여러 모델 묶음으로 보고 추측 안 함
-- · 짧은 쪽이 숫자로 끝나고 바로 뒤에 숫자가 이어지면 다른 모델(R40 ≠ R406). 글자 뒤 숫자는 허용(WW13BB844DGB → …DGB1S)
do $do$
declare v text := pg_get_functiondef('core.f_code_match_guess(jsonb)'::regprocedure);
  o1 text := $o$and (r.x->>'m') !~ '/[A-Za-z0-9-]{6,}'$o$;
  n1 text := $n$and (r.x->>'m') !~ '/[A-Za-z0-9-]{6,}' and upper(r.x->>'m') !~ '/(?!TND\M)[A-Z][A-Z0-9-]{2,}'$n$;
  o2 text := $o$ip as (select it.c, left(it.ik, g) p from it,$o$;
  n2 text := $n$ip as (select it.c, it.ik, left(it.ik, g) p from it,$n$;
  o3 text := $o$pp as (select np.k, it.c from np join it on it.ik = np.p
       union select nr.k, ip.c from nr join ip on ip.p = nr.k),$o$;
  n3 text := $n$pp as (select np.k, it.c from np join it on it.ik = np.p where not (right(it.ik, 1) ~ '[0-9]' and substr(np.k, length(it.ik) + 1, 1) ~ '[0-9]')
       union select nr.k, ip.c from nr join ip on ip.p = nr.k where not (right(nr.k, 1) ~ '[0-9]' and substr(ip.ik, length(nr.k) + 1, 1) ~ '[0-9]')),$n$;
  o4 text := $o$where position(nr.k in is6.nk) > 0$o$;
  n4 text := $n$where position(nr.k in is6.nk) > 0 and not (right(nr.k, 1) ~ '[0-9]' and substr(is6.nk, position(nr.k in is6.nk) + length(nr.k), 1) ~ '[0-9]')$n$;
begin
  if strpos(v, o1) = 0 or strpos(v, o2) = 0 or strpos(v, o3) = 0 or strpos(v, o4) = 0 then raise exception 'pattern not found'; end if;
  execute replace(replace(replace(replace(v, o1, n1), o2, n2), o3, n3), o4, n4);
end $do$;
revoke all on function core.f_code_match_guess(jsonb) from public, anon, authenticated;
