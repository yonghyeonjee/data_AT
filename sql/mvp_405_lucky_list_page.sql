-- mvp_405 store 행운권 탭 — 참여 고객 목록 검색 · 거르기 · 쪽 나누기 + 휴대폰 번호 전체 보기 (2026-12-21 사용자 지시)
--   목록: 전에는 최근 40명까지만(ev.f_staff_rows). 이제 거르기별 개수와 전체 개수를 주고 쪽으로 나눔.
--   거르기: all 전체 · ok 추첨 대상 · notok 추첨 대상 아님 · dps DPS 등록(수집 데이터 또는 직원 [DPS 등록 완료])
--           · nodps DPS 미등록 · need DPS 등록 필요(가입 동의 · 오늘 가입인데 아직 미등록) · today 오늘 참여
--           · consult 구독 문의로 넘김 · win 당첨(추첨 뒤)
--   번호 전체 보기: 고객 정보 재확인 규칙(core.f_store_pii) — 60분 안에 비밀번호를 다시 넣은 담당자만, 접근 기록 남김.
--   fn_store_lucky(옛 화면용)는 그대로 둠.
--   담당자 (2026-12-21 "매장에서는 등록한 담당자가 있을거 아냐 · store에서 구분해서 볼 수 있게"):
--     등록 = self 고객 직접(온라인 화면) / staff 직원 등록
--     담당 = 직원 등록이면 등록한 직원 · 고객 직접이면 처음 행운권을 준 직원(상담 완료 등) · 없으면 구독 문의 담당(crm.consult.handler) · 없으면 담당 없음
--     거르기 self · staff · mine(내가 담당) · 담당자 고르기 p_own('' 전체 · '-' 담당 없음 · 이름) · 담당자별 수 owners

create or replace function ev.f_owner(p_ent bigint) returns text
language sql stable security definer set search_path to 'pg_catalog', 'public' as $function$
  select coalesce(
    case when not coalesce(n.self_reg,false) and coalesce(n.created_by,'') not in ('', '고객 직접') then n.created_by end,
    (select t.issued_by from ev.ticket t where t.entrant_id = n.id and t.void_at is null
        and exists (select 1 from core.staff s where s.name = t.issued_by) order by t.issued_at, t.id limit 1),   -- 직원만 ('고객 화면' · '시험 초기화' 제외)
    (select nullif(c.handler,'') from crm.consult c where c.id = n.consult_id))
  from ev.entrant n where n.id = p_ent
$function$;
revoke all on function ev.f_owner(bigint) from public, anon, authenticated;

create or replace function ev.f_staff_list(p_ev integer, p_q text, p_flt text, p_limit integer, p_offset integer,
                                           p_me text default null, p_own text default null)
returns jsonb language sql stable security definer set search_path to 'pg_catalog', 'public' as $function$
  with q as (select nullif(btrim(coalesce(p_q,'')),'') s, nullif(ev.f_phone(p_q),'') d),
  base as (
    select n.id, n.created_at, n.consult_id, n.member_consent, n.member_answer, n.dps_done_at,
           coalesce(n.self_reg,false) self, ev.f_owner(n.id) own,
           greatest(n.created_at,
             coalesce((select max(greatest(s.granted_at, coalesce(s.used_at, s.granted_at))) from ev.spin s where s.entrant_id=n.id), n.created_at),
             coalesce((select max(t.issued_at) from ev.ticket t where t.entrant_id=n.id), n.created_at)) last_at,
           ev.f_ok(n.id) ok,
           coalesce((ev.f_dps(pii.f_get('ev.entrant', n.id::text, 'phone'))->>'reg')::boolean, false) reg,
           exists (select 1 from ev.ticket t where t.entrant_id=n.id and t.void_at is null and t.draw_rank > 0) win
      from ev.entrant n, q
     where n.event_id = p_ev
       and (q.s is null or n.name ilike '%'||q.s||'%' or (q.d is not null and char_length(q.d) >= 4 and pii.f_hit('ev.entrant', n.id::text, 'phone', q.d))
            or exists (select 1 from ev.ticket t where t.entrant_id=n.id and q.s ~ '^\d{1,6}$' and t.no = q.s::int))
  ),
  o as (select * from base b where coalesce(p_own,'') = '' or (p_own = '-' and b.own is null) or b.own = p_own),
  f as (
    select b.id, b.last_at, b.own, b.self, array_remove(array[
             'all',
             case when (b.ok->>'ok')::boolean then 'ok' else 'notok' end,
             case when b.reg or b.dps_done_at is not null then 'dps' else 'nodps' end,
             case when (b.member_consent or b.member_answer = 'join') and not (b.ok->>'member')::boolean then 'need' end,
             case when (b.created_at at time zone 'Asia/Seoul')::date = ev.f_today() then 'today' end,
             case when b.consult_id is not null then 'consult' end,
             case when b.win then 'win' end,
             case when b.self then 'self' else 'staff' end,
             case when p_me is not null and b.own = p_me then 'mine' end], null) tags
      from o b
  ),
  pick as (select id, last_at from f where coalesce(nullif(p_flt,''),'all') = any(tags)),
  pg as (select id, last_at from pick order by last_at desc, id desc
          limit greatest(1, least(coalesce(p_limit, 20), 100)) offset greatest(0, coalesce(p_offset, 0)))
  select jsonb_build_object(
    'total',  (select count(*) from pick),
    'counts', (select coalesce(jsonb_object_agg(t, c), '{}'::jsonb) from (select unnest(tags) t, count(*) c from f group by 1) z),
    'owners', (select coalesce(jsonb_object_agg(k, c), '{}'::jsonb) from (select coalesce(own, '-') k, count(*) c from base group by 1) z),
    'rows',   (select coalesce(jsonb_agg(ev.f_me(pg.id, true) || jsonb_build_object('owner', f.own, 'self', f.self)
                                         order by pg.last_at desc, pg.id desc), '[]'::jsonb) from pg join f on f.id = pg.id))
$function$;
revoke all on function ev.f_staff_list(integer,text,text,integer,integer,text,text) from public, anon, authenticated;

create or replace function public.fn_store_lucky_list(p_code text, p_q text default null, p_flt text default 'all',
                                                      p_limit integer default 20, p_offset integer default 0, p_own text default null)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public' as $function$
declare v_me text := core.f_staff(p_code); v_ev int := ev.f_cur();
begin
  if v_me is null then raise exception '권한이 없습니다' using errcode='42501'; end if;
  if v_ev is null then return jsonb_build_object('event',null,'rows','[]'::jsonb,'total',0,'counts','{}'::jsonb); end if;
  return jsonb_build_object('event', ev.f_pub(v_ev) || jsonb_build_object('expect_tickets',(select expect_tickets from ev.event where id=v_ev)),
                            'stats', ev.f_stats(v_ev), 'me', v_me)
         || ev.f_staff_list(v_ev, p_q, p_flt, p_limit, p_offset, v_me, p_own);
end $function$;
revoke all on function public.fn_store_lucky_list(text,text,text,integer,integer,text) from public;
grant execute on function public.fn_store_lucky_list(text,text,text,integer,integer,text) to anon, authenticated;

create or replace function public.fn_store_lucky_phone(p_code text, p_id bigint)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public' as $function$
declare v_me text := core.f_staff(p_code); v_ph text;
begin
  if v_me is null then raise exception '권한이 없습니다' using errcode='42501'; end if;
  if not exists (select 1 from ev.entrant where id = p_id) then raise exception '참여 고객을 찾지 못했습니다' using errcode='22023'; end if;
  perform core.f_store_pii(v_me, 'lucky_phone', 1);   -- 60분 안에 비밀번호를 다시 넣지 않았으면 [REAUTH]
  v_ph := ev.f_phone(pii.f_get('ev.entrant', p_id::text, 'phone'));
  return jsonb_build_object('id', p_id, 'phone', v_ph);
end $function$;
revoke all on function public.fn_store_lucky_phone(text,bigint) from public;
grant execute on function public.fn_store_lucky_phone(text,bigint) to anon, authenticated;
