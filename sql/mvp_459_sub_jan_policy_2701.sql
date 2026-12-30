-- mvp_459 · 2026-12-30 — 2027-01-01 00:00 KST 1월 정책 전환 예약 (DB 에는 mvp_458_sub_jan_policy_2701 + 458b 이름으로 이미 적용 — 저장소 번호는 mvp_458_ad_status_hook 과 겹쳐 459)
-- pg_cron 'sub-jan-policy-2701' (0 15 31 12 * UTC) → sub.f_jan_policy_2701() 한 번 돌고 스스로 예약을 지운다. 1/1~1/7 밖이면 아무것도 안 한다.
--   ① multi   : 3/4/5/6년 2/3/5/7% · 2027-01-01~02-15
--   ② bundle  : 삼세페 패키지 2~23품목 최대 700만 · ~02-15 (from 은 2026-11 그대로 — /quote/ 가 PKG_ALL.ym 과 비교)
--   ③ lump    : typePoint 혼수·입주 20~80만 · 이사 10~40만 (f_policy_save 가 lump 를 받지 않아 직접 저장 + policy_log)
-- 함수 원문 보기: select pg_get_functiondef('sub.f_jan_policy_2701(boolean)'::regprocedure);
-- 되돌림 시험: do $$ begin perform sub.f_jan_policy_2701(true); raise exception 'rollback'; end $$;
-- 예약 취소: select cron.unschedule('sub-jan-policy-2701');
-- 전환 뒤 되돌리기: sub.policy_log 의 by_user = 'cron:2027-01 정책(mvp_458)' 줄의 before 값
select jobname, schedule, active from cron.job where jobname = 'sub-jan-policy-2701';
