-- mvp_380 — 샵링커 주문 → 이카운트 품목 찾기 두 가지 (2026-12-17)
--
-- ① 색·기종을 옵션에서 고르는 주문은 옵션에 적힌 품목을 먼저 (core.f_ec_cands)
--    예: 상품 INK-Y610 + 옵션 '색상: INK-C610' → 옛 첫 후보 INK-Y610(노랑) · 새 첫 후보 INK-C610.
--    옵션 모델과 이름이 같은 품목(이름 끝 /TND 는 뗌)을 맨 앞에 둔다. 다음일 때만:
--      · 옵션 모델이 상품 모델 안에 들어 있지 않고
--      · 옵션에 'K515S/C515S' 처럼 모델이 여러 개 이어져 있지 않고
--      · 옛 첫 후보의 이름에 옵션 모델이 없고 ('CLT-K510S 1+1' + 옵션 'CLT-K510S (검정 1+1)' 은 그대로)
--      · 옛 첫 후보와 품목코드 앞말(CLT·INK·AT…)이 같을 때.
--    후보 개수는 그대로 — 고를 것이 여럿인 줄은 전처럼 사람이 고른다(자동 전송은 건너뜀). 첫 후보만 바뀐다.
--
-- ② 모델 칸이 비었거나 숫자(몰 상품번호)라 후보가 하나도 없는 줄은 샵링커 상품 정보의 모델로 다시 찾는다 (새 함수 core.f_sl_cands)
--    core.sl_product_model(product_code → model_no). 이름이 그 모델과 같은 정품 품목(/TND)을 맨 앞에.
--    예: SSG 모델 칸 '8467006545'(MLT-K250L) → MLT-K250L/TND · (재생) · 1+1 (셋이라 사람이 고름), 빈 모델 MLT-D111S/TND → MLT-00048.
--    후보가 이미 있는 줄 · 추가상품 줄(설치 · 연결키트 등 — 본상품 품목이 잡히면 안 됨)은 건드리지 않는다.
--    미리보기(f_sl_preview) · 목록(f_sl_range) · 주문서 만들기(f_sl_to_order) 세 곳이 같은 함수를 쓴다.
--
-- 400일 주문 3,608가지 대조: 첫 후보가 사라진 것 0 · 후보가 있던 줄의 후보 수 변화 0 ·
--   옵션 품목이 앞으로 온 것 243가지(627줄) · 없던 품목이 잡힌 것 약 660줄.
-- 12-16 주문 64건 미리보기: 품목 없음 8 → 4 · 고를 것 15 → 18. 자동 전송(sl_auto)은 꺼져 있다.
-- 본문은 다시 쓰지 않고 지점만 치환한다. 후보 저장소(ec.cand_cache · 하루)는 지난 것으로 표시만 한다.
do $outer$
declare v_def text; fn record;
  a1 text := 'length(coalesce(i.name,'''')) ln';
  b1 text := 'from (select * from r order by first, tier, ord, plain, ln, code limit 8) t';
  c1 text := 'order by first, tier, ord, plain, ln, code), ''[]''::jsonb)';
  a2 text; b2 text; c2 text;
begin
  insert into core.fn_src_backup (fn, args, tag, src)
  select 'core.'||p.proname, pg_get_function_arguments(p.oid), 'before mvp_380', p.prosrc
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace and n.nspname = 'core'
   where (p.proname = 'f_ec_cands' and pg_get_function_arguments(p.oid) = 'p_name text, p_model text, p_option text')
      or p.proname in ('f_sl_preview', 'f_sl_range', 'f_sl_to_order');

  -- ① f_ec_cands : 옵션이 가리키는 품목 먼저
  a2 := a1 || E',\n         upper(regexp_replace(coalesce(i.name,''''),''[^A-Za-z0-9가-힣]'','''',''g'')) nmk,\n'
     || E'         case when (select ok from k) <> '''' and position((select ok from k) in (select mk from k)) = 0\n'
     || E'                   and coalesce(p_option,'''') !~ ''[A-Za-z0-9]/[A-Za-z]+[0-9]''\n'
     || E'                   and regexp_replace(upper(regexp_replace(coalesce(i.name,''''),''[^A-Za-z0-9가-힣]'','''',''g'')), ''TND$'', '''') = (select ok from k)\n'
     || E'              then 0 else 1 end oex   /* mvp_380 옵션 모델과 이름이 같은 품목 */';
  b2 := E'from (select r2.* from (select r.*, case when r.oex = 0 and exists (\n'
     || E'          select 1 from (select z.code, z.nmk from r z order by z.first, z.tier, z.ord, z.plain, z.ln, z.code limit 1) t0\n'
     || E'           where split_part(t0.code,''-'',1) = split_part(r.code,''-'',1) and position((select ok from k) in t0.nmk) = 0)\n'
     || E'        then 0 else 1 end opf from r) r2   /* mvp_380 옵션 품목 먼저 */\n'
     || E'       order by opf, first, tier, ord, plain, ln, code limit 8) t';
  c2 := 'order by opf, first, tier, ord, plain, ln, code), ''[]''::jsonb)';
  select pg_get_functiondef(p.oid) into v_def from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'core' and p.proname = 'f_ec_cands' and pg_get_function_arguments(p.oid) = 'p_name text, p_model text, p_option text';
  if (length(v_def) - length(replace(v_def, a1, ''))) / length(a1) <> 1
     or (length(v_def) - length(replace(v_def, b1, ''))) / length(b1) <> 1
     or (length(v_def) - length(replace(v_def, c1, ''))) / length(c1) <> 1 then
    raise exception 'f_ec_cands 지점 수가 1 이 아님';
  end if;
  execute replace(replace(replace(v_def, a1, a2), b1, b2), c1, c2);

  -- ② 새 함수 : 후보가 없고 모델 칸이 비었거나 숫자면 샵링커 상품 정보의 모델로
  execute $f$create or replace function core.f_sl_cands(p_pc text, p_name text, p_model text, p_option text) returns jsonb
    language plpgsql volatile set search_path to 'pg_catalog','public' as $b$
declare v_c jsonb; v_mf text; v_mk text; v_x jsonb;
begin
  v_c := core.f_ec_cands_cached(p_name, p_model, p_option);
  if jsonb_array_length(coalesce(v_c,'[]'::jsonb)) > 0 or p_pc is null then return v_c; end if;
  if not (nullif(btrim(coalesce(p_model,'')),'') is null or btrim(p_model) ~ '^[0-9]+$') then return v_c; end if;
  if core.f_is_addon(p_name) then return v_c; end if;   /* 추가상품 줄에 본상품 품목이 잡히면 안 됨 */
  select s.model_no into v_mf from core.sl_product_model s
   where s.product_code = p_pc and s.model_norm is not null and nullif(btrim(s.model_no),'') is not null;
  if v_mf is null then return v_c; end if;
  v_c := coalesce(core.f_ec_cands_cached(p_name, v_mf, p_option), '[]'::jsonb);
  v_mk := regexp_replace(upper(regexp_replace(v_mf,'[^A-Za-z0-9가-힣]','','g')), 'TND$', '');
  if v_mk = '' then return v_c; end if;
  /* 이름이 그 모델과 같은 품목(정품 · 이름 끝 /TND 는 뗌)을 맨 앞에 */
  select jsonb_agg(jsonb_build_object('code', i.code, 'name', i.name, 'opt', false) order by i.code) into v_x
    from inv.item i
   where i.active and regexp_replace(upper(regexp_replace(coalesce(i.name,''),'[^A-Za-z0-9가-힣]','','g')), 'TND$', '') = v_mk;
  if v_x is null then return v_c; end if;
  return v_x || coalesce((select jsonb_agg(t.e order by t.ord) from jsonb_array_elements(v_c) with ordinality t(e, ord)
                           where not exists (select 1 from jsonb_array_elements(v_x) y where y->>'code' = t.e->>'code')), '[]'::jsonb);
end $b$$f$;
  revoke all on function core.f_sl_cands(text, text, text, text) from public, anon, authenticated;

  -- 미리보기 · 주문서 만들기 · 목록이 같은 함수를 쓰게
  for fn in select * from (values
      ('f_sl_preview',  'core.f_ec_cands_cached(o.product_name_raw,', 'core.f_sl_cands(o.product_code, o.product_name_raw,'),
      ('f_sl_to_order', 'core.f_ec_cands_cached(o.product_name_raw,', 'core.f_sl_cands(o.product_code, o.product_name_raw,'),
      ('f_sl_range',    'core.f_ec_cands_cached(d.product_name_raw,', 'core.f_sl_cands(d.product_code, d.product_name_raw,')) v(nm, fr, tt) loop
    select pg_get_functiondef(p.oid) into v_def from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'core' and p.proname = fn.nm;
    if (length(v_def) - length(replace(v_def, fn.fr, ''))) / length(fn.fr) <> 1 then raise exception '% 지점 수가 1 이 아님', fn.nm; end if;
    execute replace(v_def, fn.fr, fn.tt);
  end loop;

  -- 저장해 둔 후보는 옛 순서라 지난 것으로 표시 (다음에 물을 때 다시 계산)
  update ec.cand_cache set computed_at = now() - interval '2 days' where true;
end $outer$;
