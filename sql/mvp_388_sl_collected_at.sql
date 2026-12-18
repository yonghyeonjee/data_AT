-- mvp_388 (2026-12-17) 샵링커 수집일 저장 · '주문 수집일' 기준 = 실제 수집일 · 주문서 일자 = 수집일
--
-- 왜: 직원이 이카운트에 넣는 온라인몰 주문서는 샵링커 '수집일' 기준이다(12/8 목록 37줄 7,652,880원으로 확인).
--     데이터센터는 주문일만 저장했고, 발행 화면의 '주문 수집일' 기준은 데이터센터 적재 시각(created_at)을 써서 틀렸다.
-- 무엇:
--   core.orders.collected_at  = 샵링커 등록(수집) 시각. 수집기(tools/shoplinker/collect.mjs)가 order_reg_date 를 보낸다.
--   core.orders.collected_src = 'api'(샵링커 값) | 'est'(추정 · 수집기가 값을 보내기 전 줄)
--   추정 규칙(core.f_sl_collect_est): 샵링커주문번호는 수집 순서대로 커진다 → 번호 순으로 앞 줄들의 주문 시각 최댓값이
--     그 줄 수집 시각의 아래 끝. 샵링커 자동 수집은 22:08~22:11 이 하루의 마지막이고 다음은 00:10~00:19
--     (등록일이 남은 455줄에서 22:12~24:00 등록 0줄) → 22:09 이후면 다음 날 00:15 로 본다.
--   core.f_sl_range  : p_basis='collect' → coalesce(collected_at, order_at)
--   core.f_sl_to_order: 주문서 일자 = 수집일 (스위치 core.app_setting sl_date_basis = 'collect' · 'order' 면 예전처럼 주문일)
-- 되돌리기: update core.app_setting set value='order' where key='sl_date_basis';  (함수 원문은 core.fn_src_backup tag 'before mvp_388')

alter table core.orders add column if not exists collected_at timestamptz;
alter table core.orders add column if not exists collected_src text;
comment on column core.orders.collected_at is '샵링커 등록(수집) 시각 — API order_reg_date · collected_src=est 면 추정 (mvp_388)';

insert into core.app_setting (key, value) values ('sl_date_basis', 'collect') on conflict (key) do nothing;

create or replace function core.f_sl_collect_est(p_from timestamptz default (now() - interval '21 days'))
returns integer language plpgsql volatile security definer set search_path to 'pg_catalog', 'public' as $f$
declare v_n int;
begin
  with b as (
    select o.id, o.created_at,
           max(o.order_at) over w rm,
           max(case when o.collected_src = 'api' then o.collected_at end) over w ra
      from core.orders o
     where o.source = 'shoplinker' and o.source_ref ~ '^[0-9]{6,12}$' and o.order_at >= p_from - interval '3 days'
    window w as (order by o.source_ref::bigint rows between 400 preceding and current row)
  ), e as (
    select b.id,
           least(greatest(case when (b.rm at time zone 'Asia/Seoul')::time >= time '22:09'
                               then (((b.rm at time zone 'Asia/Seoul')::date + 1) + time '00:15') at time zone 'Asia/Seoul'
                               else b.rm end, b.ra), b.created_at) est
      from b
  )
  update core.orders o set collected_at = e.est, collected_src = 'est'
    from e
   where o.id = e.id and o.collected_src is distinct from 'api' and o.order_at >= p_from
     and e.est is not null and o.collected_at is distinct from e.est;
  get diagnostics v_n = row_count;
  return v_n;
end $f$;
revoke all on function core.f_sl_collect_est(timestamptz) from public, anon, authenticated;

do $outer$
declare v_def text; v_src text; v_args text; v_pairs text[]; i int; a text; b text; n int;
begin
  /* ── fn_sl_upsert : 수집일 저장 ── */
  select p.prosrc, pg_get_function_arguments(p.oid), pg_get_functiondef(p.oid) into v_src, v_args, v_def
    from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace where ns.nspname = 'public' and p.proname = 'fn_sl_upsert';
  if position('collected_at' in v_src) = 0 then
    insert into core.fn_src_backup (fn, args, tag, src) values ('public.fn_sl_upsert', v_args, 'before mvp_388', v_src);
    v_pairs := array[
      $a$shipping_fee, recv_name, recv_phone, recv_address)$a$,
      $a$shipping_fee, recv_name, recv_phone, recv_address, collected_at, collected_src)$a$,
      $a$r->>'address')), ''))$a$,
      $a$r->>'address')), ''), (nullif(r->>'collected_at',''))::timestamptz, case when nullif(r->>'collected_at','') is not null then 'api' end)$a$,
      $a$core.orders.recv_address), updated_at = now();$a$,
      $a$core.orders.recv_address),
      collected_at = coalesce(excluded.collected_at, core.orders.collected_at),
      collected_src = case when excluded.collected_at is not null then 'api' else core.orders.collected_src end, updated_at = now();   /* mvp_388 수집일 */$a$,
      $a$return jsonb_build_object('inserted', v_ins, 'updated', v_upd, 'nokey', v_nokey);$a$,
      $a$/* mvp_388 수집기가 수집일을 안 보낸 줄은 추정으로 채운다 (실패해도 적재는 그대로) */
  if exists (select 1 from jsonb_array_elements(p_rows) x where coalesce(x->>'source_ref','') <> '' and nullif(x->>'collected_at','') is null) then
    begin perform core.f_sl_collect_est(now() - interval '10 days'); exception when others then null; end;
  end if;
  return jsonb_build_object('inserted', v_ins, 'updated', v_upd, 'nokey', v_nokey);$a$];
    for i in 1 .. array_length(v_pairs, 1) / 2 loop
      a := v_pairs[i*2-1]; b := v_pairs[i*2];
      n := (length(v_def) - length(replace(v_def, a, ''))) / length(a);
      if n <> 1 then raise exception 'fn_sl_upsert 지점 % 개수 %', i, n; end if;
      v_def := replace(v_def, a, b);
    end loop;
    execute v_def;
  end if;

  /* ── f_sl_range : '주문 수집일' 기준 = 실제 수집일 ── */
  select p.prosrc, pg_get_function_arguments(p.oid), pg_get_functiondef(p.oid) into v_src, v_args, v_def
    from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace where ns.nspname = 'core' and p.proname = 'f_sl_range';
  if position('collected_at' in v_src) = 0 then
    insert into core.fn_src_backup (fn, args, tag, src) values ('core.f_sl_range', v_args, 'before mvp_388', v_src);
    a := $a$when p_basis = 'collect' then o.created_at$a$;
    n := (length(v_def) - length(replace(v_def, a, ''))) / length(a);
    if n <> 2 then raise exception 'f_sl_range 기준 지점 개수 %', n; end if;
    v_def := replace(v_def, a, $a$when p_basis = 'collect' then coalesce(o.collected_at, o.order_at)   /* mvp_388 샵링커 수집일 */$a$);
    a := $a$o.order_at, o.created_at, o.net_amount$a$;
    n := (length(v_def) - length(replace(v_def, a, ''))) / length(a);
    if n <> 1 then raise exception 'f_sl_range 목록 지점 개수 %', n; end if;
    v_def := replace(v_def, a, $a$o.order_at, coalesce(o.collected_at, o.created_at) created_at, o.net_amount$a$);
    execute v_def;
  end if;

  /* ── f_sl_to_order : 주문서 일자 = 수집일 ── */
  select p.prosrc, pg_get_function_arguments(p.oid), pg_get_functiondef(p.oid) into v_src, v_args, v_def
    from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace where ns.nspname = 'core' and p.proname = 'f_sl_to_order';
  if position('v_dbasis' in v_src) = 0 then
    insert into core.fn_src_backup (fn, args, tag, src) values ('core.f_sl_to_order', v_args, 'before mvp_388', v_src);
    v_pairs := array[
      $a$v_remark text; v_kind text;$a$,
      $a$v_remark text; v_kind text; v_dbasis text;$a$,
      $a$v_today    := (now() at time zone 'Asia/Seoul')::date;$a$,
      $a$v_dbasis   := coalesce((select value from core.app_setting where key='sl_date_basis'),'order');   /* mvp_388 */
  v_today    := (now() at time zone 'Asia/Seoul')::date;$a$,
      $a$(max(l.order_at) at time zone 'Asia/Seoul')::date io_date,$a$,
      $a$(max(case when v_dbasis = 'collect'
                     then coalesce((select o2.collected_at from core.orders o2 where o2.source = 'shoplinker' and o2.source_ref = l.source_ref limit 1), l.order_at)
                     else l.order_at end) at time zone 'Asia/Seoul')::date io_date,$a$,
      $a$/* mvp_383 전표 일자 = 주문일 */$a$,
      $a$/* mvp_388 전표 일자 = 샵링커 수집일 (sl_date_basis = order 면 주문일) */$a$];
    for i in 1 .. array_length(v_pairs, 1) / 2 loop
      a := v_pairs[i*2-1]; b := v_pairs[i*2];
      n := (length(v_def) - length(replace(v_def, a, ''))) / length(a);
      if n <> 1 then raise exception 'f_sl_to_order 지점 % 개수 %', i, n; end if;
      v_def := replace(v_def, a, b);
    end loop;
    execute v_def;
  end if;
end $outer$;

-- 기존 줄(2026-11-01 주문부터) 수집일 추정 채움 — 수집기가 다시 읽어 오면 'api' 값으로 바뀐다
-- select core.f_sl_collect_est(timestamptz '2026-11-01 00:00+09');
