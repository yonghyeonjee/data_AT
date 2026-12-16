-- mvp_377 — 이름 바꾼 세트도 대시보드 · 손익에서 낱개 모델로 나누기
--
-- 2026-12-16 샵링커 모델명 189개를 새 이름으로 올리고 core.sl_product_model 도 맞췄더니
--   'CLT-K808S 4색 패키지' → 'CLT-K808S 4색 세트',  'CLT-K515S/2EA' → 'CLT-K515S 2개세트',
--   'INK-M260/C260' → 'INK-M260/C260 세트',  'CLT-K606S/C607S/M607S/Y607S' → 'CLT-K606S+CMY607 3색세트' …
-- 대시보드(core.f_dash_payload 장부 모드)와 손익(core.f_dash_pnl_ledger)이 옛 이름 꼴만 알아봐서
-- ('(패키지|EA)$|/[KCMY][0-9]' 로 고르고 core.f_model_parts 로 나눔) 세트 53종 · 상품 186개가
-- 낱개 모델 · 금액 1/n 로 나뉘지 않고 세트 이름 한 줄로 잡혔다.
--
-- 새 이름은 사람이 자유롭게 적으므로 꼴을 더 늘리지 않는다. 코드 맞추기의 이름 바꿈 기록
-- (core.sl_model_rename: 옛 이름 → 새 이름)으로 그 상품의 옛 이름을 찾아, 나눌 때만 옛 이름을 쓴다.
--   · 새 이름이 그대로 나뉘는 꼴이면 새 이름 그대로
--   · 아니고, 옛 이름이 나뉘는 꼴이면 → 옛 이름대로 나눔 (화면에 보이는 것은 전과 같은 낱개 모델)
--   · 그 밖에는 그대로 (한 줄 · 새 이름으로 보임)
-- 되돌림 시험(2026-09-01 ~ 12-16): 이름을 바꾸기 전 상태와 손익 · 대시보드 값이 모두 같음, 수동 모드는 영향 없음.
-- 주문서 쪽(core.f_pkg_parts)은 코드 맞추기에 저장한 품목코드를 쓰므로 그대로다(옛 이름 · 새 이름 55쌍 코드 같음).

create or replace function core.f_sl_split_src()
 returns table(product_code text, src text)
 language plpgsql
 stable
 rows 300
 set search_path to 'pg_catalog', 'public'
as $function$
begin
  return query
  select distinct on (s.product_code) s.product_code, r.old_m
    from (select t.k, t.at,
                 nullif(btrim(regexp_replace(regexp_replace(t.new_model, '/TND$', ''), '-\s+', '-', 'g')), '') new_norm,   -- sl_product_model.model_norm 과 같은 다듬기
                 nullif(btrim(regexp_replace(regexp_replace(t.model, '/TND$', ''), '-\s+', '-', 'g')), '') old_m
            from core.sl_model_rename t
           where core.f_mkey_k(t.new_model) <> t.k) r
    join core.sl_product_model s on s.model_norm = r.new_norm
   where r.old_m ~ '(패키지|EA)$|/[KCMY][0-9]'
     and (select count(*) > 1 or max(x.mult) > 1 from core.f_model_parts(r.old_m) x)
     and not (s.model_norm ~ '(패키지|EA)$|/[KCMY][0-9]' and (select count(*) > 1 or max(x.mult) > 1 from core.f_model_parts(s.model_norm) x))
   order by s.product_code, r.at desc nulls last, r.k;
end $function$;

revoke all on function core.f_sl_split_src() from public, anon, authenticated;

do $$
declare v_def text; n_j int; n_c int;
  c_old constant text := 'coalesce(sm.model_norm, core.f_model_no(';
  c_new constant text := 'coalesce(ss.src, sm.model_norm, core.f_model_no(';
  j_pay constant text := 'left join core.sl_product_model sm on sm.product_code = o.product_code and o.source = ''shoplinker'' and p_mode = ''ledger''';
  j_led constant text := 'left join core.sl_product_model sm on sm.product_code = o.product_code and o.source = ''shoplinker''';
begin
  -- 대시보드 (장부 모드에서만)
  v_def := pg_get_functiondef('core.f_dash_payload(date,date,text)'::regprocedure);
  if position('f_sl_split_src' in v_def) = 0 then
    n_j := (length(v_def) - length(replace(v_def, j_pay, ''))) / length(j_pay);
    n_c := (length(v_def) - length(replace(v_def, c_old, ''))) / length(c_old);
    if n_j <> 2 or n_c <> 6 then raise exception 'mvp_377: f_dash_payload 가 예상과 다릅니다 (join %, coalesce %)', n_j, n_c; end if;
    execute replace(replace(v_def, j_pay,
      'left join core.f_sl_split_src() ss on ss.product_code = o.product_code and o.source = ''shoplinker'' and p_mode = ''ledger''   /* mvp_377 — 이름 바꾼 세트는 옛 이름대로 나눔 */'
      || E'\n          ' || j_pay), c_old, c_new);
  end if;
  -- 손익
  v_def := pg_get_functiondef('core.f_dash_pnl_ledger(date,date)'::regprocedure);
  if position('f_sl_split_src' in v_def) = 0 then
    n_j := (length(v_def) - length(replace(v_def, j_led, ''))) / length(j_led);
    n_c := (length(v_def) - length(replace(v_def, c_old, ''))) / length(c_old);
    if n_j <> 1 or n_c <> 1 then raise exception 'mvp_377: f_dash_pnl_ledger 가 예상과 다릅니다 (join %, coalesce %)', n_j, n_c; end if;
    execute replace(replace(v_def, j_led,
      'left join core.f_sl_split_src() ss on ss.product_code = o.product_code and o.source = ''shoplinker''   /* mvp_377 */'
      || E'\n      ' || j_led), c_old, c_new);
  end if;
end $$;

select core.f_dash_mark_dirty(true);
