-- mvp_405 행운권 QR 담당자 구분 (2026-12-21 사용자 "QR에 담당자 구분 넣어줘")
--   지갑 카드 QR = https://db.samsungat.co.kr/lucky/?at=store&by=<core.staff.id>
--   고객이 그 QR 로 처음 등록하면 ev.entrant.qr_staff 에 담당자를 남김
--   이미 등록된 고객이 담당자 QR 로 다시 들어와 등록하면 비어 있을 때만 채움(먼저 들어온 담당자 유지)
--   by 는 매장 직원(core.staff active)만 받음 · 이상한 값은 무시(등록은 그대로)
-- 되돌리기:
--   (fn_lucky_join 은 mvp_392 판으로 다시 만들기) ; alter table ev.entrant drop column qr_staff ;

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
