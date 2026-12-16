-- mvp_376 · 2026-12-16 · 구독료 간편 보기(gudok/simple.html) → 상담 견적(/quote/) 넘기기
-- 적용 기록용 (DB 에는 이미 반영돼 있음).
--
-- 무엇: 폰의 간편 보기에서 [PC 로 보내기]를 누르면 담은 제품을 담당자 이름으로 저장하고,
--       같은 담당자가 PC 에서 상담 견적을 열면 "방금 폰에서 저장한 제품을 불러올까요?" 를 묻는다.
-- 신원: 상담센터와 같은 세션 토큰(x-dc-session) — core.f_staff('') 가 담당자 이름을 돌려준다.
--       토큰이 없으면 [RELOGIN] (errcode 28000). core.f_staff 를 부르므로 세 함수 모두 VOLATILE.
-- 내용: 묶음 주소와 같은 꼴 {v:1, items:[{m,y,c,p}], extra:[{n,m,y,p}], card, tier, cardOff}
--       고객 이름 · 번호는 넣지 않는다(화면이 보내지 않는다).
-- 규칙: 담당자마다 아직 안 불러온 저장은 하나 — 새로 저장하면 앞 것은 taken_how 'replaced'.
--       12시간 지난 저장은 묻지 않는다. 불러옴/안 불러옴은 fn_store_simple_take 로 표시(줄은 남긴다).
-- 확인: 되돌림 실험(토큰 없음 거절 · 빈 저장 거절 · 두 번 저장 → 마지막 것 · 다른 담당자는 못 봄/못 가져감 ·
--       가져간 뒤 다시 안 물음 · 12시간 지난 저장 안 물음).

create table if not exists core.simple_cart (
  id         bigint generated always as identity primary key,
  staff_name text        not null,
  data       jsonb       not null,
  n          int         not null default 0,
  device     text,
  created_at timestamptz not null default now(),
  taken_at   timestamptz,
  taken_how  text
);
comment on table core.simple_cart is '구독료 간편 보기에서 [PC 로 보내기]로 저장한 제품 묶음 (mvp_376) — 상담 견적이 불러온다';
alter table core.simple_cart enable row level security;   -- 정책 없음: 함수(security definer)로만
create index if not exists simple_cart_staff_idx on core.simple_cart (staff_name, created_at desc);

create or replace function public.fn_store_simple_save(p_data jsonb)
 returns jsonb language plpgsql volatile security definer
 set search_path to 'pg_catalog', 'public'
as $function$
declare v_me text; v_n int; v_id bigint; v_at timestamptz; v_dev text;
begin
  if core.f_store_tok() is null then raise exception '[RELOGIN] 로그인이 필요합니다' using errcode='28000'; end if;
  v_me := core.f_staff('');
  if p_data is null or jsonb_typeof(p_data) <> 'object' then raise exception '저장할 내용이 없습니다'; end if;
  if length(p_data::text) > 20000 then raise exception '담은 제품이 너무 많아 저장할 수 없습니다'; end if;
  v_n := jsonb_array_length(case when jsonb_typeof(p_data->'items') = 'array' then p_data->'items' else '[]'::jsonb end)
       + jsonb_array_length(case when jsonb_typeof(p_data->'extra') = 'array' then p_data->'extra' else '[]'::jsonb end);
  if v_n = 0 then raise exception '담은 제품이 없습니다'; end if;
  if v_n > 60 then raise exception '담은 제품이 너무 많아 저장할 수 없습니다'; end if;
  v_dev := left(nullif(btrim((coalesce(nullif(current_setting('request.headers', true),''),'{}')::json)->>'x-dc-device'),''), 40);
  /* 아직 안 불러온 앞 저장분은 새 저장으로 바뀐 것 — 상담 견적은 가장 마지막 것 하나만 묻는다 */
  update core.simple_cart set taken_at = now(), taken_how = 'replaced' where staff_name = v_me and taken_at is null;
  insert into core.simple_cart (staff_name, data, n, device) values (v_me, p_data, v_n, v_dev)
    returning id, created_at into v_id, v_at;
  return jsonb_build_object('ok', true, 'id', v_id, 'me', v_me, 'n', v_n, 'saved_at', v_at);
end $function$;

create or replace function public.fn_store_simple_last()
 returns jsonb language plpgsql volatile security definer
 set search_path to 'pg_catalog', 'public'
as $function$
declare v_me text; r record;
begin
  if core.f_store_tok() is null then raise exception '[RELOGIN] 로그인이 필요합니다' using errcode='28000'; end if;
  v_me := core.f_staff('');
  select c.id, c.n, c.created_at, c.data into r from core.simple_cart c
   where c.staff_name = v_me and c.taken_at is null and c.created_at > now() - interval '12 hours'
   order by c.created_at desc limit 1;
  if r.id is null then return jsonb_build_object('found', false, 'me', v_me); end if;
  return jsonb_build_object('found', true, 'me', v_me, 'id', r.id, 'n', r.n, 'saved_at', r.created_at, 'data', r.data);
end $function$;

create or replace function public.fn_store_simple_take(p_id bigint, p_how text default 'load')
 returns jsonb language plpgsql volatile security definer
 set search_path to 'pg_catalog', 'public'
as $function$
declare v_me text; v_n int;
begin
  if core.f_store_tok() is null then raise exception '[RELOGIN] 로그인이 필요합니다' using errcode='28000'; end if;
  v_me := core.f_staff('');
  update core.simple_cart set taken_at = now(), taken_how = case when p_how = 'skip' then 'skip' else 'load' end
   where id = p_id and staff_name = v_me and taken_at is null;
  get diagnostics v_n = row_count;
  return jsonb_build_object('ok', v_n > 0);
end $function$;

revoke all on function public.fn_store_simple_save(jsonb)        from public;
revoke all on function public.fn_store_simple_last()             from public;
revoke all on function public.fn_store_simple_take(bigint, text) from public;
grant execute on function public.fn_store_simple_save(jsonb)        to anon, authenticated, service_role;
grant execute on function public.fn_store_simple_last()             to anon, authenticated, service_role;
grant execute on function public.fn_store_simple_take(bigint, text) to anon, authenticated, service_role;
