-- mvp_424 · 샵링커 모델명 바꿈 등록 저장이 그 모델의 샵링커 상품코드를 함께 돌려줌
-- 코드 맞추기 화면이 저장한 바로 뒤 '샵링커에서도 바꿔 주세요' 창에서 그 모델 줄(상품코드 · 새 모델명)만 복사하게 하려는 것.
-- 바뀌는 것: 돌려주는 값에 'pcs' 한 칸 추가 = [[상품코드, 지금 샵링커 모델명], …]
--   · 옛 이름 키 또는 새 이름 키로 걸리는 상품 (샵링커 모델 목록을 이미 새 이름으로 다시 넣은 상품도 잡히게)
-- 저장 · 검사 · 이어 주기는 mvp_371 그대로.

insert into core.fn_src_backup (fn, args, tag, src)
select 'public.fn_store_code_rename_set', 'text, text, text', 'before mvp_424',
       pg_get_functiondef('public.fn_store_code_rename_set(text,text,text)'::regprocedure);

create or replace function public.fn_store_code_rename_set(p_code text, p_model text, p_new text)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public' as $function$
declare v_me text := core.f_staff(p_code); v_m text := btrim(coalesce(p_model, ''));
        v_new text := btrim(regexp_replace(coalesce(p_new, ''), '\s+', ' ', 'g'));
        v_k text; v_nk text; v_pcs jsonb;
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

  select coalesce(jsonb_agg(jsonb_build_array(s.product_code, s.model_no) order by s.product_code), '[]'::jsonb) into v_pcs
    from core.sl_product_model s
   where s.model_norm is not null and core.f_mkey_k(s.model_norm) in (v_k, v_nk);

  return jsonb_build_object('k', v_k, 'new', v_new, 'carry', core.f_sl_rename_carry(v_k, v_me), 'pcs', v_pcs);
end $function$;
revoke all on function public.fn_store_code_rename_set(text, text, text) from public;
grant execute on function public.fn_store_code_rename_set(text, text, text) to anon, authenticated;
