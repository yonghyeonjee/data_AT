-- mvp_441 · 2026-12-23 · 삼세페 사전예약 폼(구독 문의 폼 evt=samsefe) 접수 이름표
-- 적용 기록용 — DB 에는 이미 반영돼 있다.
--
-- 폼이 inquiryType '삼세페 사전예약'(1/1 부터는 '삼세페 상담')으로 구독 GAS 에 보낸다.
-- fn_submit_inquiry 는 그대로 받아 crm.consult 에 넣는다(source web_subscription · 순번 배정 · 잔디 문의 방 카드).
-- 이 패치는 이름표 두 곳만: 접수 경로 '삼세페 사전예약 폼' · 잔디 카드 종류 '삼세페 사전예약'.
-- 원본: core.fn_src_backup tag 'before mvp_441'.

do $outer$
declare v_def text; v_new text; v_oid oid;
  a text := $a$when v_type like '간편문의%' then '간편 문의 폼'$a$;
  b text := $b$when v_type like '간편문의%' then '간편 문의'$b$;
  n1 int; n2 int;
begin
  select p.oid, pg_get_functiondef(p.oid) into v_oid, v_def
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace and n.nspname = 'public'
   where p.proname = 'fn_submit_inquiry';
  if position('삼세페' in v_def) > 0 then raise exception '이미 적용됨'; end if;
  n1 := (length(v_def) - length(replace(v_def, a, ''))) / length(a);
  n2 := (length(v_def) - length(replace(v_def, b || ' ', ''))) / length(b || ' ');
  if n1 <> 1 or n2 <> 1 then raise exception '지점 수 다름 % %', n1, n2; end if;
  insert into core.fn_src_backup (fn, args, tag, src)
  select 'public.fn_submit_inquiry', pg_get_function_arguments(v_oid), 'before mvp_441', p.prosrc
    from pg_proc p where p.oid = v_oid;
  v_new := replace(v_def, a, a || $c$ when v_type like '삼세페%' then '삼세페 사전예약 폼'$c$);
  v_new := replace(v_new, b || ' ', b || $d$ when v_type like '삼세페%' then '삼세페 사전예약' $d$);
  execute v_new;
end $outer$;

-- 단축 링크 (캠페인 2701_samsefe_sh · 착지 = 구독 문의 폼 evt=samsefe)
--   ssfqr  : QR(매장·인쇄물)      utm_source qr    · utm_medium offline     · utm_content prereg_qr
--   ssfkko : 카카오 채널 메시지   utm_source kakao · utm_medium channel_msg · utm_content prereg
