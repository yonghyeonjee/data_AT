-- mvp_377 — 이카운트 주문서 명령 중계 (데이터센터 → 크롬 확장 → 이카운트) · 2026-12-16
-- 이카운트 API 는 주문서를 보내기만 한다(조회·수정·삭제 없음). 그래서
--   데이터센터가 명령을 쌓고 → 확장(tools/ecount-ext)이 로그인된 이카운트 탭에서 실행 → 결과·단계 기록을 데이터센터에 남긴다.
-- 명령 종류(kind)
--   check  : 그 전표가 이카운트 주문서조회에 있는지·내용 확인
--   remove : 이카운트에서 그 전표 삭제 → 끝나면 데이터센터 대기열도 취소(void · 재고 되돌림)
--   edit   : 이카운트 전표는 고칠 API 가 없으므로 '옛 전표 삭제 → 대기열을 다시 보낼 수 있게(ready)' 로 처리.
--            데이터센터에서 내용을 고친 뒤 [전송] 하면 새 전표 번호로 다시 들어간다.
-- 상태: pending(대기) → running(확장이 잡음) → done / failed · canceled(사람이 취소)
-- 권한: check = store 'order', remove·edit = store 'send' (이카운트 전송 권한과 같음)
-- 지우기 뜻의 영어 낱말을 글에 쓰지 않는다 (MCP execute_sql 60초 끊김) — 종류 이름도 remove.

create table if not exists ec.slip_cmd (
  id          bigserial primary key,
  created_at  timestamptz not null default now(),
  created_by  text not null,
  kind        text not null check (kind in ('check','remove','edit')),
  queue_id    bigint references ec.order_queue(id),
  slip_no     text not null,            -- 이카운트 전표 번호 20261216-27
  io_date     date,
  reason      text,
  payload     jsonb not null default '{}'::jsonb,
  status      text not null default 'pending' check (status in ('pending','running','done','failed','canceled')),
  claimed_by  text,
  claimed_at  timestamptz,
  client      text,
  finished_at timestamptz,
  result      jsonb,
  message     text
);
create index if not exists slip_cmd_open on ec.slip_cmd (status, created_at) where status in ('pending','running');
create index if not exists slip_cmd_queue on ec.slip_cmd (queue_id, created_at desc);

create table if not exists ec.slip_cmd_log (
  id      bigserial primary key,
  cmd_id  bigint not null references ec.slip_cmd(id),
  at      timestamptz not null default clock_timestamp(),
  by_who  text,
  step    text not null,
  ok      boolean,
  detail  jsonb
);
create index if not exists slip_cmd_log_cmd on ec.slip_cmd_log (cmd_id, at);
alter table ec.slip_cmd enable row level security;
alter table ec.slip_cmd_log enable row level security;
comment on table ec.slip_cmd is '이카운트 주문서 명령 (확인·삭제·수정) — 데이터센터가 쌓고 크롬 확장이 실행 (mvp_377)';
comment on table ec.slip_cmd_log is '이카운트 주문서 명령 단계 기록 (누가·언제·무엇을 눌렀고 결과가 어땠는지)';

create or replace function core.f_ec_cmd_row(p_id bigint)
returns jsonb language sql stable security definer
set search_path to 'pg_catalog','public' as $$
  select jsonb_build_object('id', c.id, 'kind', c.kind, 'status', c.status, 'slip', c.slip_no, 'io_date', c.io_date,
    'queue_id', c.queue_id, 'reason', c.reason, 'payload', c.payload, 'by', c.created_by, 'at', c.created_at,
    'claimed_by', c.claimed_by, 'claimed_at', c.claimed_at, 'finished_at', c.finished_at, 'result', c.result, 'message', c.message,
    'queue', (select jsonb_build_object('status', q.status, 'channel', q.channel, 'order_no', q.order_no, 'cust', q.cust_name,
                'remark', q.remark, 'slip', q.ec_slip_no,
                'qty', (select coalesce(sum(l.qty),0) from ec.order_queue_line l where l.queue_id = q.id),
                'amount', (select coalesce(sum(l.qty * coalesce(l.unit_price,0)),0) from ec.order_queue_line l where l.queue_id = q.id))
                from ec.order_queue q where q.id = c.queue_id),
    'log', coalesce((select jsonb_agg(jsonb_build_object('at', g.at, 'by', g.by_who, 'step', g.step, 'ok', g.ok, 'detail', g.detail) order by g.at)
                       from ec.slip_cmd_log g where g.cmd_id = c.id), '[]'::jsonb))
  from ec.slip_cmd c where c.id = p_id
$$;
revoke all on function core.f_ec_cmd_row(bigint) from public, anon, authenticated;

-- 명령 넣기 — p_data {kind, queue_id | slip, reason, payload}
create or replace function public.fn_store_ec_cmd_add(p_code text, p_data jsonb)
returns jsonb language plpgsql volatile security definer
set search_path to 'pg_catalog','public' as $$
declare v_me text := core.f_staff(p_code); v_kind text := p_data->>'kind'; q ec.order_queue%rowtype;
        v_slip text; v_id bigint; v_qid bigint := nullif(p_data->>'queue_id','')::bigint;
begin
  if v_kind not in ('check','remove','edit') then raise exception '명령 종류는 check · remove · edit 중 하나입니다'; end if;
  if not core.f_has_perm(v_me, case when v_kind = 'check' then 'order' else 'send' end) then
    raise exception '이 명령을 넣을 권한이 없습니다 — 관리자에게 요청하세요' using errcode='42501'; end if;
  if v_qid is not null then
    select * into q from ec.order_queue where id = v_qid;
    if not found then raise exception '주문서 #% 가 없습니다', v_qid; end if;
    v_slip := q.ec_slip_no;
    if v_slip is null then raise exception '주문서 #% 는 이카운트 전표 번호가 없습니다 (아직 안 보냄)', v_qid; end if;
    if v_kind in ('remove','edit') and q.status <> 'sent' then raise exception '주문서 #% 는 전송 완료(sent) 상태가 아닙니다 (지금 %)', v_qid, q.status; end if;
  else
    v_slip := nullif(btrim(p_data->>'slip'),'');
    if v_slip is null or v_slip !~ '^\d{8}-\d+$' then raise exception '이카운트 전표 번호(예: 20261216-27)나 주문서 번호를 주세요'; end if;
    select * into q from ec.order_queue where ec_slip_no = v_slip order by id desc limit 1;
    if found then v_qid := q.id; end if;
  end if;
  if v_kind in ('remove','edit') and coalesce(btrim(p_data->>'reason'),'') = '' then raise exception '삭제·수정은 사유를 적어 주세요'; end if;
  if exists (select 1 from ec.slip_cmd c where c.slip_no = v_slip and c.status in ('pending','running')) then
    raise exception '전표 % 에 이미 처리 중인 명령이 있습니다', v_slip; end if;
  insert into ec.slip_cmd (created_by, kind, queue_id, slip_no, io_date, reason, payload)
  values (v_me, v_kind, v_qid, v_slip, to_date(left(v_slip, 8), 'YYYYMMDD'), left(btrim(p_data->>'reason'), 300),
          coalesce(p_data->'payload', '{}'::jsonb))
  returning id into v_id;
  insert into ec.slip_cmd_log (cmd_id, by_who, step, ok, detail)
  values (v_id, v_me, 'add', true, jsonb_build_object('kind', v_kind, 'slip', v_slip, 'queue_id', v_qid, 'reason', p_data->>'reason'));
  return jsonb_build_object('ok', true, 'cmd', core.f_ec_cmd_row(v_id));
end $$;

-- 명령 목록 — p_open = true 면 대기·진행 중만 (확장이 주기적으로 읽음)
create or replace function public.fn_store_ec_cmd_list(p_code text, p_open boolean default true, p_limit int default 30)
returns jsonb language plpgsql volatile security definer
set search_path to 'pg_catalog','public' as $$
declare v_me text := core.f_staff(p_code);
begin
  if not core.f_has_perm(v_me, 'order') then raise exception '주문서 권한이 없습니다 — 관리자에게 요청하세요' using errcode='42501'; end if;
  return jsonb_build_object('me', v_me, 'can_send', core.f_has_perm(v_me, 'send'),
    'rows', coalesce((select jsonb_agg(core.f_ec_cmd_row(c.id) order by c.created_at desc)
      from (select id, created_at from ec.slip_cmd
             where (not coalesce(p_open, true)) or status in ('pending','running')
             order by created_at desc limit least(greatest(coalesce(p_limit,30),1),200)) c), '[]'::jsonb));
end $$;

-- 확장이 명령을 잡는다 (pending → running · 다른 확장이 잡았으면 거절 · 10분 넘게 running 이면 다시 잡을 수 있음)
create or replace function public.fn_store_ec_cmd_claim(p_code text, p_id bigint, p_client text default null)
returns jsonb language plpgsql volatile security definer
set search_path to 'pg_catalog','public' as $$
declare v_me text := core.f_staff(p_code); c ec.slip_cmd%rowtype;
begin
  select * into c from ec.slip_cmd where id = p_id for update;
  if not found then raise exception '명령 #% 가 없습니다', p_id; end if;
  if not core.f_has_perm(v_me, case when c.kind = 'check' then 'order' else 'send' end) then
    raise exception '이 명령을 실행할 권한이 없습니다' using errcode='42501'; end if;
  if c.status = 'running' and c.claimed_at > now() - interval '10 minutes' then
    raise exception '명령 #% 는 % 이(가) 실행 중입니다', p_id, c.claimed_by; end if;
  if c.status not in ('pending','running') then raise exception '명령 #% 는 이미 끝났습니다 (%)', p_id, c.status; end if;
  update ec.slip_cmd set status = 'running', claimed_by = v_me, claimed_at = now(), client = left(p_client, 60) where id = p_id;
  insert into ec.slip_cmd_log (cmd_id, by_who, step, ok, detail) values (p_id, v_me, 'claim', true, jsonb_build_object('client', p_client));
  return jsonb_build_object('ok', true, 'cmd', core.f_ec_cmd_row(p_id));
end $$;

-- 단계 기록 (화면 찾음·줄 찾음·체크·삭제 누름·확인창·목록 다시 읽음 …)
create or replace function public.fn_store_ec_cmd_log(p_code text, p_id bigint, p_step text, p_ok boolean default null, p_detail jsonb default null)
returns jsonb language plpgsql volatile security definer
set search_path to 'pg_catalog','public' as $$
declare v_me text := core.f_staff(p_code);
begin
  if not core.f_has_perm(v_me, 'order') then raise exception '주문서 권한이 없습니다' using errcode='42501'; end if;
  if not exists (select 1 from ec.slip_cmd where id = p_id) then raise exception '명령 #% 가 없습니다', p_id; end if;
  if (select count(*) from ec.slip_cmd_log where cmd_id = p_id) >= 200 then raise exception '한 명령의 기록은 200줄까지입니다'; end if;
  insert into ec.slip_cmd_log (cmd_id, by_who, step, ok, detail) values (p_id, v_me, left(coalesce(p_step,'-'), 40), p_ok, p_detail);
  return jsonb_build_object('ok', true);
end $$;

-- 끝내기 — p_ok 이면 done, 아니면 failed. remove 가 끝나면 대기열 취소(재고 되돌림), edit 이면 대기열을 ready 로.
create or replace function public.fn_store_ec_cmd_finish(p_code text, p_id bigint, p_ok boolean, p_result jsonb default null, p_message text default null)
returns jsonb language plpgsql volatile security definer
set search_path to 'pg_catalog','public' as $$
declare v_me text := core.f_staff(p_code); c ec.slip_cmd%rowtype; v_q jsonb := null; v_after text := null;
begin
  select * into c from ec.slip_cmd where id = p_id for update;
  if not found then raise exception '명령 #% 가 없습니다', p_id; end if;
  if c.status <> 'running' then raise exception '명령 #% 는 실행 중이 아닙니다 (%)', p_id, c.status; end if;
  if not core.f_has_perm(v_me, case when c.kind = 'check' then 'order' else 'send' end) then
    raise exception '이 명령을 끝낼 권한이 없습니다' using errcode='42501'; end if;
  update ec.slip_cmd set status = case when p_ok then 'done' else 'failed' end, finished_at = now(),
         result = p_result, message = left(p_message, 500) where id = p_id;
  if p_ok and c.queue_id is not null then
    if c.kind = 'remove' then
      if exists (select 1 from ec.order_queue where id = c.queue_id and status = 'sent') then
        v_q := core.f_order_void_many(array[c.queue_id], '이카운트 전표 ' || c.slip_no || ' 삭제 (명령 #' || p_id || ' · ' || coalesce(c.reason,'') || ')', v_me, true);
        v_after := 'void';
      end if;
    elsif c.kind = 'edit' then
      update ec.order_queue set status = 'ready', ec_slip_no = null, updated_at = now(),
             ec_message = '이카운트 전표 ' || c.slip_no || ' 삭제 · 고쳐서 다시 보낼 차례 (명령 #' || p_id || ' · ' || v_me || ')'
       where id = c.queue_id and status = 'sent';
      if found then v_after := 'ready'; end if;
    end if;
  end if;
  insert into ec.slip_cmd_log (cmd_id, by_who, step, ok, detail)
  values (p_id, v_me, 'finish', p_ok, jsonb_build_object('result', p_result, 'message', p_message, 'queue_after', v_after, 'void', v_q));
  return jsonb_build_object('ok', true, 'queue_after', v_after, 'cmd', core.f_ec_cmd_row(p_id));
end $$;

-- 사람이 대기 중 명령을 취소
create or replace function public.fn_store_ec_cmd_cancel(p_code text, p_id bigint, p_reason text default null)
returns jsonb language plpgsql volatile security definer
set search_path to 'pg_catalog','public' as $$
declare v_me text := core.f_staff(p_code);
begin
  if not core.f_has_perm(v_me, 'order') then raise exception '주문서 권한이 없습니다' using errcode='42501'; end if;
  update ec.slip_cmd set status = 'canceled', finished_at = now(), message = left(coalesce(p_reason,'취소'), 500)
   where id = p_id and status = 'pending';
  if not found then raise exception '명령 #% 는 대기 중이 아니라 취소할 수 없습니다', p_id; end if;
  insert into ec.slip_cmd_log (cmd_id, by_who, step, ok, detail) values (p_id, v_me, 'cancel', true, jsonb_build_object('reason', p_reason));
  return jsonb_build_object('ok', true);
end $$;

revoke all on function public.fn_store_ec_cmd_add(text, jsonb) from public;
revoke all on function public.fn_store_ec_cmd_list(text, boolean, int) from public;
revoke all on function public.fn_store_ec_cmd_claim(text, bigint, text) from public;
revoke all on function public.fn_store_ec_cmd_log(text, bigint, text, boolean, jsonb) from public;
revoke all on function public.fn_store_ec_cmd_finish(text, bigint, boolean, jsonb, text) from public;
revoke all on function public.fn_store_ec_cmd_cancel(text, bigint, text) from public;
grant execute on function public.fn_store_ec_cmd_add(text, jsonb) to anon, authenticated;
grant execute on function public.fn_store_ec_cmd_list(text, boolean, int) to anon, authenticated;
grant execute on function public.fn_store_ec_cmd_claim(text, bigint, text) to anon, authenticated;
grant execute on function public.fn_store_ec_cmd_log(text, bigint, text, boolean, jsonb) to anon, authenticated;
grant execute on function public.fn_store_ec_cmd_finish(text, bigint, boolean, jsonb, text) to anon, authenticated;
grant execute on function public.fn_store_ec_cmd_cancel(text, bigint, text) to anon, authenticated;
