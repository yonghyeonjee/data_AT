-- mvp_421 (2026-12-22) 상담 현황 — 매장 입력이지만 고객이 온라인을 보고 온 상담은 온라인 문의 쪽으로
-- DB 에는 이미 적용됨 (기록용). 원본: core.fn_src_backup tag 'before mvp_421'
create or replace function core.f_consult_online_said(p_ch text, p_etc text, p_route text) returns boolean
language sql immutable set search_path to 'pg_catalog','public' as $f$
  select coalesce(p_ch,'') in ('gas_subscribe','gas_b2b_subscribe','homepage','kakao','naver')
      or coalesce(p_route,'') ~* '(네이버|구글|검색|블로그|쇼핑몰|시흥몰|카카오|인스타|유튜브|홈페이지|온라인|인터넷|sns|당근)'
      or coalesce(p_etc,'')   ~* '(네이버|구글|검색|블로그|쇼핑몰|시흥몰|카카오|인스타|유튜브|홈페이지|온라인|인터넷|sns|당근|구독 문의)'
$f$;

-- core.f_consult_stats 부분 치환 3곳 (pg_get_functiondef 를 읽어 지점 1개씩 확인한 뒤 execute)
--  1) (r.source = 'store') st_in,
--     → (r.source = 'store' and not core.f_consult_online_said(r.channel_code, r.channel_etc, r.inflow_route)) st_in,
--       (r.source = 'store' and core.f_consult_online_said(r.channel_code, r.channel_etc, r.inflow_route)) vs,
--  2) sx : from cs cross join lateral (values  앞에
--       , count(*) filter (where cs.vs) said, count(*) filter (where cs.vs and cs.bought) said_bought
--  3) sxo: 'bought', bought, 'quoted', quoted, 'rate'
--     → 'bought', bought, 'quoted', quoted, 'said', said, 'said_bought', said_bought, 'rate'
-- 되돌리기: core.fn_src_backup 의 tag 'before mvp_421' 원문으로 함수 본문을 되쓴다.
