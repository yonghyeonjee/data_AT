-- mvp_467 · 2027-01-01 · 삼세페 폼 접수 이름표 '삼세페 문의 예약' → '삼세페 문의'
-- 적용 기록 (DB 에는 이미 반영됨 · 다시 돌릴 필요 없음)
-- 사용자 지시: 잔디 알림이 '삼세페 문의 예약' 이 아니라 '삼세페 문의' 로 와야 한다.
--
-- ① public.fn_submit_inquiry — 서버 원본을 읽어 두 곳만 부분 치환 (지점 각 1개 확인 · 원본은 core.fn_src_backup tag 'before mvp_467')
--    접수 경로 :  when v_type like '삼세페%' then '삼세페 문의 예약 폼'   →  … then '삼세페 문의 폼'
--    카드 종류 :  when v_type like '삼세페%' then '삼세페 문의 예약'      →  … then '삼세페 문의'
--    ('삼세페 사전예약%' 줄은 그대로)
do $outer$
declare v_src text; v_args text; v_new text;
begin
  select pg_get_functiondef(p.oid), pg_get_function_arguments(p.oid) into v_src, v_args
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace and n.nspname = 'public'
   where p.proname = 'fn_submit_inquiry';
  if (length(v_src) - length(replace(v_src, $a$when v_type like '삼세페%' then '삼세페 문의 예약 폼'$a$, ''))) = 0 then raise exception '지점 1 없음'; end if;
  if (length(v_src) - length(replace(v_src, $a$when v_type like '삼세페%' then '삼세페 문의 예약' $a$, ''))) = 0 then raise exception '지점 2 없음'; end if;
  insert into core.fn_src_backup(fn, args, tag, src) values ('public.fn_submit_inquiry', v_args, 'before mvp_467', v_src);
  v_new := replace(v_src, $a$when v_type like '삼세페%' then '삼세페 문의 예약 폼'$a$, $a$when v_type like '삼세페%' then '삼세페 문의 폼'$a$);
  v_new := replace(v_new, $a$when v_type like '삼세페%' then '삼세페 문의 예약' $a$, $a$when v_type like '삼세페%' then '삼세페 문의' $a$);
  if position('문의 예약' in v_new) > 0 then raise exception '남은 곳 있음'; end if;
  execute v_new;
end $outer$;

-- ② 이미 들어온 삼세페 문의 2건의 이름표 (접수 경로 · 내용 머리말만 · raw_payload 는 그대로)
update crm.consult
   set inflow_route = replace(inflow_route, '삼세페 문의 예약', '삼세페 문의'),
       content      = replace(content,      '삼세페 문의 예약', '삼세페 문의')
 where id in (2207, 2209);

-- 폼(고도몰 service/SamSungSubscription.html · SUB v1.8.1)이 보내는 접수 유형도 같은 날 '삼세페 문의' 로 바꿨다.
-- 되돌리기: core.fn_src_backup 의 'before mvp_467' 원본을 execute.
