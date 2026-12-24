-- mvp_446 행운권 등록 완료 자동 문자 — store 알림 (2026-12-25 사용자 "발송 시간은 그대로 하고 발송 여부만 표기해줘 ·
--   알림도 보내주고 store에" · "상담입력이나 행운권 입력하면 alert 띄워주고")
--   ① fn_store_lucky_check 의 entrant 에 sms (ev.f_join_sms_st · mvp_445) — 상담 저장 완료 창이 이 고객의 문자 상태를 알림창으로
--   ② fn_store_alerts [알림 내역] 에 kind 'lucky_sms' — 등록 완료 문자 발송(·실패) 기록 · 내 담당(ev.f_owner) · 점장은 전체
--      밤 등록분이 아침 9시에 한꺼번에 나간 것도 여기서 확인
--   발송 시간(09~20시 · 밤 등록은 다음 날 9시)은 그대로
-- 되돌리기: 두 함수를 이 파일 앞 정의로 (sms 키 · lucky_sms 줄만 빠짐 — 화면은 없으면 표시 안 함)

do $do$
declare d text := pg_get_functiondef('public.fn_store_lucky_check(text,text)'::regprocedure);
        a text := $a$'consult_id',n.consult_id,$a$;
begin
  if position('f_join_sms_st' in d) > 0 then return; end if;
  if (length(d) - length(replace(d, a, ''))) / length(a) <> 1 then raise exception 'fn_store_lucky_check 지점을 찾지 못함'; end if;
  execute replace(d, a, $b$'consult_id',n.consult_id,'sms',ev.f_join_sms_st(n.id),$b$);
end $do$;

do $do$
declare d text := pg_get_functiondef('public.fn_store_alerts(text,integer)'::regprocedure);
        a text := $a$
    ) u limit least($a$;
begin
  if position('lucky_sms' in d) > 0 then return; end if;
  if (length(d) - length(replace(d, a, ''))) / length(a) <> 1 then raise exception 'fn_store_alerts 지점을 찾지 못함'; end if;
  execute replace(d, a, $b$
    union all
    -- 5) 행운권 등록 완료 자동 문자 (내 담당 · 점장은 전체 · mvp_446)
    select jsonb_build_object('kind','lucky_sms','at', sq.sent_at,
        'title', coalesce(n.name,'-')||' 님 행운권 등록 완료 문자 '||(case when sq.status = 'sent' then '발송' else '발송 안 됨' end),
        'detail', '자동 발송 · '||to_char(sq.sent_at at time zone 'Asia/Seoul','MM-DD HH24:MI')||coalesce(' · '||sq.error,'')||' · 담당 '||coalesce(ev.f_owner(n.id),'없음'),
        'mine', true, 'sent', sq.status = 'sent', 'entrant_id', n.id) x
      from ev.entrant n join crm.auto_send_queue sq on sq.rule_code = 'lucky_join' and sq.phone_mac = n.phone_mac and sq.status <> 'pending'
      where n.event_id = ev.f_cur() and sq.sent_at >= now() - interval '90 days' and (v_mgr or ev.f_owner(n.id) = v_me)$b$ || a);
end $do$;
