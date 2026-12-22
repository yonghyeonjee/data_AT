-- mvp_433 행운권 등록 완료 자동 문자 1월용 (2026-12-22) · DB 적용 이름 = mvp_431_lucky_sms_jan (번호 겹쳐 파일만 바꿈)
--   12월 31일까지 = 'lucky_join_done' 그대로 · 2027-01-01 0시(한국)부터 = 'lucky_join_done_01'
--   문구는 발송 순간에 규칙의 template_code 로 읽음(core.f_auto_send_tick) → 12/31 밤 등록 · 1/1 9시 발송분도 1월용
--   1월용 문구는 관리자 › 문자 › 템플릿에서 미리 고칠 수 있음
-- 되돌리기: select cron.unschedule('lucky-sms-jan');
--   update crm.auto_rule set template_code='lucky_join_done' where code='lucky_join';
insert into crm.sms_template (code, label, body, scope, is_ad, sort, active, note)
select 'lucky_join_done_01', '행운권 등록 완료 안내 (1월용)',
 replace(replace(t.body,
  E'· 상담 완료 시 2장 추가\n· 12월에 상담하신 분도 1월 상담 시 2장 또 지급', '· 1월 상담 완료 시 2장 추가'),
  '★ 12월 사전예약 시 혜택 최대 3배', '■ 상담 신청'),
 t.scope, t.is_ad, 51, true, 'mvp_431 · 2027-01-01 0시부터 자동 문자에 사용 (cron lucky-sms-jan)'
from crm.sms_template t where t.code = 'lucky_join_done'
on conflict (code) do nothing;

do $$ begin
  if exists (select 1 from crm.sms_template where code = 'lucky_join_done_01' and (body like '%12월%' or body not like '%1월 상담 완료 시 2장 추가%' or body not like '%■ 상담 신청%'))
    then raise exception '1월용 문구 확인 필요'; end if;
end $$;

-- 시험 발송(ev.f_join_sms)도 자동 발송과 같은 문구를 쓰게
do $mig$ declare d text; d2 text; begin
  d := pg_get_functiondef('ev.f_join_sms(bigint,text,text)'::regprocedure);
  d2 := replace(d, $a$where code = 'lucky_join_done';$a$,
    $b$where code = coalesce((select a.template_code from crm.auto_rule a where a.code = 'lucky_join'), 'lucky_join_done');$b$);
  if d2 = d then raise exception 'f_join_sms 바꿀 곳 없음'; end if;
  execute d2;
end $mig$;

-- 2027-01-01 00:00 KST = 2026-12-31 15:00 UTC · 한 번 바꾸고 예약 삭제
select cron.schedule('lucky-sms-jan', '0 15 31 12 *', $c$
update crm.auto_rule set template_code = 'lucky_join_done_01', updated_at = now(), updated_by = 'mvp_431'
 where code = 'lucky_join' and template_code = 'lucky_join_done' and now() >= timestamptz '2027-01-01 00:00+09';
select cron.unschedule('lucky-sms-jan') where now() >= timestamptz '2027-01-01 00:00+09';
$c$);
