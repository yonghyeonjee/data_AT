-- mvp_426 · 2026-12-22 · 문자 발송 완료 카드(잔디)에 금일 · 전체 누적 숫자
--   📈 이 문자 금일 · 누적 = 같은 캠페인(campaign)으로 실제 나간 문자(mode live · 테스트 아님 · 성공) — 금일은 그 발송 묶음 시작일(KST) 기준
--   🎟 행운권 발행 금일 · 누적 = 행운권 방(sms.done.lucky) 카드만 — ev.ticket 무효 아님 · 시험 참여자 제외 · 장 수(사람 수)
--   직접 발송(캠페인 없음)은 '직접 발송 · 따로 집계 없음'
-- core.f_sms_notify_tick 본문은 다른 판과 섞이지 않게 문자열 바꾸기로만 고친다(mvp_419 와 같은 방식).

do $mig$
declare v text; v_old text := $q$'by', coalesce(i->>'by', ''), 'body', v_body);$q$;
begin
  select pg_get_functiondef('core.f_sms_notify_tick()'::regprocedure) into v;
  if position('''tally''' in v) > 0 then raise notice 'mvp_426 이미 반영'; return; end if;
  if position(v_old in v) = 0 then raise exception 'mvp_426: f_sms_notify_tick 본문이 예상과 다름'; end if;
  v := replace(v, v_old, $q$'by', coalesce(i->>'by', ''), 'body', v_body,
        /* mvp_426 금일 · 누적 */
        'tally', case when coalesce(b.campaign, '') = '' then '직접 발송 · 따로 집계 없음' else
          (select '금일 ' || to_char(count(*) filter (where (m.created_at at time zone 'Asia/Seoul')::date = (b.t0 at time zone 'Asia/Seoul')::date), 'FM999,999,990')
                  || '건 · 전체 누적 ' || to_char(count(*), 'FM999,999,990') || '건'
             from crm.sms_message m where m.campaign = b.campaign and m.mode = 'live' and m.kind <> 'test' and m.status = 'sent') end,
        'tickets', case when coalesce(b.campaign, '') ilike '%lucky%' then
          (select '금일 ' || to_char(count(*) filter (where (k.issued_at at time zone 'Asia/Seoul')::date = (b.t0 at time zone 'Asia/Seoul')::date), 'FM999,999,990') || '장('
                  || to_char(count(distinct k.entrant_id) filter (where (k.issued_at at time zone 'Asia/Seoul')::date = (b.t0 at time zone 'Asia/Seoul')::date), 'FM999,999,990') || '명) · 전체 누적 '
                  || to_char(count(*), 'FM999,999,990') || '장(' || to_char(count(distinct k.entrant_id), 'FM999,999,990') || '명)'
             from ev.ticket k where k.void_at is null and not coalesce(ev.f_is_test(k.entrant_id), false)) else '' end);$q$);
  execute v;
end $mig$;

-- 카드 칸: 📊 발송 결과 바로 아래
update core.notify_rule r
   set connect = jsonb_insert(r.connect, '{1}', jsonb_build_object('title', '📈 이 문자 금일 · 누적', 'description', '{tally}'))
 where r.code in ('sms_done', 'sms_done_lucky') and not (r.connect::text like '%{tally}%');

update core.notify_rule r
   set connect = jsonb_insert(r.connect, '{2}', jsonb_build_object('title', '🎟 행운권 발행 금일 · 누적', 'description', '{tickets}'))
 where r.code = 'sms_done_lucky' and not (r.connect::text like '%{tickets}%');
