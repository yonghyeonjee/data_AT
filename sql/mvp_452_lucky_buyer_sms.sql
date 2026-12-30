-- mvp_452 · 2026-12-30 · 12월 구매 고객(행운권 미등록)에게 행운권 받기 + 삼세페 시작 안내 문자 — 준비
-- 적용 기록용 — DB 에는 이미 반영돼 있다. **문자는 아직 보내지 않았다**(사용자 확인 뒤 발송).
-- 사용자: "행운권을 받을 수 있는 고객에게 행운권을 부여하면서 삼세페 시작을 알리는 문자를 내일 보낼거야
--          · 1월 1일 00시부터 사전예약 form은 삼세페 문의 예약으로 변경할 거야" → 등록 링크 방식으로 "그렇게 준비"
--
-- 행운권은 개인정보·마케팅 수신에 동의하고 등록한 고객에게만 나간다 → 미리 넣어 주지 않고,
-- 문자의 링크로 등록하면 mvp_451(ev.f_dps_buy_sync · 10분마다)이 구매 완료까지 최대 8장을 준다.
--   되돌림 시험(대상 1명): 등록 → 8장(등록 1 · 상담 완료 2 · 구매 예약 2 · 구매 완료 3 · 전부 12월분) · 유입 src crm_sms
--                         · 등록 완료 자동 문자 대기 1건 · 대상 249 → 248
--
-- 대상(발송 순간에 다시 뽑는다) = 행사 기간 DPS 구매(판매 − 해약/교환 합 > 0 · 'DPS 소모품(대량)' 제외) 고객 중
--   휴대폰 번호 있음 · 공용 고객 아님 · 행운권 미등록(번호·고객키) · 수신거부 목록 아님 · **DPS 수신거부(consent_dps = false) 아님**
--   · 이 캠페인으로 이미 보낸 고객 아님 · 같은 번호는 한 번.  12-30 기준 249명(미등록 291 → 휴대폰·수신거부 아님 286 → DPS 수신거부 37 제외).
--   광고 문자 근거: 수신 동의 또는 최근 6개월 거래 고객(mvp_229 와 같은 규칙) — 12월 구매 고객이라 해당.
-- 문구 = crm.sms_template 'lucky_buyer_ssf'(광고 · (광고) 머리와 080 무료거부 꼬리는 발송 함수가 붙임 · LMS 512바이트)
-- 발송 설정이 테스트 모드(core.sms_config.mode = 'test')라 실제로 보내려면 발송 때만 live 로 바꿔야 한다(사용자 확인 사항).

insert into crm.campaign (code, name, medium, landing, send_on, note, active, created_by)
values ('2612_lucky_buyer_sms', '12월 구매 고객 — 행운권 받기 · 삼세페 시작 안내 문자', 'lms', 'https://db.samsungat.co.kr/lucky/', date '2026-12-31',
        'mvp_452 · 12월 DPS 구매 고객 중 행운권 미등록 · 등록하면 구매 완료까지 자동 지급(mvp_451)', true, 'mvp_452')
on conflict (code) do nothing;

-- 단축 링크 (6자 — 사람별 토큰이 붙는다)
insert into crm.link (slug, campaign, label, landing, url, utm_source, utm_medium, utm_campaign, utm_content, active, created_by) values
 ('lkbuy1', '2612_lucky_buyer_sms', '12월 구매 고객 문자 · 행운권 받기', 'https://db.samsungat.co.kr/lucky/',
  'https://db.samsungat.co.kr/lucky/?utm_source=crm_sms&utm_medium=lms&utm_campaign=2612_lucky_buyer_sms&utm_content=buyer_join',
  'crm_sms', 'lms', '2612_lucky_buyer_sms', 'buyer_join', true, 'mvp_452'),
 ('ssfsms', '2612_lucky_buyer_sms', '12월 구매 고객 문자 · 삼세페 상담 신청', 'https://www.samsungsh.co.kr/main/html.php?htmid=service/SamSungSubscription.html',
  'https://www.samsungsh.co.kr/main/html.php?htmid=service/SamSungSubscription.html&evt=samsefe&from=buyer_sms&utm_source=crm_sms&utm_medium=lms&utm_campaign=2612_lucky_buyer_sms&utm_content=ssf_consult',
  'crm_sms', 'lms', '2612_lucky_buyer_sms', 'ssf_consult', true, 'mvp_452')
on conflict (slug) do nothing;

insert into crm.sms_template (code, label, body, scope, is_ad, sort, active, note)
values ('lucky_buyer_ssf', '12월 구매 고객 · 행운권 받기 + 삼세페 시작',
E'[삼성스토어 시흥]\n{이름} 고객님, 12월에 구매해 주셔서 감사합니다.\n\n■ 구매 고객님께 행운권 최대 8장\n아래에서 등록만 하시면 구매 내역이 확인되어 자동으로 지급됩니다.\n▶ 행운권 받기\nhttps://www.samsungsh.co.kr/data/r.html?lkbuy1\n· 1등 삼성 Bespoke AI 제트 무선청소기\n· 추첨 2027년 1월 31일\n\n■ 삼성전자 세일 페스타(삼세페) 7주년\n2027년 1월 1일 ~ 2월 15일\n▶ 삼세페 상담 신청\nhttps://www.samsungsh.co.kr/data/r.html?ssfsms\n\n문의 1588-4861',
 'admin', true, 52, true, 'mvp_452 · 2026-12-31 발송용 · 대상 = ev.f_buyer_sms_rows()')
on conflict (code) do nothing;

create or replace function ev.f_buyer_sms_rows(p_campaign text default '2612_lucky_buyer_sms') returns jsonb
language sql stable security definer set search_path to 'pg_catalog','public' as $f$
with e as (select * from ev.event where id = ev.f_cur()),
buy as (
  select s.buyer_key
    from dps.sale s, e
   where s.sale_date between e.start_date and e.end_date
     and s.doc_type in ('판매','해약/교환') and coalesce(s.channel,'') <> 'DPS 소모품(대량)' and s.buyer_key is not null
   group by s.buyer_key
  having sum(s.amount) > 0 and min(s.sale_date) filter (where s.doc_type = '판매' and s.amount > 0) is not null),
t as (
  select distinct on (c.phone_mac) c.id, c.name, c.buyer_key, pii.f_get('crm.customer', c.id::text, 'phone') ph
    from buy b join crm.customer c on c.buyer_key = b.buyer_key cross join e
   where coalesce(c.phone_mob, false) and not coalesce(c.is_placeholder, false)
     and c.consent_dps is not false                                   /* DPS 수신거부 고객 제외 */
     and not exists (select 1 from ev.entrant n where n.event_id = e.id and (n.phone_mac = c.phone_mac or n.buyer_key = c.buyer_key))
     and not exists (select 1 from crm.sms_optout o where o.released_at is null and o.phone_m8 = c.phone_m8)
     and not exists (select 1 from crm.send_log g where g.campaign = p_campaign and g.buyer_key = c.buyer_key and g.status = 'sent')
   order by c.phone_mac, c.id)
select coalesce(jsonb_agg(jsonb_build_object('phone', regexp_replace(ph, '\D', '', 'g'), 'name', name, 'key', buyer_key::text) order by id), '[]'::jsonb)
  from t where regexp_replace(coalesce(ph, ''), '\D', '', 'g') ~ '^01[016789][0-9]{7,8}$'
$f$;
revoke all on function ev.f_buyer_sms_rows(text) from public, anon, authenticated;

-- 보낼 때(사용자 확인 뒤): 발송 설정을 live 로 → 예약 한 줄 → 끝나면 다시 test
--   insert into crm.sms_schedule (send_at, rows, n, body, title, campaign, kind, is_ad, note, created_by)
--   select <보낼 시각>, r, jsonb_array_length(r), t.body, '삼성스토어 시흥 행운권 · 삼세페', '2612_lucky_buyer_sms', 'campaign', true, 'mvp_452', 'mvp_452'
--     from crm.sms_template t, lateral (select ev.f_buyer_sms_rows() r) x where t.code = 'lucky_buyer_ssf';
--   (광고 문자는 21시~다음 날 8시에 보내지 않는다)

-- ── 삼세페 폼 접수 이름표: 1/1 부터 폼이 inquiryType '삼세페 문의 예약'으로 보낸다 ──
--   '삼세페 사전예약…' → 접수 경로 '삼세페 사전예약 폼' · 잔디 카드 '삼세페 사전예약' (그대로)
--   그 밖의 '삼세페…'  → '삼세페 문의 예약 폼' · '삼세페 문의 예약'   (전엔 1/1 뒤에도 '사전예약'으로 찍혔다)
--   부분 치환 2곳 · 원본 core.fn_src_backup tag 'before mvp_452'
do $outer$
declare v_def text; v_new text; v_oid oid;
  a text := $a$when v_type like '삼세페%' then '삼세페 사전예약 폼'$a$;
  b text := $b$when v_type like '삼세페%' then '삼세페 사전예약' $b$;
  n1 int; n2 int;
begin
  select p.oid, pg_get_functiondef(p.oid) into v_oid, v_def
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace and n.nspname = 'public'
   where p.proname = 'fn_submit_inquiry';
  n1 := (length(v_def) - length(replace(v_def, a, ''))) / length(a);
  n2 := (length(v_def) - length(replace(v_def, b, ''))) / length(b);
  if n1 <> 1 or n2 <> 1 then raise exception '지점 수 다름 % %', n1, n2; end if;
  insert into core.fn_src_backup (fn, args, tag, src)
  select 'public.fn_submit_inquiry', pg_get_function_arguments(v_oid), 'before mvp_452', p.prosrc from pg_proc p where p.oid = v_oid;
  v_new := replace(v_def, a, $c$when v_type like '삼세페 사전예약%' then '삼세페 사전예약 폼' when v_type like '삼세페%' then '삼세페 문의 예약 폼'$c$);
  v_new := replace(v_new, b, $d$when v_type like '삼세페 사전예약%' then '삼세페 사전예약' when v_type like '삼세페%' then '삼세페 문의 예약' $d$);
  execute v_new;
end $outer$;
