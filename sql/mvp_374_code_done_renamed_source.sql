-- mvp_374: 완료 내역 — 샵링커 모델명이 실제로 바뀐 뒤 옛 이름 줄 숨기기
-- 바꿈 등록(core.sl_model_rename)한 새 이름을 샵링커에 올리고 core.sl_product_model 에 다시 넣으면
-- 새 이름 줄(코드 이어받음, mvp_371)이 목록에 나오고 옛 이름 확인 기록은 상품 0개인 줄로 남는다.
-- 옛 이름이 샵링커 목록에서 사라졌고 새 이름이 목록에 있으면 옛 이름 줄은 완료 내역에서 뺀다(기록은 지우지 않음).
do $mig$
declare v_def text; v_old text; v_new text;
begin
  v_def := pg_get_functiondef('core.f_code_done()'::regprocedure);
  v_old := E'                        and not exists (select 1 from core.sl_product_model s where core.f_mkey_k(s.model_norm) = cm.k))\n), s as materialized (';
  v_new := E'                        and not exists (select 1 from core.sl_product_model s where core.f_mkey_k(s.model_norm) = cm.k))\n'
        || E'     and not exists (select 1 from core.sl_model_rename t where t.k = cm.k and core.f_mkey_k(t.new_model) <> cm.k\n'
        || E'                        and not exists (select 1 from core.sl_product_model s where core.f_mkey_k(s.model_norm) = cm.k)\n'
        || E'                        and exists (select 1 from core.sl_product_model s where core.f_mkey_k(s.model_norm) = core.f_mkey_k(t.new_model)))\n'
        || E'), s as materialized (';
  if position('core.f_mkey_k(t.new_model) <> cm.k' in v_def) > 0 then
    raise notice 'mvp_374: 이미 적용됨';
  elsif position(v_old in v_def) = 0 then
    raise exception 'mvp_374: core.f_code_done 에서 고칠 자리를 찾지 못했습니다';
  else
    execute replace(v_def, v_old, v_new);
  end if;
end $mig$;
