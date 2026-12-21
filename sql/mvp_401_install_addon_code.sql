-- mvp_401 (2026-12-21) — DB 에는 이미 적용됨 (기록용 · 원본 core.fn_src_backup tag 'before mvp_401' / 'before mvp_400b')
-- 1) core.f_sl_cands: 설치비 추가상품 줄은 이카운트 AS-00176 회수및설치 하나로 (사용자 결정 2026-12-21)
--    대상: 추가상품 줄(core.f_is_addon) 이름에 방문설치 · 배송/설치 · 물류설치 · 교체/설치 — 벽걸이 설치는 제외
--    예: ┗[추가상품]삼성물류 배송/설치 · 프린터 방문설치 · 삼성기사 방문설치비 · 삼성물류설치요청 · 전산소모품 방문 교체/설치
--    결과: 12/18 수집 31건 모두 바로 가능 (② 이카운트에 없는 상품에서 빠짐)
--    맨 앞에 넣은 부분:
--      if core.f_is_addon(p_name) and coalesce(p_name,'') !~ '벽걸이'
--         and coalesce(p_name,'') ~ '(방문\s*설치|배송\s*/\s*설치|물류\s*설치|교체\s*/\s*설치)' then
--        return jsonb_build_array(jsonb_build_object('code','AS-00176','name','회수및설치','opt',false));
--      end if;
-- 2) mvp_400b: public.fn_store_order_unready — core.f_order_void_many 가 (3인자)·(4인자 기본값) 두 개라
--    'is not unique' 오류 → 네 번째 인자 false 를 넣어 호출 (화면 [목록으로 되돌리기] 실패 고침)

-- mvp_402 (2026-12-21) public.fn_store_order_preview(p_code text, p_id bigint) — 이카운트 양식 미리보기 (보내지 않음)
--   core.f_order_body(p_id) 를 그대로 읽어 머리 칸(일자 · 거래처 · 담당자 · 출하창고 · 거래유형 · 구분 · 특이사항 · 모바일 · 주소 · 판매담당자 · 주문No. · 납기일자)
--   과 품목 줄(품목코드 · 이카운트 품목명 · 규격 · 수량 · 단가 · 공급가액 · 부가세 · 적요)로 돌려준다. 권한 'order'. grant anon, authenticated, service_role.

-- mvp_403 (2026-12-21) core.f_sl_sure_mark — 옵션에 품목명이 그대로 적혀 있으면 확인 끝 (원본 tag 'before mvp_403')
--   후보 품목명(끝 TND 뗌 · 6자 이상) 중 옵션 글자에 들어 있는 가장 긴 이름이 하나뿐이고 그게 첫 후보면 sure.
--   예: 옵션 '토너 MLT-K200L 1+1 (3,000매)' → MLT-00097 MLT-K200L 1+1 · 옵션 '토너 CLT-K2430L (검정)'(4색 세트 상품에서 검정만) → CLT-00329
--   결과: 12/08~12/21 확인 필요 0건 (전 2건). 10/01~ 옵션별 결과 훑어 봄 — 단품 · 1+1 · 재생 각각 맞게.
-- mvp_402b (2026-12-21) fn_store_order_preview 를 VOLATILE 로 — pii.f_get 이 읽기 기록을 남겨 STABLE 에서 'read-only transaction' 오류

-- mvp_404 (2026-12-21) 상담센터에서 이카운트 품목 등록 — DB 에는 이미 적용됨
--   ec.api_def 'product_save' = /OAPI/V2/InventoryBasic/SaveBasicProduct (ProductList[].BulkDatas: PROD_CD · PROD_DES · SIZE_DES · UNIT · PROD_TYPE · CLASS_CD)
--   ec.item_reg_req (요청 줄 · RLS 켬) · public.fn_store_item_reg_info(p_code) 머리글자별 다음 번호
--   public.fn_store_item_register(p_code, p_rows) 형식·중복 검사 후 요청만 남김 (권한 order · 20개까지)
--   public.fn_store_item_reg_status(p_code, p_id) · core.f_item_reg_run() + pg_cron 'ecount-item-register' (* * * * *)
--     이카운트 등록 성공한 품목만 inv.item 에 넣고, 끝나면 ec_item_sync_req 로 품목 전체 다시 읽기
--   이카운트에서 이 API 를 아직 '사용 신청(검증)' 하지 않았으면 실패 이유가 화면에 나온다 → [등록용 엑셀] 로 대신
