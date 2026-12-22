-- mvp_432 행운권 등록 유입 경로 저장 (2026-12-22)
--   ev.entrant.src        처음 들어온 곳 (kakao_channel · wevity · naver · samsungsh … · 'direct' = 링크 없이 직접 접속 · null = 기록 전/매장)
--   ev.entrant.src_detail 그 링크의 utm_content
--   ev.entrant.src_via    등록 화면 바로 앞에 누른 우리 링크 (예: gift_btn · blog)
--   화면: lucky/index.html 이 p_data.src = {s,d,v} 로 보냄 · 블로그(sno=228)를 거친 고객은 sdp/note/lucky_gift.js 가 출처를 이어 줌
--   새 등록에만 저장(이미 등록한 고객은 안 바뀜) · 매장(방문 · 담당자 QR)은 저장 안 함
-- 되돌리기: 아래 바꾼 함수의 추가 부분을 빼고 alter table ev.entrant 에서 src · src_detail · src_via 칸 제거
alter table ev.entrant add column if not exists src text, add column if not exists src_detail text, add column if not exists src_via text;

create or replace function ev.f_src_clean(p text) returns text language sql immutable set search_path to 'pg_catalog' as $$
  select nullif(left(regexp_replace(lower(coalesce(p,'')), '[^a-z0-9_.-]', '', 'g'), 40), '') $$;

create or replace function ev.f_src_label(p text) returns text language sql immutable set search_path to 'pg_catalog' as $$
  select case p when 'kakao_channel' then '카카오채널' when 'kakao' then '카카오톡' when 'samsungsh' then '시흥몰' when 'gudok' then '구독센터'
    when 'pmall' then 'P몰' when 'small' then 'S몰' when 'atmall' then 'AT몰' when 'blog' then '블로그 안내 글' when 'crm_auto' then '행운권 문자'
    when 'wevity' then '위비티' when 'supertoday' then '슈퍼투데이' when 'eventskr' then '이벤트코리아' when 'tipping' then '티핑'
    when 'naver' then '네이버' when 'google' then '구글' when 'daum' then '다음' when 'youtube' then '유튜브'
    when 'instagram' then '인스타그램' when 'ig' then '인스타그램' when 'facebook' then '페이스북' when 'fb' then '페이스북'
    when 'direct' then '직접 접속' else p end $$;
revoke all on function ev.f_src_clean(text), ev.f_src_label(text) from public, anon, authenticated;

do $mig$
declare d text; d2 text;
begin
  -- 등록: 새 고객에게만 경로 저장
  d := pg_get_functiondef('public.fn_lucky_join(text,text,jsonb)'::regprocedure);
  d2 := replace(d, 'self_reg, channel, qr_staff, qr_staff_at) values', 'self_reg, channel, src, src_detail, src_via, qr_staff, qr_staff_at) values');
  d2 := replace(d2, $a$then '방문' else '온라인' end, v_by, case$a$, $b$then '방문' else '온라인' end,
      case when v_by is null and p_data->>'channel' is distinct from '방문' then ev.f_src_clean(p_data->'src'->>'s') end,
      case when v_by is null and p_data->>'channel' is distinct from '방문' then ev.f_src_clean(p_data->'src'->>'d') end,
      case when v_by is null and p_data->>'channel' is distinct from '방문' then ev.f_src_clean(p_data->'src'->>'v') end, v_by, case$b$);
  if position('src_via, qr_staff' in d2) = 0 or position('p_data->''src''->>''v''' in d2) = 0 then raise exception 'fn_lucky_join 바꿀 곳 없음'; end if;
  execute d2;

  -- 직원 화면 고객 줄
  d := pg_get_functiondef('ev.f_me(bigint,boolean,boolean)'::regprocedure);
  d2 := replace(d, $a$'channel', n.channel,$a$, $b$'channel', n.channel, 'src', case when p_staff then ev.f_src_label(n.src) end, 'src_detail', case when p_staff then n.src_detail end,$b$);
  if d2 = d then raise exception 'f_me 바꿀 곳 없음'; end if;
  execute d2;

  -- 현황 숫자
  d := pg_get_functiondef('ev.f_stats(integer)'::regprocedure);
  d2 := replace(d, $a$    'tickets', (select count(*) from ev.ticket t$a$, $b$    'by_src', (select coalesce(jsonb_agg(jsonb_build_array(k, c) order by c desc, k), '[]'::jsonb) from (select ev.f_src_label(src) k, count(*) c from n where src is not null group by 1) z),
    'tickets', (select count(*) from ev.ticket t$b$);
  if d2 = d then raise exception 'f_stats 바꿀 곳 없음'; end if;
  execute d2;

  -- 잔디 행운권 방 보고의 유입 경로
  d := pg_get_functiondef('ev.f_lucky_report(text,boolean)'::regprocedure);
  d2 := replace(d, $a$else coalesce(e.channel, '온라인') end$a$, $b$else coalesce(ev.f_src_label(e.src), e.channel, '온라인') end$b$);
  if d2 = d then raise exception 'f_lucky_report 바꿀 곳 없음'; end if;
  execute d2;
end $mig$;
