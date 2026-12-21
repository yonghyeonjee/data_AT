-- 파일 번호 mvp_419 (main 번호 겹침으로 머지 때 바꿈) · DB 적용 이름은 mvp_416_lucky_jandi_room_report
-- mvp_416 행운권 잔디 방 (2026-12-21 사용자 지정 주소)
--  ① 행운권 문자(캠페인 이름에 lucky) 발송 완료·24시간 결과 카드 → 잔디 '행운권' 방(jandi_lucky) · 다른 문자는 그대로 jandi_sms
--  ② 매일 23:59 오늘 하루 행운권 신청자 수 · 09:30 00:00~09:29 신청 내용 (ev.f_lucky_report)
--  DB 적용 이름: mvp_416_lucky_jandi_room_report

insert into core.notify_channel (code, label, kind, endpoint, enabled, note, sort)
values ('jandi_lucky', '잔디 · 행운권', 'jandi', 'https://wh.jandi.com/connect-api/webhook/28415825/307b602f1ab85621c6450ad8eb9d0759', true,
        '행운권 문자 발송 알림 · 매일 23:59 하루 신청자 수 · 09:30 밤사이 신청 내용 (mvp_416, 2026-12-21 사용자 지정 주소)', 65)
on conflict (code) do update set endpoint = excluded.endpoint, enabled = true, label = excluded.label, note = excluded.note;

/* ① 문자 카드 — 기존 sms_done / sms_result 와 같은 모양, 방만 다르다 */
insert into core.notify_rule (code, label, event, channel_code, enabled, template, cond, note, sort, connect, color)
select 'sms_done_lucky', '행운권 문자 발송 완료', 'sms.done.lucky', 'jandi_lucky', true, template, cond,
       '캠페인 이름에 lucky 가 든 문자(행운권 등록 완료 자동 문자 등) — sms_done 대신 행운권 방으로 (mvp_416)', 23, connect, color
  from core.notify_rule where code = 'sms_done'
on conflict (code) do nothing;
insert into core.notify_rule (code, label, event, channel_code, enabled, template, cond, note, sort, connect, color)
select 'sms_result_lucky', '행운권 문자 24시간 결과', 'sms.result.lucky', 'jandi_lucky', true, template, cond,
       '캠페인 이름에 lucky 가 든 문자 — sms_result 대신 행운권 방으로 (mvp_416)', 24, connect, color
  from core.notify_rule where code = 'sms_result'
on conflict (code) do nothing;

do $mig$
declare v text;
begin
  select pg_get_functiondef('core.f_sms_notify_tick()'::regprocedure) into v;
  if position('sms.done.lucky' in v) = 0 then
    if position($q$perform core.f_notify('sms.done', v_vars);$q$ in v) = 0
       or position($q$perform core.f_notify('sms.result', v_vars);$q$ in v) = 0 then
      raise exception 'f_sms_notify_tick 모양이 예상과 다름';
    end if;
    v := replace(v, $q$perform core.f_notify('sms.done', v_vars);$q$,
      $q$perform core.f_notify(case when coalesce(b.campaign,'') ilike '%lucky%' then 'sms.done.lucky' else 'sms.done' end, v_vars);   /* mvp_416 행운권 방 */$q$);
    v := replace(v, $q$perform core.f_notify('sms.result', v_vars);$q$,
      $q$perform core.f_notify(case when coalesce(v_camp,'') ilike '%lucky%' then 'sms.result.lucky' else 'sms.result' end, v_vars);   /* mvp_416 행운권 방 */$q$);
    execute v;
  end if;
end $mig$;

/* ② 하루 요약 — p_kind 'day' = 오늘 00:00~지금(23:59 실행) · 'am' = 오늘 00:00~09:29 (09:30 실행) */
create or replace function ev.f_lucky_report(p_kind text default 'day', p_test boolean default false)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public' as $f$
declare
  v_ev int := ev.f_cur();
  v_d date := (now() at time zone 'Asia/Seoul')::date;
  v_t0 timestamptz := (v_d::timestamp) at time zone 'Asia/Seoul';
  v_t1 timestamptz;
  v_n int; v_ok int; v_mk int; v_tot int; v_ok_tot int; v_t_tot int;
  v_paths text; v_tk text; v_clk text; v_list text; v_more int; v_vars jsonb; v_cnt int;
begin
  if p_kind not in ('day', 'am') then raise exception 'p_kind 는 day 또는 am'; end if;
  v_t1 := case when p_kind = 'am' then v_t0 + interval '9 hours 30 minutes' else now() end;

  create temp table if not exists _lk_rep (id bigint, at timestamptz, name text, ph4 text, path text, staff text, ok boolean, mk boolean, need text) on commit drop;
  truncate _lk_rep;
  insert into _lk_rep
  select e.id, e.created_at, e.name, right(regexp_replace(coalesce(e.phone,''), '\D', '', 'g'), 4),
         case when e.qr_staff is not null then '매장 QR' when not coalesce(e.self_reg, false) then '직원 등록' else coalesce(e.channel, '온라인') end,
         (select s.name from core.staff s where s.id = e.qr_staff),
         coalesce((ev.f_ok(e.id)->>'ok')::boolean, false), coalesce(e.marketing_ok, false),
         case when coalesce((ev.f_ok(e.id)->>'detail')::boolean, false) then '' else '관심 상품군·주소 미등록' end
    from ev.entrant e
   where e.event_id = v_ev and e.created_at >= v_t0 and e.created_at < v_t1;

  select count(*), count(*) filter (where ok), count(*) filter (where mk) into v_n, v_ok, v_mk from _lk_rep;
  select string_agg(path || ' ' || c || '명', ' · ' order by c desc) into v_paths from (select path, count(*) c from _lk_rep group by 1) z;

  select count(*), count(*) filter (where coalesce((ev.f_ok(e.id)->>'ok')::boolean, false)) into v_tot, v_ok_tot from ev.entrant e where e.event_id = v_ev;
  select count(*) into v_t_tot from ev.ticket t where t.event_id = v_ev and t.void_at is null;
  select string_agg(nm || ' ' || c || '장', ' · ' order by c desc) into v_tk
    from (select case t.stage when 'join' then '등록' when 'consult' then '상담 완료' when 'reserve' then '사전예약' when 'buy' then '구매 완료' else coalesce(t.stage, t.reason, '기타') end nm, count(*) c
            from ev.ticket t where t.event_id = v_ev and t.void_at is null and t.issued_at >= v_t0 and t.issued_at < v_t1 group by 1) z;

  /* 행운권 링크(캠페인 이름에 lucky) 클릭 — 출처별 */
  select string_agg(src || ' ' || c || '회', ' · ' order by c desc) into v_clk
    from (select case l.utm_source when 'wevity' then '위비티' when 'supertoday' then '슈퍼투데이' when 'eventskr' then '이벤트코리아' when 'tipping' then '티핑'
                   when 'samsungsh' then '시흥몰' when 'gudok' then '구독센터' when 'crm_auto' then '등록 완료 문자' when 'small' then '스몰' when 'atmall' then '앳몰'
                   else coalesce(l.utm_source, l.campaign) end src, count(*) c
            from crm.link_hit h join crm.link l on l.slug = h.slug
           where l.campaign ilike '%lucky%' and h.at >= v_t0 and h.at < v_t1 group by 1 order by 2 desc limit 8) z;

  select count(*) into v_cnt from _lk_rep;
  select string_agg('• ' || to_char(at at time zone 'Asia/Seoul', 'HH24:MI') || ' ' || left(name, 1) || repeat('○', greatest(length(name) - 1, 1))
                    || case when ph4 <> '' then ' (…' || ph4 || ')' else '' end || ' · ' || path || coalesce(' · ' || staff, '')
                    || ' · ' || case when ok then '추첨 대상' when not mk then '마케팅 미동의' else nullif(need, '') end, E'\n' order by at)
    into v_list from (select * from _lk_rep order by at limit 30) z;
  v_more := greatest(v_cnt - 30, 0);

  v_vars := jsonb_build_object(
    'test', case when p_test then '[시험] ' else '' end,
    'date', to_char(v_d, 'MM-DD') || ' (' || (array['일','월','화','수','목','금','토'])[extract(dow from v_d)::int + 1] || ')',
    'range', case when p_kind = 'am' then '00:00 ~ 09:29' else '00:00 ~ ' || to_char(v_t1 at time zone 'Asia/Seoul', 'HH24:MI') end,
    'n', v_n::text, 'ok_n', v_ok::text, 'mk_n', v_mk::text,
    'paths', coalesce(v_paths, '없음'), 'tickets', coalesce(v_tk, '없음'), 'clicks', coalesce(v_clk, '없음'),
    'total', v_tot::text, 'ok_total', v_ok_tot::text, 't_total', v_t_tot::text,
    'list', coalesce(v_list, '신청 없음') || case when v_more > 0 then E'\n… 외 ' || v_more || '명' else '' end);

  perform core.f_notify(case when p_kind = 'am' then 'lucky.morning' else 'lucky.daily' end, v_vars);
  return v_vars;
end $f$;
revoke all on function ev.f_lucky_report(text, boolean) from public, anon, authenticated;

insert into core.notify_rule (code, label, event, channel_code, enabled, template, cond, note, sort, connect, color) values
('lucky_daily', '행운권 하루 신청자 수 (23:59)', 'lucky.daily', 'jandi_lucky', true,
 '{test}🍀 행운권 오늘 신청 {n}명 · {date} · 누적 {total}명', '{}'::jsonb,
 '매일 23:59 — 오늘 00:00~23:59 신청자 수 · 경로 · 지급 행운권 · 링크 클릭 · 누적 (ev.f_lucky_report day, mvp_416)', 66,
 '[{"title":"📊 오늘 신청 ({range})","description":"{n}명 · 추첨 대상 {ok_n}명 · 마케팅 동의 {mk_n}명"},
   {"title":"🧭 경로","description":"{paths}"},
   {"title":"🎟️ 오늘 지급 행운권","description":"{tickets}"},
   {"title":"🔗 오늘 행운권 링크 클릭","description":"{clicks}"},
   {"title":"📈 누적","description":"신청 {total}명 · 추첨 대상 {ok_total}명 · 행운권 {t_total}장 · [행운권 현황](https://db.samsungat.co.kr/admin.html#lucky)"}]'::jsonb,
 '#16A34A'),
('lucky_morning', '행운권 밤사이 신청 (09:30)', 'lucky.morning', 'jandi_lucky', true,
 '{test}🌅 행운권 밤사이 신청 {n}명 · {date} {range}', '{}'::jsonb,
 '매일 09:30 — 오늘 00:00~09:29 신청 내용 목록 (ev.f_lucky_report am, mvp_416)', 67,
 '[{"title":"📋 신청 목록","description":"{list}"},
   {"title":"📊 요약","description":"{n}명 · 추첨 대상 {ok_n}명 · 마케팅 동의 {mk_n}명 · {paths}"},
   {"title":"🎟️ 지급 행운권","description":"{tickets}"},
   {"title":"🔗 행운권 링크 클릭","description":"{clicks}"},
   {"title":"📈 누적","description":"신청 {total}명 · 추첨 대상 {ok_total}명 · 행운권 {t_total}장 · [행운권 현황](https://db.samsungat.co.kr/admin.html#lucky)"}]'::jsonb,
 '#D97706')
on conflict (code) do update set template = excluded.template, connect = excluded.connect, channel_code = excluded.channel_code, note = excluded.note, enabled = true;

/* pg_cron 은 UTC — 23:59 KST = 14:59 UTC · 09:30 KST = 00:30 UTC */
select cron.unschedule(jobid) from cron.job where jobname in ('lucky-report-day', 'lucky-report-am');
select cron.schedule('lucky-report-day', '59 14 * * *', $$select ev.f_lucky_report('day')$$);
select cron.schedule('lucky-report-am', '30 0 * * *', $$select ev.f_lucky_report('am')$$);
