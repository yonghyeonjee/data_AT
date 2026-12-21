-- mvp_411 (2026-12-21) 이카운트 주문서 발행 기록
-- 사용자: "지금 올린게 2026/12/08-81 로 일자-no잖아 · 이 기록을 datacenter에도 발행후에 발행기록으로 남겨줘야해"
-- 전표 한 장 = 한 줄 (ec.slip_issue). 보내기(core.f_order_send)가 성공하면 그 자리에서 남긴다.
-- 이카운트 일자-No. = '2026/12/08 -81' (이카운트 화면 모양). 상태는 읽을 때 정한다: 든 주문서가 전부 취소면 '삭제됨'.
-- 기록이 실패해도 보내기는 되돌리지 않는다 (이카운트로 나간 전표는 돌아오지 않으므로).

create table if not exists ec.slip_issue (
  id         bigserial primary key,
  slip_no    text not null unique,          -- 20261208-81 (이카운트 API SlipNo)
  ec_no      text not null,                 -- 2026/12/08 -81 (이카운트 일자-No.)
  io_date    date,                          -- 전표 일자 = 수집일
  cust_code  text,
  n_orders   int not null default 0,
  n_lines    int not null default 0,
  supply     numeric not null default 0,
  vat        numeric not null default 0,
  total      numeric not null default 0,    -- VAT 포함
  queue_ids  bigint[] not null default '{}',
  issued_by  text,
  issued_at  timestamptz not null default now(),
  note       text
);
alter table ec.slip_issue enable row level security;

create or replace function core.f_ec_no(p_slip text) returns text
language sql immutable set search_path to 'pg_catalog','public' as $$
  select case when p_slip ~ '^\d{8}-\d+$'
              then substr(p_slip,1,4)||'/'||substr(p_slip,5,2)||'/'||substr(p_slip,7,2)||' -'||split_part(p_slip,'-',2)
              else p_slip end
$$;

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
end $$;
revoke all on function core.f_slip_issue_log(text, bigint[], text, timestamptz, text) from public, anon, authenticated;

-- 보내기 성공 바로 뒤에 기록 (기록 오류는 삼킨다)
do $outer$
declare v_def text; v_oid oid; n int;
  a text := $a$n_ok := n_ok + g.n; n_slip := n_slip + 1;$a$;
  b text := $a$n_ok := n_ok + g.n; n_slip := n_slip + 1;
      begin perform core.f_slip_issue_log(v_slip, g.ids, p_by); exception when others then null; end;   /* mvp_411 발행 기록 */$a$;
begin
  select p.oid into v_oid from pg_proc p join pg_namespace s on s.oid = p.pronamespace where s.nspname = 'core' and p.proname = 'f_order_send';
  v_def := pg_get_functiondef(v_oid);
  insert into core.fn_src_backup (fn, args, tag, src) values ('core.f_order_send', pg_get_function_arguments(v_oid), 'before mvp_411', v_def);
  n := (length(v_def) - length(replace(v_def, a, ''))) / length(a);
  if n <> 1 then raise exception 'f_order_send 지점 %개', n; end if;
  execute replace(v_def, a, b);
end $outer$;

-- 담당자 화면이 읽는 발행 기록
create or replace function public.fn_store_ec_issues(p_code text, p_days int default 60)
returns jsonb language plpgsql volatile security definer set search_path to 'pg_catalog','public' as $$
declare v_me text := core.f_staff(p_code); v_rows jsonb;
begin
  if not core.f_has_perm(v_me, 'order') then raise exception '주문서 권한이 없습니다' using errcode='42501'; end if;
  select coalesce(jsonb_agg(jsonb_build_object(
           'slip', i.slip_no, 'ec_no', i.ec_no, 'io_date', i.io_date, 'orders', i.n_orders, 'lines', i.n_lines,
           'supply', i.supply, 'vat', i.vat, 'total', i.total, 'by', i.issued_by, 'note', i.note,
           'at', to_char(i.issued_at at time zone 'Asia/Seoul','YYYY-MM-DD HH24:MI'),
           'live', st.live, 'state', case when st.live = 0 then '삭제됨' when st.live < i.n_orders then '일부 취소' else '발행' end
         ) order by i.issued_at desc), '[]'::jsonb)
    into v_rows
    from ec.slip_issue i
    cross join lateral (select count(*) filter (where q.status <> 'void') live from ec.order_queue q where q.id = any(i.queue_ids)) st
   where i.issued_at >= now() - make_interval(days => greatest(1, least(coalesce(p_days,60), 400)));
  return jsonb_build_object('ok', true, 'rows', v_rows);
end $$;
revoke all on function public.fn_store_ec_issues(text, int) from public;
grant execute on function public.fn_store_ec_issues(text, int) to anon, authenticated;

-- 이미 보낸 전표 채우기 (데이터센터가 보낸 것만 · 직원이 직접 올린 manual 은 발행 기록이 아님)
do $bf$
declare r record;
begin
  for r in select q.ec_slip_no s, array_agg(q.id order by q.id) ids, min(q.sent_at) at, min(q.created_by) who
             from ec.order_queue q
            where q.ec_slip_no ~ '^\d{8}-\d+$' and q.origin <> 'manual' and q.sent_at is not null
            group by q.ec_slip_no loop
    perform core.f_slip_issue_log(r.s, r.ids, r.who, r.at, '지난 전송에서 채움');
  end loop;
end $bf$;
