-- mvp_463 · 2026-12-31 — 상담센터 고객 정보 추가 인증(MFA · 문자 6자리)
-- (Supabase 마이그레이션 기록에는 mvp_462_store_mfa 이름으로 들어갔다 — 같은 날 다른 작업이 462 를 먼저 써서 463 으로 번호만 바꿨다)
-- 사용자 결정: "고객 정보 보는곳엔 MFA" · "한 아이피는 7일에 한번" · "문자로 하자" · 통과 단위 = 담당자 + IP ("만들기")
--
-- 무엇을 하나
--   고객 정보를 여는 함수들이 모두 지나는 core.f_store_pii 에, 비밀번호 재확인(60분) 다음 문턱을 하나 더 둔다.
--   '이 담당자가 이 IP 에서 7일 안에 문자 인증을 했는가' — 아니면 '[MFA] …' 를 던지고, 화면이 6자리 창을 띄운다.
--
-- 스위치  core.app_setting  store_mfa = off | test | on   (처음 값 off — 아무도 영향 없음)
--   off  : 검사 안 함 (지금까지와 같음)
--   test : store_mfa_staff(담당자 id 를 쉼표로) 에 든 사람만 검사 — 테스트 계정으로 먼저 본다
--   on   : 모든 담당자 검사. 세션 없이(4자리 코드만으로) 들어온 호출은 고객 정보가 닫힌다
--   store_mfa_days = 한 번 통과하면 다시 묻지 않는 날 수 (기본 7 · 1~30)
--
-- 통과 단위 = 담당자 + IP  (IPv6 는 앞 /64 로 묶는다 · IP 를 모르면 그 로그인 세션 동안만)
-- 코드: 6자리 · 5분 · 5번 틀리면 못 씀 · 다시 받기는 1분에 한 번 · 1시간 5번 · 해시만 저장
-- 문자: core.f_sms_send (센드온 · kind test = 설정 모드와 무관하게 실제 발송 · 관리자 암호 키 인증과 같은 방식)
--       보낸 뒤 crm.sms_message.body 의 코드는 ****** 로 가린다 (발송 기록에 코드가 남지 않게)
-- 기록: crm.access_log  store_mfa_send · store_mfa_fail · store_mfa_ok
--
-- 되돌리기: update core.app_setting set value='off' where key='store_mfa';   (함수 · 표는 그대로 둬도 영향 없음)
-- 켜는 순서: ① store/test 에서 test 모드로 확인 → ② store.html 에 창 승격(없으면 '[MFA] …' 글만 보인다)
--            → ③ 휴대폰 없는 재직자 번호 입력 → ④ on.  on 전에 f_store_pii 를 부르는 함수들의 p_me 가 담당자 이름인지 다시 본다.

create table if not exists core.staff_mfa_trust (
  staff_id bigint      not null references core.staff(id),
  ipkey    text        not null,
  ok_at    timestamptz not null default now(),
  ok_until timestamptz not null,
  sid      bigint,
  primary key (staff_id, ipkey)
);
comment on table core.staff_mfa_trust is 'mvp_463 상담센터 추가 인증 — 담당자 + IP 별 통과 기록 (ok_until 까지 다시 묻지 않음)';

create table if not exists core.staff_mfa_otp (
  staff_id  bigint primary key references core.staff(id),
  code_hash text,
  exp       timestamptz,
  tries     int not null default 0,
  sent_at   timestamptz,
  win_start timestamptz,
  win_n     int not null default 0
);
comment on table core.staff_mfa_otp is 'mvp_463 상담센터 추가 인증 — 보낸 인증번호(해시만) · 틀린 횟수 · 보내기 횟수 창';

alter table core.staff_mfa_trust enable row level security;
alter table core.staff_mfa_otp   enable row level security;
revoke all on core.staff_mfa_trust, core.staff_mfa_otp from anon, authenticated;

insert into core.app_setting (key, value) values ('store_mfa', 'off'), ('store_mfa_days', '7'), ('store_mfa_staff', '')
on conflict (key) do nothing;

-- 통과 단위의 열쇠: IPv4 는 그대로 · IPv6 는 /64 · 모르면 세션
create or replace function core.f_mfa_ipkey(p_sid bigint)
 returns text
 language plpgsql
 stable
 set search_path to 'pg_catalog', 'public'
as $function$
declare v text;
begin
  select btrim(coalesce(r.ip, '')) into v from core.f_req_ident() r;
  if coalesce(v, '') = '' then return 'sid:' || coalesce(p_sid::text, '0'); end if;
  if position(':' in v) > 0 then
    begin
      return host(network(set_masklen(v::inet, 64))) || '/64';
    exception when others then return v;
    end;
  end if;
  return v;
end $function$;

create or replace function core.f_mfa_trusted(p_staff bigint, p_sid bigint)
 returns boolean
 language sql
 stable
 security definer
 set search_path to 'pg_catalog', 'public'
as $function$
  select exists (select 1 from core.staff_mfa_trust t
                  where t.staff_id = p_staff and t.ipkey = core.f_mfa_ipkey(p_sid) and t.ok_until > now());
$function$;

-- 고객 정보 문턱: 비밀번호 재확인(기존 그대로) → 추가 인증(새로)
create or replace function core.f_store_pii(p_me text, p_action text, p_n integer default null::integer)
 returns void
 language plpgsql
 security definer
 set search_path to 'pg_catalog', 'public'
as $function$
declare v_sid bigint; v_el timestamptz; v_mode text; v_staff bigint;
begin
  v_sid := nullif(current_setting('dc.sid', true), '')::bigint;
  if v_sid is not null or core.f_store_session_mode() then
    select elevated_until into v_el from core.staff_session where id = v_sid;
    if v_el is null or v_el < now() then
      raise exception '[REAUTH] 고객 정보를 보려면 비밀번호를 다시 입력하세요' using errcode = '28000';
    end if;
  end if;
  /* 추가 인증 (mvp_463): store_mfa = off 면 여기서 아무것도 하지 않는다 */
  v_mode := coalesce((select value from core.app_setting where key = 'store_mfa'), 'off');
  if v_mode in ('on', 'test') then
    select s.id into v_staff from core.staff s where s.name = p_me and s.active;
    if v_mode = 'on'
       or (v_staff is not null and v_staff::text = any (string_to_array(
             regexp_replace(coalesce((select value from core.app_setting where key = 'store_mfa_staff'), ''), '\s', '', 'g'), ','))) then
      if v_sid is null or v_staff is null then
        raise exception '고객 정보는 아이디와 비밀번호로 로그인한 뒤에 볼 수 있습니다' using errcode = '28000';
      end if;
      if not core.f_mfa_trusted(v_staff, v_sid) then
        raise exception '[MFA] 고객 정보를 보려면 문자 인증이 필요합니다' using errcode = '28000';
      end if;
    end if;
  end if;
  insert into crm.access_log (action, row_count, reason, actor_email) values ('store:' || p_action, p_n, null, 'store:' || coalesce(p_me, ''));
end $function$;

-- 인증번호 보내기
create or replace function public.fn_store_mfa_send()
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'pg_catalog', 'public'
as $function$
/* mvp_463 — 상담센터 추가 인증: 로그인한 담당자의 등록 휴대폰으로 6자리 (1분에 한 번 · 1시간 5번 · 해시만 저장) */
declare v_me text; v_sid bigint; v_staff bigint; v_phone text; v_el timestamptz; o core.staff_mfa_otp%rowtype; v_code text; v_res jsonb;
begin
  if core.f_store_tok() is null then raise exception '[RELOGIN] 로그인이 필요합니다' using errcode = '28000'; end if;
  v_me := core.f_staff('');
  v_sid := nullif(current_setting('dc.sid', true), '')::bigint;
  select elevated_until into v_el from core.staff_session where id = v_sid;
  if v_el is null or v_el < now() then raise exception '[REAUTH] 비밀번호를 먼저 확인하세요' using errcode = '28000'; end if;
  select s.id, regexp_replace(coalesce(s.mobile, ''), '\D', '', 'g') into v_staff, v_phone from core.staff s where s.name = v_me and s.active;
  if v_staff is null then raise exception '[RELOGIN] 로그인이 필요합니다' using errcode = '28000'; end if;
  if core.f_mfa_trusted(v_staff, v_sid) then return jsonb_build_object('ok', true, 'trusted', true); end if;
  if v_phone !~ '^01[016789][0-9]{7,8}$' then
    raise exception '등록된 휴대폰 번호가 없어 인증번호를 보낼 수 없습니다 — 관리자에게 번호 등록을 요청하세요' using errcode = '28000';
  end if;
  select * into o from core.staff_mfa_otp where staff_id = v_staff;
  /* 방금 보낸 번호가 살아 있으면 새로 보내지 않는다 (창을 닫았다 다시 연 경우) */
  if o.sent_at is not null and o.sent_at > now() - interval '60 seconds' and o.code_hash is not null and o.exp > now() then
    return jsonb_build_object('ok', true, 'last4', right(v_phone, 4), 'again_in', greatest(1, 60 - extract(epoch from (now() - o.sent_at))::int));
  end if;
  if o.win_start is not null and o.win_start > now() - interval '1 hour' and o.win_n >= 5 then
    raise exception '인증번호는 1시간에 5번까지 받을 수 있습니다 — 잠시 뒤 다시 해 주세요' using errcode = '28000';
  end if;
  v_code := lpad(((('x' || encode(extensions.gen_random_bytes(4), 'hex'))::bit(32)::bigint & 2147483647) % 1000000)::text, 6, '0');
  v_res := core.f_sms_send(jsonb_build_array(jsonb_build_object('phone', v_phone, 'name', v_me)),
    '[데이터센터] 상담센터 인증번호 ' || v_code || ' (5분 안에 입력 · 남에게 알려주지 마세요)',
    '데이터센터 인증', 'store_mfa', 'test', false, 'store:' || v_me, '{}'::jsonb);
  if coalesce((v_res ->> 'sent')::int, 0) < 1 then
    raise exception '인증번호 문자를 보내지 못했습니다 (%) — 잠시 뒤 다시 해 주세요',
      coalesce(v_res -> 'items' -> 0 ->> 'reason', v_res -> 'groups' -> 0 ->> 'message', '원인 모름') using errcode = '28000';
  end if;
  /* 발송 기록에는 코드를 남기지 않는다 */
  update crm.sms_message set body = replace(body, v_code, '******') where batch_id = (v_res ->> 'batch_id')::uuid;
  insert into core.staff_mfa_otp (staff_id, code_hash, exp, tries, sent_at, win_start, win_n)
  values (v_staff, encode(extensions.digest(v_code || ':' || v_staff::text || ':store_mfa', 'sha256'), 'hex'), now() + interval '5 minutes', 0, now(), now(), 1)
  on conflict (staff_id) do update set code_hash = excluded.code_hash, exp = excluded.exp, tries = 0, sent_at = now(),
     win_start = case when core.staff_mfa_otp.win_start is null or core.staff_mfa_otp.win_start < now() - interval '1 hour' then now() else core.staff_mfa_otp.win_start end,
     win_n     = case when core.staff_mfa_otp.win_start is null or core.staff_mfa_otp.win_start < now() - interval '1 hour' then 1 else core.staff_mfa_otp.win_n + 1 end;
  insert into crm.access_log (action, row_count, reason, actor_email) values ('store_mfa_send', 1, '뒤 ' || right(v_phone, 4), 'store:' || v_me);
  return jsonb_build_object('ok', true, 'last4', right(v_phone, 4), 'exp_sec', 300);
end $function$;

-- 인증번호 확인 — 틀린 횟수가 남아야 하므로 틀려도 예외를 던지지 않고 ok:false 를 돌려준다
create or replace function public.fn_store_mfa_verify(p_code text)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'pg_catalog', 'public'
as $function$
/* mvp_463 — 상담센터 추가 인증: 6자리 확인 → 이 담당자 + 이 IP 를 store_mfa_days(기본 7)일 동안 통과로 기록 */
declare v_me text; v_sid bigint; v_staff bigint; o core.staff_mfa_otp%rowtype; v_in text; v_days int; v_key text; v_until timestamptz; v_n int;
begin
  if core.f_store_tok() is null then raise exception '[RELOGIN] 로그인이 필요합니다' using errcode = '28000'; end if;
  v_me := core.f_staff('');
  v_sid := nullif(current_setting('dc.sid', true), '')::bigint;
  select s.id into v_staff from core.staff s where s.name = v_me and s.active;
  if v_staff is null then raise exception '[RELOGIN] 로그인이 필요합니다' using errcode = '28000'; end if;
  v_in := regexp_replace(coalesce(p_code, ''), '\D', '', 'g');
  select * into o from core.staff_mfa_otp where staff_id = v_staff for update;
  if o.code_hash is null or o.exp is null or o.exp < now() then
    return jsonb_build_object('ok', false, 'expired', true, 'msg', '인증번호가 없거나 5분이 지났습니다 — [다시 받기]를 누르세요');
  end if;
  if o.tries >= 5 then
    return jsonb_build_object('ok', false, 'expired', true, 'msg', '5번 틀려 이 인증번호는 쓸 수 없습니다 — [다시 받기]를 누르세요');
  end if;
  if length(v_in) <> 6 or encode(extensions.digest(v_in || ':' || v_staff::text || ':store_mfa', 'sha256'), 'hex') <> o.code_hash then
    v_n := o.tries + 1;
    update core.staff_mfa_otp set tries = v_n where staff_id = v_staff;
    insert into crm.access_log (action, row_count, reason, actor_email) values ('store_mfa_fail', v_n, null, 'store:' || v_me);
    return jsonb_build_object('ok', false, 'left', 5 - v_n, 'msg',
      case when v_n < 5 then format('인증번호가 맞지 않습니다 (%s/5)', v_n) else '5번 틀렸습니다 — [다시 받기]로 새 번호를 받으세요' end);
  end if;
  v_days := greatest(1, least(30, coalesce((select nullif(btrim(value), '')::int from core.app_setting where key = 'store_mfa_days'), 7)));
  v_key := core.f_mfa_ipkey(v_sid);
  v_until := now() + v_days * interval '1 day';
  insert into core.staff_mfa_trust (staff_id, ipkey, ok_at, ok_until, sid) values (v_staff, v_key, now(), v_until, v_sid)
  on conflict (staff_id, ipkey) do update set ok_at = now(), ok_until = excluded.ok_until, sid = excluded.sid;
  update core.staff_mfa_otp set code_hash = null, exp = null, tries = 0 where staff_id = v_staff;
  insert into crm.access_log (action, row_count, reason, actor_email) values ('store_mfa_ok', 1, v_key, 'store:' || v_me);
  return jsonb_build_object('ok', true, 'until', v_until, 'days', v_days);
end $function$;

revoke all on function core.f_mfa_ipkey(bigint), core.f_mfa_trusted(bigint, bigint) from public, anon, authenticated;
revoke all on function public.fn_store_mfa_send(), public.fn_store_mfa_verify(text) from public;
grant execute on function public.fn_store_mfa_send(), public.fn_store_mfa_verify(text) to anon, authenticated, service_role;

-- 테스트 계정(id 14 'test')의 휴대폰은 가짜 모양 번호였다 → 사용자 본인 번호로 바꿨다 (번호는 여기 적지 않는다 · execute_sql 로 한 줄)
--   그 계정의 잠금 해제 뒷번호 4자리도 같이 바뀐다.
