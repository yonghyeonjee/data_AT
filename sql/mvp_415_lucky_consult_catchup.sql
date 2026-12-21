-- mvp_415 행운권 · 상담 완료 행운권(2장) 빠짐 보완 (2026-12-21)
--
-- 문제 (12월 대조 결과)
--   ev.f_consult_sync(crm.consult 트리거)는 상담 결과가 「상담완료 · 구매완료」로 '바뀔 때'만 행운권을 줬다.
--   1) 상담을 먼저 완료하고 행운권 등록을 나중에 한 고객 → 등록할 때 상담 기록을 다시 보지 않아 빠짐 (예: 상담 12/17 → 등록 12/18)
--   2) 판매 기록처럼 결과는 처음부터 「구매완료」인데 전화번호가 나중에 붙은 상담 → 결과가 안 바뀌어 빠짐
--
-- 고침
--   a) ev.f_consult_catchup(p_ent): 이번 달(KST) 같은 전화번호의 완료 상담을 찾아 상담 완료(+구매완료면 구매 예약) 행운권을 준다.
--      f_grant 가 '이번 달 같은 단계 1번'을 지키므로 여러 번 불러도 중복 없음.
--      직원이 행운권을 모두 무효 처리한(잘못 입력) 고객은 건너뜀.
--   b) ev.entrant 등록 · 마케팅 동의 · 전화번호 변경 때 a) 실행 (트리거 zz_lucky_consult_catchup)
--   c) crm.consult 트리거: 결과가 같아도 전화번호(phone_mac)가 새로 붙거나 바뀌면 다시 확인
--   d) 지금 빠진 고객 한 번에 보완 (이 파일 맨 아래)

create or replace function ev.f_consult_catchup(p_ent bigint)
returns int[]
language plpgsql security definer
set search_path to 'pg_catalog', 'public'
as $$
declare n ev.entrant; c record; nos int[] := '{}'; v_by text;
        v_from timestamptz := date_trunc('month', now() at time zone 'Asia/Seoul') at time zone 'Asia/Seoul';
begin
  select * into n from ev.entrant where id = p_ent;
  if n.id is null or n.phone_mac is null or not coalesce(n.marketing_ok, false) then return nos; end if;
  if n.event_id is distinct from ev.f_cur() then return nos; end if;
  -- 직원이 행운권을 전부 무효 처리한 고객(잘못 입력 등)은 손대지 않음
  if exists (select 1 from ev.ticket t where t.entrant_id = n.id)
     and not exists (select 1 from ev.ticket t where t.entrant_id = n.id and t.void_at is null) then return nos; end if;
  -- 이번 달 완료 상담 중 가장 최근 것 (구매완료 우선)
  select x.id, x.result, x.handler into c
    from crm.consult x
   where x.phone_mac = n.phone_mac and x.result in ('상담완료','구매완료')
     and x.deleted_at is null and x.hidden_at is null
     and coalesce(x.consult_at, x.created_at) >= v_from
   order by (x.result = '구매완료') desc, coalesce(x.consult_at, x.created_at) desc
   limit 1;
  if c.id is null then return nos; end if;
  v_by := coalesce(nullif(c.handler, ''), '상담 연동');
  if ev.f_rule_now(n.event_id, 'consult') then
    nos := nos || ev.f_grant_upto(n.id, 'consult', '상담 #' || c.id, v_by);
  end if;
  if c.result = '구매완료' then
    if ev.f_rule_now(n.event_id, 'buy') then nos := nos || ev.f_grant(n.id, 'buy', '상담 #' || c.id, v_by);
    elsif ev.f_rule_now(n.event_id, 'reserve') then nos := nos || ev.f_grant(n.id, 'reserve', '상담 #' || c.id || ' 판매 완료', v_by);
    end if;
  end if;
  return nos;
end $$;
revoke all on function ev.f_consult_catchup(bigint) from public, anon, authenticated;

-- b) 행운권 등록 · 동의 · 번호 변경 때 이번 달 상담 기록 확인
create or replace function ev.tg_consult_catchup()
returns trigger
language plpgsql security definer
set search_path to 'pg_catalog', 'public'
as $$
begin
  if not coalesce(new.marketing_ok, false) or new.phone_mac is null then return null; end if;
  if tg_op = 'UPDATE' and coalesce(old.marketing_ok, false) and old.phone_mac is not distinct from new.phone_mac then return null; end if;
  begin
    perform ev.f_consult_catchup(new.id);
  exception when others then
    raise warning 'lucky consult catchup (entrant %): %', new.id, sqlerrm;
  end;
  return null;
end $$;

drop trigger if exists zz_lucky_consult_catchup on ev.entrant;
create trigger zz_lucky_consult_catchup
  after insert or update of marketing_ok, phone_mac on ev.entrant
  for each row execute function ev.tg_consult_catchup();

-- c) 상담 기록: 결과가 같아도 전화번호가 새로 붙으면 다시 확인
create or replace function ev.f_consult_sync()
returns trigger
language plpgsql security definer
set search_path to 'pg_catalog', 'public'
as $$
declare v_ent bigint; v_by text; v_ev int := ev.f_cur();
begin
  if new.result not in ('상담완료','구매완료') or new.phone_mac is null or new.hidden_at is not null or new.deleted_at is not null then return new; end if;
  if tg_op = 'UPDATE' and old.result is not distinct from new.result
     and old.phone_mac is not distinct from new.phone_mac
     and (old.hidden_at is null) = (new.hidden_at is null)
     and (old.deleted_at is null) = (new.deleted_at is null) then return new; end if;
  begin
    select n.id into v_ent from ev.entrant n where n.event_id = v_ev and n.phone_mac = new.phone_mac limit 1;
    if v_ent is null then return new; end if;
    v_by := coalesce(nullif(new.handler,''), '상담 연동');
    if ev.f_rule_now(v_ev, 'consult') then perform ev.f_grant_upto(v_ent, 'consult', '상담 #' || new.id, v_by); end if;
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

-- d) 지금 빠진 고객 보완 (이번 달 완료 상담이 있는 등록 고객 전부 다시 확인 · 이미 받은 고객은 f_grant 가 건너뜀)
do $$
declare r record;
begin
  for r in select n.id from ev.entrant n where n.event_id = ev.f_cur() and coalesce(n.marketing_ok, false) and n.phone_mac is not null
                                           and not coalesce(ev.f_is_test(n.id), false) loop   -- 시험 번호는 제외
    perform ev.f_consult_catchup(r.id);
  end loop;
end $$;
