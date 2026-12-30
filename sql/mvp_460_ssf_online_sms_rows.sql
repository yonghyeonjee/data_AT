-- mvp_460 · 2026-12-30 · 삼세페 12/31 문자 — 데이터센터 몫에 온라인 회원 추가 (발송 · 예약은 하지 않는다 · 사용자 확인 뒤)
-- 사용자 직접 지시: "DPS에선 전체 하나의 문자만 보내야해" · "datacenter에선 행운권 등록자, dps 외에 온라인 회원 전체야" · "3,970명으로 · 한도 올리도록 4500으로"
--   DPS        = 한 통 (문구 보관 crm.sms_template ssf_dps_6m · 사용자가 DPS 에서 직접)
--   데이터센터 = 행운권 등록자(ev.f_ssf_sms_rows(1~3) · 문구 ssf_g1~3) + 온라인 회원(아래 함수 · 문구 ssf_all)
-- 온라인 회원 = 고객 명부(crm.customer) 중 고도몰 회원(godo_member_ids · 시흥몰 · P몰 · S몰 · AT몰). 회원 자료 마지막 업로드 2026-09-07.
--   20,158 → 보낼 수 있는 번호 · 수신거부 아님 · 행운권 미등록 16,106 → DPS 고객 아님 15,780
--   → 수신 동의 또는 최근 6개월 안 거래(광고 문자 근거 · mvp_229 와 같은 규칙) 3,970 → 같은 번호가 DPS 고객 줄에도 있는 9명 뺌 = 3,961 (12-30 저녁)
--   동의도 최근 거래도 없는 11,805명은 대상이 아니다.

-- ① 하루 발송 상한 3,000 → 4,500 (사용자 지시 · core.f_sms_send 가 오늘 실제 발송 수 + 이번 묶음 > 상한이면 거절)
update core.sms_config set daily_limit = 4500, updated_at = now(), updated_by = 'msg-session 2026-12-30 (사용자 지시 · 3000→4500)' where id = 1 and daily_limit = 3000;

-- ② 온라인 회원 대상 (부를 때마다 새로 뽑는다 · 실행 권한 없음)
create or replace function ev.f_ssf_online_rows() returns jsonb
language sql stable security definer set search_path to 'pg_catalog','public' as $f$
with e as (select * from ev.event where id = ev.f_cur()),
b6 as (   /* 최근 6개월 안 거래 (광고 문자 근거 · mvp_229 와 같은 규칙) */
  select distinct o.buyer_key from core.orders o where o.order_at >= now() - interval '6 months' and o.buyer_key is not null),
m as (    /* 온라인 회원(고도몰 4개 몰) — DPS 고객 · 행운권 등록자는 뺀다 */
  select c.id, c.name, c.buyer_key, c.phone_mac
    from crm.customer c
   where jsonb_typeof(c.godo_member_ids) = 'object' and c.godo_member_ids <> '{}'::jsonb
     and coalesce(c.phone_mob, false) and not coalesce(c.is_placeholder, false)
     and c.consent_dps is not false
     and c.dps_customer_no is null and not ('dps' = any(coalesce(c.source_channels, '{}'::text[])))
     /* 같은 번호가 DPS 고객 줄에도 있으면 뺀다 (DPS 문자와 겹침 방지) */
     and not exists (select 1 from crm.customer c2 where c2.phone_mac = c.phone_mac and c2.id <> c.id
                        and (c2.dps_customer_no is not null or 'dps' = any(coalesce(c2.source_channels, '{}'::text[]))))
     and (coalesce(c.consent_marketing, false) or c.buyer_key in (select b6.buyer_key from b6))
     and not exists (select 1 from ev.entrant n, e where n.event_id = e.id and (n.phone_mac = c.phone_mac or n.buyer_key = c.buyer_key))),
d as (
  select distinct on (m.phone_mac) m.*, regexp_replace(coalesce(pii.f_get('crm.customer', m.id::text, 'phone'), ''), '\D', '', 'g') tel
    from m order by m.phone_mac, m.id)
select coalesce(jsonb_agg(jsonb_build_object('phone', d.tel, 'name', d.name, 'key', d.buyer_key::text) order by d.phone_mac), '[]'::jsonb)
  from d
 where d.tel ~ '^01[016789][0-9]{7,8}$'
   and not exists (select 1 from crm.sms_optout o where o.released_at is null and o.phone_m8 = pii.f_mac8(d.tel))
   and not exists (select 1 from crm.send_log l where l.campaign in ('2612_ssf_group_sms','2612_lucky_buyer_sms') and l.status = 'sent' and l.buyer_key = d.buyer_key)
$f$;
revoke all on function ev.f_ssf_online_rows() from public, anon, authenticated;

-- ── 2026-12-30 18:07 넣음(사용자 "지금 예약") : crm.sms_schedule id 37~55 · 19줄 · 4,201명 · 12/31 14:00 ~ 15:30 · 한 줄 250명 · created_by 'msg-session mvp_460' ──
--   아래는 넣을 때 쓴 식의 원형(260 을 250 으로 · 순서 3 → 2 → 1 그룹 → 온라인 회원 · 이미 대기 중인 같은 캠페인 예약이 있으면 넣지 않는 조건을 붙였다).
-- ── 보낼 때 (사용자 확인 뒤 · 12/31 14:00 예정) ──
--   문구가 "D-1 · 내일 시작" 이라 12/31 에만 쓴다. 대상은 넣는 순간 고정된다 → 발송 직전에 넣는다.
--   kind 'auto' + auto_live = 설정이 test 여도 실제로 나간다(mvp_455 와 같은 방식). 한 줄 260명 · 5분 간격 → 온라인 회원 16줄 약 80분.
--   링크에 사람별 토큰이 붙어 본문이 사람마다 달라 한 명에 한 번씩 호출된다(한 줄 500명 상한 · 분마다 5줄).
-- insert into crm.sms_schedule (send_at, rows, n, body, title, campaign, kind, is_ad, note, created_by, opt)
-- select <시작 시각> + (row_number() over (order by ord, part) - 1) * interval '5 minutes', rows, jsonb_array_length(rows), body, '삼세페 D-1! 삼성스토어 시흥',
--        '2612_ssf_group_sms', 'auto', true, lab||' · '||part||'차', 'mvp_460', '{"auto_live":true}'::jsonb
--   from (select array_position(array[3,2,1], g) ord, '삼세페 문자 '||g||'그룹' lab, ((i-1)/260)::int + 1 part, t.body, jsonb_agg(x order by i) rows
--           from generate_series(1,3) g join crm.sms_template t on t.code = 'ssf_g'||g
--           cross join lateral jsonb_array_elements(ev.f_ssf_sms_rows(g)) with ordinality a(x,i) group by 1,2,3,4
--         union all
--         select 9, '삼세페 문자 온라인 회원', ((i-1)/260)::int + 1, t.body, jsonb_agg(x order by i)
--           from crm.sms_template t cross join lateral jsonb_array_elements(ev.f_ssf_online_rows()) with ordinality a(x,i)
--          where t.code = 'ssf_all' group by 1,2,3,4) q;
