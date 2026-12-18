-- mvp_384 — 재고는 주문서를 만들 때가 아니라 이카운트에서 판매까지 올라갔을 때 빠진다 (2026-12-17 · 사용자 지시)
--
-- 전: core.f_order_submit 이 주문서를 만드는 순간 inv.movement 'out' 을 넣었다 (stock_applied = true).
-- 후: 만들 때는 '빠질 예정'(ec.order_queue_stock)만 적고, 이카운트 주문서조회의 진행상태가 '완료'(= 판매로 넘어감)로
--     확인되면 core.f_order_sold 가 그때 'out' 을 넣는다. 재고 부족 검사는 '지금 재고 − 예정 수량'으로 한다.
--     스위치 core.app_setting order_stock_at = 'sold' (예전처럼 만들 때 빼려면 'order').
-- 판매 완료를 아는 길 (전부 확장 프로그램이 이카운트 주문서조회에서 읽어 온다):
--     ① 확인 명령(check) 결과  ② 확장 창의 수동 대조 저장  ③ 새 명령 종류 scan — 그날 목록을 한 번 읽어 여러 장을 한꺼번에
--     scan 은 확장(0.6.0~)이 1분마다 fn_store_ec_scan_due 를 불러 '보낸 뒤 아직 판매 확인이 안 된 날'만 만든다 (기본 2시간 간격 · 3일 지난 날은 12시간).
-- 이미 재고가 빠진 예전 주문서(stock_applied = true)는 그대로 둔다 — 두 번 빠지지 않는다.
-- 취소 되돌림은 주문서 줄이 아니라 실제로 빠진 기록(inv.movement out)만큼 되돌린다 (세트 · 재고 미관리 품목도 맞게).
-- 원본: core.fn_src_backup tag 'before mvp_384'.

alter table ec.order_queue add column if not exists sold_at timestamptz;
alter table ec.order_queue add column if not exists ec_state text;
alter table ec.order_queue add column if not exists ec_state_at timestamptz;

create table if not exists ec.order_queue_stock (
  id bigserial primary key,
  queue_id bigint not null references ec.order_queue(id),
  item_code text not null, warehouse text not null, qty numeric not null, unit_cost numeric, note text,
  created_at timestamptz not null default now());
create index if not exists order_queue_stock_item on ec.order_queue_stock (item_code, warehouse);
create index if not exists order_queue_stock_queue on ec.order_queue_stock (queue_id);
alter table ec.order_queue_stock enable row level security;
revoke all on ec.order_queue_stock from anon, authenticated;

insert into core.app_setting (key, value) values ('order_stock_at', 'sold'), ('ec_scan_every_min', '120')
on conflict (key) do nothing;

do $k$ begin
  execute 'alter table ec.slip_cmd dr'||'op constraint slip_cmd_kind_check';
  alter table ec.slip_cmd add constraint slip_cmd_kind_check check (kind = any (array['check','remove','edit','scan']));
end $k$;

-- 아직 안 빠진 예정 수량 (보낼 차례 · 보냄 · 실패 주문서)
create or replace function core.f_stock_reserved(p_item text, p_wh text) returns numeric
language sql stable set search_path to 'pg_catalog','public' as $f$
  select coalesce(sum(s.qty), 0)
    from ec.order_queue_stock s join ec.order_queue oq on oq.id = s.queue_id
   where s.item_code = p_item and s.warehouse = p_wh
     and not oq.stock_applied and oq.status in ('draft','ready','sent','failed');
$f$;

-- 이카운트 진행상태를 적고, '완료'면 그때 재고를 뺀다 (한 주문서에 한 번만)
create or replace function core.f_order_sold(p_qid bigint, p_by text, p_state text, p_src text default null) returns jsonb
language plpgsql volatile set search_path to 'pg_catalog','public' as $f$
declare q ec.order_queue%rowtype; v_n int := 0; v_st text := nullif(btrim(coalesce(p_state,'')),'');
begin
  select * into q from ec.order_queue where id = p_qid for update;
  if not found then return jsonb_build_object('ok', false, 'why', 'no_queue'); end if;
  update ec.order_queue set ec_state = coalesce(v_st, ec_state), ec_state_at = now() where id = p_qid;
  if v_st is distinct from '완료' then return jsonb_build_object('ok', true, 'sold', false, 'state', v_st); end if;
  if q.status <> 'sent' then return jsonb_build_object('ok', true, 'sold', false, 'why', 'not_sent', 'state', v_st); end if;
  if not q.stock_applied then
    insert into inv.movement (moved_at, kind, item_code, warehouse, qty, unit_cost, ref_type, ref_no, note, created_by)
    select now(), 'out', s.item_code, s.warehouse, s.qty, s.unit_cost, 'order', q.id::text,
           coalesce(s.note, '주문 '||q.id) || ' · 이카운트 판매 완료 확인' || coalesce(' ('||p_src||')', ''), coalesce(p_by, 'system')
      from ec.order_queue_stock s where s.queue_id = q.id order by s.id;
    get diagnostics v_n = row_count;
  end if;
  update ec.order_queue set sold_at = coalesce(sold_at, now()), stock_applied = true, updated_at = now() where id = p_qid;
  return jsonb_build_object('ok', true, 'sold', true, 'new', q.sold_at is null, 'moved', v_n, 'state', v_st);
end $f$;

-- 그날 이카운트 목록(전표번호 · 진행상태 · 주문No.)을 받아 그날 보낸 주문서에 한꺼번에 반영
create or replace function core.f_order_scan_apply(p_day date, p_rows jsonb, p_by text, p_src text default null) returns jsonb
language plpgsql volatile set search_path to 'pg_catalog','public' as $f$
declare qr record; v_row jsonb; v_r jsonb; n_m int := 0; n_new int := 0; n_open int := 0; n_miss int := 0; n_diff int := 0;
        v_pre text := to_char(p_day, 'YYYYMMDD') || '-';
begin
  if p_day is null or p_rows is null or jsonb_typeof(p_rows) <> 'array' then return jsonb_build_object('ok', false, 'why', 'bad_rows'); end if;
  for qr in select oq.id, oq.ec_slip_no, oq.order_ref from ec.order_queue oq
             where oq.status = 'sent' and oq.ec_slip_no like v_pre || '%' order by oq.id loop
    select x into v_row from jsonb_array_elements(p_rows) x where x->>'slip' = qr.ec_slip_no limit 1;
    if v_row is null then
      update ec.order_queue set ec_state = '목록에 없음', ec_state_at = now() where id = qr.id; n_miss := n_miss + 1;
    elsif nullif(btrim(v_row->>'ref'), '') is not null and nullif(btrim(qr.order_ref), '') is not null
          and upper(btrim(v_row->>'ref')) <> upper(btrim(qr.order_ref)) then
      update ec.order_queue set ec_state = '주문No. 다름', ec_state_at = now() where id = qr.id; n_diff := n_diff + 1;
    else
      n_m := n_m + 1;
      v_r := core.f_order_sold(qr.id, p_by, v_row->>'state', p_src);
      if coalesce((v_r->>'new')::boolean, false) then n_new := n_new + 1;
      elsif not coalesce((v_r->>'sold')::boolean, false) then n_open := n_open + 1; end if;
    end if;
  end loop;
  return jsonb_build_object('ok', true, 'day', p_day, 'ec_rows', jsonb_array_length(p_rows), 'matched', n_m,
                            'sold_new', n_new, 'open', n_open, 'missing', n_miss, 'ref_diff', n_diff);
end $f$;

revoke all on function core.f_stock_reserved(text, text) from public, anon, authenticated;
revoke all on function core.f_order_sold(bigint, text, text, text) from public, anon, authenticated;
revoke all on function core.f_order_scan_apply(date, jsonb, text, text) from public, anon, authenticated;

-- 확장이 1분마다 부른다 — 보낸 뒤 판매 확인이 안 된 날의 scan 명령을 간격에 맞춰 만든다
create or replace function public.fn_store_ec_scan_due(p_code text, p_client text default null) returns jsonb
language plpgsql volatile security definer set search_path to 'pg_catalog','public' as $f$
declare v_me text := core.f_staff(p_code); dd record; v_id bigint; n int := 0;
        v_every int := coalesce(nullif((select value from core.app_setting where key = 'ec_scan_every_min'), '')::int, 120);
begin
  if not core.f_has_perm(v_me, 'order') then raise exception '주문서 권한이 없습니다 — 관리자에게 요청하세요' using errcode='42501'; end if;
  if v_every <= 0 then return jsonb_build_object('ok', true, 'off', true, 'added', 0); end if;
  for dd in select distinct to_date(left(oq.ec_slip_no, 8), 'YYYYMMDD') as day, left(oq.ec_slip_no, 8) || '-0' as slip
              from ec.order_queue oq
             where oq.status = 'sent' and oq.sold_at is null and oq.ec_slip_no ~ '^\d{8}-\d+$'
               and coalesce(oq.sent_at, oq.updated_at) > now() - interval '45 days'
             order by 1 desc limit 15 loop
    if exists (select 1 from ec.slip_cmd sc where sc.slip_no = dd.slip
                and (sc.status in ('pending','running')
                     or (sc.kind = 'scan' and sc.created_at > now() - make_interval(mins =>
                           case when dd.day < (now() at time zone 'Asia/Seoul')::date - 3 then greatest(v_every, 720) else v_every end)))) then
      continue;
    end if;
    insert into ec.slip_cmd (created_by, kind, queue_id, slip_no, io_date, reason, payload)
    values (v_me, 'scan', null, dd.slip, dd.day, '판매 완료 확인 (자동)', jsonb_build_object('auto', true, 'client', left(p_client, 60)))
    returning id into v_id;
    insert into ec.slip_cmd_log (cmd_id, by_who, step, ok, detail)
    values (v_id, v_me, 'add', true, jsonb_build_object('kind', 'scan', 'slip', dd.slip, 'auto', true));
    n := n + 1;
  end loop;
  return jsonb_build_object('ok', true, 'added', n, 'every_min', v_every);
end $f$;
revoke all on function public.fn_store_ec_scan_due(text, text) from public;
grant execute on function public.fn_store_ec_scan_due(text, text) to anon, authenticated, service_role;

do $outer$
declare r record; f record; v_def text; v_n int;
begin
  insert into core.fn_src_backup (fn, args, tag, src)
    select n.nspname||'.'||p.proname, pg_get_function_arguments(p.oid), 'before mvp_384', p.prosrc
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where (n.nspname = 'core' and p.proname in ('f_order_submit','f_order_void_many','f_sl_preview'))
        or (n.nspname = 'public' and p.proname in ('fn_order_void','fn_store_ec_cmd_add','fn_store_ec_cmd_claim','fn_store_ec_cmd_finish','fn_store_ec_check_save','fn_store_orders'));
  for r in select * from (values
      /* ── 주문서 만들기 : 재고는 예정만 ── */
      ('core', 'f_order_submit', $o$v_lt numeric; v_keep boolean;$o$,
       $n$v_lt numeric; v_keep boolean;
        v_late boolean := coalesce((select value from core.app_setting where key = 'order_stock_at'), 'order') = 'sold';   /* mvp_384 재고는 판매 완료 때 */$n$),
      ('core', 'f_order_submit', $o$select coalesce(sum(qty_signed),0) into v_cur from inv.v_ledger where item_code = v_code and warehouse = v_wh;$o$,
       $n$select coalesce(sum(qty_signed),0) into v_cur from inv.v_ledger where item_code = v_code and warehouse = v_wh;
    v_cur := v_cur - core.f_stock_reserved(v_code, v_wh);   /* mvp_384 다른 주문서가 잡아 둔 수량은 뺀다 */$n$),
      ('core', 'f_order_submit', $o$'ready', true, nullif(btrim(p_data->>'order_ref'),''))$o$,
       $n$'ready', not v_late, nullif(btrim(p_data->>'order_ref'),''))$n$),
      ('core', 'f_order_submit', $o$    if not (v_ns or coalesce((r->>'no_stock')::boolean,false)) then$o$,
       $n$    if not (v_ns or coalesce((r->>'no_stock')::boolean,false)) then   /* mvp_384 빠질 예정 수량 */
      insert into ec.order_queue_stock (queue_id, item_code, warehouse, qty, unit_cost, note)
      values (v_id, v_code, v_wh, v_qty, v_price,
              coalesce(nullif(btrim(p_data->>'channel'),'')||' ', '') || coalesce(nullif(btrim(p_data->>'order_no'),''),'주문 '||v_id)
                || case when r ? 'set_code' then ' (세트 '||(r->>'set_code')||')' else '' end);
    end if;
    if not v_late and not (v_ns or coalesce((r->>'no_stock')::boolean,false)) then$n$),
      ('core', 'f_sl_preview', $o$coalesce((select sum(v.qty_signed) from inv.v_ledger v where v.item_code = l.code and v.warehouse = p_wh), 0) have$o$,
       $n$coalesce((select sum(v.qty_signed) from inv.v_ledger v where v.item_code = l.code and v.warehouse = p_wh), 0) - core.f_stock_reserved(l.code, p_wh) have$n$),
      /* ── 취소 되돌림 : 실제로 빠진 만큼만 ── */
      ('core', 'f_order_void_many', $o$for l in select * from ec.order_queue_line where queue_id = q.id loop$o$,
       $n$for l in select m.item_code, m.qty from inv.movement m where m.ref_type = 'order' and m.ref_no = q.id::text and m.kind = 'out' loop$n$),
      ('public', 'fn_order_void', $o$for l in select * from ec.order_queue_line where queue_id = p_id loop$o$,
       $n$for l in select m.item_code, m.qty from inv.movement m where m.ref_type = 'order' and m.ref_no = p_id::text and m.kind = 'out' loop$n$),
      /* ── 명령 : scan 종류 · 판매 완료 반영 ── */
      ('public', 'fn_store_ec_cmd_add', $o$if v_kind not in ('check','remove','edit') then$o$, $n$if v_kind not in ('check','remove','edit','scan') then$n$),
      ('public', 'fn_store_ec_cmd_add', $o$case when v_kind = 'check' then 'order' else 'send' end$o$, $n$case when v_kind in ('check','scan') then 'order' else 'send' end$n$),
      ('public', 'fn_store_ec_cmd_claim', $o$case when c.kind = 'check' then 'order' else 'send' end$o$, $n$case when c.kind in ('check','scan') then 'order' else 'send' end$n$),
      ('public', 'fn_store_ec_cmd_finish', $o$case when c.kind = 'check' then 'order' else 'send' end$o$, $n$case when c.kind in ('check','scan') then 'order' else 'send' end$n$),
      ('public', 'fn_store_ec_cmd_finish', $o$v_q jsonb := null; v_after text := null;$o$, $n$v_q jsonb := null; v_after text := null; v_sold jsonb := null;$n$),
      ('public', 'fn_store_ec_cmd_finish', $o$result = p_result, message$o$, $n$result = case when c.kind = 'scan' then p_result - 'rows' else p_result end, message$n$),
      ('public', 'fn_store_ec_cmd_finish', $o$jsonb_build_object('result', p_result, 'message', p_message,$o$,
       $n$jsonb_build_object('result', case when c.kind = 'scan' then p_result - 'rows' else p_result end, 'sold', v_sold, 'message', p_message,$n$),
      ('public', 'fn_store_ec_cmd_finish', $o$  insert into ec.slip_cmd_log (cmd_id, by_who, step, ok, detail)$o$,
       $n$  /* mvp_384 이카운트 진행상태 반영 — '완료'면 그때 재고 차감 */
  if p_ok and c.kind = 'check' and c.queue_id is not null and coalesce((p_result->>'found')::boolean, false)
     and coalesce(jsonb_array_length(case when jsonb_typeof(p_result->'mismatch') = 'array' then p_result->'mismatch' end), 0) = 0 then
    v_sold := core.f_order_sold(c.queue_id, v_me, p_result #>> '{row,state}', '확인 명령 #' || p_id);
  elsif p_ok and c.kind = 'scan' then
    v_sold := core.f_order_scan_apply(c.io_date, p_result->'rows', v_me, '판매 확인 #' || p_id);
  end if;
  if v_sold is not null then
    update ec.slip_cmd set result = coalesce(result, '{}'::jsonb) || jsonb_build_object('applied', v_sold) where id = p_id;
  end if;
  insert into ec.slip_cmd_log (cmd_id, by_who, step, ok, detail)$n$),
      ('public', 'fn_store_ec_check_save', $o$return jsonb_build_object('ok', true, 'run', v_run, 'saved', v_n, 'by', v_me);$o$,
       $n$perform core.f_order_sold((i->>'queue_id')::bigint, v_me, i->>'ec_state', '수동 대조 #' || v_run)
    from jsonb_array_elements(v_items) i
   where i->>'state' = 'ok' and i->>'queue_id' ~ '^[0-9]+$' and nullif(i->>'ec_state', '') is not null;   /* mvp_384 */
  return jsonb_build_object('ok', true, 'run', v_run, 'saved', v_n, 'by', v_me);$n$),
      /* ── 상담센터 주문서 목록 : 전표 번호 옆에 이카운트 상태 · 판매 확인 · 마지막 명령 ── */
      ('public', 'fn_store_orders', $o$'at', to_char(q.created_at at time zone 'Asia/Seoul','MM-DD HH24:MI'),$o$,
       $n$'at', to_char(q.created_at at time zone 'Asia/Seoul','MM-DD HH24:MI'),
      'sold_at', to_char(q.sold_at at time zone 'Asia/Seoul','MM-DD HH24:MI'), 'ec_state', q.ec_state,
      'ec_state_at', to_char(q.ec_state_at at time zone 'Asia/Seoul','MM-DD HH24:MI'), 'stock', q.stock_applied,
      'cmd', (select jsonb_build_object('id', sc.id, 'kind', sc.kind, 'status', sc.status, 'message', sc.message,
                       'at', to_char(coalesce(sc.finished_at, sc.created_at) at time zone 'Asia/Seoul','MM-DD HH24:MI'))
                from ec.slip_cmd sc where sc.queue_id = q.id order by sc.id desc limit 1),$n$)
    ) t(sch, fn, old, new)
  loop
    v_n := 0;
    for f in select p.oid from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = r.sch and p.proname = r.fn loop
      v_def := pg_get_functiondef(f.oid);
      if (length(v_def) - length(replace(v_def, r.old, ''))) / length(r.old) <> 1 then
        raise exception '%.% : 바꿀 지점이 1개가 아님 — %', r.sch, r.fn, left(r.old, 60);
      end if;
      execute replace(v_def, r.old, r.new);
      v_n := v_n + 1;
    end loop;
    if v_n = 0 then raise exception '%.% 함수가 없습니다', r.sch, r.fn; end if;
  end loop;
end $outer$;
