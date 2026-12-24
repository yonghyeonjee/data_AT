-- mvp_446 행운권 등록 완료 문자 — 밤·새벽 등록도 바로 발송 (2026-12-25 사용자 "새벽에 신청해도 문자 보내줘")
--   자동 발송 엔진(core.f_auto_send_tick)은 09:00~20:00 KST 에만 보냈다 (광고 문자 기준).
--   규칙에 params.any_hour = true 를 두면 그 규칙의 대기 줄만 시간 밖에도 보낸다 — 다른 자동 발송 규칙은 그대로.
--   이번에 켜는 규칙 = lucky_join (행운권 등록 완료 안내) 하나.
--   ※ 정보통신망법 제50조: 21시~다음 날 8시 광고성 문자는 별도 야간 수신 동의가 필요하다.
--     등록 완료 문구에 사전예약 혜택·상담 신청 링크(광고성)가 들어 있으므로 밤 발송 문구는 따로 둔다:
--     밤(20시~09시)에는 template 'lucky_join_done_night' (등록 완료 · 내 행운권 링크 · 추첨일 · 문의만) 로 보낸다.
-- 되돌리기: update crm.auto_rule set params = params - 'any_hour' where code = 'lucky_join';
--           (f_auto_send_tick 의 any_hour 분기는 두어도 무해 — any_hour 규칙이 없으면 예전과 같다)

insert into crm.sms_template (code, label, body, is_ad, scope, sort, note, active)
values ('lucky_join_done_night', '행운권 등록 완료 안내 (밤)',
$t$[삼성스토어 시흥]
{이름} 고객님, 행운권 등록이 완료되었습니다.

▶ 내 행운권 바로 보기
{내행운권링크}
※ 추첨 대상이 되려면 내 행운권 페이지에서 추첨 조건을 꼭 확인해 주세요

■ 추첨일 2027년 1월 31일

문의 1588-4861$t$, false, 'admin', 51, 'mvp_446 · 20시~09시 등록 완료 안내 (광고 문구 뺀 판)', true)
on conflict (code) do nothing;

update crm.auto_rule set params = params || '{"any_hour": true, "night_template": "lucky_join_done_night"}'::jsonb, updated_by = 'mvp_446'
 where code = 'lucky_join';

do $do$
declare d text := pg_get_functiondef('core.f_auto_send_tick(integer)'::regprocedure);
  a1 text := $a$  if extract(hour from v_now) < 9 or extract(hour from v_now) >= 20 then return jsonb_build_object('skip','시간 밖'); end if;$a$;
  b1 text := $b$  v_night := extract(hour from v_now) < 9 or extract(hour from v_now) >= 20;
  /* mvp_446 — 시간 밖에는 params.any_hour 규칙만 (행운권 등록 완료 안내) */
  if v_night and not exists (select 1 from crm.auto_rule x where coalesce((x.params->>'any_hour')::boolean, false) and x.enabled and x.archived_at is null)
    then return jsonb_build_object('skip','시간 밖'); end if;$b$;
  a2 text := $a$where status = 'pending' and not_before <= now()$a$;
  b2 text := $b$where status = 'pending' and not_before <= now()
              and (not v_night or rule_code in (select x.code from crm.auto_rule x where coalesce((x.params->>'any_hour')::boolean, false)))$b$;
  a3 text := $a$select a.code, a.enabled, a.archived_at, t.body, coalesce(t.is_ad,false) is_ad into r
      from crm.auto_rule a join crm.sms_template t on t.code = a.template_code where a.code = q.rule_code;$a$;
  b3 text := $b$select a.code, a.enabled, a.archived_at, t.body, coalesce(t.is_ad,false) is_ad into r
      from crm.auto_rule a join crm.sms_template t
        on t.code = case when v_night and nullif(a.params->>'night_template','') is not null then a.params->>'night_template' else a.template_code end
     where a.code = q.rule_code;$b$;
  a4 text := $a$declare v_now timestamp := now() at time zone 'Asia/Seoul';$a$;
begin
  if position('v_night' in d) > 0 then return; end if;
  if (length(d) - length(replace(d, a1, ''))) / length(a1) <> 1 then raise exception 'f_auto_send_tick 시간 줄을 찾지 못함'; end if;
  if (length(d) - length(replace(d, a2, ''))) / length(a2) <> 1 then raise exception 'f_auto_send_tick 대기열 줄을 찾지 못함'; end if;
  if (length(d) - length(replace(d, a3, ''))) / length(a3) <> 1 then raise exception 'f_auto_send_tick 문구 줄을 찾지 못함'; end if;
  if (length(d) - length(replace(d, a4, ''))) / length(a4) <> 1 then raise exception 'f_auto_send_tick declare 줄을 찾지 못함'; end if;
  d := replace(d, a1, b1); d := replace(d, a2, b2); d := replace(d, a3, b3);
  d := replace(d, a4, a4 || ' v_night boolean;');
  execute d;
end $do$;
