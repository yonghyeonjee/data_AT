-- mvp_413 (2026-12-21) ① 배송비 = 같은 주문에 한 번 · SSG 는 줄마다 1/n 이라 합친 금액
--                      ② 발행한 주문서 자동 검증 (샵링커 주문과 대조)
-- 사용자: "배송료가 같은 주문에 한번 · 4개 상품 4개에 3천원 → 1개로 합쳐서 발행 · SSG 주문은 1/n로 나오니까 합쳐진 금액으로"
--         "자동 검증 넣어줘"

-- ① core.f_sl_fee: 송장 묶음별 합 → 주문 하나에 한 번.
--    보통 몰은 같은 배송비가 줄마다 그대로 찍혀 오므로 가장 큰 값 한 번,
--    설정 sl_fee_split_malls(기본 'SSG') 의 몰은 줄마다 나눠 찍혀 오므로 줄 합계.
--    착불·수취인부담(sl_fee_skip_types)은 전처럼 0. 돌려주는 모양(fee·trk·known·type)은 그대로 + split.
--    2026-06 이후 자료로 대조: 여러 줄 주문 12건 모두 전과 같은 값 (SSG 여러 줄 주문은 아직 없음).
insert into core.app_setting (key, value) values ('sl_fee_split_malls', 'SSG') on conflict (key) do nothing;

do $outer$
declare v_oid oid;
begin
  select p.oid into v_oid from pg_proc p join pg_namespace s on s.oid=p.pronamespace where s.nspname='core' and p.proname='f_sl_fee';
  insert into core.fn_src_backup (fn, args, tag, src) values ('core.f_sl_fee', pg_get_function_arguments(v_oid), 'before mvp_413', pg_get_functiondef(v_oid));
end $outer$;

create or replace function core.f_sl_fee(p_order_no text) returns jsonb
language sql stable set search_path to 'pg_catalog','public' as $$
  with l as (
    select nullif(btrim(o.tracking_no),'') trk,
           nullif(btrim(coalesce(o.raw_payload->>'fee_type','')),'') ft,
           o.shipping_fee sf, o.channel_name ch
      from core.orders o
     where o.source = 'shoplinker' and o.order_no = p_order_no
       and coalesce(o.refund_amount,0) = 0
  ), k as (
    select array(select btrim(x) from unnest(string_to_array(
             coalesce((select value from core.app_setting where key='sl_fee_skip_types'),'착불,수취인부담'), ',')) x where btrim(x) <> '') skip,
           array(select btrim(x) from unnest(string_to_array(
             coalesce((select value from core.app_setting where key='sl_fee_split_malls'),'SSG'), ',')) x where btrim(x) <> '') split
  ), f as (
    select case when l.ft is not null and l.ft = any((select skip from k)::text[]) then 0 else coalesce(l.sf,0) end v,
           l.sf, l.ft, l.trk, l.ch
      from l
  ), s as (
    select coalesce(bool_or(f.ch = any((select split from k)::text[])), false) sp from f
  )
  select jsonb_build_object(
           'fee',   case when (select sp from s) then coalesce(sum(v),0) else coalesce(max(v),0) end,
           'trk',   count(distinct trk),
           'known', coalesce(bool_or(sf is not null),false),
           'type',  max(ft),
           'split', (select sp from s))
    from f;
$$;

-- ② 발행 검증 — "올린 이카운트의 주문서 목록과 샵링커 주문을 맞춰서 기존 규칙에 정상적으로 적용되었나 · 아직은 사람과 프로세스가 함께 확인"
--   프로세스(자동): 이카운트로 실제 보낸 요청(ec.api_log · 응답 성공)을 주문별로 풀어 샵링커 주문과 규칙대로 맞춰 본다
--     · 주문이 양쪽에 다 있는지 · 상품 금액 = 샵링커 금액(발행 안 함·소모품 규칙 적용 줄만) · 배송비 = 주문에 한 번(SSG 는 합계)
--     · 전표 일자 = 샵링커 수집일 · 거래처 = 오픈마켓 · 같은 주문이 다른 주문서에도 올라갔는지
--     · 그날 수집 주문 중 아직 안 올린 주문 수(실패 아님 · 참고)
--   이카운트 목록: 확장 프로그램이 읽어 온 주문서 목록(ec.slip_check)에 이 전표가 있고 금액이 같은지 — 대조 전이면 '대조 전'
--   사람: 담당자가 보고 [확인] → confirmed_by · confirmed_at
alter table ec.slip_issue add column if not exists verify jsonb;
alter table ec.slip_issue add column if not exists verified_at timestamptz;
alter table ec.slip_issue add column if not exists api_log_id bigint;
alter table ec.slip_issue add column if not exists confirmed_by text;
alter table ec.slip_issue add column if not exists confirmed_at timestamptz;

create or replace function core.f_slip_issue_verify(p_slip text) returns jsonb
language plpgsql volatile security definer set search_path to 'pg_catalog','public' as $$
declare s record; v jsonb; v_fee_on boolean; v_fee_item text; v_cust text; v_req jsonb; v_ec jsonb;
begin
  select * into s from ec.slip_issue where slip_no = p_slip;
  if not found then return null; end if;
  v_fee_on := coalesce((select value from core.app_setting where key='sl_fee_on'),'on') = 'on';
  v_fee_item := coalesce((select value from core.app_setting where key='sl_fee_item'),'AS-00076');
  v_cust := nullif((select value from core.app_setting where key='sl_cust_code'),'');
  if s.api_log_id is null then
    select a.id into s.api_log_id from ec.api_log a
     where a.code = 'sale_order' and a.ok and a.at >= s.issued_at - interval '10 minutes' and a.at <= s.issued_at + interval '10 minutes'
       and a.req->'SaleOrderList'->0->'BulkDatas'->>'UPLOAD_SER_NO' = (select min(x) from unnest(s.queue_ids) x)::text
     order by a.id desc limit 1;
    if s.api_log_id is null then   -- 지난 전송 (시각이 기록과 다를 수 있음)
      select a.id into s.api_log_id from ec.api_log a
       where a.code = 'sale_order' and a.ok
         and a.req->'SaleOrderList'->0->'BulkDatas'->>'UPLOAD_SER_NO' = (select min(x) from unnest(s.queue_ids) x)::text
       order by a.id desc limit 1;
    end if;
  end if;
  select a.req into v_req from ec.api_log a where a.id = s.api_log_id;

  with sent as (   -- 이카운트로 보낸 줄
    select split_part(e->'BulkDatas'->>'REMARKS', ' / ', 2) ono, e->'BulkDatas'->>'PROD_CD' cd,
           coalesce((e->'BulkDatas'->>'SUPPLY_AMT')::numeric,0) + coalesce((e->'BulkDatas'->>'VAT_AMT')::numeric,0) amt,
           e->'BulkDatas'->>'IO_DATE' iod, e->'BulkDatas'->>'CUST' cust
      from jsonb_array_elements(coalesce(v_req->'SaleOrderList','[]'::jsonb)) e
  ), so_l as (   -- 이카운트에 갔어야 할 샵링커 줄 (f_sl_to_order 와 같은 거르기)
    select o.order_no, o.gross_amount, o.collected_at
      from core.orders o
     where o.source = 'shoplinker' and o.order_no in (select ono from sent)
       and coalesce(o.refund_amount,0) = 0
       and not core.f_sl_noorder_line(o.product_code, o.model_code, o.option_text)
       and core.f_sl_issue_line(o.product_code, o.product_name_raw, o.model_code, o.option_text, o.goods_kind, o.category)
  ), so as (
    select order_no, sum(gross_amount) amt, min((collected_at at time zone 'Asia/Seoul')::date) col from so_l group by 1
  ), se as (
    select ono, sum(amt) filter (where cd <> v_fee_item) amt, coalesce(sum(amt) filter (where cd = v_fee_item),0) fee,
           count(*) filter (where cd = v_fee_item) fee_n, min(iod) iod, bool_and(cust is not distinct from coalesce(v_cust, cust)) cust_ok
      from sent group by 1
  ), r as (
    select se.ono, so.order_no is not null hit, se.amt, so.amt sl_amt, se.fee, se.fee_n,
           case when v_fee_on then coalesce((core.f_sl_fee(se.ono)->>'fee')::numeric,0) else 0 end sl_fee,
           se.iod, so.col, se.cust_ok,
           exists (select 1 from ec.order_queue z where z.order_no = se.ono and z.status = 'sent' and z.origin <> 'manual'
                     and z.id <> all(s.queue_ids)) dup
      from se left join so on so.order_no = se.ono
  ), iss as (
    select ono, k from r cross join lateral (values
      (case when ono = '' then '적요에 주문번호 없음' end),
      (case when ono <> '' and not hit then '샵링커에 없는 주문' end),
      (case when hit and coalesce(amt,0) <> sl_amt then '상품 금액 '||to_char(coalesce(amt,0),'FM999,999,990')||' ↔ 샵링커 '||to_char(sl_amt,'FM999,999,990') end),
      (case when fee <> sl_fee then '배송비 '||to_char(fee,'FM999,999,990')||' ↔ 규칙 '||to_char(sl_fee,'FM999,999,990') end),
      (case when fee_n > 1 then '배송비 줄 '||fee_n||'개 (주문에 한 번)' end),
      (case when hit and iod is distinct from to_char(col,'YYYYMMDD') then '전표 일자 '||coalesce(iod,'-')||' ↔ 수집일 '||to_char(col,'YYYYMMDD') end),
      (case when not cust_ok then '거래처가 오픈마켓이 아님' end),
      (case when dup then '다른 주문서에도 올라감' end)) t(k)
     where k is not null
  ), day_left as (   -- 그날 수집 · 이카운트에 갔어야 하는데 아직 어느 주문서에도 없는 주문
    select count(distinct o.order_no) n
      from core.orders o
     where o.source = 'shoplinker' and coalesce(o.is_test,false) = false and coalesce(o.refund_amount,0) = 0
       and (o.collected_at at time zone 'Asia/Seoul')::date = s.io_date
       and not core.f_sl_noorder_line(o.product_code, o.model_code, o.option_text)
       and core.f_sl_issue_line(o.product_code, o.product_name_raw, o.model_code, o.option_text, o.goods_kind, o.category)
       and not exists (select 1 from ec.order_queue z where z.order_no = o.order_no and z.status = 'sent')
  )
  select jsonb_build_object(
    'ok', v_req is not null and not exists (select 1 from iss),
    'sent_found', v_req is not null,
    'orders', (select count(*) from r), 'matched', (select count(*) from r where hit),
    'lines', (select count(*) from sent),
    'amount', (select coalesce(sum(amt),0) from r), 'sl_amount', (select coalesce(sum(sl_amt),0) from r),
    'fee', (select coalesce(sum(fee),0) from r), 'sl_fee', (select coalesce(sum(sl_fee),0) from r),
    'total', (select coalesce(sum(amt),0) from sent),
    'issues', coalesce((select jsonb_agg(jsonb_build_object('order', ono, 'what', k)) from (select * from iss limit 40) i), '[]'::jsonb),
    'n_issues', (select count(*) from iss),
    'day_left', (select n from day_left))
  into v;

  -- 이카운트 목록 (확장 프로그램이 읽어 온 것) — 발행 뒤 가장 최근 대조
  select jsonb_build_object('state', c.state, 'amount', c.ec_amount, 'qty', c.ec_qty, 'ec_state', c.ec_state, 'why', c.why,
           'at', to_char(c.at at time zone 'Asia/Seoul','MM-DD HH24:MI'),
           'ok', c.state = 'ok' or (c.ec_amount is not null and c.ec_amount = s.total))
    into v_ec
    from ec.slip_check c
   where c.slip_key = p_slip and c.at >= s.issued_at
   order by c.id desc limit 1;
  v := v || jsonb_build_object('ec', v_ec);

  update ec.slip_issue set verify = v, verified_at = now(), api_log_id = s.api_log_id where slip_no = p_slip;
  return v;
end $$;
revoke all on function core.f_slip_issue_verify(text) from public, anon, authenticated;

-- 발행 기록을 남긴 바로 뒤에 검증 (오류는 삼킨다 — 전송 결과는 그대로)
create or replace function core.f_slip_issue_log(p_slip text, p_ids bigint[], p_by text, p_at timestamptz default null, p_note text default null)
returns void language plpgsql volatile security definer set search_path to 'pg_catalog','public' as $$
begin
  if p_slip is null or coalesce(cardinality(p_ids),0) = 0 then return; end if;
  insert into ec.slip_issue (slip_no, ec_no, io_date, cust_code, n_orders, n_lines, supply, vat, total, queue_ids, issued_by, issued_at, note)
  select p_slip, core.f_ec_no(p_slip), min(q.io_date), min(q.cust_code), count(distinct q.id),
         coalesce(sum(l.n),0), coalesce(sum(l.sup),0), coalesce(sum(l.vat),0), coalesce(sum(l.sup + l.vat),0),
         array_agg(distinct q.id order by q.id), p_by, coalesce(p_at, now()), p_note
    from ec.order_queue q
    left join lateral (select count(*) n, sum(coalesce(x.supply_amt,0)) sup, sum(coalesce(x.vat_amt,0)) vat
                         from ec.order_queue_line x where x.queue_id = q.id) l on true
   where q.id = any(p_ids)
  on conflict (slip_no) do update
     set n_orders = excluded.n_orders, n_lines = excluded.n_lines, supply = excluded.supply, vat = excluded.vat,
         total = excluded.total, queue_ids = excluded.queue_ids, io_date = excluded.io_date;
  begin perform core.f_slip_issue_verify(p_slip); exception when others then null; end;   -- mvp_413
end $$;

-- 이카운트와 대조(확장 프로그램)가 끝나면 그 날짜의 발행 기록을 다시 검증 — 이카운트 목록 칸이 채워지게
create or replace function core.f_slip_issue_reverify_day(p_from date, p_to date) returns int
language plpgsql volatile security definer set search_path to 'pg_catalog','public' as $$
declare r record; n int := 0;
begin
  for r in select slip_no from ec.slip_issue where io_date between coalesce(p_from, io_date) and coalesce(p_to, io_date)
             and issued_at >= now() - interval '60 days' loop
    begin perform core.f_slip_issue_verify(r.slip_no); n := n + 1; exception when others then null; end;
  end loop;
  return n;
end $$;
revoke all on function core.f_slip_issue_reverify_day(date, date) from public, anon, authenticated;

do $outer$
declare v_def text; v_oid oid; n int;
  a text := $a$  get diagnostics v_n = row_count;$a$;
  b text := $a$  get diagnostics v_n = row_count;
  begin perform core.f_slip_issue_reverify_day(nullif(p_data->>'from','')::date, nullif(p_data->>'to','')::date); exception when others then null; end;   /* mvp_413 발행 검증 다시 */$a$;
begin
  select p.oid into v_oid from pg_proc p join pg_namespace s on s.oid=p.pronamespace where s.nspname='public' and p.proname='fn_store_ec_check_save';
  v_def := pg_get_functiondef(v_oid);
  insert into core.fn_src_backup (fn, args, tag, src) values ('public.fn_store_ec_check_save', pg_get_function_arguments(v_oid), 'before mvp_413', v_def);
  n := (length(v_def) - length(replace(v_def, a, ''))) / length(a);
  if n <> 1 then raise exception 'fn_store_ec_check_save 지점 %개', n; end if;
  execute replace(v_def, a, b);
end $outer$;

-- 담당자 화면: [다시 검증] · [확인] (사람)
create or replace function public.fn_store_ec_issue_verify(p_code text, p_slip text)
returns jsonb language plpgsql volatile security definer set search_path to 'pg_catalog','public' as $$
declare v_me text := core.f_staff(p_code);
begin
  if not core.f_has_perm(v_me, 'order') then raise exception '주문서 권한이 없습니다' using errcode='42501'; end if;
  if not exists (select 1 from ec.slip_issue where slip_no = p_slip) then raise exception '발행 기록이 없는 전표입니다'; end if;
  return jsonb_build_object('ok', true, 'verify', core.f_slip_issue_verify(p_slip));
end $$;
revoke all on function public.fn_store_ec_issue_verify(text, text) from public;
grant execute on function public.fn_store_ec_issue_verify(text, text) to anon, authenticated;

create or replace function public.fn_store_ec_issue_confirm(p_code text, p_slip text, p_on boolean default true)
returns jsonb language plpgsql volatile security definer set search_path to 'pg_catalog','public' as $$
declare v_me text := core.f_staff(p_code);
begin
  if not core.f_has_perm(v_me, 'order') then raise exception '주문서 권한이 없습니다' using errcode='42501'; end if;
  update ec.slip_issue set confirmed_by = case when p_on then v_me end, confirmed_at = case when p_on then now() end where slip_no = p_slip;
  if not found then raise exception '발행 기록이 없는 전표입니다'; end if;
  return jsonb_build_object('ok', true, 'by', case when p_on then v_me end);
end $$;
revoke all on function public.fn_store_ec_issue_confirm(text, text, boolean) from public;
grant execute on function public.fn_store_ec_issue_confirm(text, text, boolean) to anon, authenticated;

-- 목록에 검증·확인 칸
do $outer$
declare v_def text; v_oid oid; n int;
  a text := $a$'live', st.live,$a$;
  b text := $a$'live', st.live, 'verify', i.verify, 'verified_at', to_char(i.verified_at at time zone 'Asia/Seoul','MM-DD HH24:MI'),
           'confirmed_by', i.confirmed_by, 'confirmed_at', to_char(i.confirmed_at at time zone 'Asia/Seoul','MM-DD HH24:MI'),$a$;
begin
  select p.oid into v_oid from pg_proc p join pg_namespace s on s.oid=p.pronamespace where s.nspname='public' and p.proname='fn_store_ec_issues';
  v_def := pg_get_functiondef(v_oid);
  insert into core.fn_src_backup (fn, args, tag, src) values ('public.fn_store_ec_issues', pg_get_function_arguments(v_oid), 'before mvp_413', v_def);
  n := (length(v_def) - length(replace(v_def, a, ''))) / length(a);
  if n <> 1 then raise exception 'fn_store_ec_issues 지점 %개', n; end if;
  execute replace(v_def, a, b);
end $outer$;
