-- mvp_400 행운권 부여 = 고른 단계까지 앞 단계 포함 (2026-12-18 사용자 지시)
--   상담 완료 = 등록 + 상담 완료 · 구매 예약 = 등록 + 상담 완료 + 구매 예약
--   이미 받은 단계는 f_grant 가 건너뜀 (등록 = 행사 중 1번 · 그 외 달마다 1번) → 더 받지 않음
--   구매 완료(1월부터) = 등록 + 상담 완료 + 구매 완료. 구매 예약은 넣지 않음 (예약 없이 바로 산 고객 · 지금 상담 연동과 같음)
create or replace function ev.f_grant_upto(p_ent bigint, p_stage text, p_ref text, p_by text)
returns integer[] language plpgsql security definer set search_path to 'pg_catalog', 'public' as $function$
declare v_ev int; v_path text[]; s text; nos int[] := '{}';
begin
  select event_id into v_ev from ev.entrant where id = p_ent for update;
  if v_ev is null then return nos; end if;
  v_path := case p_stage when 'join' then array['join'] when 'consult' then array['join','consult']
                 when 'reserve' then array['join','consult','reserve'] when 'buy' then array['join','consult','buy']
                 else array['join', p_stage] end;
  foreach s in array v_path loop
    if s <> p_stage and not ev.f_rule_now(v_ev, s) then continue; end if;   -- 꺼 둔 앞 단계는 건너뜀
    nos := nos || ev.f_grant(p_ent, s,
      case when s = p_stage then p_ref when s = 'join' then null else (ev.f_rule(v_ev, p_stage)->>'label') || ' 부여에 포함' end, p_by);
  end loop;
  return nos;
end $function$;
revoke all on function ev.f_grant_upto(bigint,text,text,text) from public, anon, authenticated;

do $patch$
declare d text; a text; b text;
begin
  -- 매장 부여
  d := pg_get_functiondef('public.fn_store_lucky_issue(text,jsonb)'::regprocedure);
  a := $a$  nos := ev.f_grant(v_ent, 'join', null, v_me);
  if v_stage <> 'join' then nos := nos || ev.f_grant(v_ent, v_stage, nullif(concat_ws(' · ', nullif(v_reason,''), nullif(v_ref,'')),''), v_me); end if;
$a$;
  b := $b$  nos := ev.f_grant_upto(v_ent, v_stage, nullif(concat_ws(' · ', nullif(v_reason,''), nullif(v_ref,'')),''), v_me);
$b$;
  if position(a in d) = 0 then raise exception 'fn_store_lucky_issue 본문이 예상과 다름'; end if;
  execute replace(d, a, b);
  -- 상담 입력 연동(상담완료 · 구매완료) — 등록 행운권이 빠져 있으면 함께
  d := pg_get_functiondef('ev.f_consult_sync()'::regprocedure);
  a := $a$perform ev.f_grant(v_ent, 'consult', $a$; b := $b$perform ev.f_grant_upto(v_ent, 'consult', $b$;
  if position(a in d) = 0 then raise exception 'f_consult_sync 본문이 예상과 다름'; end if;
  execute replace(d, a, b);
end $patch$;
