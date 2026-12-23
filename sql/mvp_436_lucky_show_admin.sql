-- mvp_436 행운권 추첨 발표 화면(/lucky/?show=draw)은 관리자만
-- 발표 화면은 이제 fn_lucky_info(누구나) 대신 이 함수로 읽는다 — 관리자 화면에서 로그인한 브라우저(같은 주소 db.samsungat.co.kr)의 세션으로 부름
-- 돌려주는 내용은 fn_lucky_info 와 같다 (ev.f_pub). 고객 화면(fn_lucky_info)은 그대로.

create or replace function public.fn_lucky_show(p_event integer default null)
returns jsonb
language plpgsql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare v int := coalesce(p_event, ev.f_cur());
begin
  if core.f_role() <> 'admin' then
    raise exception '추첨 발표 화면은 관리자만 열 수 있습니다' using errcode = '42501';
  end if;
  if v is null then return jsonb_build_object('ok', false, 'error', '진행 중인 이벤트가 없습니다'); end if;
  return jsonb_build_object('ok', true, 'event', ev.f_pub(v));
end $function$;

revoke all on function public.fn_lucky_show(integer) from public, anon;
grant execute on function public.fn_lucky_show(integer) to authenticated;

-- store 행운권 탭 위 요약(오늘 · 전체(추첨 대상) · 상담 연결 · D-day)용: 상담 연결 수
--   상담 연결 = 참여 고객 중 상담 완료 · 구매 예약 · 구매 완료 행운권을 받았거나 구독 문의 (행운권)이 있는 고객 (사람 수, 시험 번호 제외)
--   consult_link_today = 오늘 그 행운권을 받았거나 오늘 구독 문의가 생긴 고객
create or replace function ev.f_stats(p_ev integer)
 returns jsonb
 language sql
 stable security definer
 set search_path to 'pg_catalog', 'public'
as $function$
  with n as (select n.*, ev.f_ok(n.id) ok from ev.entrant n where n.event_id = p_ev and not ev.f_is_test(n.id)),
  lk as (
    select n.id,
           exists (select 1 from ev.ticket t where t.entrant_id = n.id and t.event_id = p_ev and t.void_at is null and t.stage in ('consult','reserve','buy'))
             or n.consult_id is not null as linked,
           exists (select 1 from ev.ticket t where t.entrant_id = n.id and t.event_id = p_ev and t.void_at is null and t.stage in ('consult','reserve','buy')
                      and (t.issued_at at time zone 'Asia/Seoul')::date = ev.f_today())
             or exists (select 1 from crm.consult c where c.id = n.consult_id and (c.created_at at time zone 'Asia/Seoul')::date = ev.f_today()) as linked_today
      from n)
  select jsonb_build_object(
    'entrants', (select count(*) from n),
    'entrants_today', (select count(*) from n where (created_at at time zone 'Asia/Seoul')::date = ev.f_today()),
    'self_reg', (select count(*) from n where self_reg),
    'marketing_ok', (select count(*) from n where marketing_ok),
    'detail', (select count(*) from n where detail_at is not null),
    'member', (select count(*) from n where (ok->>'member')::boolean),
    'eligible', (select count(*) from n where (ok->>'ok')::boolean),
    'consult_req', (select count(*) from n where consult_id is not null),
    'consult_link', (select count(*) from lk where linked),
    'consult_link_today', (select count(*) from lk where linked_today),
    'dps_need', (select count(*) from n where (member_consent or member_answer='join') and not (ok->>'member')::boolean),
    'member_consent', (select count(*) from n where member_consent),
    'dps_done', (select count(*) from n where dps_done_at is not null),
    'by_channel', (select coalesce(jsonb_object_agg(k, c), '{}'::jsonb) from (select coalesce(channel, case when self_reg then '온라인' else '방문' end) k, count(*) c from n group by 1) z),
    'by_src', (select coalesce(jsonb_agg(jsonb_build_array(k, c) order by c desc, k), '[]'::jsonb) from (select ev.f_src_label(src) k, count(*) c from n where src is not null group by 1) z),
    'tickets', (select count(*) from ev.ticket t where t.event_id=p_ev and t.void_at is null and not ev.f_is_test(t.entrant_id)),
    'tickets_today', (select count(*) from ev.ticket t where t.event_id=p_ev and t.void_at is null and not ev.f_is_test(t.entrant_id) and (t.issued_at at time zone 'Asia/Seoul')::date = ev.f_today()),
    'tickets_eligible', (select count(*) from ev.ticket t join n on n.id = t.entrant_id where t.void_at is null and (n.ok->>'ok')::boolean),
    'by_month', (select coalesce(jsonb_object_agg(ym, s), '{}'::jsonb) from (
        select ym, jsonb_object_agg(stage, c) s from (select t.ym, coalesce(t.stage,'join') stage, count(*) c from ev.ticket t
          where t.event_id=p_ev and t.void_at is null and not ev.f_is_test(t.entrant_id) group by 1,2) a group by ym) b)
  ) $function$;
