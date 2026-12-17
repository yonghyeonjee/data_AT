-- mvp_380 행운 이벤트 — 행운권만 (2026-12-17 결정)
-- 즉석뽑기(룰렛·복권) 진행 안 함: 멤버십 가입해도 즉석뽑기 자동 지급 없음 · 담당자 [주기]에서도 즉석뽑기 못 줌
-- 행사 기간 12/1 ~ 1/31 · 럭키드로우 추첨 1월 31일
-- 매장 방문 2장(1월부터 1장) · 상담 완료 3장(1월 1장)은 그대로. 이미 나간 즉석뽑기는 그대로 둔다.

create or replace function ev.f_welcome(p_ent bigint, p_by text, p_member boolean default null) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog','public' as $$
declare n ev.entrant; v_nos int[] := '{}'; v_n int;
begin
  select * into n from ev.entrant where id = p_ent;
  if n.id is null then return '{}'::jsonb; end if;
  if not exists (select 1 from ev.ticket t where t.entrant_id = n.id and t.void_at is null and t.reason = '매장 방문') then
    v_n := case when ev.f_today() <= date '2026-12-31' then 2 else 1 end;
    for i in 1..v_n loop
      v_nos := v_nos || ev.f_ticket_issue(n.event_id, n.id, '매장 방문', null, p_by);
    end loop;
  end if;
  return jsonb_build_object('spin', 0, 'tickets', to_jsonb(v_nos), 'ticket', v_nos[1]);
end $$;
revoke all on function ev.f_welcome(bigint,text,boolean) from public, anon, authenticated;

-- 담당자 [주기] — 즉석뽑기 막기
do $do$
declare d text := pg_get_functiondef('public.fn_store_lucky_issue(text,jsonb)'::regprocedure);
  a text := 'if n_sp < 0 or n_sp > 3 then raise exception ''즉석뽑기는 한 번에 3회까지 줄 수 있습니다'' using errcode=''22023''; end if;';
begin
  if position(a in d) = 0 then raise exception 'fn_store_lucky_issue 즉석뽑기 검사 문구를 찾지 못함'; end if;
  execute replace(d, a, 'if n_sp <> 0 then raise exception ''이번 행사는 행운권만 드립니다 (즉석뽑기 없음)'' using errcode=''22023''; end if;');
end $do$;

-- 담당자 목록 [즉석뽑기 1회 주기] 막기
do $do$
declare d text := pg_get_functiondef('public.fn_store_lucky_mark(text,jsonb)'::regprocedure);
  a text := 'begin';
  k int := position('give_spin' in d);
begin
  if k = 0 then raise notice 'fn_store_lucky_mark 에 give_spin 없음 — 그대로 둠'; return; end if;
  -- 함수 본문 첫 begin 바로 뒤에 막는 줄을 넣는다
  k := position(E'\nbegin\n' in d);
  if k = 0 then raise exception 'fn_store_lucky_mark begin 위치를 찾지 못함'; end if;
  execute overlay(d placing E'\nbegin\n  if coalesce(p_data->>''op'','''') = ''give_spin'' then raise exception ''이번 행사는 행운권만 드립니다 (즉석뽑기 없음)'' using errcode=''22023''; end if;\n' from k for 7);
end $do$;

update ev.event set end_date = date '2027-01-31', draw_date = date '2027-01-31' where id = 1;
