-- mvp_338 (2026-12-03) — 상담센터(/store) [온라인] 일매출 수기 입력 끄기
--
-- 사용자: "온라인 일매출 적는 건 기능 꺼버려"
--   탭은 권한 'channel' 이 있어야 보인다 (data-perm="channel"). 권한을 모두 빼면 탭이 사라진다.
--   저장 함수 실행 권한도 거둬서 화면을 거치지 않은 저장도 막는다.
--   이미 들어간 core.channel_daily 값은 그대로 둔다.
--
-- 다시 켜려면: 해당 직원에게 'channel' 권한 부여 +
--   grant execute on function public.fn_store_channel_save(text, date, jsonb) to anon, authenticated;

delete from core.staff_perm where perm = 'channel';
update core.perm_def set default_on = false,
       note = '꺼짐(2026-12-03) — 채널별 매출·환불 수기 입력. 다시 켜려면 권한 부여 + fn_store_channel_save 실행 권한 복구'
 where code = 'channel';
revoke execute on function public.fn_store_channel_save(text, date, jsonb) from anon, authenticated, public;
