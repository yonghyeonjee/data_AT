/* mvp_407 — 금액등록 내역 보기 (2026-12-21)

   "금액 등록된 내역은 어디서 봐?" — 상담 현황 › 자세히 보기 › 입력 내역 에 [금액등록] 거르개.
   public.fn_store_sale_consults 부분 치환 3곳 (원본 core.fn_src_backup tag 'before mvp_407'):
     · counts 에 'amt'  = count(*) filter (where st = 'other' and coalesce(expected_amount,0) > 0 and linked_order_id is null)
     · 거르개(tot · pg 두 곳) 에  or (v_st = 'amt' and st = 'other' and coalesce(expected_amount,0) > 0 and linked_order_id is null)
     · 줄에 'expected', k.expected_amount, 'expect_date', k.expected_purchase_date
   기준은 상담 현황 카드(core.f_consult_stats quoted · qamount)와 같다 : 희망 금액 > 0 · 구매완료 아님 · 판매 연결 없음. */
do $outer$
declare v_src text; v_args text; v_new text;
  a1 text := $a$'need', count(*) filter (where st='need'),$a$;
  b1 text := $a$'need', count(*) filter (where st='need'), 'amt', count(*) filter (where st = 'other' and coalesce(expected_amount,0) > 0 and linked_order_id is null),$a$;
  a2 text := $a$v_st = 'all' or (v_st = 'sold' and st <> 'other') or st = v_st$a$;
  b2 text := $a$v_st = 'all' or (v_st = 'sold' and st <> 'other') or st = v_st or (v_st = 'amt' and st = 'other' and coalesce(expected_amount,0) > 0 and linked_order_id is null)$a$;
  a3 text := $a$'content', left(k.content, 100),$a$;
  b3 text := $a$'content', left(k.content, 100), 'expected', k.expected_amount, 'expect_date', k.expected_purchase_date,$a$;
begin
  select p.prosrc, pg_get_function_arguments(p.oid) into v_src, v_args from pg_proc p where p.proname='fn_store_sale_consults' and p.pronamespace='public'::regnamespace;
  if (length(v_src)-length(replace(v_src,a1,'')))/length(a1) <> 1 then raise exception 'a1'; end if;
  if (length(v_src)-length(replace(v_src,a2,'')))/length(a2) <> 2 then raise exception 'a2'; end if;
  if (length(v_src)-length(replace(v_src,a3,'')))/length(a3) <> 1 then raise exception 'a3'; end if;
  insert into core.fn_src_backup (fn, args, tag, src) values ('fn_store_sale_consults', v_args, 'before mvp_407', v_src);
  v_new := replace(replace(replace(v_src, a1, b1), a2, b2), a3, b3);
  execute format('create or replace function public.fn_store_sale_consults(%s) returns jsonb language plpgsql volatile security definer set search_path to ''pg_catalog'',''public'' as %L', v_args, v_new);
end $outer$;
