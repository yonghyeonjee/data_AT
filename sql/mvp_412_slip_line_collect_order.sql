-- mvp_412 (2026-12-21) 이카운트 주문서 한 장의 줄 순서 = 샵링커 수집 순서
-- 사용자: "이거 작성되는 순서 샵링커의 수집일 순으로 맞춰주고"
-- core.f_order_body_group 이 주문서를 데이터센터 번호(id) 순으로 이어 붙이던 것을
-- core.orders(shoplinker).collected_at → 주문번호 → id 순으로. 주문 안의 품목 순서는 그대로(f_order_body).
-- 이미 보낸 2026/12/08 -81 은 예전 순서(33건 중 30건이 수집 순이 아님)로 이카운트에 들어가 있다 — 다시 보내야 바뀐다.
-- 원본: core.fn_src_backup tag 'before mvp_412'

do $outer$
declare v_def text; v_oid oid; n int;
  a text := $a$for i in select x from unnest(p_ids) x order by x loop$a$;
  b text := $a$for i in select x from unnest(p_ids) x
              left join ec.order_queue qq on qq.id = x
              order by (select min(o.collected_at) from core.orders o where o.source = 'shoplinker' and o.order_no = qq.order_no) nulls last,
                       qq.order_no, x loop   /* mvp_412 샵링커 수집 순서대로 */$a$;
begin
  select p.oid into v_oid from pg_proc p join pg_namespace s on s.oid = p.pronamespace where s.nspname = 'core' and p.proname = 'f_order_body_group';
  v_def := pg_get_functiondef(v_oid);
  insert into core.fn_src_backup (fn, args, tag, src) values ('core.f_order_body_group', pg_get_function_arguments(v_oid), 'before mvp_412', v_def);
  n := (length(v_def) - length(replace(v_def, a, ''))) / length(a);
  if n <> 1 then raise exception '지점 %개', n; end if;
  execute replace(v_def, a, b);
end $outer$;

-- 검증 (2026-12-21 · 전표 20261208-81 ↔ 샵링커 수집일 12-08 주문서 대상 33건)
--  주문 33 = 33 · 한쪽에만 있는 주문 0 · 주문별 금액 차이 0 · 배송비 차이 0 · 줄 적요에 주문번호 33/33
--  상품 합계 7,652,880 = 7,652,880 · 운송료 줄 5,500 = 샵링커 배송비 5,500 · 전표 7,658,380
--  수량이 다른 3건은 묶음 상품을 낱개 품목으로 나눈 것 (INK 2색 세트 · CLT 4색 세트 ×2 · 804S 2EA 묶음)
--  이카운트 API 요청 1번 · 43줄 · 한 장(UPLOAD_SER_NO 1개) · 7,658,380 · HTTP 200 성공
