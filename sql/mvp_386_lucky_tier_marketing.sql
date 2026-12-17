-- mvp_386 행운권 규칙 바꿈 (2026-12-17 사용자)
--   1) 온라인(고객 화면)에서 이름·휴대폰만 등록 = 행운권 총 1장   (매장에서 등록만 해도 같음)
--   2) 매장 방문 상담 완료                   = 총 2장 (온라인으로 1장 받은 고객은 1장 더)
--   3) 구매 예약                            = 총 5장
--   단계마다 '총 장수'까지 채워 준다 (이미 가진 장수는 빼고 · 같은 단계를 또 눌러도 더 안 나감 · 순서가 바뀌어도 총 장수 기준)
--   마케팅 정보 수신 동의 고객만 행운권을 받는다 (동의 없으면 등록만 되고 0장 · 나중에 동의하면 그때 채워 줌)
--   행운권 번호 = 1~9999 중 안 쓴 번호 랜덤 (화면 4자리)  — mvp_385 의 1~1000 을 넓힘
--   12월/1월 장수 차이(2·3장 / 1·1장)는 없앰

create or replace function ev.f_ticket_no(p_event int) returns int
language plpgsql set search_path = ev, pg_temp as $$
declare v int;
begin
  perform pg_advisory_xact_lock(482201, p_event);
  select g into v from generate_series(1,9999) g
   where not exists (select 1 from ev.ticket t where t.event_id = p_event and t.no = g)
   order by random() limit 1;
  if v is null then raise exception '행운권 번호(9999장)가 모두 찼습니다'; end if;
  return v;
end $$;

-- 총 p_total 장까지 채워 준다 · 마케팅 수신 동의가 없으면 0장
create or replace function ev.f_ticket_topup(p_ent bigint, p_total int, p_reason text, p_ref text, p_by text) returns int[]
language plpgsql security definer set search_path to 'pg_catalog', 'public' as $$
declare n ev.entrant; v_have int; nos int[] := '{}';
begin
  select * into n from ev.entrant where id = p_ent for update;
  if n.id is null or not coalesce(n.marketing_ok, false) then return nos; end if;
  select count(*) into v_have from ev.ticket where entrant_id = n.id and void_at is null;
  for i in 1..greatest(p_total - v_have, 0) loop
    nos := nos || ev.f_ticket_issue(n.event_id, n.id, p_reason, p_ref, p_by);
  end loop;
  return nos;
end $$;
revoke all on function ev.f_ticket_topup(bigint, int, text, text, text) from public;
do $$ begin
  if exists (select 1 from pg_roles where rolname='anon') then
    execute 'revoke all on function ev.f_ticket_topup(bigint, int, text, text, text) from anon, authenticated'; end if;
end $$;

-- 참여 등록(온라인·매장 등록·DPS 등록 완료·시험 초기화) = 총 1장
create or replace function ev.f_welcome(p_ent bigint, p_by text, p_member boolean default null) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog', 'public' as $$
declare v_nos int[];
begin
  v_nos := ev.f_ticket_topup(p_ent, 1, case when p_by = '고객 화면' then '온라인 참여' else '매장 등록' end, null, p_by);
  return jsonb_build_object('spin', 0, 'tickets', to_jsonb(v_nos), 'ticket', v_nos[1]);
end $$;

-- 담당자 [주기] — 단계(stage): join 참여 등록 총 1장 · consult 상담 완료 총 2장 · reserve 구매 예약 총 5장
--   (예전 화면이 보내는 tickets·reason 도 받아서 단계로 바꿈)
create or replace function public.fn_store_lucky_issue(p_code text, p_data jsonb) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog', 'public' as $function$
declare v_me text := core.f_staff(p_code); e ev.event; v_ent bigint; v_old text; n ev.entrant;
  v_nm text := btrim(regexp_replace(coalesce(p_data->>'name',''),'\s+',' ','g'));
  v_ph text := ev.f_phone(p_data->>'phone');
  n_sp int := coalesce(nullif(p_data->>'spins','')::int, 0);
  n_tk int := coalesce(nullif(p_data->>'tickets','')::int, 0);
  v_reason text := left(btrim(coalesce(p_data->>'reason','')), 40);
  v_ref text := left(btrim(coalesce(p_data->>'ref','')), 80);
  v_stage text := coalesce(nullif(p_data->>'stage',''),
                    case when v_reason like '%구매 예약%' then 'reserve' when n_tk > 0 or v_reason like '%상담%' then 'consult' else 'join' end);
  v_has_consent boolean := p_data ? 'privacy';
  v_target int; nos int[] := '{}';
begin
  if v_me is null then raise exception '권한이 없습니다' using errcode='42501'; end if;
  select * into e from ev.event where id = ev.f_cur() for update;
  if e.id is null then raise exception '진행 중인 이벤트가 없습니다' using errcode='22023'; end if;
  if ev.f_today() > e.end_date and not e.keep_open then raise exception '이벤트 기간(%까지)이 끝났습니다', e.end_date using errcode='22023'; end if;
  if v_nm = '' or char_length(v_nm) > 20 then raise exception '고객 이름을 적어 주세요 (20자까지)' using errcode='22023'; end if;
  if v_ph !~ '^01[0-9]{8,9}$' then raise exception '휴대폰 번호를 확인해 주세요 (010 으로 시작하는 10~11자리)' using errcode='22023'; end if;
  if n_sp <> 0 then raise exception '이번 행사는 행운권만 드립니다 (즉석뽑기 없음)' using errcode='22023'; end if;
  if v_stage not in ('join','consult','reserve') then raise exception '단계(참여 등록 · 상담 완료 · 구매 예약)를 골라 주세요' using errcode='22023'; end if;
  v_target := case v_stage when 'reserve' then 5 when 'consult' then 2 else 1 end;

  select id, name into v_ent, v_old from ev.entrant where event_id = e.id and phone_mac = pii.f_mac(v_ph, 'p');
  if v_ent is null then
    if not (v_has_consent and coalesce((p_data->>'privacy')::boolean,false)) then
      raise exception '개인정보 수집·이용 동의(필수)를 받아 주세요' using errcode='22023'; end if;
    insert into ev.entrant(event_id, name, phone, memo, created_by) values (e.id, v_nm, v_ph, nullif(left(btrim(coalesce(p_data->>'memo','')),100),''), v_me)
    returning id into v_ent;
  elsif ev.f_name(v_old) <> ev.f_name(v_nm) then
    raise exception '이 번호는 다른 이름(%)으로 등록돼 있습니다. 이름을 확인해 주세요', ev.f_mask_name(v_old) using errcode='22023';
  end if;
  if v_has_consent then perform ev.f_consent_save(v_ent, p_data, '담당자 ' || v_me); end if;
  select * into n from ev.entrant where id = v_ent;
  if n.privacy_at is null then raise exception '개인정보 수집·이용 동의(필수)를 받아 주세요' using errcode='22023'; end if;

  if coalesce(n.marketing_ok, false) then
    nos := ev.f_ticket_topup(v_ent, v_target,
             case v_stage when 'reserve' then '구매 예약' when 'consult' then coalesce(nullif(v_reason,''),'상담 완료') else '매장 등록' end, v_ref, v_me);
  end if;

  return jsonb_build_object('ok',true,'new_tickets',to_jsonb(nos),'stage',v_stage,'target',v_target,
    'no_marketing', not coalesce(n.marketing_ok,false),
    'have',(select count(*) from ev.ticket where entrant_id = v_ent and void_at is null),
    'row',ev.f_me(v_ent, true),'stats',ev.f_stats(e.id));
end $function$;
