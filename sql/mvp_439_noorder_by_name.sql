-- mvp_439 (2026-12-23 · v663) 모델명 없는 샵링커 상품도 [주문서로 등록 안 함]
-- DB 에는 이미 적용됨 (MCP). 원문 백업 core.fn_src_backup tag = 'before mvp_432' (번호가 다른 세션과 겹쳐 파일만 439)
-- 키: core.sl_model_noorder.k = 'N:' || 상품명(영문·숫자·한글만, 대문자)  — 모델 키와 섞이지 않게 머리에 N:
create or replace function core.f_noorder_nk(p text) returns text language sql immutable set search_path to 'pg_catalog' as $b$
  select case when coalesce(upper(regexp_replace(coalesce(p,''),'[^A-Za-z0-9가-힣]','','g')),'')='' then null
              else 'N:'||upper(regexp_replace(p,'[^A-Za-z0-9가-힣]','','g')) end $b$;

-- 4인자 판: 3인자 판(모델·상품코드 기준)이 아니면, 모델이 비어 있는 줄은 상품명으로 본다
create or replace function core.f_sl_noorder_line(p_pc text, p_model text, p_option text, p_name text) returns boolean
language plpgsql stable set search_path to 'pg_catalog','public' as $b$
begin
  if not exists (select 1 from core.sl_model_noorder) then return false; end if;
  if core.f_sl_noorder_line(p_pc, p_model, p_option) then return true; end if;
  if coalesce(trim(p_model),'') = '' and core.f_noorder_nk(p_name) is not null then
    return exists (select 1 from core.sl_model_noorder x where x.k = core.f_noorder_nk(p_name));
  end if;
  return false;
end $b$;

-- public.fn_store_code_noorder_name(p_code, p_names jsonb, p_on) — fn_store_code_noorder 와 같은 꼴 (core.f_staff · 200개까지 · 끄기 = 그 키 지움)
-- core.f_sl_range · core.f_sl_to_order · core.f_slip_issue_verify(2곳):
--   core.f_sl_noorder_line(o.product_code, o.model_code, o.option_text)
--   → core.f_sl_noorder_line(o.product_code, o.model_code, o.option_text, o.product_name_raw)   (pg_get_functiondef 치환)
-- 되돌림 시험: 12/09 수집 [더함] 멀티스마트 통합 리모컨 상품명 키를 넣으면 f_sl_range total 42 → 41 · 그 줄 1 → 0
-- 되돌리기: 코드 맞추기 화면엔 이 키가 안 나온다 — select * from core.sl_model_noorder where k like 'N:%'; 로 찾아 지운다
