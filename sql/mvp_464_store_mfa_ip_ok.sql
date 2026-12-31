-- mvp_464 · 2026-12-31 — 상담센터 추가 인증: 지금까지 접속한 IP 는 문자 없이 통과
-- 사용자 결정: "그냥 지금 들어온 ip 들은 다 되는걸로하자 · 다음주 화요일에 점검하는걸로"  (점검 = 2027-01-05 화)
--
-- 무엇을 하나
--   core.staff_mfa_ip_ok = 문자 인증 없이 통과시키는 IP 목록 (누가 쓰든 그 IP 면 통과 · until 이 비면 기한 없음).
--   2026-12-31 까지 담당자 로그인(core.staff_session)에 쓰인 IP 전부를 넣었다 (넣은 수는 아래 insert 결과 · IP 는 여기 적지 않는다).
--   core.f_mfa_trusted = '담당자 + IP 통과 기록(7일)' 또는 '통과 IP 목록' 이면 참.
--   → 추가 인증을 켜도 목록 안 IP 에서는 지금처럼 비밀번호만 · 목록 밖 IP 에서만 문자 6자리.
--
-- 같이 고친 것: core.f_store_pii — 세션 없이(4자리 코드만으로) 온 호출도 목록 안 IP 면 지금처럼 통과,
--   목록 밖이면 '로그인한 뒤에 볼 수 있습니다' (mvp_463 은 on 일 때 세션 없는 호출을 IP 와 무관하게 닫았다).
--
-- 스위치(core.app_setting store_mfa)는 이 파일에서 바꾸지 않는다.
-- 2027-01-05 점검 때 볼 것: 목록의 IP 가 매장 것인지 · 집/휴대폰 것인지 (select ipkey, note, added_at from core.staff_mfa_ip_ok)
--   — 지난 접속 기록에 든 IP 를 그대로 믿은 것이라, 남이 쓴 IP 가 섞였으면 그 줄을 빼야 한다.
-- 목록 손보기: IP 추가 = insert … / 기한 두기 = update … set until = … / 빼기 = until 을 지난 시각으로.

create table if not exists core.staff_mfa_ip_ok (
  ipkey    text primary key,
  note     text,
  added_at timestamptz not null default now(),
  until    timestamptz
);
comment on table core.staff_mfa_ip_ok is 'mvp_464 상담센터 추가 인증 — 문자 없이 통과시키는 IP 목록 (until 이 비면 기한 없음 · 2027-01-05 점검)';
alter table core.staff_mfa_ip_ok enable row level security;
revoke all on core.staff_mfa_ip_ok from anon, authenticated;

insert into core.staff_mfa_ip_ok (ipkey, note)
select distinct case when btrim(ss.ip) like '%:%' then host(network(set_masklen(btrim(ss.ip)::inet, 64))) || '/64' else btrim(ss.ip) end,
       '2026-12-31 이전 접속 IP · 2027-01-05 점검'
  from core.staff_session ss
 where coalesce(btrim(ss.ip), '') <> ''
on conflict (ipkey) do nothing;

create or replace function core.f_mfa_trusted(p_staff bigint, p_sid bigint)
 returns boolean
 language sql
 stable
 security definer
 set search_path to 'pg_catalog', 'public'
as $function$
  /* mvp_464: 담당자 + IP 통과 기록(7일) 또는 통과 IP 목록 */
  with k as (select core.f_mfa_ipkey(p_sid) as ipkey)
  select exists (select 1 from core.staff_mfa_trust t, k where t.staff_id = p_staff and t.ipkey = k.ipkey and t.ok_until > now())
      or exists (select 1 from core.staff_mfa_ip_ok a, k where a.ipkey = k.ipkey and (a.until is null or a.until > now()));
$function$;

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
  /* 추가 인증 (mvp_463 · mvp_464): store_mfa = off 면 여기서 아무것도 하지 않는다.
     통과 = 이 담당자 + 이 IP 가 7일 안에 문자 인증을 했거나, 통과 IP 목록(core.staff_mfa_ip_ok)에 든 IP */
  v_mode := coalesce((select value from core.app_setting where key = 'store_mfa'), 'off');
  if v_mode in ('on', 'test') then
    select s.id into v_staff from core.staff s where s.name = p_me and s.active;
    if v_mode = 'on'
       or (v_staff is not null and v_staff::text = any (string_to_array(
             regexp_replace(coalesce((select value from core.app_setting where key = 'store_mfa_staff'), ''), '\s', '', 'g'), ','))) then
      if v_staff is null then
        raise exception '고객 정보는 아이디와 비밀번호로 로그인한 뒤에 볼 수 있습니다' using errcode = '28000';
      end if;
      if not core.f_mfa_trusted(v_staff, v_sid) then
        if v_sid is null then
          raise exception '고객 정보는 아이디와 비밀번호로 로그인한 뒤에 볼 수 있습니다' using errcode = '28000';
        end if;
        raise exception '[MFA] 고객 정보를 보려면 문자 인증이 필요합니다' using errcode = '28000';
      end if;
    end if;
  end if;
  insert into crm.access_log (action, row_count, reason, actor_email) values ('store:' || p_action, p_n, null, 'store:' || coalesce(p_me, ''));
end $function$;

revoke all on function core.f_mfa_trusted(bigint, bigint) from public, anon, authenticated;

-- 덧붙임 (같은 날 · Supabase 기록 이름 mvp_464b_store_mfa_test_ignores_ip_list)
-- 사용자: "화요일에 켜기 · 그 화면을 테스트해보고 싶어" → 시험 모드(store_mfa = test)에서는 통과 IP 목록을 보지 않는다.
--   목록 안 IP(매장 등)에서도 인증번호 창을 볼 수 있게. on 모드는 그대로 '통과 기록 또는 통과 IP 목록'.
create or replace function core.f_mfa_trusted(p_staff bigint, p_sid bigint)
 returns boolean
 language sql
 stable
 security definer
 set search_path to 'pg_catalog', 'public'
as $function$
  with k as (select core.f_mfa_ipkey(p_sid) as ipkey)
  select exists (select 1 from core.staff_mfa_trust t, k where t.staff_id = p_staff and t.ipkey = k.ipkey and t.ok_until > now())
      or (coalesce((select value from core.app_setting where key = 'store_mfa'), 'off') <> 'test'
          and exists (select 1 from core.staff_mfa_ip_ok a, k where a.ipkey = k.ipkey and (a.until is null or a.until > now())));
$function$;
revoke all on function core.f_mfa_trusted(bigint, bigint) from public, anon, authenticated;
