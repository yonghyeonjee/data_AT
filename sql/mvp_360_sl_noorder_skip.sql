-- mvp_360 — '주문서 발행 안함' 모델은 주문서 변환에서도 뺌
-- 코드 확인 화면에서 [발행 안함]으로 표시한 모델(core.sl_model_noorder)의 주문 줄은
--   · 샵링커 주문 목록(f_sl_range — 주문서 화면 · 자동 주문서 sl_auto 가 씀)에서 빠짐 → 그 줄만 있는 주문은 목록에 안 나옴
--   · 주문서 만들기(f_sl_to_order)에서도 빠짐 → 섞인 주문은 나머지 줄로만 주문서
-- 모델 찾기: 샵링커 상품코드의 모델(sl_product_model) 또는 주문 줄 모델(f_sl_model) 중 하나라도 표시돼 있으면 뺌

create or replace function core.f_sl_noorder_line(p_pc text, p_model text, p_option text)
returns boolean language sql stable set search_path to 'pg_catalog', 'public' as $$
  select exists (select 1 from core.sl_model_noorder)
     and (exists (select 1 from core.sl_product_model s join core.sl_model_noorder x on x.k = core.f_mkey_k(s.model_norm) where s.product_code = p_pc)
          or exists (select 1 from core.sl_model_noorder x where x.k = core.f_mkey_k(core.f_sl_model(p_model, p_option))));
$$;
revoke all on function core.f_sl_noorder_line(text, text, text) from public, anon, authenticated;

do $do$
declare v text;
begin
  v := pg_get_functiondef('core.f_sl_range(date,date,text,text,text,integer,boolean)'::regprocedure);
  if strpos(v, $o$and coalesce(o.refund_amount,0) = 0$o$) = 0 then raise exception 'f_sl_range pattern not found'; end if;
  execute replace(v, $o$and coalesce(o.refund_amount,0) = 0$o$,
                     $n$and coalesce(o.refund_amount,0) = 0
       and not core.f_sl_noorder_line(o.product_code, o.model_code, o.option_text)   /* mvp_360 발행 안함 */$n$);

  v := pg_get_functiondef('core.f_sl_to_order(text[],text,text,boolean,jsonb)'::regprocedure);
  if strpos(v, $o$and coalesce(o.refund_amount,0)=0$o$) = 0 then raise exception 'f_sl_to_order pattern not found'; end if;
  execute replace(v, $o$and coalesce(o.refund_amount,0)=0$o$,
                     $n$and coalesce(o.refund_amount,0)=0
         and not core.f_sl_noorder_line(o.product_code, o.model_code, o.option_text)   /* mvp_360 발행 안함 */$n$);
end $do$;
