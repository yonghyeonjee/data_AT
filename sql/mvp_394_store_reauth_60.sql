-- mvp_394 · 2026-12-18 · 담당자 고객 정보 비밀번호 재확인 유지 10분 → 60분 (DB 에 적용됨 · 기록용)
-- 사용자: "이거 시간이 남았는데, 왜 다시 로그인시켜?" → "재확인 유지 10분 -> 60분"
-- fn_store_reauth(재확인 뒤) · fn_store_login(로그인 때 함께 주는 elevated_until) · fn_store_auth_info(화면 표시)가 모두 이 값 하나를 읽는다 — 함수는 안 고침.
update core.app_setting set value='60' where key='store_reauth_min';
-- 되돌리기: update core.app_setting set value='10' where key='store_reauth_min';
-- 자동 연장은 없다(사용자가 60분 고정으로 고름). 이미 로그인해 있던 세션은 다음 재확인(또는 다음 로그인)부터 60분.
