-- mvp_402 행운권 추첨 대상에서 DPS(삼성멤버십) 조건 빼기 · 매장 상담 완료 = DPS 등록 완료 (2026-12-21)
-- 사용자 결정: "추첨대상 dps아니어도 해주는 걸로하자 / 매장상담하면서 dps 등록 완료로 보고"
--  1) 행사 1 추첨 대상 = 관심 상품군 등록 + 마케팅 정보 수신 동의 (need.member = false · 관리자 프로모션 관리에서 다시 켤 수 있음)
--  2) 매장 상담 완료 · 구매 예약 · 구매 완료 행운권을 주면 그 고객은 DPS 등록 완료(dps_done_at)로 표시 — 직원이 상담하며 등록
--  3) 이미 상담 · 예약 · 구매 행운권을 받은 고객도 같은 표시 (가장 이른 행운권 시각 · 준 직원)

update ev.event set need = coalesce(need, '{}'::jsonb) || '{"member":false}'::jsonb where id = 1;

create or replace function ev.f_grant(p_ent bigint, p_stage text, p_ref text, p_by text)
 returns integer[]
 language plpgsql
 security definer
 set search_path to 'pg_catalog', 'public'
as $function$
declare n ev.entrant; r jsonb; v_no int; nos int[] := '{}'; v_ym text := ev.f_ym();
begin
  select * into n from ev.entrant where id = p_ent for update;
  if n.id is null or not coalesce(n.marketing_ok, false) then return nos; end if;
  r := ev.f_rule(n.event_id, p_stage);
  if r is null then raise exception '부여 항목(%)이 이 회차에 없습니다', p_stage using errcode='22023'; end if;
  if not coalesce((r->>'on')::boolean, true) then return nos; end if;
  if coalesce(r->>'from', '') > v_ym then
    raise exception '% 행운권은 %월부터 드립니다', coalesce(r->>'label', p_stage), ltrim(substr(r->>'from', 6, 2), '0') using errcode='22023';
  end if;
  if exists (select 1 from ev.ticket t where t.entrant_id = n.id and t.stage = p_stage and (t.ym = v_ym or coalesce((r->>'once')::boolean, false)) and t.event_id = n.event_id and t.void_at is null) then return nos; end if;
  for i in 1..greatest(coalesce((r->>'n')::int, 1), 0) loop
    v_no := ev.f_ticket_no(n.event_id);
    insert into ev.ticket(event_id, entrant_id, no, mode, reason, ref, issued_by, stage, ym)
    values (n.event_id, n.id, v_no, 'draw', coalesce(r->>'label', p_stage), nullif(left(coalesce(p_ref,''),80),''), p_by, p_stage, v_ym);
    nos := nos || v_no;
  end loop;
  -- mvp_402 매장 상담 완료 · 구매 예약 · 구매 완료 = 직원이 상담하며 DPS 등록 → DPS 등록 완료 표시
  if p_stage in ('consult','reserve','buy') and n.dps_done_at is null then
    update ev.entrant set dps_done_at = now(), dps_done_by = coalesce(nullif(p_by,''), '매장 상담') where id = n.id;
  end if;
  return nos;
end $function$;

update ev.entrant n set dps_done_at = t.iat, dps_done_by = coalesce(nullif(t.iby,''), '매장 상담')
  from (select distinct on (entrant_id) entrant_id, issued_at iat, issued_by iby from ev.ticket
         where stage in ('consult','reserve','buy') and void_at is null order by entrant_id, issued_at) t
 where t.entrant_id = n.id and n.dps_done_at is null;
