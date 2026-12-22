-- mvp_428 문자 링크 결과를 하루 한 장으로 (2026-12-22)
-- 전: 발송 묶음마다 24시간 뒤 결과 카드 한 장씩 (행운권 등록 완료 자동 문자는 한 사람에 한 장 → 하루 수십 장)
-- 후: 매일 오전 9시가 넘은 첫 tick 에 '어제(KST) 나간 문자'를 방별(문자 발송 방 · 행운권 방)로 한 장
--     문자(캠페인)별 줄 + 합계 · 링크 클릭 · 누른 사람의 클릭 뒤 30일 안 주문 · 캠페인 링크로 온 문의 (숫자 기준은 지금까지)
--     sms_result · sms_result_lucky 는 끔 · 발송 완료 카드는 그대로 (안내 문구만 바꿈)

create table if not exists crm.sms_daily_notice (
  day     date not null,
  room    text not null,           -- 'sms' | 'lucky'
  sent_at timestamptz not null default now(),
  info    jsonb,
  primary key (day, room)
);
alter table crm.sms_daily_notice enable row level security;

/* 하루 결과 숫자 — 알림은 보내지 않는다(시험용으로도 안전). 그날 나간 문자가 없으면 null */
create or replace function core.f_sms_daily_vars(p_day date, p_lucky boolean)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $$
declare v_from timestamptz := (p_day::timestamp at time zone 'Asia/Seoul');
        v_to   timestamptz := ((p_day + 1)::timestamp at time zone 'Asia/Seoul');
        v_costs jsonb; r jsonb; v_rate text; v_tk text;
begin
  select coalesce(c.last_check->'costs', '{}'::jsonb) into v_costs from core.sms_config c where c.id = 1;
  v_costs := coalesce(v_costs, '{}'::jsonb);

  with mm as (
    select m.id, coalesce(m.campaign, '') camp, m.kind, m.status, m.msg_type, m.created_at, m.buyer_key,
           regexp_match(m.body, '[?]([a-z0-9]{6})([a-z0-9]{6})(?![a-z0-9])') g
      from crm.sms_message m
     where m.created_at >= v_from and m.created_at < v_to and m.mode = 'live' and m.kind <> 'test'
       and (coalesce(m.campaign, '') ilike '%lucky%') = p_lucky
       and not exists (select 1 from crm.auto_send_queue q where q.is_test and q.result->>'batch_id' = m.batch_id::text)
  ), hh as (
    select mm.id, mm.camp, mm.kind, mm.status, mm.msg_type, mm.buyer_key, mm.g, count(h.slug) n, min(h.at) fa
      from mm left join crm.link_hit h on mm.g is not null and h.slug = mm.g[1] and h.tok = mm.g[2] and h.at >= mm.created_at
     group by mm.id, mm.camp, mm.kind, mm.status, mm.msg_type, mm.buyer_key, mm.g
  ), ob as (
    select hh.camp, o.source || ':' || o.order_no ok, o.net_amount amt
      from hh join core.orders o on o.buyer_key = hh.buyer_key and o.order_at >= hh.fa and o.order_at < hh.fa + interval '30 days'
                                and not o.is_test and o.net_amount > 0
     where hh.n > 0 and hh.buyer_key is not null
  ), obt as (
    select distinct on (ok) ok, amt from ob
  ), ag as (
    select hh.camp, max(hh.kind) kind,
           count(*) filter (where hh.status = 'sent') sent,
           count(*) filter (where hh.status in ('failed', 'blocked')) bad,
           round(coalesce(sum(case when hh.status = 'sent' then coalesce((v_costs->>hh.msg_type)::numeric, 0) end), 0) * 1.1) cost,
           count(*) filter (where hh.g is not null and hh.status = 'sent') tracked,
           count(*) filter (where hh.n > 0) clicked,
           coalesce(sum(hh.n), 0) clicks
      from hh group by hh.camp
  ), pc as (
    select ag.*,
           (select count(distinct ob.ok) from ob where ob.camp = ag.camp) orders,
           (select count(*) from crm.consult_live cl where ag.camp <> '' and cl.created_at >= v_from and core.f_consult_campaign(cl.raw_payload) = ag.camp) inq,
           coalesce((select a.label from crm.auto_rule a where 'auto_' || a.code = ag.camp),
                    (select cp.name from crm.campaign cp where cp.code = ag.camp), nullif(ag.camp, ''), '직접 발송') label
      from ag
  )
  select jsonb_build_object(
           'n_camp', count(*), 'sent', coalesce(sum(pc.sent), 0), 'bad', coalesce(sum(pc.bad), 0), 'cost', coalesce(sum(pc.cost), 0),
           'tracked', coalesce(sum(pc.tracked), 0), 'clicked', coalesce(sum(pc.clicked), 0), 'clicks', coalesce(sum(pc.clicks), 0),
           'inq', coalesce(sum(pc.inq), 0),
           'orders', (select count(*) from obt), 'amt', (select coalesce(sum(obt.amt), 0) from obt),
           'lines', string_agg(
             '• ' || pc.label || ' · ' || case pc.kind when 'auto' then '자동 문자' when 'campaign' then '발송 대상' else '직접 발송' end
             || ' — 성공 ' || to_char(pc.sent, 'FM999,999,990') || '건'
             || case when pc.bad > 0 then ' · 실패·차단 ' || pc.bad || '건' else '' end
             || ' · 링크 누른 사람 ' || pc.clicked || '명 / ' || to_char(pc.tracked, 'FM999,999,990') || '통 ('
             || case when pc.tracked > 0 then round(100.0 * pc.clicked / pc.tracked, 1) || '%' else '사람별 링크 없음' end || ')'
             || ' · 클릭 ' || pc.clicks || '회 · 구매 ' || pc.orders || '건 · 문의 ' || pc.inq || '건',
             E'\n' order by pc.sent desc, pc.label))
    into r from pc;

  if coalesce((r->>'n_camp')::int, 0) = 0 then return null; end if;

  v_rate := case when (r->>'tracked')::int > 0 then round(100.0 * (r->>'clicked')::int / (r->>'tracked')::int, 1) || '%' else '사람별 링크 없음' end;
  if p_lucky then
    select '어제 ' || to_char(count(*) filter (where k.issued_at >= v_from and k.issued_at < v_to), 'FM999,999,990') || '장('
           || to_char(count(distinct k.entrant_id) filter (where k.issued_at >= v_from and k.issued_at < v_to), 'FM999,999,990') || '명) · 지금까지 누적 '
           || to_char(count(*), 'FM999,999,990') || '장(' || to_char(count(distinct k.entrant_id), 'FM999,999,990') || '명)'
      into v_tk
      from ev.ticket k where k.void_at is null and not coalesce(ev.f_is_test(k.entrant_id), false);
  end if;

  return jsonb_build_object(
    'day', to_char(p_day, 'MM-DD') || '(' || (array['일','월','화','수','목','금','토'])[extract(dow from p_day)::int + 1] || ')',
    'sent', to_char((r->>'sent')::int, 'FM999,999,990'),
    'fail_txt', case when (r->>'bad')::int > 0 then ' · 실패·차단 ' || (r->>'bad') || '건' else '' end,
    'cost', to_char((r->>'cost')::numeric, 'FM999,999,990'),
    'clicked', to_char((r->>'clicked')::int, 'FM999,999,990'),
    'tracked', to_char((r->>'tracked')::int, 'FM999,999,990'),
    'clicks', to_char((r->>'clicks')::int, 'FM999,999,990'),
    'rate', v_rate,
    'orders', (r->>'orders'),
    'buy', case when (r->>'orders')::int > 0 then (r->>'orders') || '건 · ' || to_char((r->>'amt')::numeric, 'FM999,999,990') || '원 (클릭 뒤 30일 안 주문 · 지금까지)'
                else '아직 없음 (온라인 주문은 하루 다섯 번 몰아서 들어옵니다)' end,
    'inq', case when (r->>'inq')::int > 0 then '캠페인 링크로 온 문의 ' || (r->>'inq') || '건' else '없음' end,
    'lines', r->>'lines',
    'tickets', coalesce(v_tk, ''));
end $$;
revoke all on function core.f_sms_daily_vars(date, boolean) from public, anon, authenticated;

/* f_sms_notify_tick ② — 발송마다 24시간 결과 → 하루 한 장 */
do $mig$
declare d text; a int; z int;
        v_new text := $blk$  /* ② 하루 결과 (mvp_428) — 매일 오전 9시가 넘은 첫 tick 에 어제(KST) 나간 문자를 방별로 한 장 · 발송마다 24시간 결과 카드는 그만 */
  v_day := (now() at time zone 'Asia/Seoul')::date - 1;
  if extract(hour from now() at time zone 'Asia/Seoul') >= 9 then
    foreach v_lk in array array[false, true] loop
      exit when clock_timestamp() - v_t0 > interval '25 seconds';
      continue when exists (select 1 from crm.sms_daily_notice d where d.day = v_day and d.room = case when v_lk then 'lucky' else 'sms' end);
      begin
        v_vars := core.f_sms_daily_vars(v_day, v_lk);
        if v_vars is not null then
          perform core.f_notify(case when v_lk then 'sms.daily.lucky' else 'sms.daily' end, v_vars);
          v_res := v_res + 1;
        end if;
        insert into crm.sms_daily_notice (day, room, info) values (v_day, case when v_lk then 'lucky' else 'sms' end, coalesce(v_vars, '{"none": true}'::jsonb))
        on conflict do nothing;
      exception when others then
        insert into crm.sms_daily_notice (day, room, info) values (v_day, case when v_lk then 'lucky' else 'sms' end, jsonb_build_object('error', left(sqlerrm, 300)))
        on conflict do nothing;
      end;
    end loop;
  end if;


  /* ③$blk$;
begin
  d := pg_get_functiondef('core.f_sms_notify_tick'::regproc);
  if position('mvp_428' in d) > 0 then raise notice 'mvp_428 이미 반영'; return; end if;
  a := position(E'  for b in\n    select x.* from crm.sms_batch_notice x' in d);
  z := position(E'  /* ③' in d);
  if a = 0 or z = 0 or z < a then raise exception 'f_sms_notify_tick 모양이 예상과 다릅니다 (a=%, z=%)', a, z; end if;
  d := left(d, a - 1) || v_new || substr(d, z + length(E'  /* ③'));
  if position('v_low int := 0;' in d) = 0 then raise exception 'declare 줄을 찾지 못했습니다'; end if;
  d := replace(d, 'v_low int := 0;', 'v_low int := 0; v_day date; v_lk boolean;');
  execute d;
end $mig$;

/* 알림 규칙 — 하루 결과 2개 추가 · 24시간 결과 2개 끄기 · 완료 카드 안내 문구 */
insert into core.notify_rule (code, event, label, template, connect, channel_code, color, sort, note, enabled, cond)
select v.code, v.event, v.label,
       '📈 어제({day}) 문자 링크 결과 · 성공 {sent}건{fail_txt} · 링크 클릭 {clicked}명 ({rate}) · 구매 {orders}건',
       jsonb_build_array(
         jsonb_build_object('title', '📨 문자별', 'description', '{lines}'),
         jsonb_build_object('title', '🔗 링크 클릭 (합계)', 'description', '누른 사람 {clicked}명 / 사람별 링크 문자 {tracked}통 ({rate}) · 총 클릭 {clicks}회'),
         jsonb_build_object('title', '🛒 구매 (링크를 누른 사람)', 'description', '{buy}'),
         jsonb_build_object('title', '💬 문의', 'description', '{inq}'),
         jsonb_build_object('title', '💰 비용', 'description', '{cost}원 (부가세 포함)'),
         jsonb_build_object('title', '🎟 행운권 발행', 'description', '{tickets}'),
         jsonb_build_object('title', '🔗 확인', 'description', '[발송 결과 보기](https://db.samsungat.co.kr/admin.html#sms) · [발송 링크 관리](https://db.samsungat.co.kr/admin.html#utm) · 클릭·구매·문의는 보낸 뒤부터 지금까지')),
       v.ch, '#1428A0', v.sort, v.note, true, '{}'::jsonb
  from (values
    ('sms_daily', 'sms.daily', '문자 링크 하루 결과', 'jandi_sms', 21,
     '매일 오전 9시가 넘은 첫 tick 에 어제(KST) 나간 문자(행운권 제외)를 한 장 — 문자별 줄 + 합계 (core.f_sms_daily_vars, mvp_428)'),
    ('sms_daily_lucky', 'sms.daily.lucky', '행운권 문자 하루 결과', 'jandi_lucky', 24,
     '캠페인 이름에 lucky 가 든 문자 — 행운권 방으로 하루 한 장 (mvp_428)')
  ) v(code, event, label, ch, sort, note)
 where not exists (select 1 from core.notify_rule x where x.code = v.code);

update core.notify_rule set enabled = false, note = note || ' · mvp_428 부터 끔 → sms_daily(_lucky) 하루 한 장'
 where code in ('sms_result', 'sms_result_lucky') and enabled;

update core.notify_rule
   set connect = (select jsonb_agg(case when e->>'title' = '🔗 확인'
                                        then jsonb_set(e, '{description}', to_jsonb(replace(e->>'description', '24시간 뒤 링크 클릭·구매 결과를 한 번 더 보냅니다', '링크 클릭·구매 결과는 다음 날 오전 9시에 하루치를 한 장으로 보냅니다')))
                                        else e end order by o)
                    from jsonb_array_elements(connect) with ordinality t(e, o))
 where code in ('sms_done', 'sms_done_lucky');

/* 어제 것은 이미 발송마다 24시간 결과가 나갔으니 하루 결과를 또 보내지 않는다 */
insert into crm.sms_daily_notice (day, room, info)
select (now() at time zone 'Asia/Seoul')::date - 1, r, '{"skip": "mvp_428 도입 전 — 발송마다 24시간 결과로 이미 보냄"}'::jsonb
  from unnest(array['sms', 'lucky']) r
on conflict do nothing;
