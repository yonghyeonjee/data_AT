-- mvp_374 · 2026-12-16 · 담당자(상담센터 · 상담 견적) 로그인 유지 60분 → 120분 (DB 에 적용됨 · 기록용)
-- 사용자 지시: "store 페이지 admin 페이지 너무 로그아웃이 자주돼 지금보다 완화해줘 · 로그인하고 유지 시간을 2시간으로 하자"
-- fn_store_login · fn_store_extend 가 이 값으로 만료를 잡는다 (mvp_279). 이미 로그인해 있던 세션은 [⏱ 연장]을 누르거나 다시 로그인할 때부터 120분.
update core.app_setting set value='120' where key='store_session_min';
-- 되돌리기: update core.app_setting set value='60' where key='store_session_min';
-- 그대로인 것: 자리 비움 30분 · 창을 다시 열면 잠금 → 휴대폰 뒷번호 4자리(fn_store_unlock · 5번 틀리면 세션 끊김 · 휴대폰 미등록이면 비밀번호)
