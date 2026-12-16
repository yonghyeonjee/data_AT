-- mvp_378 행운 이벤트 — 배너 규칙대로 (2026-12-17)
-- 매장 방문·고객 등록 = 행운권 2장 (12월 31일까지 · 1월부터 1장) · 한 번만
-- 상담 완료(구독·혼수·입주·이사) = 담당자 화면에서 행운권 3장 더 (1월은 1장) — 사유 '구독 상담 완료' / '혼수·입주·이사 상담 완료'
-- 삼성멤버십 가입 = 즉석뽑기 1회 자동 · 한 번만 (전: 참여 등록 누구나 1회 + 멤버십 가입 행운권 1장)
-- 이미 나간 즉석뽑기·행운권은 그대로 둔다.

create or replace function ev.f_welcome(p_ent bigint, p_by text, p_member boolean default null) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog','public' as $$
declare n ev.entrant; v_sp int := 0; v_nos int[] := '{}'; v_n int;
begin
  select * into n from ev.entrant where id = p_ent;
  if n.id is null then return '{}'::jsonb; end if;
  if not exists (select 1 from ev.ticket t where t.entrant_id = n.id and t.void_at is null and t.reason = '매장 방문') then
    v_n := case when ev.f_today() <= date '2026-12-31' then 2 else 1 end;
    for i in 1..v_n loop
      v_nos := v_nos || ev.f_ticket_issue(n.event_id, n.id, '매장 방문', null, p_by);
    end loop;
  end if;
  if coalesce(p_member, coalesce(n.member_consent,false) or n.member_answer = 'join')
     and not exists (select 1 from ev.spin s where s.entrant_id = n.id and s.void_at is null and s.reason = '멤버십 가입') then
    insert into ev.spin(event_id, entrant_id, reason, granted_by) values (n.event_id, n.id, '멤버십 가입', p_by); v_sp := 1;
  end if;
  return jsonb_build_object('spin', v_sp, 'tickets', to_jsonb(v_nos), 'ticket', v_nos[1]);
end $$;
revoke all on function ev.f_welcome(bigint,text,boolean) from public, anon, authenticated;

-- 담당자 [주기] 행운권 사유 안내 문구
do $do$
declare d text := pg_get_functiondef('public.fn_store_lucky_issue(text,jsonb)'::regprocedure);
begin
  if position('행운권 사유(100만원 이상 구매 · 구독 계약)를 골라 주세요' in d) = 0 then
    raise exception 'fn_store_lucky_issue 문구를 찾지 못함'; end if;
  execute replace(d, '행운권 사유(100만원 이상 구매 · 구독 계약)를 골라 주세요', '행운권 사유(구독 상담 완료 · 혼수·입주·이사 상담 완료)를 골라 주세요');
end $do$;
