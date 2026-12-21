-- mvp_409 행운권 — ① QR 담당자 구분 ② 내 행운권 바로 보기 링크 ③ 등록 완료 안내 문자 (2026-12-21)
--   (① 은 feat/lucky-qr-staff 의 mvp_405 였으나 main 에 mvp_405_lucky_list_page·mvp_408_dps_buyday_backfill 이 먼저 들어가 409 로 옮김 · DB 적용 기록 이름은 mvp_408_lucky_qr_staff_join_sms)
-- ① 사용자 "QR에 담당자 구분 넣어줘"
--   지갑 카드 QR = https://db.samsungat.co.kr/lucky/?at=store&by=<core.staff.id>
--   고객이 그 QR 로 처음 등록하면 ev.entrant.qr_staff 에 담당자를 남김
--   이미 등록된 고객이 담당자 QR 로 다시 들어와 등록하면 비어 있을 때만 채움(먼저 들어온 담당자 유지)
--   by 는 매장 직원(core.staff active)만 받음 · 이상한 값은 무시(등록은 그대로)
-- 되돌리기:
--   (fn_lucky_join 은 mvp_392 판으로 다시 만들기) ; alter table ev.entrant drop column qr_staff, drop column qr_staff_at, drop column look_key ;
--   drop function public.fn_lucky_key(text), ev.f_join_sms(bigint,text,text), ev.f_look_url(bigint), ev.f_look_key(bigint) ;
--   delete from crm.sms_template where code='lucky_join_done' ; update crm.link set active=false where slug in ('lksub','lkwed') ;

alter table ev.entrant add column if not exists qr_staff integer references core.staff(id);
alter table ev.entrant add column if not exists qr_staff_at timestamptz;
comment on column ev.entrant.qr_staff is '처음 들어온 담당자 QR (/lucky/?by=core.staff.id) — mvp_405';

create or replace function ev.f_qr_staff(p_data jsonb) returns integer
language sql stable security definer set search_path to 'pg_catalog', 'public' as $$
  select s.id from core.staff s
   where (p_data->>'by') ~ '^[0-9]{1,6}$' and s.id = (p_data->>'by')::int and s.active
$$;

CREATE OR REPLACE FUNCTION public.fn_lucky_join(p_name text, p_phone text, p_data jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare e ev.event; v_ip text; v_nm text := btrim(regexp_replace(coalesce(p_name,''),'\s+',' ','g')); v_ph text := ev.f_phone(p_phone);
  v_ent bigint; v_old text; v_by integer := ev.f_qr_staff(p_data);
begin
  select coalesce(nullif(r.ip,''), r.key) into v_ip from core.f_req_ident() r;
  if (select count(*) from ev.join_log j where j.ip = v_ip and j.at > now() - interval '1 hour') >= 10 then
    return jsonb_build_object('ok',false,'error','등록을 너무 많이 시도했습니다. 직원에게 말씀해 주세요'); end if;
  select * into e from ev.event where id = ev.f_cur();
  if e.id is null then return jsonb_build_object('ok',false,'error','진행 중인 이벤트가 없습니다'); end if;
  if ev.f_today() > e.end_date and not e.keep_open then return jsonb_build_object('ok',false,'error','이벤트 기간이 끝났습니다'); end if;
  if v_nm = '' or char_length(v_nm) > 20 then return jsonb_build_object('ok',false,'error','이름을 적어 주세요'); end if;
  if v_ph !~ '^01[0-9]{8,9}$' then return jsonb_build_object('ok',false,'error','휴대폰 번호를 확인해 주세요'); end if;
  if coalesce((p_data->>'privacy')::boolean,false) = false then return jsonb_build_object('ok',false,'error','개인정보 수집·이용 동의(필수)에 체크해 주세요'); end if;
  insert into ev.join_log(ip) values (v_ip);
  select id, name into v_ent, v_old from ev.entrant where event_id = e.id and phone_mac = pii.f_mac(v_ph, 'p');
  if v_ent is null then
    insert into ev.entrant(event_id, name, phone, created_by, self_reg, channel, qr_staff, qr_staff_at) values (e.id, v_nm, v_ph, '고객 직접', true,
      case when p_data->>'channel' = '방문' then '방문' else '온라인' end, v_by, case when v_by is not null then now() end) returning id into v_ent;
  elsif ev.f_name(v_old) <> ev.f_name(v_nm) then
    return jsonb_build_object('ok',false,'error','이 번호는 다른 이름으로 등록돼 있습니다. 직원에게 말씀해 주세요');
  elsif v_by is not null then
    update ev.entrant set qr_staff = v_by, qr_staff_at = now() where id = v_ent and qr_staff is null;
  end if;
  perform ev.f_consent_save(v_ent, p_data, '고객 화면'); perform ev.f_welcome(v_ent, '고객 화면', null);
  return jsonb_build_object('ok',true,'event',ev.f_pub(e.id),'me',ev.f_me(v_ent));
end $function$;

-- 담당자별 QR 등록 수 (관리자 확인용 · 개인정보 없이 숫자만)
create or replace view ev.v_qr_staff as
  select e.event_id, s.id as staff_id, s.name as staff, count(*) as entrants,
         count(*) filter (where e.marketing_ok) as marketing_ok,
         min(e.qr_staff_at) as first_at, max(e.qr_staff_at) as last_at
    from ev.entrant e join core.staff s on s.id = e.qr_staff
   group by 1,2,3;
revoke all on ev.v_qr_staff from public, anon, authenticated;

-- ② 내 행운권 바로 보기 링크 — 사용자 "참여등록 완료한 고객에게는 내행운권 확인 페이지가 바로 보이는 URL"
--   https://db.samsungat.co.kr/lucky/?k=<look_key>  (사람마다 20자 무작위 · 이름·번호를 다시 적지 않아도 바로 내 행운권)
--   키는 처음 필요할 때 만든다(ev.f_look_key) · 틀린 키는 ev.lookup_fail 에 남겨 이름·번호 조회와 같은 횟수 제한
alter table ev.entrant add column if not exists look_key text;
create unique index if not exists entrant_look_key_uq on ev.entrant(look_key) where look_key is not null;
comment on column ev.entrant.look_key is '내 행운권 바로 보기 링크 키 /lucky/?k= — mvp_409';

create or replace function ev.f_look_key(p_ent bigint) returns text
language plpgsql security definer set search_path to 'pg_catalog', 'public' as $$
declare v text;
begin
  select look_key into v from ev.entrant where id = p_ent;
  if v is null then
    v := translate(encode(extensions.gen_random_bytes(15), 'base64'), '+/=', '-_');
    update ev.entrant set look_key = v where id = p_ent and look_key is null returning look_key into v;
    if v is null then select look_key into v from ev.entrant where id = p_ent; end if;
  end if;
  return v;
end $$;
revoke all on function ev.f_look_key(bigint) from public, anon, authenticated;

create or replace function ev.f_look_url(p_ent bigint) returns text
language sql security definer set search_path to 'pg_catalog', 'public' as $$
  select 'https://db.samsungat.co.kr/lucky/?k=' || ev.f_look_key(p_ent)
$$;
revoke all on function ev.f_look_url(bigint) from public, anon, authenticated;

create or replace function public.fn_lucky_key(p_key text) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog', 'public' as $function$
declare v_ip text; v_ent bigint; v_nm text; v_ph text; e ev.event; v_new int[] := '{}';
begin
  select coalesce(nullif(r.ip,''), r.key) into v_ip from core.f_req_ident() r;
  if (select count(*) from ev.lookup_fail f where f.ip = v_ip and f.at > now() - interval '10 minutes') >= 15 then
    return jsonb_build_object('ok',false,'error','조회를 너무 많이 시도했습니다. 10분 뒤 다시 해 주세요'); end if;
  if coalesce(p_key,'') !~ '^[A-Za-z0-9_-]{16,40}$' then return jsonb_build_object('ok',false,'error','링크가 올바르지 않습니다'); end if;
  select n.id, n.name, pii.f_get('ev.entrant', n.id::text, 'phone') into v_ent, v_nm, v_ph
    from ev.entrant n where n.look_key = p_key and n.event_id = ev.f_cur();
  if v_ent is null then
    insert into ev.lookup_fail(ip) values (v_ip);
    return jsonb_build_object('ok',false,'error','링크가 만료됐거나 올바르지 않습니다. 이름·휴대폰 번호로 확인해 주세요'); end if;
  select * into e from ev.event where id = ev.f_cur();
  if e.id is not null and e.drawn_at is null and (e.keep_open or ev.f_today() between e.start_date and e.end_date) then
    v_new := ev.f_grant(v_ent, 'join', null, '고객 화면');
  end if;
  return jsonb_build_object('ok',true,'event',ev.f_pub(ev.f_cur()),'me',ev.f_me(v_ent),'new',to_jsonb(v_new),
                            'who',jsonb_build_object('name',v_nm,'phone',ev.f_phone(v_ph)));
end $function$;
revoke all on function public.fn_lucky_key(text) from public;
grant execute on function public.fn_lucky_key(text) to anon, authenticated;

-- ③ 등록 완료 안내 문자 — 사용자 "DATACENTER에서 등록완료한 고객에게 문자로 안내 · 12월 사전예약 3배 혜택 ·
--    구독 / 혼수·입주·이사 문의 링크 · 전화 1588-4861 · 일단은 테스트로만"
--   문구 = crm.sms_template 'lucky_join_done' (관리자 › 문자 › 템플릿에서 고칠 수 있음)
--   {이름} · {내행운권링크}(사람마다 ?k=) · 문의 링크 2개는 단축 링크(crm.link · 클릭 집계)
--   보내기 = ev.f_join_sms(entrant, kind) — 지금은 kind 'test'(시험 번호 1통)로만 쓴다. 등록 때 자동 발송은 아직 안 붙임.
insert into crm.campaign (code, name, medium, landing, note, created_by) values
 ('2612_lucky_sms', '행운권 등록 완료 안내 문자', 'lms', 'https://db.samsungat.co.kr/lucky/', 'mvp_409', 'mvp_409')
on conflict (code) do nothing;
insert into crm.link (slug, campaign, label, landing, url, utm_source, utm_medium, utm_campaign, utm_content, active, created_by) values
 ('lksub', '2612_lucky_sms', '행운권 등록 완료 문자 · 구독 상담신청', 'https://www.samsungsh.co.kr/main/html.php?htmid=service/SamSungSubscription.html',
  'https://www.samsungsh.co.kr/main/html.php?htmid=service/SamSungSubscription.html&utm_source=crm_auto&utm_medium=lms&utm_campaign=2612_lucky_sms&utm_content=sub_consult',
  'crm_auto','lms','2612_lucky_sms','sub_consult', true, 'mvp_409'),
 ('lkwed', '2612_lucky_sms', '행운권 등록 완료 문자 · 혼수/입주/이사 상담신청', 'https://www.samsungsh.co.kr/main/html.php?htmid=service/SamSungSubscription.html?evt=wedding',
  'https://www.samsungsh.co.kr/main/html.php?htmid=service/SamSungSubscription.html?evt=wedding&utm_source=crm_auto&utm_medium=lms&utm_campaign=2612_lucky_sms&utm_content=wedding_consult',
  'crm_auto','lms','2612_lucky_sms','wedding_consult', true, 'mvp_409')
on conflict (slug) do nothing;

insert into crm.sms_template (code, label, body, scope, is_ad, sort, active, note) values
 ('lucky_join_done', '행운권 등록 완료 안내', E'[삼성스토어 시흥]\n{이름} 고객님, 행운권 등록이 완료되었습니다.\n\n▶ 내 행운권 바로 보기\n{내행운권링크}\n\n★ 12월 사전예약 시 혜택 최대 3배\n· 구독 상담 신청\n{구독링크}\n· 혼수·입주·이사 상담 신청\n{혼수링크}\n\n■ 행운권 경품\n1등 삼성 Bespoke AI 제트 무선청소기\n2등 블루스카이 5500 공기청정기\n3등 AGK 스빙 전동 채칼\n4등 카누 바리스타 캡슐커피머신\n5등 블랙앤데커 두유 제조기\n\n■ 추첨일 2027년 1월 31일\n\n문의 1588-4861',
  'admin', false, 50, true, 'mvp_409 · 행운권 등록 완료 고객 안내 (ev.f_join_sms)')
on conflict (code) do nothing;

create or replace function ev.f_join_sms(p_ent bigint, p_kind text default 'test', p_by text default null) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog', 'public' as $$
declare t crm.sms_template; v_nm text; v_ph text; v_sb text := coalesce((select value from core.app_setting where key='short_base'),'');
begin
  select * into t from crm.sms_template where code = 'lucky_join_done';
  select n.name, pii.f_get('ev.entrant', n.id::text, 'phone') into v_nm, v_ph from ev.entrant n where n.id = p_ent;
  if v_ph is null then raise exception '참여 고객이 없습니다' using errcode='22023'; end if;
  return core.f_sms_send(
    jsonb_build_array(jsonb_build_object('phone', v_ph, 'name', v_nm,
      'vars', jsonb_build_object('내행운권링크', ev.f_look_url(p_ent), '구독링크', v_sb || 'lksub', '혼수링크', v_sb || 'lkwed'))),
    t.body, '삼성스토어 시흥 행운권', '2612_lucky_sms', p_kind, t.is_ad, coalesce(p_by, 'mvp_409'), '{}'::jsonb);
end $$;
revoke all on function ev.f_join_sms(bigint, text, text) from public, anon, authenticated;
