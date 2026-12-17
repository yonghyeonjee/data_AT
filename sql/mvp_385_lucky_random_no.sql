-- mvp_385 행운권 번호 = 1~1000 중 아직 안 쓴 번호를 랜덤으로 (화면은 4자리 No.0427)
--   1000장이 다 차면 1001~9999 중 랜덤 (발급이 막히지 않게)
--   같은 시각 두 발급이 같은 번호를 고르지 않도록 회차별 잠금 + 기존 고유 색인 ux_ev_ticket_no(event_id, no)
--   발급 함수 ev.f_ticket_issue · public.fn_store_lucky_issue 의 "max(no)+1" 한 줄만 바꾼다
--   이미 나간 행운권(추첨 전 회차)도 랜덤 번호로 다시 매긴다

create or replace function ev.f_ticket_no(p_event int) returns int
language plpgsql set search_path = ev, pg_temp as $$
declare v int;
begin
  perform pg_advisory_xact_lock(482201, p_event);
  select g into v from generate_series(1,1000) g
   where not exists (select 1 from ev.ticket t where t.event_id = p_event and t.no = g)
   order by random() limit 1;
  if v is null then
    select g into v from generate_series(1001,9999) g
     where not exists (select 1 from ev.ticket t where t.event_id = p_event and t.no = g)
     order by random() limit 1;
  end if;
  if v is null then raise exception '행운권 번호가 모두 찼습니다'; end if;
  return v;
end $$;
revoke all on function ev.f_ticket_no(int) from public;
do $$ begin
  if exists (select 1 from pg_roles where rolname='anon') then execute 'revoke all on function ev.f_ticket_no(int) from anon, authenticated'; end if;
end $$;

do $$
declare f text; d text; old text := 'select coalesce(max(no),0)+1 into v_no from ev.ticket where event_id = e.id;';
begin
  foreach f in array array['ev.f_ticket_issue','public.fn_store_lucky_issue'] loop
    select pg_get_functiondef(f::regproc) into d;
    if position(old in d) = 0 then raise exception '% : 번호 매기는 줄을 찾지 못함', f; end if;
    execute replace(d, old, 'v_no := ev.f_ticket_no(e.id);');
  end loop;
end $$;

-- 이미 나간 행운권 번호 다시 매기기 (추첨 안 한 회차만)
do $$
declare t record;
begin
  update ev.ticket k set no = -k.id
    from ev.event e where e.id = k.event_id and e.drawn_at is null;
  for t in select k.id, k.event_id from ev.ticket k join ev.event e on e.id = k.event_id
            where e.drawn_at is null order by k.id loop
    update ev.ticket set no = ev.f_ticket_no(t.event_id) where id = t.id;
  end loop;
end $$;
