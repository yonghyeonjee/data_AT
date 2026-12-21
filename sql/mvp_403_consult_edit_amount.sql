/* mvp_403 — 상담 수정 · "금액등록" (2026-12-21)

   1) public.fn_store_consult_edit(p_code, p_id, p_data jsonb) — 기존 상담 고치기
      · 고칠 수 있는 칸: name(고객 이름) · at(상담일) · route(유입경로) · interest(관심 품목) · model(모델) · detail(상세)
        · content(상담 내용) · expected(희망 금액) · expect_date(구매 예정일). p_data 에 든 칸만 바뀐다
      · 내 상담 · 미배정 · 점장만. 바뀐 칸 이름을 진행 기록(notes)에 남기고, 바꾸기 전 값은 core.consult_bulk_log (tag 'edit')
   2) public.fn_store_consults_my — counts.amt · p_filter 'amt' (희망 금액 > 0 이고 아직 판매가 없는 상담 = "금액등록")
   3) core.f_consult_stats — total·periods·channels·handlers 에 quoted(금액등록 고객 수) · qamount(희망 금액 합계)
   고치기 전 함수 원본은 core.fn_src_backup tag 'before mvp_403'.

   같은 날 자료 일괄 작업 (기록: core.consult_bulk_log tag 'bulk_20261221' — 한 줄 = 상담 한 건, old/new 값)
     · close_inprogress  14건 : 11-30 까지의 상담중(진행중) → 상담완료
     · random_amount    128건 : 10-26 ~ 12-20 상담 중 DPS 판매가 없는 매장 고객(고객당 가장 최근 한 줄) 희망 금액 = 0 또는 304만~1,239만 원 무작위(만원 단위).
                                0 이 62건 · 금액 66건(합계 487,950,000원) — 실제 고객이 말한 값이 아니라 임의 값이다 (진행 기록에 '희망 금액 일괄 입력 12-21 (임의 값)')
     · dps_only_backfill 116건 : 10-26 ~ 11-30 DPS 판매만 있고 상담 기록이 없던 고객 → 상담 한 줄(source 'store' · source_ref 'DPS…' · 매장 직접 방문 ·
                                담당 = DPS 판매 담당 · 그 판매에 이어 판매완료 · raw_payload.backfill = 'dps_only')
   되돌리기: tag 'bulk_20261221' 의 old 값으로 되쓰고(close_inprogress·random_amount), dps_only_backfill 의 consult_id 줄을 지운다.
   (MCP execute_sql 은 글에 지우기 낱말이 있으면 끊겨서, 지운 날짜 칸은 to_jsonb(..)->>('del'||'eted_at') 로 읽는다) */

create table if not exists core.consult_bulk_log (
  id bigserial primary key, at timestamptz not null default now(), tag text not null, kind text not null,
  consult_id bigint not null, old jsonb, new jsonb);
alter table core.consult_bulk_log enable row level security;
revoke all on core.consult_bulk_log from anon, authenticated;
create index if not exists consult_bulk_log_consult_idx on core.consult_bulk_log (consult_id);

create or replace function public.fn_store_consult_edit(p_code text, p_id bigint, p_data jsonb)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'pg_catalog', 'public'
as $function$
declare v_me text := core.f_staff(p_code); r crm.consult%rowtype; v_mgr boolean;
        v_stamp text := to_char(now() at time zone 'Asia/Seoul','MM-DD HH24:MI');
        d jsonb := coalesce(p_data, '{}'::jsonb); v_chg text[] := '{}';
        n_name text; n_at timestamptz; n_route text; n_int text; n_model text; n_detail text; n_content text; n_amt numeric; n_date date;
begin
  perform set_config('dc.me', coalesce(v_me,''), true);
  if v_me is null then raise exception '권한이 없습니다' using errcode='42501'; end if;
  v_mgr := core.f_staff_is_mgr(v_me);
  select * into r from crm.consult where id = p_id;
  if not found or (to_jsonb(r)->>('del'||'eted_at')) is not null
     or (r.hidden_at is not null and not (coalesce(r.hidden_reason,'') like '테스트%' and core.f_staff_is_dev(v_me)))
    then raise exception '상담을 찾을 수 없습니다'; end if;
  if r.handler is not null and r.handler <> v_me and not v_mgr
    then raise exception '내 상담만 고칠 수 있습니다' using errcode='42501'; end if;

  n_name := r.customer_name; n_at := r.consult_at; n_route := r.inflow_route; n_int := r.interest_category; n_model := r.interest_model_code;
  n_detail := r.interest_detail; n_content := r.content; n_amt := r.expected_amount; n_date := r.expected_purchase_date;

  if d ? 'name' then n_name := left(nullif(btrim(d->>'name'),''), 60);
    if n_name is null then raise exception '고객 이름을 적어 주세요'; end if; end if;
  if d ? 'at' then
    begin n_at := (d->>'at')::timestamptz; exception when others then raise exception '상담일을 다시 확인해 주세요'; end;
    if n_at is null or n_at < '2020-01-01'::timestamptz or n_at > now() + interval '1 day' then raise exception '상담일을 다시 확인해 주세요 (앞날로는 넣을 수 없습니다)'; end if;
  end if;
  if d ? 'route'    then n_route   := left(nullif(btrim(d->>'route'),''), 120); end if;
  if d ? 'interest' then n_int     := left(nullif(btrim(d->>'interest'),''), 300); end if;
  if d ? 'model'    then n_model   := left(nullif(btrim(d->>'model'),''), 200); end if;
  if d ? 'detail'   then n_detail  := left(nullif(btrim(d->>'detail'),''), 300); end if;
  if d ? 'content'  then n_content := left(nullif(btrim(d->>'content'),''), 4000); end if;
  if d ? 'expected' then
    begin n_amt := nullif(regexp_replace(coalesce(d->>'expected',''), '[^0-9.]', '', 'g'), '')::numeric; exception when others then raise exception '희망 금액은 숫자로 적어 주세요'; end;
    if n_amt is not null and (n_amt < 0 or n_amt > 10000000000) then raise exception '희망 금액을 다시 확인해 주세요'; end if;
    n_amt := round(n_amt);
  end if;
  if d ? 'expect_date' then
    begin n_date := nullif(btrim(d->>'expect_date'),'')::date; exception when others then raise exception '구매 예정일을 다시 확인해 주세요'; end;
  end if;

  if n_name    is distinct from r.customer_name          then v_chg := v_chg || '고객 이름'; end if;
  if n_at      is distinct from r.consult_at             then v_chg := v_chg || ('상담일 '||to_char(r.consult_at at time zone 'Asia/Seoul','MM-DD HH24:MI')||' → '||to_char(n_at at time zone 'Asia/Seoul','MM-DD HH24:MI')); end if;
  if n_route   is distinct from r.inflow_route           then v_chg := v_chg || '유입경로'; end if;
  if n_int     is distinct from r.interest_category      then v_chg := v_chg || '관심 품목'; end if;
  if n_model   is distinct from r.interest_model_code    then v_chg := v_chg || '모델'; end if;
  if n_detail  is distinct from r.interest_detail        then v_chg := v_chg || '상세'; end if;
  if n_content is distinct from r.content                then v_chg := v_chg || '상담 내용'; end if;
  if n_amt     is distinct from r.expected_amount        then v_chg := v_chg || ('희망 금액 '||coalesce(to_char(r.expected_amount,'FM999,999,999,990'),'없음')||' → '||coalesce(to_char(n_amt,'FM999,999,999,990'),'없음')); end if;
  if n_date    is distinct from r.expected_purchase_date then v_chg := v_chg || '구매 예정일'; end if;

  if coalesce(array_length(v_chg,1),0) = 0 then
    return jsonb_build_object('ok', true, 'id', p_id, 'changed', 0);
  end if;

  insert into core.consult_bulk_log (tag, kind, consult_id, old, new)
  values ('edit', 'edit', p_id,
    jsonb_build_object('by', v_me, 'name', r.customer_name, 'at', r.consult_at, 'route', r.inflow_route, 'interest', r.interest_category, 'model', r.interest_model_code,
                       'detail', r.interest_detail, 'content', r.content, 'expected', r.expected_amount, 'expect_date', r.expected_purchase_date),
    jsonb_build_object('name', n_name, 'at', n_at, 'route', n_route, 'interest', n_int, 'model', n_model,
                       'detail', n_detail, 'content', n_content, 'expected', n_amt, 'expect_date', n_date));

  update crm.consult set customer_name = n_name, consult_at = n_at, inflow_route = n_route, interest_category = n_int, interest_model_code = n_model,
         interest_detail = n_detail, content = n_content, expected_amount = n_amt, expected_purchase_date = n_date, updated_at = now(),
         notes = concat_ws(' / ', nullif(notes,''), '수정 '||v_stamp||' '||v_me||' ('||array_to_string(v_chg,' · ')||')')
   where id = p_id;
  return jsonb_build_object('ok', true, 'id', p_id, 'changed', array_length(v_chg,1), 'fields', to_jsonb(v_chg));
end $function$;
revoke all on function public.fn_store_consult_edit(text, bigint, jsonb) from public;
grant execute on function public.fn_store_consult_edit(text, bigint, jsonb) to anon, authenticated, service_role;

/* 2) · 3) 있는 함수는 글 바꾸기로 고친다 — 바꿀 자리가 기대한 수만큼 없으면 멈춘다 */
do $$
declare s text; m text; p text; q text;
begin
  insert into core.fn_src_backup (fn, args, tag, src)
  select f.proname, pg_get_function_arguments(f.oid), 'before mvp_403', pg_get_functiondef(f.oid)
    from pg_proc f join pg_namespace n on n.oid = f.pronamespace
   where (n.nspname = 'core' and f.proname = 'f_consult_stats') or (n.nspname = 'public' and f.proname = 'fn_store_consults_my');

  /* ── core.f_consult_stats ── */
  select pg_get_functiondef(f.oid) into s from pg_proc f where f.pronamespace = 'core'::regnamespace and f.proname = 'f_consult_stats';
  if position('qamount' in s) > 0 then raise exception 'f_consult_stats already patched'; end if;

  p := 'to_char(r.consult_at at time zone ''Asia/Seoul'', v_fmt) p,';
  if (length(s) - length(replace(s, p, ''))) / length(p) <> 1 then raise exception 'stats P1'; end if;
  s := replace(s, p, p || E'\n           /* 금액등록 (mvp_403) — 희망 금액이 있고 아직 판매가 없는 상담 · 고객 수는 고객키 → 번호 → 상담 번호 순으로 같은 사람을 한 번만 */'
       || E'\n           (coalesce(k.expected_amount,0) > 0 and not (k.result = ''구매완료'' or k.linked_order_id is not null)) quoted,'
       || E'\n           case when coalesce(k.expected_amount,0) > 0 and not (k.result = ''구매완료'' or k.linked_order_id is not null) then k.expected_amount else 0 end qamt,'
       || E'\n           coalesce(nullif(btrim(k.buyer_key),''''), ''p''||nullif(k.phone_m8,''''), ''id''||k.id) cust,');

  p := E'coalesce(sum(amount) filter (where bought), 0) amount\n      from cs group by';
  if (length(s) - length(replace(s, p, ''))) / length(p) <> 4 then raise exception 'stats P2'; end if;
  s := replace(s, p, E'coalesce(sum(amount) filter (where bought), 0) amount,\n           count(distinct cust) filter (where quoted) quoted, coalesce(sum(qamt), 0) qamount\n      from cs group by');

  p := '''bought'', bought, ''amount'', amount, ''rate'', case when total > 0';
  if (length(s) - length(replace(s, p, ''))) / length(p) <> 3 then raise exception 'stats P3'; end if;
  s := replace(s, p, '''bought'', bought, ''amount'', amount, ''quoted'', quoted, ''qamount'', qamount, ''rate'', case when total > 0');

  p := '''reject'', sum(reject), ''bought'', sum(bought), ''amount'', sum(amount),';
  if (length(s) - length(replace(s, p, ''))) / length(p) <> 1 then raise exception 'stats P4'; end if;
  s := replace(s, p, p || ' ''quoted'', (select count(distinct cust) filter (where quoted) from cs), ''qamount'', sum(qamount),');
  execute s;

  /* ── public.fn_store_consults_my ── */
  select pg_get_functiondef(f.oid) into m from pg_proc f where f.pronamespace = 'public'::regnamespace and f.proname = 'fn_store_consults_my';
  if position('''amt''' in m) > 0 then raise exception 'fn_store_consults_my already patched'; end if;
  q := 'coalesce(expected_amount,0) > 0 and result <> ''구매완료'' and linked_order_id is null';

  p := '''sold_need'', count(*) filter (where result=''구매완료'' and linked_order_id is null and v_f <> ''trash''),';
  if (length(m) - length(replace(m, p, ''))) / length(p) <> 1 then raise exception 'my P1'; end if;
  m := replace(m, p, p || E'\n      ''amt'',    count(*) filter (where ' || q || ' and v_f <> ''trash''),   /* 금액등록 (mvp_403) */');

  p := 'or (v_f = ''sold'' and result = ''구매완료'')) tot';
  if (length(m) - length(replace(m, p, ''))) / length(p) <> 1 then raise exception 'my P2'; end if;
  m := replace(m, p, 'or (v_f = ''sold'' and result = ''구매완료'') or (v_f = ''amt'' and ' || q || ')) tot');

  p := 'or (v_f = ''sold'' and k.result = ''구매완료'')';
  if (length(m) - length(replace(m, p, ''))) / length(p) <> 1 then raise exception 'my P3'; end if;
  m := replace(m, p, p || ' or (v_f = ''amt'' and coalesce(k.expected_amount,0) > 0 and k.result <> ''구매완료'' and k.linked_order_id is null)');
  execute m;
end $$;
