-- mvp_444 · 2026-12-24 · 상담 현황 집계 — 올해 조회가 8초 제한에 걸리던 것 · 가망 고객 자세히(담당자 · 희망 금액)  (v688)
-- "올해는 또 안나오네" · "가망 고객을 어느채널, 누가, 얼마, 몇건 인지 볼 수 있게"
--
-- core.f_consult_stats 부분 치환 5곳 (각 지점 1개 확인 · 원본은 core.fn_src_backup tag 'before mvp_444')
--   ① 구매 금액(연결 주문의 같은 주문번호 합계) — core.orders 에 order_no 단독 색인이 없어 구매 상담마다 24만 줄을 훑었다
--      (올해 397건 = 7.8초 · authenticated 8초 제한). 같은 출처(source) + 주문번호로 찾게 바꿔 기존 색인
--      (source, order_no, line_no)을 탄다. 연결 주문 400건 전부 옛 식과 값이 같음을 확인(합계 1,044,809,755).
--   ② CTE pth: 담당자(handler)별로 한 번 더 나누고 가망(진행 중 + 보류)의 희망 금액 합 pamt · 금액 적은 건수 pq
--   ③ 출력 paths: h(담당자) · amt(가망 희망 금액 합) · q(금액 적은 가망 건수) 추가
-- DB 에는 이미 적용됨 — 이 파일은 기록용.

do $outer$
declare v_src text; v_args text; v_new text; a text; i int;
  olds text[] := array[
    $a$(select sum(o.net_amount) from core.orders o$a$,
    $a$where o.order_no = (select o2.order_no from core.orders o2 where o2.id = k.linked_order_id) and not coalesce(o.is_test,false)$a$,
    $a$select ch, route, via, st_in, count(*) total,$a$,
    $a$from cs group by ch, route, via, st_in$a$,
    $a$'via', via, 'st', st_in, 'total', total,$a$ ];
  news text[] := array[
    $b$(select sum(o.net_amount) from core.orders o2 join core.orders o on o.source = o2.source and o.order_no = o2.order_no   /* mvp_444 같은 출처 + 주문번호 — 색인을 탄다 */$b$,
    $b$where o2.id = k.linked_order_id and not coalesce(o.is_test,false)$b$,
    $b$select ch, route, via, st_in, handler, coalesce(sum(qamt) filter (where bucket in ('open','hold')), 0) pamt,
           count(*) filter (where bucket in ('open','hold') and quoted) pq, count(*) total,$b$,
    $b$from cs group by ch, route, via, st_in, handler$b$,
    $b$'via', via, 'st', st_in, 'h', handler, 'amt', pamt, 'q', pq, 'total', total,$b$ ];
begin
  select p.prosrc, pg_get_function_arguments(p.oid) into v_src, v_args
    from pg_proc p join pg_namespace n on n.oid=p.pronamespace and n.nspname='core' where p.proname='f_consult_stats';
  if position('mvp_444' in v_src) > 0 then raise exception 'already patched'; end if;
  v_new := v_src;
  for i in 1..array_length(olds,1) loop a := olds[i];
    if (length(v_src) - length(replace(v_src, a, ''))) / length(a) <> 1 then raise exception 'anchor % count', i; end if;
    v_new := replace(v_new, a, news[i]);
  end loop;
  insert into core.fn_src_backup(fn, args, tag, src) values ('core.f_consult_stats', v_args, 'before mvp_444', v_src);
  execute format('create or replace function core.f_consult_stats(%s) returns jsonb language plpgsql stable security definer set search_path to ''pg_catalog'',''public'' as %L', v_args, v_new);
end $outer$;

-- 확인 (2026-12-24): 올해(1/1~12/24) 8.2초 → 0.2초 · 12월 1.4초 → 0.06초 · paths 를 뺀 응답은 치환 전과 md5 같음
--   12월 paths: 69줄 · 가망(open+hold) 합 59 = total · 문의 합 165 = total · amt 합 165,197,400 · q 합 25 · 담당 8명
