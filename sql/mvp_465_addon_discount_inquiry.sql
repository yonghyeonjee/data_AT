-- mvp_465 · 2026-12-31 · 가망 고객 추가 할인 문의 — 잔디 알림 이름 · 상품 안내 문구 27번
-- (적용 기록 · DB 에는 이미 반영)
-- 사용자: "구매가 고민이신가요? … 이 문구 눈에 좀더 잘 띄게 · 추가 할인 사항 · 링크도 남겨야지 구독 문의로 ·
--          구독문의 form에서 전화번호, 이름만 남기고 제품 정보는 가져가고 · 가망 고객 추가 할인 문의 라고 잔디로 알림이 가게"

-- 1) fn_submit_inquiry 이름표 3곳 부분 치환 (원본 core.fn_src_backup tag 'before mvp_465')
--    inquiryType 이 '가망 고객…' 으로 시작하면
--    · 접수 경로 v_route  = '추가 할인 문의 폼'
--    · 잔디 카드 kind      = '가망 고객 추가 할인 문의'
--    · 잔디 카드 icon      = 💰
do $outer$
declare v_oid oid; v_def text; v_new text;
  a1 text := $a$when v_type like '자급제%' then '자급제 문의 폼'$a$;
  b1 text := $b$when v_type like '가망 고객%' then '추가 할인 문의 폼' when v_type like '자급제%' then '자급제 문의 폼'$b$;
  a2 text := $a$when v_type like '자급제%' then '자급제 문의' else$a$;
  b2 text := $b$when v_type like '가망 고객%' then '가망 고객 추가 할인 문의' when v_type like '자급제%' then '자급제 문의' else$b$;
  a3 text := $a$'icon', case when v_type = 'B2B구독' then '🏢' else '📋' end$a$;
  b3 text := $b$'icon', case when v_type = 'B2B구독' then '🏢' when v_type like '가망 고객%' then '💰' else '📋' end$b$;
  n1 int; n2 int; n3 int;
begin
  select p.oid, pg_get_functiondef(p.oid) into v_oid, v_def
    from pg_proc p join pg_namespace n on n.oid=p.pronamespace and n.nspname='public' where p.proname='fn_submit_inquiry';
  n1 := (length(v_def) - length(replace(v_def, a1, ''))) / length(a1);
  n2 := (length(v_def) - length(replace(v_def, a2, ''))) / length(a2);
  n3 := (length(v_def) - length(replace(v_def, a3, ''))) / length(a3);
  if n1 <> 1 or n2 <> 1 or n3 <> 1 then raise exception '지점 수 다름 % % %', n1, n2, n3; end if;
  if position('가망 고객%' in v_def) > 0 then raise exception '이미 적용됨'; end if;
  insert into core.fn_src_backup(fn, args, tag, src)
    select 'public.fn_submit_inquiry', pg_get_function_arguments(v_oid), 'before mvp_465', p.prosrc from pg_proc p where p.oid = v_oid;
  v_new := replace(replace(replace(v_def, a1, b1), a2, b2), a3, b3);
  execute v_new;
end $outer$;

-- 2) 상품 안내 문구 27번(시흥몰 전 상품 공통) — 강조 상자(제목 ★) + [추가 할인 문의하기] 단추
--    단추 주소의 {goodsNo} · {name} · {model} 은 sdp/note/goods_note.js 가 보고 있는 상품 값으로 바꾼다
update sub.goods_note
   set title = '★구매가 고민이신가요?',
       body  = E'상담을 통해 상담완료(고객등록) 후\n!!추가 할인 사항!!까지 확인해보세요',
       tone  = 'yellow',
       btn_label = '추가 할인 문의하기 ›',
       btn_url   = 'https://www.samsungsh.co.kr/main/html.php?htmid=service/SamSungSubscription.html&evt=addon&from=goods_note&utm_source=shmall&utm_medium=goods_note&utm_campaign=addon_discount&pg={goodsNo}&pn={name}&pm={model}',
       btn_tone  = 'blue',
       updated_by = 'claude@2026-12-31 mvp_465', updated_at = now()
 where id = 27;
-- 되돌리기: title null · body '구매가 고민이신가요? 상담을 통해 상담완료(고객등록) 후 추가 할인 사항까지 확인해보세요' · tone 'blue' · btn_label/btn_url null · btn_tone 'kakao'
