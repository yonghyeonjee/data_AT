-- mvp_376 — 이카운트 주문서 체크 (크롬 확장 tools/ecount-ext 0.2) · 2026-12-16
-- 확장이 store 로그인(x-dc-session) 으로 데이터센터와 주고받는다.
--   fn_store_ec_queue      : 기간 안 이카운트 주문서 대기열(ec.order_queue) + 마지막 확인 결과
--   fn_store_ec_check_save : 확장이 이카운트 주문서조회와 대조한 결과를 저장
-- 권한: store 권한 'order' (주문서 화면과 같음). 둘 다 anon 3초 안에 끝나는 작은 조회.
-- 새로 더하기만 — 기존 표·함수는 그대로.

create table if not exists ec.slip_check_run (
  id        bigserial primary key,
  at        timestamptz not null default now(),
  by_staff  text not null,
  d_from    date,
  d_to      date,
  ec_rows   int,
  pages     int,
  ec_span   jsonb,
  counts    jsonb,
  warn      jsonb,
  client    text
);
create table if not exists ec.slip_check (
  id        bigserial primary key,
  run_id    bigint not null references ec.slip_check_run(id),
  queue_id  bigint references ec.order_queue(id),
  slip_key  text,
  order_no  text,
  io_date   date,
  state     text not null check (state in ('ok','missing','diff','dup','dup_risk','void_left','no_record')),
  why       text,
  ec_amount numeric,
  ec_qty    numeric,
  ec_state  text,
  at        timestamptz not null default now()
);
create index if not exists slip_check_queue_at on ec.slip_check (queue_id, at desc);
create index if not exists slip_check_key on ec.slip_check (slip_key);
create index if not exists slip_check_run_idx on ec.slip_check (run_id);
alter table ec.slip_check_run enable row level security;
alter table ec.slip_check enable row level security;
comment on table ec.slip_check_run is '이카운트 주문서 체크 실행 한 번 (확장 tools/ecount-ext · mvp_376)';
comment on table ec.slip_check is '이카운트 주문서조회 대조 결과 줄 (직접 입력=주문No. 없는 줄은 run.counts 에 개수만)';

create or replace function public.fn_store_ec_queue(p_code text, p_from date, p_to date)
returns jsonb language plpgsql volatile security definer
set search_path to 'pg_catalog','public' as $$
declare v_me text := core.f_staff(p_code);
begin
  if not core.f_has_perm(v_me, 'order') then raise exception '주문서 권한이 없습니다 — 관리자에게 요청하세요' using errcode='42501'; end if;
  if p_from is null or p_to is null or p_to < p_from then raise exception '기간을 확인하세요'; end if;
  if p_to - p_from > 370 then raise exception '기간은 1년 안으로 고르세요'; end if;
  return jsonb_build_object('me', v_me, 'perms', to_jsonb(core.f_staff_perms(v_me)),
    'rows', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', q.id, 'io_date', q.io_date, 'order_no', q.order_no, 'channel', q.channel,
        'status', q.status, 'slip', q.ec_slip_no, 'batch', q.batch_id,
        'qty', (select coalesce(sum(l.qty),0) from ec.order_queue_line l where l.queue_id = q.id),
        'amount', (select coalesce(sum(l.qty * coalesce(l.unit_price,0)),0) from ec.order_queue_line l where l.queue_id = q.id),
        'check', (select jsonb_build_object('state', c.state, 'at', c.at, 'why', c.why)
                    from ec.slip_check c where c.queue_id = q.id order by c.at desc limit 1)
      ) order by q.io_date, q.id)
      from ec.order_queue q where q.io_date between p_from and p_to), '[]'::jsonb),
    'last_run', (select jsonb_build_object('at', r.at, 'by', r.by_staff, 'from', r.d_from, 'to', r.d_to, 'counts', r.counts)
                   from ec.slip_check_run r order by r.at desc limit 1));
end $$;

create or replace function public.fn_store_ec_check_save(p_code text, p_data jsonb)
returns jsonb language plpgsql volatile security definer
set search_path to 'pg_catalog','public' as $$
declare v_me text := core.f_staff(p_code); v_run bigint; v_n int; v_items jsonb := coalesce(p_data->'items','[]'::jsonb);
begin
  if not core.f_has_perm(v_me, 'order') then raise exception '주문서 권한이 없습니다 — 관리자에게 요청하세요' using errcode='42501'; end if;
  if jsonb_typeof(v_items) <> 'array' then raise exception 'items 가 목록이 아닙니다'; end if;
  if jsonb_array_length(v_items) > 5000 then raise exception '한 번에 5,000줄까지 저장합니다 — 기간을 줄이세요'; end if;
  insert into ec.slip_check_run (by_staff, d_from, d_to, ec_rows, pages, ec_span, counts, warn, client)
  values (v_me, nullif(p_data->>'from','')::date, nullif(p_data->>'to','')::date,
          nullif(p_data->>'ec_rows','')::int, nullif(p_data->>'pages','')::int,
          p_data->'span', p_data->'counts', p_data->'warn', left(p_data->>'client', 40))
  returning id into v_run;
  insert into ec.slip_check (run_id, queue_id, slip_key, order_no, io_date, state, why, ec_amount, ec_qty, ec_state)
  select v_run,
         (select q.id from ec.order_queue q where q.id = nullif(i->>'queue_id','')::bigint),
         left(nullif(i->>'slip_key',''), 30), left(nullif(i->>'order_no',''), 60),
         case when i->>'io_date' ~ '^\d{4}-\d{2}-\d{2}$' then (i->>'io_date')::date end,
         i->>'state', left(nullif(i->>'why',''), 500),
         case when i->>'ec_amount' ~ '^-?[0-9.]+$' then (i->>'ec_amount')::numeric end,
         case when i->>'ec_qty' ~ '^-?[0-9.]+$' then (i->>'ec_qty')::numeric end,
         left(nullif(i->>'ec_state',''), 30)
    from jsonb_array_elements(v_items) i
   where i->>'state' in ('ok','missing','diff','dup','dup_risk','void_left','no_record');
  get diagnostics v_n = row_count;
  return jsonb_build_object('ok', true, 'run', v_run, 'saved', v_n, 'by', v_me);
end $$;

revoke all on function public.fn_store_ec_queue(text, date, date) from public;
revoke all on function public.fn_store_ec_check_save(text, jsonb) from public;
grant execute on function public.fn_store_ec_queue(text, date, date) to anon, authenticated;
grant execute on function public.fn_store_ec_check_save(text, jsonb) to anon, authenticated;
