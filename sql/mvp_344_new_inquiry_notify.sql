-- mvp_344 · 2026-12-03 · 새 문의 알림 — 윈도우 알림 프로그램 · 브라우저 알림 받기
-- DB 에는 이미 적용됨 (이 파일은 기록). Edge Function 원본 tools/edge/push-notify.ts · 브라우저 store/push-sw.js · 윈도우 tools/winnotify/notify.ps1
-- core.f_is_service() 는 원래 있던 것을 쓴다(만들지 않음).

-- 새 문의 알림 — 윈도우 알림 프로그램 · 브라우저 알림 받기 (2026-12-03)
-- 기기(윈도우 프로그램 · 브라우저)를 담당자 이름으로 등록하고, 새 문의가 들어오면 그 기기가 읽을 목록을 준다.
--   윈도우 프로그램: 20초마다 fn_notify_feed(토큰) 를 읽어 윈도우 알림을 띄운다 (tools/winnotify/notify.ps1).
--   브라우저: 새 문의가 들어오면 트리거 → Edge Function push-notify 가 내용 없는 알림을 보내고,
--            브라우저(store/push-sw.js)가 자기 토큰으로 fn_notify_feed 를 읽어 띄운다.
-- 알림에 실리는 것: 가린 이름(김○○) · 문의 경로 · 관심 품목 · 담당 · 시각. 전화번호는 없다.

create table if not exists core.notify_device(
  id bigserial primary key,
  staff text not null,
  kind text not null check (kind in ('win','push')),
  label text,
  scope text not null default 'mine' check (scope in ('mine','all')),
  token_hash text not null unique,
  endpoint text, p256dh text, auth text,
  last_id bigint not null default 0,          -- fn_notify_feed 가 마지막으로 돌려준 상담 id
  sent_id bigint not null default 0,          -- push: 마지막으로 알림을 보낸 상담 id
  created_at timestamptz not null default now(),
  last_seen timestamptz,
  revoked_at timestamptz,
  fail_n int not null default 0);
create index if not exists notify_device_staff_live on core.notify_device(staff) where revoked_at is null;
create index if not exists notify_device_endpoint_live on core.notify_device(endpoint) where revoked_at is null and endpoint is not null;
alter table core.notify_device enable row level security;
revoke all on core.notify_device from anon, authenticated;

create table if not exists core.push_vapid(
  id int primary key default 1 check (id = 1),
  pub text not null,            -- 브라우저에 주는 공개 키 (base64url)
  jwk jsonb not null,           -- 서명 키 — Edge Function(서비스 키)만 읽는다
  created_at timestamptz not null default now());
alter table core.push_vapid enable row level security;
revoke all on core.push_vapid from anon, authenticated;

/* 이 담당자(또는 매장 전체)에게 알릴 새 문의 — 새 문의(진행전) · 숨김/지움 아님 · 6시간 안에 들어온 것 · 문의일이 하루 안(옛 자료 일괄 올리기 제외) */
create or replace function core.f_notify_items(p_staff text, p_scope text, p_after bigint, p_limit int default 8)
returns table(id bigint, created timestamptz, name text, src text, item text, handler text, mine boolean)
language sql stable security definer set search_path to 'pg_catalog','public' as $fn$
  select c.id, c.created_at,
         case when c.customer_name is null or btrim(c.customer_name) = '' then null
              when length(btrim(c.customer_name)) <= 2 then left(btrim(c.customer_name),1) || '○'
              else left(btrim(c.customer_name),1) || repeat('○', length(btrim(c.customer_name)) - 2) || right(btrim(c.customer_name),1) end,
         core.f_consult_src(c.source, c.inflow_route),
         left(nullif(btrim(coalesce(c.interest_category,'')),''), 40),
         c.handler,
         coalesce(c.handler = p_staff, false)
    from crm.consult c
   where c.id > coalesce(p_after, 0)
     and c.created_at > now() - interval '6 hours'
     and c.consult_at > now() - interval '1 day'
     and c.hidden_at is null and c.deleted_at is null
     and c.result = '진행전'
     and (p_scope = 'all' or c.handler = p_staff or (coalesce(c.handler,'') = '' and core.f_staff_is_mgr(p_staff)))
   order by c.id
   limit greatest(1, least(coalesce(p_limit, 8), 50))
$fn$;
revoke all on function core.f_notify_items(text,text,bigint,int) from public, anon, authenticated;

/* 상담센터에서 기기 등록 — 토큰은 이때 한 번만 돌려준다(DB 에는 해시만). 매장 전체는 점장·대표만 */
create or replace function public.fn_store_notify_register(p_code text, p_kind text, p_label text default null, p_scope text default 'mine', p_sub jsonb default null)
returns jsonb language plpgsql volatile security definer set search_path to 'pg_catalog','public' as $fn$
declare v_me text := core.f_staff(p_code); v_tok text; v_scope text; v_id bigint; v_ep text; v_max bigint;
begin
  if v_me is null then raise exception '담당자 로그인이 필요합니다' using errcode='42501'; end if;
  if coalesce(p_kind,'') not in ('win','push') then raise exception '알 수 없는 알림 종류입니다'; end if;
  v_scope := case when p_scope = 'all' and core.f_staff_is_mgr(v_me) then 'all' else 'mine' end;
  if p_kind = 'push' then
    v_ep := nullif(btrim(coalesce(p_sub->>'endpoint','')),'');
    if v_ep is null or v_ep !~ '^https://' or coalesce(p_sub->'keys'->>'p256dh','') = '' or coalesce(p_sub->'keys'->>'auth','') = '' then
      raise exception '브라우저 알림 정보가 올바르지 않습니다'; end if;
    update core.notify_device set revoked_at = now() where endpoint = v_ep and revoked_at is null;
  end if;
  if (select count(*) from core.notify_device where staff = v_me and revoked_at is null) >= 20 then
    raise exception '알림 기기가 너무 많습니다 — 쓰지 않는 기기를 먼저 해제하세요'; end if;
  select coalesce(max(c.id), 0) into v_max from crm.consult c;
  v_tok := encode(extensions.gen_random_bytes(24), 'hex');
  insert into core.notify_device(staff, kind, label, scope, token_hash, endpoint, p256dh, auth, last_id, sent_id, last_seen)
  values (v_me, p_kind, left(nullif(btrim(coalesce(p_label,'')),''), 60), v_scope,
          encode(extensions.digest(v_tok, 'sha256'), 'hex'),
          v_ep, p_sub->'keys'->>'p256dh', p_sub->'keys'->>'auth', v_max, v_max, now())
  returning id into v_id;
  return jsonb_build_object('ok', true, 'id', v_id, 'token', v_tok, 'staff', v_me, 'scope', v_scope);
end $fn$;

create or replace function public.fn_store_notify_list(p_code text)
returns jsonb language plpgsql volatile security definer set search_path to 'pg_catalog','public' as $fn$
declare v_me text := core.f_staff(p_code);
begin
  if v_me is null then raise exception '담당자 로그인이 필요합니다' using errcode='42501'; end if;
  return jsonb_build_object('me', v_me, 'mgr', core.f_staff_is_mgr(v_me),
    'pub', (select v.pub from core.push_vapid v where v.id = 1),
    'devices', coalesce((select jsonb_agg(jsonb_build_object(
        'id', d.id, 'kind', d.kind, 'label', d.label, 'scope', d.scope,
        'at', to_char(d.created_at at time zone 'Asia/Seoul', 'YYYY-MM-DD HH24:MI'),
        'seen', to_char(d.last_seen at time zone 'Asia/Seoul', 'MM-DD HH24:MI'),
        'ep', right(coalesce(d.endpoint,''), 24)) order by d.created_at desc)
      from core.notify_device d where d.staff = v_me and d.revoked_at is null), '[]'::jsonb));
end $fn$;

create or replace function public.fn_store_notify_remove(p_code text, p_id bigint)
returns jsonb language plpgsql volatile security definer set search_path to 'pg_catalog','public' as $fn$
declare v_me text := core.f_staff(p_code);
begin
  if v_me is null then raise exception '담당자 로그인이 필요합니다' using errcode='42501'; end if;
  update core.notify_device set revoked_at = now() where id = p_id and staff = v_me and revoked_at is null;
  return jsonb_build_object('ok', found);
end $fn$;

/* 기기가 읽는 새 문의 — 토큰으로만. 5건까지 돌려주고 나머지는 '외 N건' · 읽은 곳까지 표시를 옮긴다 */
create or replace function public.fn_notify_feed(p_token text)
returns jsonb language plpgsql volatile security definer set search_path to 'pg_catalog','public' as $fn$
declare d record; v_all jsonb; v_max bigint; v_n int;
begin
  select * into d from core.notify_device where token_hash = encode(extensions.digest(coalesce(p_token,''), 'sha256'), 'hex');
  if d.id is null or d.revoked_at is not null or not exists (select 1 from core.staff s where s.name = d.staff and s.active) then
    return jsonb_build_object('ok', false, 'gone', true);
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('id', i.id, 'at', to_char(i.created at time zone 'Asia/Seoul', 'HH24:MI'),
           'name', i.name, 'src', i.src, 'item', i.item, 'handler', i.handler, 'mine', i.mine) order by i.id), '[]'::jsonb),
         max(i.id), count(*)
    into v_all, v_max, v_n
    from core.f_notify_items(d.staff, d.scope, d.last_id, 50) i;
  update core.notify_device set last_seen = now(), last_id = greatest(last_id, coalesce(v_max, last_id)) where id = d.id;
  return jsonb_build_object('ok', true, 'staff', d.staff, 'scope', d.scope,
    'items', coalesce((select jsonb_agg(e) from (select e from jsonb_array_elements(v_all) with ordinality t(e, o) where o > greatest(v_n - 5, 0)) z), '[]'::jsonb),
    'more', greatest(v_n - 5, 0));
end $fn$;

create or replace function public.fn_notify_unregister(p_token text)
returns jsonb language plpgsql volatile security definer set search_path to 'pg_catalog','public' as $fn$
begin
  update core.notify_device set revoked_at = now()
   where token_hash = encode(extensions.digest(coalesce(p_token,''), 'sha256'), 'hex') and revoked_at is null;
  return jsonb_build_object('ok', found);
end $fn$;

/* ── Edge Function push-notify 만 부르는 것 (서비스 키) ── */
create or replace function public.fn_push_vapid_get()
returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog','public' as $fn$
begin
  if not core.f_is_service() then raise exception '권한이 없습니다' using errcode='42501'; end if;
  return (select jsonb_build_object('pub', v.pub, 'jwk', v.jwk) from core.push_vapid v where v.id = 1);
end $fn$;

create or replace function public.fn_push_vapid_set(p_pub text, p_jwk jsonb)
returns jsonb language plpgsql volatile security definer set search_path to 'pg_catalog','public' as $fn$
begin
  if not core.f_is_service() then raise exception '권한이 없습니다' using errcode='42501'; end if;
  insert into core.push_vapid(id, pub, jwk) values (1, p_pub, p_jwk) on conflict (id) do nothing;
  return (select jsonb_build_object('pub', v.pub) from core.push_vapid v where v.id = 1);
end $fn$;

/* 알림을 보낼 브라우저 — 보낸 곳(sent_id) 뒤에 새 문의가 있는 것. 고르면서 sent_id 를 옮겨 두 번 보내지 않는다 */
create or replace function public.fn_push_due()
returns jsonb language plpgsql volatile security definer set search_path to 'pg_catalog','public' as $fn$
declare v jsonb;
begin
  if not core.f_is_service() then raise exception '권한이 없습니다' using errcode='42501'; end if;
  with t as (
    select d.id, (select max(i.id) from core.f_notify_items(d.staff, d.scope, d.sent_id, 50) i) mx
      from core.notify_device d
     where d.kind = 'push' and d.revoked_at is null and d.fail_n < 20
       and exists (select 1 from core.staff s where s.name = d.staff and s.active)),
  u as (
    update core.notify_device n set sent_id = t.mx from t
     where n.id = t.id and t.mx is not null
    returning n.id, n.endpoint)
  select coalesce(jsonb_agg(jsonb_build_object('id', u.id, 'endpoint', u.endpoint)), '[]'::jsonb) into v from u;
  return v;
end $fn$;

create or replace function public.fn_push_result(p_ok bigint[], p_gone bigint[], p_fail bigint[])
returns jsonb language plpgsql volatile security definer set search_path to 'pg_catalog','public' as $fn$
begin
  if not core.f_is_service() then raise exception '권한이 없습니다' using errcode='42501'; end if;
  update core.notify_device set fail_n = 0 where id = any(coalesce(p_ok, '{}')) and fail_n <> 0;
  update core.notify_device set revoked_at = now() where id = any(coalesce(p_gone, '{}')) and revoked_at is null;
  update core.notify_device set fail_n = fail_n + 1 where id = any(coalesce(p_fail, '{}'));
  return jsonb_build_object('ok', true);
end $fn$;

revoke all on function public.fn_push_vapid_get(), public.fn_push_vapid_set(text,jsonb), public.fn_push_due(),
  public.fn_push_result(bigint[],bigint[],bigint[]) from public, anon, authenticated;
grant execute on function public.fn_push_vapid_get(), public.fn_push_vapid_set(text,jsonb), public.fn_push_due(),
  public.fn_push_result(bigint[],bigint[],bigint[]) to service_role;

/* 새 문의가 들어오면 push-notify 를 한 번 부른다 (문장마다 한 번 · pg_net 이라 커밋 뒤에 나가고 접수를 늦추지 않는다).
   브라우저 알림 기기가 하나도 없으면 부르지 않는다. 실패해도 접수에는 영향 없음 */
create or replace function core.f_consult_push_kick()
returns trigger language plpgsql security definer set search_path to 'pg_catalog','public' as $fn$
declare v_key text;
begin
  if exists (select 1 from nt where nt.result = '진행전' and nt.hidden_at is null and nt.deleted_at is null)
     and exists (select 1 from core.notify_device d where d.kind = 'push' and d.revoked_at is null) then
    begin
      select value into v_key from core.app_setting where key = 'anon_key';
      if coalesce(v_key,'') <> '' then
        perform net.http_post(
          url := 'https://wdahskrcpjooqhwwxjiu.supabase.co/functions/v1/push-notify',
          headers := jsonb_build_object('Authorization', 'Bearer ' || v_key, 'Content-Type', 'application/json'),
          body := '{}'::jsonb, timeout_milliseconds := 15000);
      end if;
    exception when others then null;
    end;
  end if;
  return null;
end $fn$;

create trigger trg_consult_push after insert on crm.consult
  referencing new table as nt for each statement execute function core.f_consult_push_kick();

-- 되돌림 실험 (2026-12-03 · 세션 흉내 · 롤백): 이수혁 mine · 차효범 all 등록 → 구독 문의(진행전) 1건 · 매장 입력(진행중) 1건 · 다른 담당 1건
--   이수혁 feed 1건(홍○순 · 구독 문의 · 내 담당) → 다시 읽으면 0건 · 차효범(all) 2건 · 틀린 토큰 gone · 해제 뒤 gone
--   브라우저 기기 등록 뒤 새 문의 → fn_push_due 1건 · 트리거가 pg_net 요청 1건 넣음
-- Edge Function push-notify ?init=1 → 200 {"ok":true,"ready":true} · core.push_vapid 한 줄 생김
