-- mvp_391 · 2026-12-18 · 행운권 부여 항목에 시작 월 (사용자 「STEP2 에서 등록만 · 상담완료 · 구매 예약 / 1월에는 구매완료도 / 12월 · 1월이 구분되게」)
-- 규칙 줄(ev.event.rules)에 from = 'YYYY-MM' (비우면 처음부터) — 그 달 전에는 주지 않음
--   12월 = 등록 1 · 상담 완료 2 · 구매 예약 2 / 1월부터 = + 구매 완료 3
-- 상담 입력 연동: 판매 완료인데 구매 완료 항목이 아직(12월)이면 구매 예약 행운권으로 대신
-- 화면(ev.f_pub)에 from · now(이번 달 받을 수 있음) 내려줌

-- 1) 지금 회차 — 구매 완료는 2027-01 부터
update ev.event e
   set rules = (select jsonb_agg(case when x->>'code' = 'buy' and not (x ? 'from') then x || '{"from":"2027-01"}'::jsonb else x end order by o)
                  from jsonb_array_elements(e.rules) with ordinality t(x, o))
 where e.id = ev.f_cur() and e.rules is not null;

-- 2) 이번 달에 받을 수 있는 항목인지
create or replace function ev.f_rule_now(p_ev int, p_code text) returns boolean
language sql stable security definer set search_path to 'pg_catalog', 'public' as $$
  select coalesce((select coalesce((x->>'on')::boolean, true) and coalesce(x->>'from', '') <= ev.f_ym()
                     from ev.event e, jsonb_array_elements(coalesce(e.rules,'[]'::jsonb)) x
                    where e.id = p_ev and x->>'code' = p_code limit 1), false) $$;
revoke all on function ev.f_rule_now(int, text) from public;

-- 3) 함수 본문 고치기 (pg_get_functiondef 에서 바꿀 곳이 정확히 있어야 함)
do $m$
declare d text; d2 text;
begin
  -- f_grant: 시작 월 전이면 안 줌 (직원 화면에서 누르면 알림)
  d := pg_get_functiondef('ev.f_grant(bigint,text,text,text)'::regprocedure);
  d2 := replace(d, $a$  if not coalesce((r->>'on')::boolean, true) then return nos; end if;$a$,
                   $a$  if not coalesce((r->>'on')::boolean, true) then return nos; end if;
  if coalesce(r->>'from', '') > v_ym then
    raise exception '% 행운권은 %월부터 드립니다', coalesce(r->>'label', p_stage), ltrim(substr(r->>'from', 6, 2), '0') using errcode='22023';
  end if;$a$);
  if d2 = d then raise exception 'f_grant 바꿀 곳 없음'; end if;
  execute d2;

  -- f_pub: 규칙에 from · now
  d := pg_get_functiondef('ev.f_pub(integer)'::regprocedure);
  d2 := replace(d, $a$jsonb_build_object('code',x->>'code','label',x->>'label','n',(x->>'n')::int)$a$,
                   $a$jsonb_build_object('code',x->>'code','label',x->>'label','n',(x->>'n')::int,'from',nullif(x->>'from',''),'now',coalesce(x->>'from','') <= ev.f_ym())$a$);
  if d2 = d then raise exception 'f_pub 바꿀 곳 없음'; end if;
  execute d2;

  -- 관리자 저장: 시작 월 형식
  d := pg_get_functiondef('public.fn_lucky_admin_save(jsonb)'::regprocedure);
  d2 := replace(d, $a$        raise exception '부여 규칙 줄을 확인해 주세요 (코드 영문 소문자 · 이름 · 장수 0~20)' using errcode='22023'; end if;$a$,
                   $a$        raise exception '부여 규칙 줄을 확인해 주세요 (코드 영문 소문자 · 이름 · 장수 0~20)' using errcode='22023'; end if;
      if coalesce(x->>'from','') !~ '^([0-9]{4}-(0[1-9]|1[0-2]))?$' then raise exception '시작 월은 2027-01 처럼 적어 주세요' using errcode='22023'; end if;
      if x->>'code' = 'join' and coalesce(x->>'from','') <> '' then raise exception '등록(join)은 시작 월 없이 둡니다' using errcode='22023'; end if;$a$);
  if d2 = d then raise exception 'fn_lucky_admin_save 바꿀 곳 없음'; end if;
  execute d2;
end $m$;

-- 4) 상담 입력 연동 — 판매 완료: 구매 완료 항목이 이번 달에 없으면 구매 예약으로
create or replace function ev.f_consult_sync() returns trigger
language plpgsql security definer set search_path to 'pg_catalog', 'public' as $$
declare v_ent bigint; v_by text; v_ev int := ev.f_cur();
begin
  if new.result not in ('상담완료','구매완료') or new.phone_mac is null or new.hidden_at is not null or new.deleted_at is not null then return new; end if;
  if tg_op = 'UPDATE' and old.result is not distinct from new.result then return new; end if;
  begin
    select n.id into v_ent from ev.entrant n where n.event_id = v_ev and n.phone_mac = new.phone_mac limit 1;
    if v_ent is null then return new; end if;
    v_by := coalesce(nullif(new.handler,''), '상담 연동');
    if ev.f_rule_now(v_ev, 'consult') then perform ev.f_grant(v_ent, 'consult', '상담 #' || new.id, v_by); end if;
    if new.result = '구매완료' then
      if ev.f_rule_now(v_ev, 'buy') then perform ev.f_grant(v_ent, 'buy', '상담 #' || new.id, v_by);
      elsif ev.f_rule_now(v_ev, 'reserve') then perform ev.f_grant(v_ent, 'reserve', '상담 #' || new.id || ' 판매 완료', v_by);
      end if;
    end if;
  exception when others then
    raise warning 'lucky consult sync %: %', new.id, sqlerrm;
  end;
  return new;
end $$;
