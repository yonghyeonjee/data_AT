-- mvp_410 (2026-12-21) 이카운트 주문서 = 수집일마다 한 장 · 이카운트에 이미 있는 주문도 주문서에서 빼지 않는다
-- 사용자: "이카운트로 발송할때 12/8은 단 하나의 주문서로 작성될거야 · 이미 업로드 된것을 찾기는 해도 주문서에서 제외하지마"
--         "수집일별로 한장으로 보내는 로직이야"
-- 데이터센터 주문서(ec.order_queue)는 전처럼 샵링커 주문 하나 = 한 줄로 남는다(상태 · 삭제 · 재고).
-- 보낼 때 온라인(origin online) 줄을 (전표 일자 = 수집일 · 거래처 · 담당 · 창고 · 거래유형 · 구분)으로 묶어
-- 이카운트 판매주문서 한 장(UPLOAD_SER_NO 하나)으로 보낸다. 묶인 줄은 같은 전표번호를 받는다.
-- 한 장에는 주문마다 다른 머리 칸(모바일 · 주소 · 주문No.)을 넣을 수 없어 뺀다 — 주문번호는 품목 줄 적요(채널 / 주문번호)에 남는다.
-- 스위치: core.app_setting sl_slip_per_day = on(기본) / off(주문마다 한 장 · 예전 방식).
-- 직원이 이카운트에 직접 올린 주문(origin manual 기록 · ec.slip_ref)은 '이카운트에 있음'(in_ec)으로 표시만 하고 주문서 만들기에서 빼지 않는다.
-- 원본: core.fn_src_backup tag 'before mvp_410'

insert into core.app_setting (key, value) values ('sl_slip_per_day', 'on') on conflict (key) do nothing;

-- 묶는 열쇠
create or replace function core.f_order_group_key(p_id bigint) returns text
language sql stable set search_path to 'pg_catalog','public' as $$
  select case when q.origin = 'online' and coalesce((select value from core.app_setting where key = 'sl_slip_per_day'), 'on') = 'on'
              then concat_ws('|', 'day', q.io_date, q.cust_code, q.emp_code, q.wh_code, q.deal_type, q.kind_code)
              else 'id:' || q.id end
    from ec.order_queue q where q.id = p_id
$$;

-- 같은 전표번호로 나간 줄 (보낸 뒤 확인 · 삭제 · 고치기는 한 장 단위)
create or replace function core.f_order_slip_ids(p_id bigint) returns bigint[]
language sql stable set search_path to 'pg_catalog','public' as $$
  select coalesce((select array_agg(x.id order by x.id)
                     from ec.order_queue q join ec.order_queue x on x.ec_slip_no = q.ec_slip_no and x.origin <> 'manual' and x.status = q.status
                    where q.id = p_id and q.ec_slip_no is not null and q.origin <> 'manual'), array[p_id])
$$;

-- 한 장에 같이 들어갈 줄 (보내기 전 미리보기)
create or replace function core.f_order_group_ids(p_id bigint) returns bigint[]
language plpgsql stable set search_path to 'pg_catalog','public' as $$
declare q record; v_k text;
begin
  select id, status, ec_slip_no into q from ec.order_queue where id = p_id;
  if not found then return array[p_id]; end if;
  if q.status = 'sent' then return core.f_order_slip_ids(p_id); end if;
  v_k := core.f_order_group_key(p_id);
  if v_k like 'id:%' or q.status not in ('ready','failed','draft') then return array[p_id]; end if;
  return coalesce((select array_agg(x.id order by x.id) from ec.order_queue x
                    where x.status in ('ready','failed') and x.io_date = (select io_date from ec.order_queue where id = p_id)
                      and core.f_order_group_key(x.id) = v_k), array[p_id]);
end $$;

-- 여러 주문서를 이카운트 한 장으로
create or replace function core.f_order_body_group(p_ids bigint[]) returns jsonb
language plpgsql stable set search_path to 'pg_catalog','public' as $$
declare v_first bigint; v_map jsonb; v_hk text[]; h jsonb := null; lines jsonb := '[]'::jsonb; i bigint; b jsonb; e jsonb; k text; v_memo text; q record;
begin
  select min(x) into v_first from unnest(p_ids) x;
  select * into q from ec.order_queue where id = v_first;
  v_map := coalesce((select value::jsonb from core.app_setting where key = 'ec_field_map'), '{}'::jsonb);
  /* 머리 칸 — 첫 주문서 값으로 맞춘다 (묶는 열쇠가 같아 거래처 · 담당 · 창고 · 일자 · 거래유형 · 구분은 원래 같다) */
  v_hk := array['IO_DATE','CUST','EMP_CD','WH_CD','TIME_DATE','IO_TYPE']
          || array_remove(array[v_map->>'kind', v_map->>'remark', v_map->>'handler', v_map->>'deal_type'], null);
  v_memo := coalesce(nullif(regexp_replace(coalesce(q.remark,''),'[^0-9A-Za-z가-힣 ,.()/-]',' ','g'),''), to_char(q.io_date,'FMMM')||'월 주문건');
  for i in select x from unnest(p_ids) x order by x loop
    b := core.f_order_body(i);
    for e in select t.v->'BulkDatas' from jsonb_array_elements(coalesce(b->'SaleOrderList','[]'::jsonb)) t(v) loop
      if h is null then
        h := '{}'::jsonb;
        foreach k in array v_hk loop if e ? k then h := h || jsonb_build_object(k, e->k); end if; end loop;
      end if;
      foreach k in array v_hk loop e := e - k; end loop;
      /* 주문마다 다른 머리 칸은 한 장에 못 넣는다 — 모바일 · 주소 · 주문No. 빼고 특이사항 메모만 */
      e := e - coalesce(v_map->>'addr', 'U_TXT1') - coalesce(v_map->>'order_ref', 'DOC_NO') - coalesce(v_map->>'phone', 'U_MEMO1') - 'U_MEMO1';
      e := e || h || jsonb_build_object('UPLOAD_SER_NO', v_first::text, 'U_MEMO1', v_memo);
      lines := lines || jsonb_build_object('BulkDatas', jsonb_strip_nulls(e));
    end loop;
  end loop;
  return jsonb_build_object('SaleOrderList', lines);
end $$;

create or replace function core.f_order_body_for(p_id bigint) returns jsonb
language plpgsql stable set search_path to 'pg_catalog','public' as $$
declare v_ids bigint[];
begin
  if core.f_order_group_key(p_id) like 'id:%' then return core.f_order_body(p_id); end if;
  v_ids := core.f_order_group_ids(p_id);
  return core.f_order_body_group(v_ids);
end $$;

insert into core.fn_src_backup (fn, args, tag, src) select 'core.f_order_send', pg_get_function_arguments(p.oid), 'before mvp_410', pg_get_functiondef(p.oid) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'core' and p.proname = 'f_order_send';

-- 보내기 — 묶음 하나 = 이카운트 호출 한 번 (시간 예산 · remaining 은 그대로)
create or replace function core.f_order_send(p_ids bigint[], p_by text) returns jsonb
language plpgsql volatile security definer set search_path to 'pg_catalog','public' as $fn$
declare g record; v_body jsonb; v_res jsonb; n_ok int := 0; n_fail int := 0; n_slip int := 0; det jsonb := '[]'::jsonb; v_msg text; v_slip text; v_ok boolean; v_d jsonb;
        v_start timestamptz := clock_timestamp(); v_rest bigint[] := '{}';   /* 시간 예산 (mvp_151) — 이미 나간 HTTP 는 롤백되지 않는다 */
begin
  for g in
    select k, array_agg(id order by id) ids, array_agg(order_no order by id) nos, min(io_date) io_date, count(*) n, bool_and(k like 'id:%') single
      from (select q.id, q.order_no, q.io_date, core.f_order_group_key(q.id) k
              from ec.order_queue q where q.status in ('ready','failed') and (p_ids is null or q.id = any(p_ids)) order by q.io_date, q.id limit 200) s
     group by k order by min(io_date), min(id)
  loop
    if clock_timestamp() - v_start > interval '1.0 second' then v_rest := v_rest || g.ids; continue; end if;
    begin
      v_body := case when g.single then core.f_order_body(g.ids[1]) else core.f_order_body_group(g.ids) end;
      v_res := core.f_ec_call('sale_order', v_body);
    exception when others then v_res := jsonb_build_object('ok', false, 'message', sqlerrm); end;
    v_d := v_res#>'{data,Data}';
    v_ok := coalesce((v_res->>'ok')::boolean, false) and coalesce((v_d->>'FailCnt')::int, 0) = 0 and coalesce((v_d->>'SuccessCnt')::int, 0) > 0;
    if v_ok then
      v_slip := coalesce(v_d#>>'{SlipNos,0}', v_d#>>'{ResultDetails,0,SlipNo}', v_d->>'TRACE_ID');
      update ec.order_queue set status='sent', sent_at=now(), ec_message=null, try_count=try_count+1, ec_slip_no=v_slip, updated_at=now() where id = any(g.ids);
      n_ok := n_ok + g.n; n_slip := n_slip + 1;
      det := det || jsonb_build_object('id', g.ids[1], 'ids', to_jsonb(g.ids), 'n', g.n, 'io_date', g.io_date,
                                       'order_no', case when g.n = 1 then g.nos[1] else to_char(g.io_date,'MM/DD') || ' 수집 ' || g.n || '건 (한 장)' end, 'ok', true, 'slip', v_slip);
    else
      v_msg := left(coalesce(
        (select string_agg(coalesce(e->>'ColCd','')||' '||coalesce(e->>'Message',''), ' / ') from jsonb_array_elements(coalesce(v_d#>'{ResultDetails,0,Errors}','[]'::jsonb)) e),
        nullif(v_d#>>'{ResultDetails,0,TotalError}',''), nullif(v_res->>'message',''), '전송 실패'), 500);
      update ec.order_queue set status='failed', ec_message = v_msg, try_count = try_count+1, updated_at=now() where id = any(g.ids);
      n_fail := n_fail + g.n;
      det := det || jsonb_build_object('id', g.ids[1], 'ids', to_jsonb(g.ids), 'n', g.n, 'io_date', g.io_date,
                                       'order_no', case when g.n = 1 then g.nos[1] else to_char(g.io_date,'MM/DD') || ' 수집 ' || g.n || '건 (한 장)' end,
                                       'ok', false, 'message', v_msg, 'raw', left(v_res::text, 1500));
      perform core.f_notify('ecount.order_failed', jsonb_build_object('order_no', case when g.n = 1 then coalesce(g.nos[1], g.ids[1]::text) else to_char(g.io_date,'MM/DD') || ' 수집 ' || g.n || '건' end, 'message', left(v_msg, 200), 'by', p_by));
    end if;
  end loop;
  return jsonb_build_object('ok', n_fail = 0 and coalesce(array_length(v_rest,1),0) = 0, 'sent', n_ok, 'failed', n_fail, 'slips', n_slip, 'by', p_by, 'detail', det,
                            'remaining', to_jsonb(v_rest));
end $fn$;
revoke all on function core.f_order_group_key(bigint), core.f_order_slip_ids(bigint), core.f_order_group_ids(bigint),
                       core.f_order_body_group(bigint[]), core.f_order_body_for(bigint) from public, anon, authenticated;

-- 부분 치환 (pg_get_functiondef 를 읽어 바꿈 · 지점 개수 확인)
do $outer$
declare v_def text; v_oid oid;
  function_list text[][] := array[
    -- [함수, 바꿀 것, 새 것]
    array['core.f_sl_range', $a$(exists (select 1 from ec.order_queue q where q.order_no = o.order_no and q.status <> 'void')
              or core.f_ec_slip_of(o.order_no, o.alt_order_no) is not null) done,$a$,
          $a$exists (select 1 from ec.order_queue q where q.order_no = o.order_no and q.status <> 'void' and q.origin <> 'manual') done,   /* mvp_410 직원이 직접 올린 주문은 빼지 않는다 */
           (exists (select 1 from ec.order_queue q where q.order_no = o.order_no and q.status <> 'void' and q.origin = 'manual')
              or exists (select 1 from ec.slip_ref s where s.order_no = o.order_no or (o.alt_order_no is not null and s.order_no = o.alt_order_no))) in_ec,$a$],
    array['core.f_sl_range', $a$and (p_include_done or not (exists (select 1 from ec.order_queue q where q.order_no = o.order_no and q.status <> 'void')
                                   or core.f_ec_slip_of(o.order_no, o.alt_order_no) is not null))$a$,
          $a$and (p_include_done or not exists (select 1 from ec.order_queue q where q.order_no = o.order_no and q.status <> 'void' and q.origin <> 'manual'))   /* mvp_410 */$a$],
    array['core.f_sl_range', $a$bool_or(l.done) done,$a$, $a$bool_or(l.done) done, bool_or(l.in_ec) in_ec,$a$],
    array['core.f_sl_range', $a$'done', done, 'status', status,$a$, $a$'done', done, 'in_ec', (in_ec and not done), 'status', status,$a$],
    array['core.f_sl_range', $a$'done', (select count(*) from _slp where done),$a$, $a$'done', (select count(*) from _slp where done), 'in_ec', (select count(*) from _slp where in_ec and not done),$a$],
    array['core.f_sl_to_order', $a$if exists (select 1 from ec.order_queue q where q.order_no = r.order_no and q.status <> 'void') then$a$,
          $a$if exists (select 1 from ec.order_queue q where q.order_no = r.order_no and q.status <> 'void' and q.origin <> 'manual') then   /* mvp_410 */$a$],
    array['core.f_sl_to_order', $a$if core.f_ec_slip_of(r.order_no, r.alt) is not null then$a$,
          $a$if false and core.f_ec_slip_of(r.order_no, r.alt) is not null then   /* mvp_410 이카운트에 이미 있어도 주문서에서 빼지 않는다 (찾기만) */$a$],
    array['public.fn_store_ec_days', $a$where q.status = 'sent' and q.order_no is not null$a$, $a$where q.status = 'sent' and q.origin <> 'manual' and q.order_no is not null$a$],
    array['public.fn_store_ec_days', $a$'dc', (select count(*) from ec.order_queue q where q.status = 'sent' and q.ec_slip_no like$a$,
          $a$'dc', (select count(distinct q.ec_slip_no) from ec.order_queue q where q.status = 'sent' and q.origin <> 'manual' and q.ec_slip_no like$a$],
    array['public.fn_store_ec_days', $a$    'start', (select value$a$,
          $a$    /* mvp_410 이카운트에 이미 있는 주문 (직원이 직접 올린 것) — 주문서에는 그대로 들어간다 */
    'found', (select coalesce(jsonb_object_agg(to_char(t.cd,'YYYY-MM-DD'), jsonb_build_object('n', t.n, 'amt', t.amt)), '{}'::jsonb)
               from (select (o.collected_at at time zone 'Asia/Seoul')::date cd, count(distinct o.order_no) n, sum(o.gross_amount)::bigint amt
                       from core.orders o
                      where o.source = 'shoplinker' and o.collected_at >= now() - interval '45 days'
                        and o.order_no in (select q.order_no from ec.order_queue q where q.origin = 'manual' and q.status <> 'void' and q.order_no is not null)
                      group by 1) t),
    'per_day', coalesce((select value from core.app_setting where key = 'sl_slip_per_day'), 'on') = 'on',
    'start', (select value$a$],
    array['core.f_ec_cmd_row', $a$'qty', (select coalesce(sum(l.qty),0) from ec.order_queue_line l where l.queue_id = q.id),$a$,
          $a$'qty', (select coalesce(sum(l.qty),0) from ec.order_queue_line l where l.queue_id = any(core.f_order_slip_ids(q.id))),   /* mvp_410 한 장 단위 */
                'orders', cardinality(core.f_order_slip_ids(q.id)),$a$],
    array['core.f_ec_cmd_row', $a$'amount', (select coalesce(sum(l.qty * coalesce(l.unit_price,0)),0) from ec.order_queue_line l where l.queue_id = q.id))$a$,
          $a$'amount', (select coalesce(sum(l.qty * coalesce(l.unit_price,0)),0) from ec.order_queue_line l where l.queue_id = any(core.f_order_slip_ids(q.id))))$a$],
    array['public.fn_store_ec_cmd_finish', $a$v_q := core.f_order_void_many(array[c.queue_id], '이카운트 전표 '$a$, $a$v_q := core.f_order_void_many(core.f_order_slip_ids(c.queue_id), '이카운트 전표 '$a$],
    array['public.fn_store_ec_cmd_finish', $a$v_q := core.f_order_void_many(array[c.queue_id], '이카운트에서 직접 지운 전표 '$a$, $a$v_q := core.f_order_void_many(core.f_order_slip_ids(c.queue_id), '이카운트에서 직접 지운 전표 '$a$],
    array['public.fn_store_ec_cmd_finish', $a$where id = c.queue_id and status = 'sent';$a$, $a$where id = any(core.f_order_slip_ids(c.queue_id)) and status = 'sent';   /* mvp_410 한 장 단위 */$a$],
    array['public.fn_store_ec_cmd_finish', $a$v_sold := core.f_order_sold(c.queue_id, v_me, p_result #>> '{row,state}', '확인 명령 #' || p_id);$a$,
          $a$select jsonb_agg(core.f_order_sold(x, v_me, p_result #>> '{row,state}', '확인 명령 #' || p_id)) into v_sold from unnest(core.f_order_slip_ids(c.queue_id)) x;   /* mvp_410 한 장에 든 주문 전부 */$a$],
    array['public.fn_store_order_preview', $a$begin b := core.f_order_body(p_id); exception$a$, $a$begin b := core.f_order_body_for(p_id); exception$a$],
    array['public.fn_store_order_preview', $a$'order_no', q.order_no, 'channel', q.channel, 'head', hd$a$,
          $a$'order_no', q.order_no, 'channel', q.channel, 'orders', cardinality(core.f_order_group_ids(p_id)), 'group_ids', to_jsonb(core.f_order_group_ids(p_id)), 'per_day', core.f_order_group_key(p_id) not like 'id:%', 'head', hd$a$]
  ];
  i int; f text; prev text := ''; n int;
begin
  for i in 1 .. array_length(function_list, 1) loop
    f := function_list[i][1];
    if f <> prev then
      if prev <> '' then execute v_def; end if;
      select p.oid into v_oid from pg_proc p join pg_namespace s on s.oid = p.pronamespace where s.nspname || '.' || p.proname = f;
      v_def := pg_get_functiondef(v_oid);
      insert into core.fn_src_backup (fn, args, tag, src) values (f, pg_get_function_arguments(v_oid), 'before mvp_410', v_def);
      prev := f;
    end if;
    n := (length(v_def) - length(replace(v_def, function_list[i][2], ''))) / greatest(length(function_list[i][2]), 1);
    if n <> 1 then raise exception '% 지점 %개 (1개여야 함): %', f, n, left(function_list[i][2], 80); end if;
    v_def := replace(v_def, function_list[i][2], function_list[i][3]);
  end loop;
  execute v_def;
end $outer$;
