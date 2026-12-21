-- 파일 번호 mvp_418 (main 번호 겹침으로 머지 때 바꿈) · DB 적용 이름은 mvp_411_lucky_sms_short_links
-- mvp_411 행운권 등록 완료 문자 — 모든 링크를 단축 주소 + DATACENTER 추적 (2026-12-21 사용자 "메시지는 단축URL하고 우리 DATACENTER에서 추적할 수 있게")
--   ① 6자 단축 링크 3개 (사람별 토큰을 붙이는 기존 장치 crm.link_rcpt 는 6자 slug + 6자 토큰 = 12자만 풀어 줌 — 5자 lksub·lkwed 는 사람별로 못 씀)
--        lkmine = 내 행운권 바로 보기 (db.samsungat.co.kr/lucky/?k=사람별 키) · lksub1 = 구독 상담 신청 · lkwed1 = 혼수·입주·이사 상담 신청
--        캠페인 2612_lucky_sms · utm crm_auto / lms / 2612_lucky_sms / my_ticket·sub_consult·wedding_consult
--   ② 대기열에 고객 키(core.f_buyer_key 이름+번호) — 자동 발송이 링크마다 사람별 토큰을 붙임(core.f_sms_link_personalize)
--        → crm.link_hit.buyer_key 로 누가 눌렀는지 · 문자 기록(crm.sms_message.key)도 고객에 묶임
--   ③ fn_link_go: 주소에 {lucky_k} 가 있으면 그 고객의 내 행운권 키로 바꿔 보냄 (고객을 못 찾으면 /lucky/?look=1 확인 화면)
--   예전 lksub·lkwed 는 이미 나간 문자(최문정·시험 번호) 때문에 그대로 둠
-- 되돌리기: fn_link_go 의 mvp_411 한 줄 삭제 · ev.tg_join_sms / ev.f_join_sms 를 mvp_410 / mvp_409 판으로

insert into crm.link (slug, campaign, label, landing, url, utm_source, utm_medium, utm_campaign, utm_content, active, created_by) values
 ('lkmine', '2612_lucky_sms', '행운권 등록 완료 문자 · 내 행운권 바로 보기', 'https://db.samsungat.co.kr/lucky/',
  'https://db.samsungat.co.kr/lucky/?k={lucky_k}&utm_source=crm_auto&utm_medium=lms&utm_campaign=2612_lucky_sms&utm_content=my_ticket',
  'crm_auto','lms','2612_lucky_sms','my_ticket', true, 'mvp_411'),
 ('lksub1', '2612_lucky_sms', '행운권 등록 완료 문자 · 구독 상담신청', 'https://www.samsungsh.co.kr/main/html.php?htmid=service/SamSungSubscription.html',
  'https://www.samsungsh.co.kr/main/html.php?htmid=service/SamSungSubscription.html&utm_source=crm_auto&utm_medium=lms&utm_campaign=2612_lucky_sms&utm_content=sub_consult',
  'crm_auto','lms','2612_lucky_sms','sub_consult', true, 'mvp_411'),
 ('lkwed1', '2612_lucky_sms', '행운권 등록 완료 문자 · 혼수/입주/이사 상담신청', 'https://www.samsungsh.co.kr/main/html.php?htmid=service/SamSungSubscription.html?evt=wedding',
  'https://www.samsungsh.co.kr/main/html.php?htmid=service/SamSungSubscription.html?evt=wedding&utm_source=crm_auto&utm_medium=lms&utm_campaign=2612_lucky_sms&utm_content=wedding_consult',
  'crm_auto','lms','2612_lucky_sms','wedding_consult', true, 'mvp_411')
on conflict (slug) do nothing;

alter table ev.entrant add column if not exists buyer_key char(16);
comment on column ev.entrant.buyer_key is '고객 키 core.f_buyer_key(이름, 번호) — 문자 단축 링크 클릭을 참여 고객에 묶음 (mvp_411)';
create index if not exists entrant_buyer_key_ix on ev.entrant (buyer_key) where buyer_key is not null;
update ev.entrant n set buyer_key = core.f_buyer_key(n.name, pii.f_get('ev.entrant', n.id::text, 'phone'))
 where n.buyer_key is null and n.event_id = ev.f_cur();

/* 단축 링크 → 그 고객의 내 행운권 주소 */
create or replace function ev.f_link_lucky(p_url text, p_key text) returns text
language plpgsql security definer set search_path to 'pg_catalog', 'public' as $$
declare v_id bigint;
begin
  if p_key is not null then
    select n.id into v_id from ev.entrant n where n.buyer_key = p_key::char(16) and n.event_id = ev.f_cur() order by n.id desc limit 1;
  end if;
  if v_id is null then return replace(p_url, 'k={lucky_k}', 'look=1'); end if;
  return replace(p_url, '{lucky_k}', ev.f_look_key(v_id));
end $$;
revoke all on function ev.f_link_lucky(text, text) from public, anon, authenticated;

do $do$
declare d text := pg_get_functiondef('public.fn_link_go(text,text,text)'::regprocedure);
        a text := $a$  if v_url is null then return null; end if;$a$;
begin
  if position('ev.f_link_lucky' in d) > 0 then return; end if;
  if (length(d) - length(replace(d, a, ''))) / length(a) <> 1 then raise exception 'fn_link_go 지점을 찾지 못함'; end if;
  execute replace(d, a, a || $b$
  if position('{lucky_k}' in v_url) > 0 then v_url := ev.f_link_lucky(v_url, v_key); end if;   /* mvp_411 행운권 내 행운권 링크 */$b$);
end $do$;

create or replace function ev.tg_join_sms() returns trigger
language plpgsql security definer set search_path to 'pg_catalog', 'public' as $$
declare v_ph text; v_sb text; v_from timestamptz; v_key text;
begin
  if NEW.join_sms_at is not null or not coalesce(NEW.marketing_ok, false) then return null; end if;
  if TG_OP = 'UPDATE' and coalesce(OLD.marketing_ok, false) then return null; end if;   -- 동의가 새로 켜질 때만
  begin
    v_from := nullif((select value from core.app_setting where key = 'lucky_join_sms_from'), '')::timestamptz;
    if v_from is null or NEW.created_at < v_from or NEW.created_at < now() - interval '1 day' then return null; end if;
    if NEW.event_id is distinct from ev.f_cur() then return null; end if;
    if not exists (select 1 from crm.auto_rule a where a.code = 'lucky_join' and a.enabled and a.archived_at is null) then return null; end if;
    v_ph := pii.f_get('ev.entrant', NEW.id::text, 'phone');
    if coalesce(v_ph, '') = '' then return null; end if;
    v_key := core.f_buyer_key(NEW.name, v_ph);
    v_sb := coalesce((select value from core.app_setting where key = 'short_base'), '');
    insert into crm.auto_send_queue (rule_code, run_date, campaign, buyer_key, phone, name, vars, not_before)
    values ('lucky_join', (now() at time zone 'Asia/Seoul')::date, '2612_lucky_sms', v_key, v_ph, NEW.name,
            jsonb_build_object('내행운권링크', v_sb || 'lkmine', '구독링크', v_sb || 'lksub1', '혼수링크', v_sb || 'lkwed1'), now())
    on conflict do nothing;
    update ev.entrant set join_sms_at = now(), buyer_key = coalesce(buyer_key, v_key::char(16)) where id = NEW.id;
  exception when others then
    raise warning '행운권 등록 완료 문자 대기열 실패 (entrant %): %', NEW.id, sqlerrm;
  end;
  return null;
end $$;
revoke all on function ev.tg_join_sms() from public, anon, authenticated;

/* 수동 발송(관리자 시험·재발송)도 같은 단축 링크 · 고객 키 */
create or replace function ev.f_join_sms(p_ent bigint, p_kind text default 'test', p_by text default null) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog', 'public' as $$
declare t crm.sms_template; v_nm text; v_ph text; v_sb text := coalesce((select value from core.app_setting where key='short_base'),'');
begin
  select * into t from crm.sms_template where code = 'lucky_join_done';
  select n.name, pii.f_get('ev.entrant', n.id::text, 'phone') into v_nm, v_ph from ev.entrant n where n.id = p_ent;
  if v_ph is null then raise exception '참여 고객이 없습니다' using errcode='22023'; end if;
  update ev.entrant set buyer_key = core.f_buyer_key(v_nm, v_ph)::char(16) where id = p_ent and buyer_key is null;
  return core.f_sms_send(
    jsonb_build_array(jsonb_build_object('phone', v_ph, 'name', v_nm, 'key', core.f_buyer_key(v_nm, v_ph),
      'vars', jsonb_build_object('내행운권링크', v_sb || 'lkmine', '구독링크', v_sb || 'lksub1', '혼수링크', v_sb || 'lkwed1'))),
    t.body, '삼성스토어 시흥 행운권', '2612_lucky_sms', p_kind, t.is_ad, coalesce(p_by, 'mvp_411'), '{}'::jsonb);
end $$;
revoke all on function ev.f_join_sms(bigint, text, text) from public, anon, authenticated;
