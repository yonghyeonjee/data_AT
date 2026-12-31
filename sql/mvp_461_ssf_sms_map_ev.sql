-- mvp_461 · 2026-12-31 · 삼세페 12/31 문자 — 전체 문구에 약도(네이버 지도 단축 링크) + 전기차 무료 충전 추가
-- 사용자 직접 지시(12-31 오전): "전체에 전기차 무료 충전 / 약도 (단축링크) - 네이버 지도로 넣어주고"
-- DB 에는 이미 적용됨(12-31 11:23). 이 파일은 기록용.
--
-- 바꾼 것
--  1) crm.link 2줄(캠페인 2612_ssf_group_sms)
--     ssfmap = 데이터센터 발송 문구용 · ssfmp6 = DPS 한 통 문구용
--     가는 곳 = 네이버 지도 '삼성스토어 시흥' 검색(구독센터 [오시는 길] 단추와 같은 주소)
--     주소를 바꿔야 하면 crm.link.url 만 고치면 된다(문자에 적힌 단축 주소는 그대로 · 보낸 뒤에도 됨)
--  2) crm.sms_template 5종(ssf_g1 · ssf_g2 · ssf_g3 · ssf_all · ssf_dps_6m)
--     '▶ 전화 1588-4861' 줄 앞에  ▶ 약도 (네이버 지도) + 단축 주소
--     맨 끝 '매일 10:30 ~ 20:00' 다음 줄에  전기차 무료 충전
--  3) crm.sms_schedule 대기 줄 id 37~55(19줄 · 4,201명 · 12-31 14:00~15:30)의 body 에 같은 치환
--     대상 · 시각 · 캠페인 · 줄 수는 그대로
--
-- 바꾼 뒤 md5(body)
--   ssf_g1     3ebcd22f… -> 2a1601a6a8839002068f2518e944692a (999자 · 1,466바이트)
--   ssf_g2     922d72f4… -> 8615d2b2af10c98cf12c30405a936854 (993자 · 1,458바이트)
--   ssf_g3     339b518e… -> 113a9132de689f8f6e7ec0604d8d388c (1,055자 · 1,565바이트)
--   ssf_all    dfcc32d9… -> 331ebeda43bf06b6cec49ba8ebed2a12 (1,079자 · 1,568바이트)
--   ssf_dps_6m b47d27ef… -> f5e73933f84b50d99203b9804eeb0343 (1,104자 · 1,612바이트)
--   광고 머리 · 꼬리 73바이트 + 사람별 링크 토큰(링크당 6자)을 더해도 2,000바이트 아래
--
-- 되돌리기(발송 전): 아래 치환을 거꾸로(추가한 두 덩이를 빈 글자로) · 링크 2줄은 active=false

do $outer$
declare
  v_tel  text := '▶ 전화 1588-4861';
  v_end  text := '매일 10:30 ~ 20:00';
  v_ev   text := E'\n전기차 무료 충전';
  v_base text := 'https://www.samsungsh.co.kr/data/r.html?';
  v_map  text := 'https://map.naver.com/p/search/%EC%82%BC%EC%84%B1%EC%8A%A4%ED%86%A0%EC%96%B4%20%EC%8B%9C%ED%9D%A5';
  n int; m int;
begin
  select count(*) into n from crm.sms_template
   where code in ('ssf_g1','ssf_g2','ssf_g3','ssf_all','ssf_dps_6m')
     and (length(body)-length(replace(body, v_tel, '')))/length(v_tel) = 1
     and body like '%'||v_end and position('전기차' in body) = 0 and position('약도' in body) = 0;
  if n <> 5 then raise exception '템플릿 지점 불일치 %', n; end if;
  select count(*) into m from crm.sms_schedule
   where id between 37 and 55 and status = 'pending' and send_at > now() + interval '20 minutes'
     and (length(body)-length(replace(body, v_tel, '')))/length(v_tel) = 1
     and body like '%'||v_end and position('전기차' in body) = 0 and position('약도' in body) = 0;
  if m <> 19 then raise exception '예약 지점 불일치 %', m; end if;

  insert into crm.link (slug, campaign, label, landing, url, utm_source, utm_medium, utm_campaign, utm_content, created_by)
  values ('ssfmap', '2612_ssf_group_sms', '삼세페 문자 · 약도 (네이버 지도)', v_map, v_map, 'crm_sms', 'lms', '2612_ssf_group_sms', 'map', 'msg-session mvp_461'),
         ('ssfmp6', '2612_ssf_group_sms', '삼세페 문자 · 약도 (네이버 지도) · DPS 한 통', v_map, v_map, 'crm_sms', 'lms', '2612_ssf_group_sms', 'g6_map', 'msg-session mvp_461');

  update crm.sms_template
     set body = replace(body, v_tel, E'▶ 약도 (네이버 지도)\n' || v_base || case when code = 'ssf_dps_6m' then 'ssfmp6' else 'ssfmap' end || E'\n' || v_tel) || v_ev,
         updated_at = now()
   where code in ('ssf_g1','ssf_g2','ssf_g3','ssf_all','ssf_dps_6m');

  update crm.sms_schedule
     set body = replace(body, v_tel, E'▶ 약도 (네이버 지도)\n' || v_base || 'ssfmap' || E'\n' || v_tel) || v_ev,
         note = note || ' · 약도·전기차 추가 12-31'
   where id between 37 and 55 and status = 'pending';
end $outer$;

-- ── 같은 날 11:35 · 이어진 지시 "전기차 무료 충전 너무 아래에 있다 · 고객 혜택 안에 함께 있어야지" ──
-- 맨 끝 줄 '전기차 무료 충전' 을 빼고, 위쪽 혜택 목록의 '④ 행운권 : …' 다음 줄에 '⑤ 전기차 : 무료 충전' (문구 5종 + 대기 예약 37~55 · DB 적용됨)
-- 바꾼 뒤 md5(body): ssf_g1 2026ddc20760236a811accbb5d48e0de · ssf_g2 b0589cc8dbfc9b1d4a252c32d71fe168 · ssf_g3 e02fb280bdf95dd69847e50a6f376483
--                    ssf_all 0bf4af9bb9d35f69c6affca949537b83 (1,573바이트) · ssf_dps_6m b56d43d3ed44a2d9f87256dcfc16fbe4 (1,617바이트)
do $outer$
declare
  v_tail text := E'매일 10:30 ~ 20:00\n전기차 무료 충전';
  v_cut  int  := length(E'\n전기차 무료 충전');
  v_pat  text := '(④ 행운권 :[^\n]*\n)';
  v_new  text := E'\\1⑤ 전기차 : 무료 충전\n';
  n int; m int;
begin
  select count(*) into n from crm.sms_template
   where code in ('ssf_g1','ssf_g2','ssf_g3','ssf_all','ssf_dps_6m')
     and body like '%'||v_tail and position('⑤' in body) = 0;
  if n <> 5 then raise exception '템플릿 지점 불일치 %', n; end if;
  select count(*) into m from crm.sms_schedule
   where id between 37 and 55 and status = 'pending' and send_at > now() + interval '20 minutes'
     and body like '%'||v_tail and position('⑤' in body) = 0;
  if m <> 19 then raise exception '예약 지점 불일치 %', m; end if;
  update crm.sms_template
     set body = regexp_replace(left(body, length(body) - v_cut), v_pat, v_new), updated_at = now()
   where code in ('ssf_g1','ssf_g2','ssf_g3','ssf_all','ssf_dps_6m');
  update crm.sms_schedule
     set body = regexp_replace(left(body, length(body) - v_cut), v_pat, v_new)
   where id between 37 and 55 and status = 'pending';
end $outer$;
