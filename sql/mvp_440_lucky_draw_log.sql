-- mvp_440 행운권 추첨 기록 — 추첨 · 발표 · 되돌리기를 그때그때 DB(ev.draw_log)에 남기고 잔디 행운권 방(jandi_lucky)에 카드
--   추첨(fn_lucky_draw_run · 관리자 [추첨하기])  → 당첨 줄마다 'draw' 기록 + 카드 1장 (당첨자 이름은 넣지 않음 — 매장 발표 전이라)
--   발표(fn_lucky_announce · 추첨 발표 화면에서 등수 결과가 열릴 때) → 그 등수 당첨 줄마다 'announce' 기록 + 카드 1장
--       같은 추첨의 같은 당첨을 두 번 발표해도(새로 고침 · [처음부터]) 기록 · 카드는 처음 한 번만
--   되돌리기(fn_lucky_draw_reset) → 'reset' 기록(되돌린 당첨 목록) + 카드 1장
--   담당자 화면(store) 행운권 탭: fn_store_lucky_wins — 발표된 등수만 당첨자 표시 · 발표 전 등수는 '발표 전'

create table if not exists ev.draw_log (
  id         bigserial primary key,
  event_id   integer not null references ev.event(id),
  kind       text not null check (kind in ('draw','announce','reset')),
  rank       integer,
  ticket_id  bigint references ev.ticket(id) on delete set null,
  entrant_id bigint,
  ticket_no  integer,
  by         text,
  at         timestamptz not null default now(),
  note       jsonb
);
create index if not exists draw_log_ev_idx on ev.draw_log (event_id, kind, at);
create index if not exists draw_log_ticket_idx on ev.draw_log (ticket_id, kind);
alter table ev.draw_log enable row level security;
revoke all on ev.draw_log from public, anon, authenticated;
revoke all on sequence ev.draw_log_id_seq from public, anon, authenticated;
comment on table ev.draw_log is '행운권 추첨 기록 (mvp_440) — draw 추첨 · announce 발표 화면 공개 · reset 되돌리기';

/* ── 잔디 카드 3종 (행운권 방) ── */
insert into core.notify_rule (code, label, event, channel_code, enabled, template, cond, note, sort, connect, color) values
('lucky_drawn', '행운권 추첨 완료', 'lucky.drawn', 'jandi_lucky', true,
 '🎲 행운권 추첨 완료 · 당첨 {n}명 · {at}', '{}'::jsonb,
 '관리자 [추첨하기](fn_lucky_draw_run) 때 한 장 — 당첨자 이름은 매장 발표 전이라 넣지 않음 (mvp_440)', 68,
 '[{"title":"🏆 경품","description":"{prizes}"},{"title":"👤 추첨","description":"{by} · 추첨 대상 고객 {ok_n}명 · 행운권 {t_n}장 · 1인 1경품"},{"title":"📺 발표","description":"당첨자는 매장 추첨 발표 화면에서 5등부터 공개 · 발표할 때마다 이 방에 카드 · [발표 기록 보기](https://db.samsungat.co.kr/store)"}]'::jsonb,
 '#1428A0'),
('lucky_announce', '행운권 당첨 발표', 'lucky.announce', 'jandi_lucky', true,
 '🎉 {rank}등 당첨 발표 · {prize} · 행운권 No.{no}', '{}'::jsonb,
 '추첨 발표 화면에서 등수 결과가 열릴 때(fn_lucky_announce) — 같은 당첨은 처음 한 번만 (mvp_440)', 69,
 '[{"title":"👤 당첨 고객","description":"{name} 고객님 · 뒷번호 {p4} · 행운권 {tk}장 중 1장"},{"title":"🕒 발표","description":"{at} · 발표 화면 {by}"},{"title":"📋 다음","description":"{left} · 경품 안내 연락 · [당첨자 보기](https://db.samsungat.co.kr/store)"}]'::jsonb,
 '#B5141F'),
('lucky_reset', '행운권 추첨 되돌림', 'lucky.reset', 'jandi_lucky', true,
 '↩️ 행운권 추첨 되돌림 · {at}', '{}'::jsonb,
 '관리자 [다시 추첨](fn_lucky_draw_reset) 때 한 장 (mvp_440)', 70,
 '[{"title":"👤 되돌림","description":"{by} · 되돌린 당첨 {n}명 · 발표된 등수 {ann}개 · 다시 추첨할 수 있음"}]'::jsonb,
 '#6B7280')
on conflict (code) do update set label=excluded.label, event=excluded.event, channel_code=excluded.channel_code, enabled=excluded.enabled,
  template=excluded.template, note=excluded.note, sort=excluded.sort, connect=excluded.connect, color=excluded.color;

/* ── 추첨 — 기존 그대로 + 기록 · 카드 ── */
create or replace function public.fn_lucky_draw_run(p_event integer, p_one_per_person boolean default true)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare e ev.event; p jsonb; v_t bigint; n int := 0; v_ok bigint[]; v_by text; v_prz text;
begin
  if core.f_role() <> 'admin' then raise exception '추첨은 관리자만 할 수 있습니다' using errcode='42501'; end if;
  select * into e from ev.event where id = p_event for update;
  if e.id is null then raise exception '회차를 찾지 못했습니다' using errcode='22023'; end if;
  if e.drawn_at is not null then raise exception '이미 추첨했습니다 (%)', to_char(e.drawn_at at time zone 'Asia/Seoul','MM-DD HH24:MI') using errcode='22023'; end if;
  select array_agg(n.id) into v_ok from ev.entrant n where n.event_id = e.id and not ev.f_is_test(n.id) and (ev.f_ok(n.id)->>'ok')::boolean;
  for p in select x from jsonb_array_elements(e.draw_prizes) x order by (x->>'rank')::int loop
    for k in 1..coalesce((p->>'qty')::int,1) loop
      select t.id into v_t from ev.ticket t
       where t.event_id = e.id and t.void_at is null and t.draw_rank is null and t.entrant_id = any(coalesce(v_ok,'{}'))
         and (not p_one_per_person or not exists (select 1 from ev.ticket w where w.event_id = e.id and w.entrant_id = t.entrant_id and w.draw_rank is not null))
       order by random() limit 1;
      exit when v_t is null;
      update ev.ticket set draw_rank = (p->>'rank')::int where id = v_t; n := n + 1;
    end loop;
  end loop;
  if n = 0 then raise exception '추첨 대상 고객의 행운권이 없습니다 (세부 내용 · 삼성멤버십 · 마케팅 동의 확인)' using errcode='22023'; end if;
  v_by := coalesce(auth.jwt()->>'email','admin');
  update ev.event set drawn_at = now(), drawn_by = v_by where id = e.id;

  insert into ev.draw_log (event_id, kind, rank, ticket_id, entrant_id, ticket_no, by)
  select e.id, 'draw', t.draw_rank, t.id, t.entrant_id, t.no, v_by
    from ev.ticket t where t.event_id = e.id and t.draw_rank is not null and t.void_at is null order by t.draw_rank desc, t.no;

  select string_agg(format('%s등 %s', (x->>'rank'), x->>'label'), ' · ' order by (x->>'rank')::int desc) into v_prz
    from jsonb_array_elements(e.draw_prizes) x;
  perform core.f_notify('lucky.drawn', jsonb_build_object(
    'n', n, 'at', to_char(now() at time zone 'Asia/Seoul', 'MM-DD HH24:MI'), 'by', v_by, 'prizes', coalesce(v_prz,''),
    'ok_n', coalesce(array_length(v_ok,1),0),
    't_n', (select count(*) from ev.ticket t where t.event_id = e.id and t.void_at is null and t.entrant_id = any(coalesce(v_ok,'{}')))));
  return public.fn_lucky_admin(e.id, null);
end $function$;

/* ── 되돌리기 — 기존 그대로 + 기록 · 카드 ── */
create or replace function public.fn_lucky_draw_reset(p_event integer, p_confirm text)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare e ev.event; v_by text := coalesce(auth.jwt()->>'email','admin'); v_n int; v_ann int; v_w jsonb;
begin
  if core.f_role() <> 'admin' then raise exception '관리자만 되돌릴 수 있습니다' using errcode='42501'; end if;
  if coalesce(p_confirm,'') <> '다시 추첨' then raise exception '확인 글자가 맞지 않습니다' using errcode='22023'; end if;
  if exists (select 1 from ev.ticket where event_id = p_event and draw_rank is not null and redeemed_at is not null) then
    raise exception '이미 경품을 드린 당첨이 있어 되돌릴 수 없습니다' using errcode='22023'; end if;
  select * into e from ev.event where id = p_event for update;
  select count(*), coalesce(jsonb_agg(jsonb_build_object('rank', t.draw_rank, 'ticket_id', t.id, 'no', t.no, 'entrant_id', t.entrant_id) order by t.draw_rank), '[]'::jsonb)
    into v_n, v_w from ev.ticket t where t.event_id = p_event and t.draw_rank is not null;
  select count(distinct l.rank) into v_ann from ev.draw_log l
   where l.event_id = p_event and l.kind = 'announce' and e.drawn_at is not null and l.at >= e.drawn_at;
  update ev.ticket set draw_rank = null where event_id = p_event and draw_rank is not null;
  update ev.event set drawn_at = null, drawn_by = null, updated_at = now() where id = p_event;
  if v_n > 0 then
    insert into ev.draw_log (event_id, kind, by, note) values (p_event, 'reset', v_by, jsonb_build_object('winners', v_w, 'drawn_at', e.drawn_at));
    perform core.f_notify('lucky.reset', jsonb_build_object('at', to_char(now() at time zone 'Asia/Seoul', 'MM-DD HH24:MI'), 'by', v_by, 'n', v_n, 'ann', v_ann));
  end if;
  return public.fn_lucky_admin(p_event, null);
end $function$;

/* ── 발표 — 추첨 발표 화면(관리자 · 담당자 로그인 브라우저)에서 등수 결과가 열릴 때 ── */
create or replace function public.fn_lucky_announce(p_rank integer, p_event integer default null, p_code text default null)
returns jsonb
language plpgsql
volatile security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare v int := coalesce(p_event, ev.f_cur()); v_who text; e ev.event; r record; n int := 0; v_left int; v_lbl text;
begin
  if core.f_role() = 'admin' then
    v_who := coalesce(auth.jwt()->>'email', '관리자');
  elsif core.f_store_tok() is not null or nullif(btrim(coalesce(p_code,'')), '') is not null then
    v_who := core.f_staff(p_code);
  end if;
  if v_who is null then
    raise exception '추첨 발표 기록은 관리자 화면 또는 담당자 화면에 로그인한 브라우저에서만 남길 수 있습니다' using errcode = '42501';
  end if;
  if v is null then return jsonb_build_object('ok', false, 'error', '진행 중인 이벤트가 없습니다'); end if;
  select * into e from ev.event where id = v;
  if e.drawn_at is null then return jsonb_build_object('ok', false, 'error', '아직 추첨 전입니다'); end if;
  select x->>'label' into v_lbl from jsonb_array_elements(e.draw_prizes) x where (x->>'rank')::int = p_rank limit 1;

  for r in select t.id, t.no, t.entrant_id, n2.name, right(coalesce(n2.phone,''), 4) as p4,
                  (select count(*) from ev.ticket x where x.event_id = e.id and x.entrant_id = t.entrant_id and x.void_at is null) as tk
             from ev.ticket t join ev.entrant n2 on n2.id = t.entrant_id
            where t.event_id = e.id and t.draw_rank = p_rank and t.void_at is null
            order by t.no loop
    /* 같은 추첨(drawn_at 뒤)의 같은 당첨은 처음 한 번만 — 동시에 두 화면이 눌러도 한 번 */
    perform pg_advisory_xact_lock(hashtextextended('lucky_announce:'||r.id, 0));
    if exists (select 1 from ev.draw_log l where l.ticket_id = r.id and l.kind = 'announce' and l.at >= e.drawn_at) then continue; end if;
    insert into ev.draw_log (event_id, kind, rank, ticket_id, entrant_id, ticket_no, by)
    values (e.id, 'announce', p_rank, r.id, r.entrant_id, r.no, v_who);
    n := n + 1;
    select count(distinct t.draw_rank) into v_left from ev.ticket t
     where t.event_id = e.id and t.draw_rank is not null and t.void_at is null
       and not exists (select 1 from ev.draw_log l where l.ticket_id = t.id and l.kind = 'announce' and l.at >= e.drawn_at);
    perform core.f_notify('lucky.announce', jsonb_build_object(
      'rank', p_rank, 'prize', coalesce(v_lbl,''), 'no', lpad(r.no::text, 4, '0'), 'name', r.name, 'p4', r.p4, 'tk', r.tk,
      'at', to_char(now() at time zone 'Asia/Seoul', 'MM-DD HH24:MI:SS'), 'by', v_who,
      'left', case when v_left = 0 then '모든 등수 발표 완료' else format('남은 발표 %s개 등수', v_left) end));
  end loop;
  return jsonb_build_object('ok', true, 'rank', p_rank, 'announced', n, 'already', n = 0);
end $function$;

revoke all on function public.fn_lucky_announce(integer, integer, text) from public;
grant execute on function public.fn_lucky_announce(integer, integer, text) to anon, authenticated;

/* ── 담당자 화면 — 추첨 · 발표 기록 (발표된 등수만 당첨자) ── */
create or replace function public.fn_store_lucky_wins(p_code text)
returns jsonb
language plpgsql
volatile security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare v_me text := core.f_staff(p_code); v int := ev.f_cur(); e ev.event;
begin
  if v_me is null then raise exception '권한이 없습니다' using errcode='42501'; end if;
  if v is null then return jsonb_build_object('ok', true, 'event', null); end if;
  select * into e from ev.event where id = v;
  return jsonb_build_object('ok', true,
    'event', jsonb_build_object('id', e.id, 'name', e.name, 'draw_date', e.draw_date, 'drawn_at', e.drawn_at),
    'ranks', (select coalesce(jsonb_agg(jsonb_build_object(
        'rank', (x->>'rank')::int, 'label', x->>'label',
        'wins', (select coalesce(jsonb_agg(case when a.at is null then jsonb_build_object('pending', true)
                   else jsonb_build_object('id', n2.id, 'no', t.no, 'name', n2.name, 'phone', '010-****-'||right(coalesce(n2.phone,''),4),
                        'at', a.at, 'by', a.by, 'redeemed_at', t.redeemed_at) end order by t.no), '[]'::jsonb)
                  from ev.ticket t join ev.entrant n2 on n2.id = t.entrant_id
                  left join lateral (select l.at, l.by from ev.draw_log l where l.ticket_id = t.id and l.kind = 'announce' and l.at >= e.drawn_at order by l.at limit 1) a on true
                 where e.drawn_at is not null and t.event_id = e.id and t.draw_rank = (x->>'rank')::int and t.void_at is null))
        order by (x->>'rank')::int desc), '[]'::jsonb)
      from jsonb_array_elements(e.draw_prizes) x),
    'log', (select coalesce(jsonb_agg(jsonb_build_object('kind', l.kind, 'rank', l.rank, 'no', l.ticket_no, 'at', l.at, 'by', l.by) order by l.at desc, l.id desc), '[]'::jsonb)
              from (select * from ev.draw_log where event_id = e.id and kind <> 'draw' order by at desc, id desc limit 30) l)
  );
end $function$;

revoke all on function public.fn_store_lucky_wins(text) from public;
grant execute on function public.fn_store_lucky_wins(text) to anon, authenticated;
