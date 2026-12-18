-- mvp_382 — 샵링커 주문 → 주문서 : 코드 확인에서 맞춰 둔 코드면 '확인 필요'가 아니라 '바로 가능' (2026-12-17)
--
-- 왜: 12/8 주문 '확인 필요' 32줄 중 17줄은 코드 확인(/store/code)에서 맞춰 둔 코드(ec.product_alias)가 첫 후보와 같았다.
--     주문서 쪽은 후보 개수(같은 모델 글자의 1+1 · 4색 패키지 · 재생 품목까지 셈)가 2개 이상이면 무조건 '확인 필요'로 봤다.
-- 무엇: 첫 후보에 sure=true 를 달고(n_cand 1 로 셈) 후보 목록은 그대로 둔다 — ③ 단계에서 다른 품목으로 바꿀 수 있다.
--   확정 조건 = 그 모델(옵션에서 잡힌 후보면 옵션 모델)로 맞춰 둔 코드가 꼭 하나이고 첫 후보와 같음
--               + 주문 글의 종류(재생 · 1+1 · 패키지/세트)가 첫 후보와 다른데 그 종류에 맞는 다른 후보가 있으면 제외.
--   맞춰 둔 코드가 둘 이상(이카운트 중복 코드 — WD-FLTR AT-00607/00651 등)이면 그대로 '확인 필요' → 코드 확인 › [중복 코드] 에서 하나로 모으면 풀린다.
-- 쓰는 품목코드는 전과 같다(첫 후보). 표시와 건수(바로 가능 / 확인 필요 · n_ambig)만 바뀐다.
-- 원본: core.fn_src_backup tag 'before mvp_382'.

create or replace function core.f_sl_sure_mark(p_cands jsonb, p_pc text, p_name text, p_model text, p_option text)
returns jsonb language plpgsql stable set search_path to 'pg_catalog','public' as $fn$
declare v_top text; v_topn text; v_key text; v_m text; v_codes text[]; v_txt text; fo boolean[]; ft boolean[];
begin
  if p_cands is null or jsonb_typeof(p_cands) <> 'array' or jsonb_array_length(p_cands) < 2 then return p_cands; end if;
  if core.f_is_addon(p_name) then return p_cands; end if;
  v_top := p_cands->0->>'code'; v_topn := coalesce(p_cands->0->>'name','');
  if coalesce((p_cands->0->>'opt')::boolean, false) then
    v_key := core.f_mkey_k(core.f_model_in_option(p_option));
  else
    v_m := p_model;
    if nullif(btrim(coalesce(v_m,'')),'') is null or btrim(v_m) ~ '^[0-9]+$' then
      select s.model_no into v_m from core.sl_product_model s
       where s.product_code = p_pc and s.model_norm is not null and nullif(btrim(s.model_no),'') is not null limit 1;
    end if;
    v_key := core.f_mkey_k(v_m);
  end if;
  if coalesce(v_key,'') = '' then return p_cands; end if;
  select array_agg(distinct a.ec_code) into v_codes
    from ec.product_alias a join inv.item i on i.code = a.ec_code and i.active and not coalesce(i.excluded,false)
   where a.alias_key in (v_key, v_key||'TND') and core.f_mkey_k(a.alias) = v_key;   /* alias_key 색인으로 먼저 좁힘 (382b) */
  if v_codes is null or array_length(v_codes,1) <> 1 or v_codes[1] <> v_top then return p_cands; end if;
  v_txt := coalesce(p_name,'')||' '||coalesce(p_option,'');
  fo := array[v_txt ~ '재생', v_txt ~ '1\s*\+\s*1', upper(v_txt) ~ '패키지|세트|4색|(^|[^A-Z])SET([^A-Z]|$)'];
  ft := array[v_topn ~ '재생', v_topn ~ '1\s*\+\s*1', upper(v_topn) ~ '패키지|세트|4색|(^|[^A-Z])SET([^A-Z]|$)'];
  if fo <> ft and exists (
       select 1 from jsonb_array_elements(p_cands) with ordinality e(x, ord)
        where e.ord > 1 and array[(e.x->>'name') ~ '재생', (e.x->>'name') ~ '1\s*\+\s*1',
                                  upper(coalesce(e.x->>'name','')) ~ '패키지|세트|4색|(^|[^A-Z])SET([^A-Z]|$)'] = fo) then
    return p_cands;
  end if;
  return jsonb_set(p_cands, '{0,sure}', 'true'::jsonb);
end $fn$;
revoke all on function core.f_sl_sure_mark(jsonb, text, text, text, text) from public, anon, authenticated;

do $outer$
declare r record; v_def text; v_n int;
begin
  for r in select * from (values
      ('f_sl_eff_n',
       $o$when p_sp is null then jsonb_array_length(coalesce(p_cands, '[]'::jsonb))$o$,
       $n$when p_sp is null then case when p_cands->0->>'sure' = 'true' then 1 else jsonb_array_length(coalesce(p_cands, '[]'::jsonb)) end$n$),
      ('f_sl_range',
       $o$core.f_sl_cands(d.product_code, d.product_name_raw, d.model_code, d.option_text) cands,$o$,
       $n$core.f_sl_sure_mark(core.f_sl_cands(d.product_code, d.product_name_raw, d.model_code, d.option_text), d.product_code, d.product_name_raw, d.model_code, d.option_text) cands,   /* mvp_382 맞춰 둔 코드면 확정 */$n$),
      ('f_sl_preview',
       $o$core.f_sl_cands(o.product_code, o.product_name_raw, o.model_code, o.option_text) cands,$o$,
       $n$core.f_sl_sure_mark(core.f_sl_cands(o.product_code, o.product_name_raw, o.model_code, o.option_text), o.product_code, o.product_name_raw, o.model_code, o.option_text) cands,   /* mvp_382 */$n$),
      ('f_sl_preview',
       $o$jsonb_array_length(l1.cands) en$o$,
       $n$case when l1.cands->0->>'sure' = 'true' then 1 else jsonb_array_length(l1.cands) end en$n$)
    ) t(fn, old, new)
  loop
    select pg_get_functiondef(p.oid) into v_def from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'core' and p.proname = r.fn;
    v_n := (length(v_def) - length(replace(v_def, r.old, ''))) / length(r.old);
    if v_n <> 1 then raise exception '% : 바꿀 지점 %개 (1개여야 함)', r.fn, v_n; end if;
    insert into core.fn_src_backup (fn, args, tag, src)
      select 'core.'||r.fn, pg_get_function_arguments(p.oid), 'before mvp_382', p.prosrc
        from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'core' and p.proname = r.fn;
    execute replace(v_def, r.old, r.new);
  end loop;
end $outer$;
