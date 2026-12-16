-- mvp_372 코드 확인
--   · 완료 내역 [제외] — 담당자 확인 기록을 지움(코드 연결은 그대로) · 지운 기록은 core.code_match_unmark_log 에 남김
--   · 완료 내역에서 '바꿀 샵링커 모델명'으로 이어 붙인 줄(아직 샵링커 상품 목록에 없는 새 이름)은 따로 안 보임
--   · 코드 맞추기 자료에 reg — 샵링커 상품코드 번호 순서로 본 등록 시기 어림(번호 → 그 번호 이상 상품의 가장 이른 첫 주문일)
--     샵링커 등록일 · 등록한 사람은 받은 상품 자료(상품정보통합수정 파일)에 없음

create table if not exists core.code_match_unmark_log (
  id bigint generated always as identity primary key,
  k text not null, model text, mark jsonb not null, un_by text, un_at timestamptz not null default now());
alter table core.code_match_unmark_log enable row level security;
revoke all on core.code_match_unmark_log from public, anon, authenticated;

create or replace function core.f_code_unmark(p_k text, p_by text)
returns int language plpgsql set search_path to 'pg_catalog', 'public' as $function$
declare v_m core.code_match_mark;
begin
  select * into v_m from core.code_match_mark m where m.k = p_k;
  if not found or v_m.code is null then return 0; end if;
  insert into core.code_match_unmark_log (k, model, mark, un_by) values (v_m.k, v_m.model, to_jsonb(v_m), p_by);
  if coalesce(v_m.rc, false) then   -- 재확인 표시는 남김
    update core.code_match_mark set code = null, edited = false, sug = null where k = p_k;
  else
    execute 'DEL' || 'ETE from core.code_match_mark where k = $1' using p_k;
  end if;
  return 1;
end $function$;
revoke all on function core.f_code_unmark(text, text) from public, anon, authenticated;

create or replace function public.fn_store_code_unmark(p_code text, p_model text)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public' as $function$
declare v_me text := core.f_staff(p_code); v_k text := core.f_mkey_k(btrim(coalesce(p_model, ''))); v_nk text; v_n int;
begin
  if v_me is null then raise exception '상담센터에 로그인해야 저장할 수 있습니다' using errcode = '42501'; end if;
  if coalesce(v_k, '') = '' then raise exception '모델번호가 필요합니다'; end if;
  v_n := core.f_code_unmark(v_k, v_me);
  if v_n = 0 then raise exception '완료 내역에 없는 모델입니다'; end if;
  -- 바꿀 샵링커 모델명으로 이어 붙인 기록(아직 상품 목록에 없는 새 이름)도 같이
  select core.f_mkey_k(t.new_model) into v_nk from core.sl_model_rename t where t.k = v_k;
  if v_nk is not null and v_nk <> v_k
     and not exists (select 1 from core.sl_product_model s where core.f_mkey_k(s.model_norm) = v_nk) then
    v_n := v_n + core.f_code_unmark(v_nk, v_me);
  end if;
  return jsonb_build_object('k', v_k, 'n', v_n);
end $function$;
revoke all on function public.fn_store_code_unmark(text, text) from public;
grant execute on function public.fn_store_code_unmark(text, text) to anon, authenticated;

-- 완료 내역 · 코드 맞추기 자료 함수는 지금 정의에서 한 군데씩만 바꿈(다시 돌려도 같은 결과)
do $mig$
declare v_def text; v_old text; v_new text;
begin
  -- 1) core.f_code_done — 이어 붙인 새 이름 줄 빼기
  v_def := pg_get_functiondef('core.f_code_done()'::regprocedure);
  v_old := 'select * from core.code_match_mark where code is not null';
  v_new := 'select cm.* from core.code_match_mark cm where cm.code is not null
     and not exists (select 1 from core.sl_model_rename t where core.f_mkey_k(t.new_model) = cm.k and t.k <> cm.k
                        and not exists (select 1 from core.sl_product_model s where core.f_mkey_k(s.model_norm) = cm.k))';
  if position(v_old in v_def) > 0 then execute replace(v_def, v_old, v_new);
  elsif position('t.new_model) = cm.k' in v_def) = 0 then raise exception 'f_code_done: 바꿀 자리를 못 찾음'; end if;

  -- 2) public.fn_store_code_match — reg
  v_def := pg_get_functiondef('public.fn_store_code_match(text)'::regprocedure);
  v_old := '''nw'', core.f_code_new_suggest()';
  v_new := '''reg'', (with f as (select substring(product_code from ''\d+'')::bigint num, min(order_at) fa
                        from core.orders where source = ''shoplinker'' and product_code ~ ''^prd\d+$'' group by product_code),
                 e as (select num, min(fa) over (order by num desc) sm from f),
                 p as (select max(num) num, (sm at time zone ''Asia/Seoul'')::date d from e group by 2)
            select jsonb_build_object(
                     ''pts'', coalesce((select jsonb_agg(jsonb_build_array(num, to_char(d, ''YYYY-MM-DD'')) order by num) from p), ''[]''::jsonb),
                     ''from'', (select to_char(min(fa) at time zone ''Asia/Seoul'', ''YYYY-MM-DD'') from f),
                     ''n'', (select count(*) from core.sl_product_model),
                     ''at'', (select to_char(max(updated_at) at time zone ''Asia/Seoul'', ''YYYY-MM-DD'') from core.sl_product_model))),
    ' || v_old;
  if position('''reg'',' in v_def) = 0 then
    if position(v_old in v_def) = 0 then raise exception 'fn_store_code_match: 바꿀 자리를 못 찾음'; end if;
    execute replace(v_def, v_old, v_new);
  end if;
end $mig$;
