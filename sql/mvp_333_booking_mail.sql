-- mvp_333 · 네이버 예약 확정 메일 → 방문 예약 명단 (2026-12-02)
-- 왜: "[네이버 예약] 삼성스토어 시흥 새로운 예약이 확정 되었습니다." 메일(naverbooking_noreply@navercorp.com)이 오면
--     담당자가 [디스플레이 관리] › 예약 넣기로 손으로 옮겨 적고 있었다. 지메일 GAS(tools/gmail/gmail_booking.gs)가
--     메일 본문을 그대로 보내면 서버가 읽어 core.signage_guest(= 상담센터 홈 [방문 예약] · [디스플레이 관리] 명단)에 올린다.
--     명단 항목 = 성함 · 예약상품 · 예약된 곳(네이버 예약) · 신청일시 · 예약일시.
-- 원칙: 본문 풀기는 서버가 한다(GAS 는 원문만 보냄) — 메일 모양이 바뀌어도 GAS 를 다시 붙여넣지 않고 여기만 고친다.
--       받은 메일은 전부 raw.booking_mail 에 남는다(같은 메일은 한 번만 · 같은 예약번호도 한 번만).
-- 범위: **확정 메일만** 명단에 올린다. 취소·변경 메일은 실제 메일을 아직 못 봐서 처리하지 않는다 —
--       오면 raw.booking_mail 에 원문만 남고(result 'not_confirm') 명단은 그대로다. 실제 메일을 본 뒤 만든다.
-- 키: 견적문의 GAS 와 같은 키(core.api_key 'gmail_inquiry') — 새 키를 만들지 않는다.

-- ─── 1. 명단 표에 칸 추가 ───
alter table core.signage_guest
  add column if not exists product     text,          -- 예약상품 (예: 이사가전 상담 예약하기)
  add column if not exists place       text,          -- 예약된 매장 (메일 제목의 업체명 · 예: 삼성스토어 시흥)
  add column if not exists applied_at  timestamptz,   -- 예약신청 일시
  add column if not exists ref         text,          -- 예약번호
  add column if not exists mail_id     text;          -- 반영한 지메일 메시지 ID
create unique index if not exists ux_signage_guest_ref on core.signage_guest (src, ref) where ref is not null;

-- ─── 2. 받은 메일 기록 ───
create table if not exists raw.booking_mail (
  msg_id      text primary key,
  at          timestamptz not null default now(),
  received_at timestamptz,
  subject     text,
  kind        text,          -- confirm · other
  raw         text,
  parsed      jsonb,
  result      text,          -- inserted · adopted · duplicate_ref · not_confirm · skipped
  guest_id    bigint
);
alter table raw.booking_mail enable row level security;

create table if not exists core.heartbeat (key text primary key, at timestamptz not null default now(), note text);

-- ─── 3. 본문 풀기 ───
-- 라벨 뒤 값 하나. 값이 같은 줄에 있든(탭·공백·붙어 있음) 다음 줄에 있든 읽고, 한 줄로 뭉개진 본문이면 다음 라벨 앞에서 끊는다.
create or replace function core.f_booking_field(p_raw text, p_labels text) returns text
language sql immutable as $$
  select nullif(btrim(regexp_replace(
           (regexp_match(p_raw, '(?:' || p_labels || ')[ \t]*[:：]?\s*([^\n]+)'))[1],
           '\s+(?:예약자\s*명|예약\s*신청|예약\s*내역|예약\s*번호|예약\s*상품|이용\s*일시|결제\s*상태|결제\s*수단|결제\s*예상|요청\s*사항).*$', ''),
         E' \t '), '')
$$;

-- '2026.12.06.(일) 오후 2:00' · '2026.12.02. 00:33:31' → 날짜
create or replace function core.f_booking_day(p text) returns date
language plpgsql immutable as $$
declare d text[];
begin
  d := regexp_match(coalesce(p,''), '(\d{4})\s*[.\-/년]\s*(\d{1,2})\s*[.\-/월]\s*(\d{1,2})');
  if d is null then return null; end if;
  return make_date(d[1]::int, d[2]::int, d[3]::int);
exception when others then return null;
end $$;

-- 같은 글에서 시각 (없으면 null) — 오전/오후 · 24시간 둘 다
create or replace function core.f_booking_time(p text) returns time
language plpgsql immutable as $$
declare t text[]; h int; rest text;
begin
  rest := regexp_replace(coalesce(p,''), '^.*?\d{4}\s*[.\-/년]\s*\d{1,2}\s*[.\-/월]\s*\d{1,2}\s*[.일]?', '');
  t := regexp_match(rest, '(오전|오후|AM|PM|am|pm)?\s*(\d{1,2})\s*:\s*(\d{2})(?:\s*:\s*(\d{2}))?');
  if t is null then return null; end if;
  h := t[2]::int;
  if lower(coalesce(t[1],'')) in ('오후','pm') and h < 12 then h := h + 12; end if;
  if lower(coalesce(t[1],'')) in ('오전','am') and h = 12 then h := 0; end if;
  return make_time(h, t[3]::int, coalesce(t[4],'0')::int);
exception when others then return null;
end $$;

create or replace function core.f_booking_parse(p_subject text, p_raw text) returns jsonb
language plpgsql immutable as $$
declare v_raw text := translate(replace(coalesce(p_raw,''), E'\r', ''), E' ', ' ');
  v_subj text := coalesce(p_subject,'');
  v_name text; v_use text; v_app text; v_ad date; v_at time;
begin
  v_name := core.f_booking_field(v_raw, '예약자\s*명');
  -- 네이버가 가운데 글자를 * 로 가려 보낸다 → 매장 화면의 가림 표기(○)와 같게. 끝의 '님' 은 뗀다.
  v_name := nullif(left(btrim(replace(regexp_replace(coalesce(v_name,''), '\s*님\s*$', ''), '*', '○')), 30), '');
  v_use  := core.f_booking_field(v_raw, '이용\s*일시');
  v_app  := core.f_booking_field(v_raw, '예약\s*신청\s*일시');
  v_ad   := core.f_booking_day(v_app); v_at := core.f_booking_time(v_app);
  return jsonb_strip_nulls(jsonb_build_object(
    'kind', case when v_subj ~ '\[네이버\s*예약\]' and v_subj ~ '예약이\s*확정' then 'confirm' else 'other' end,
    'name', v_name,
    'product', left(core.f_booking_field(v_raw, '예약\s*상품'), 80),
    'ref', (regexp_match(coalesce(core.f_booking_field(v_raw, '예약\s*번호'),''), '(\d{5,})'))[1],
    'place', case when v_subj ~ '\[네이버\s*예약\]' then
               nullif(left(btrim(regexp_replace(regexp_replace(v_subj, '^.*\[네이버\s*예약\]\s*', ''), '\s*(?:새로운\s*)?예약(?:이|을|\s).*$', '')), 40), '') end,
    'day', core.f_booking_day(v_use),
    'time', to_char(core.f_booking_time(v_use), 'HH24:MI'),
    'applied_at', case when v_ad is not null then ((v_ad + coalesce(v_at, time '00:00')) at time zone 'Asia/Seoul') end));
end $$;

-- ─── 4. 명단에 올리기 (키 검사 없는 본체 — public 입구가 키를 본다) ───
create or replace function core.f_booking_ingest(p_rows jsonb) returns jsonb
language plpgsql volatile security definer set search_path to 'pg_catalog','public' as $$
declare r jsonb; p jsonb; v_id text; v_recv timestamptz; v_kind text; v_name text; v_ref text; v_day date; v_tm time;
  v_gid bigint; v_res text; v_out jsonb := '[]'::jsonb;
  n_ins int := 0; n_adopt int := 0; n_dup int := 0; n_other int := 0; n_skip int := 0;
  c_src constant text := '네이버 예약'; c_by constant text := '네이버 예약 메일';
begin
  for r in select x from jsonb_array_elements(coalesce(p_rows,'[]'::jsonb)) x order by x->>'received_at' nulls last loop
    v_id := nullif(btrim(coalesce(r->>'msg_id','')),'');
    if v_id is null then n_skip := n_skip + 1; continue; end if;
    if exists (select 1 from raw.booking_mail m where m.msg_id = v_id) then n_dup := n_dup + 1; continue; end if;   -- 같은 메일
    begin v_recv := (r->>'received_at')::timestamptz; exception when others then v_recv := null; end;
    v_recv := coalesce(v_recv, now());
    p := core.f_booking_parse(r->>'subject', r->>'raw');
    v_kind := p->>'kind'; v_name := p->>'name'; v_ref := p->>'ref';
    v_day := (p->>'day')::date; v_tm := (p->>'time')::time; v_gid := null;

    if v_kind <> 'confirm' then
      -- 확정 메일이 아니다(취소·변경 등) — 명단은 건드리지 않고 원문만 남긴다
      v_res := 'not_confirm'; n_other := n_other + 1;

    elsif v_ref is null or v_day is null or v_name is null then
      v_res := 'skipped'; n_skip := n_skip + 1;

    else
      select g.id into v_gid from core.signage_guest g where g.src = c_src and g.ref = v_ref;
      if v_gid is not null then
        v_res := 'duplicate_ref'; n_dup := n_dup + 1;        -- 같은 예약번호가 이미 명단에 있다 — 그대로 둔다
      else
        -- 담당자가 같은 예약을 손으로 먼저 넣었으면(같은 날 · 네이버 예약 · 가린 이름과 맞음) 그 줄에 붙인다 — 두 줄이 되지 않게.
        select g.id into v_gid from core.signage_guest g
         where g.src = c_src and g.ref is null and g.consult_id is null and g.day = v_day
           and (g.tm is null or v_tm is null or g.tm = v_tm)
           and replace(g.name,' ','') like replace(replace(replace(v_name,'%',''),'_',''),'○','_')
         order by g.id limit 1;
        if v_gid is not null then
          update core.signage_guest g set ref = v_ref, tm = coalesce(g.tm, v_tm), product = p->>'product', place = p->>'place',
                 applied_at = (p->>'applied_at')::timestamptz, mail_id = v_id, updated_at = now()
           where g.id = v_gid;
          v_res := 'adopted'; n_adopt := n_adopt + 1;
        else
          insert into core.signage_guest(day, name, src, tm, sort, created_by, updated_by, product, place, applied_at, ref, mail_id)
          values (v_day, v_name, c_src, v_tm,
                  coalesce((select max(sort) + 1 from core.signage_guest where day = v_day and consult_id is null), 0),
                  c_by, c_by, p->>'product', p->>'place', (p->>'applied_at')::timestamptz, v_ref, v_id)
          returning id into v_gid;
          v_res := 'inserted'; n_ins := n_ins + 1;
        end if;
      end if;
    end if;

    insert into raw.booking_mail(msg_id, received_at, subject, kind, raw, parsed, result, guest_id)
    values (v_id, v_recv, left(r->>'subject', 200), v_kind, left(replace(coalesce(r->>'raw',''), E'\r', ''), 6000), p, v_res, v_gid);
    v_out := v_out || jsonb_build_object('msg_id', v_id, 'result', v_res, 'name', v_name,
                                         'day', v_day, 'time', p->>'time', 'product', p->>'product',
                                         'subject', left(r->>'subject', 60));
  end loop;
  insert into core.heartbeat (key, at, note) values ('gmail_booking', now(), 'GAS 예약 메일')
    on conflict (key) do update set at = now(), note = excluded.note;
  return jsonb_build_object('ok', true, 'inserted', n_ins, 'adopted', n_adopt, 'duplicate', n_dup,
                            'other', n_other, 'skipped', n_skip, 'rows', v_out);
end $$;

-- ─── 5. GAS 가 부르는 입구 3개 (키 = gmail_inquiry) ───
create or replace function public.fn_booking_mail_ingest(p_key text, p_rows jsonb) returns jsonb
language plpgsql volatile security definer set search_path to 'pg_catalog','public' as $$
begin
  if not core.f_api_ok('gmail_inquiry', p_key) then raise exception '키가 맞지 않습니다' using errcode='42501'; end if;
  return core.f_booking_ingest(p_rows);
end $$;

-- 최근 메일 ID 전부를 보내면 아직 안 받은 것만 돌려준다 (1시간 대조)
create or replace function public.fn_booking_mail_check(p_key text, p_ids jsonb) returns jsonb
language plpgsql volatile security definer set search_path to 'pg_catalog','public' as $$
declare v_missing jsonb;
begin
  if not core.f_api_ok('gmail_inquiry', p_key) then raise exception '키가 맞지 않습니다' using errcode='42501'; end if;
  insert into core.heartbeat (key, at, note) values ('gmail_booking', now(), 'GAS 1시간 대조')
    on conflict (key) do update set at = now(), note = excluded.note;
  select coalesce(jsonb_agg(x), '[]'::jsonb) into v_missing
    from jsonb_array_elements_text(coalesce(p_ids,'[]'::jsonb)) x
   where nullif(btrim(x),'') is not null and not exists (select 1 from raw.booking_mail m where m.msg_id = x);
  return jsonb_build_object('ok', true, 'missing', v_missing, 'total', (select count(*) from raw.booking_mail));
end $$;

create or replace function public.fn_booking_mail_status(p_key text) returns jsonb
language plpgsql volatile security definer set search_path to 'pg_catalog','public' as $$
begin
  if not core.f_api_ok('gmail_inquiry', p_key) then raise exception '키가 맞지 않습니다' using errcode='42501'; end if;
  return jsonb_build_object('ok', true,
    'mails', (select count(*) from raw.booking_mail),
    'bookings', (select count(*) from core.signage_guest where src = '네이버 예약' and ref is not null),
    'last', (select to_char(max(at) at time zone 'Asia/Seoul', 'YYYY-MM-DD HH24:MI') from raw.booking_mail));
end $$;

revoke all on function public.fn_booking_mail_ingest(text, jsonb), public.fn_booking_mail_check(text, jsonb), public.fn_booking_mail_status(text) from public;
grant execute on function public.fn_booking_mail_ingest(text, jsonb), public.fn_booking_mail_check(text, jsonb), public.fn_booking_mail_status(text) to anon, authenticated, service_role;
revoke all on function core.f_booking_ingest(jsonb) from public;

-- ─── 6. 명단을 읽는 함수 2개에 새 칸 (원본을 core.fn_src_backup 에 남기고 · 서버 원본을 읽어 부분 치환 · 지점마다 1개인지 확인) ───
insert into core.fn_src_backup (fn, args, tag, src)
select ns.nspname || '.' || p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')', pg_get_function_arguments(p.oid),
       'before mvp_333', pg_get_functiondef(p.oid)
  from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace
 where (ns.nspname, p.proname) in (('core','f_signage_list'), ('public','fn_store_visits'));

do $outer$
declare v_def text; i int; n int;
  olds text[] := array[
    $o$'상담 방문 예약' src, 0 srt$o$,
    $o$'manual', g.src, g.sort$o$,
    $o$'done',done)$o$ ];
  news text[] := array[
    $n$'상담 방문 예약' src, 0 srt, null::text product, null::text place, null::timestamptz applied_at, null::text ref$n$,
    $n$'manual', g.src, g.sort, g.product, g.place, g.applied_at, g.ref$n$,
    $n$'done',done,'product',product,'place',place,'applied_at',applied_at,'ref',ref)$n$ ];
begin
  select pg_get_functiondef(p.oid) into v_def from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace
   where ns.nspname = 'core' and p.proname = 'f_signage_list';
  for i in 1..array_length(olds,1) loop
    n := (length(v_def) - length(replace(v_def, olds[i], ''))) / length(olds[i]);
    if n <> 1 then raise exception 'f_signage_list 지점 % 가 %개', i, n; end if;
    v_def := replace(v_def, olds[i], news[i]);
  end loop;
  execute v_def;
end $outer$;

do $outer$
declare v_def text; i int; n int;
  olds text[] := array[
    $o$'interest',c.interest_category) r$o$,
    $o$'src',coalesce(g.src,'직접 추가'),'hidden',g.hidden)$o$ ];
  news text[] := array[
    $n$'interest',c.interest_category,'applied_at',c.created_at) r$n$,
    $n$'src',coalesce(g.src,'직접 추가'),'hidden',g.hidden,'product',g.product,'place',g.place,'applied_at',g.applied_at,'ref',g.ref)$n$ ];
begin
  select pg_get_functiondef(p.oid) into v_def from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace
   where ns.nspname = 'public' and p.proname = 'fn_store_visits';
  for i in 1..array_length(olds,1) loop
    n := (length(v_def) - length(replace(v_def, olds[i], ''))) / length(olds[i]);
    if n <> 1 then raise exception 'fn_store_visits 지점 % 가 %개', i, n; end if;
    v_def := replace(v_def, olds[i], news[i]);
  end loop;
  execute v_def;   -- create or replace → 권한 그대로 (anon·authenticated·service_role)
end $outer$;

-- ─── 7. 확인 (저장하지 않는 시험 · 따로 보낸 호출에서 raise 로 되돌림 · 가짜 이름) ───
--   core.f_booking_ingest 에 본문 모양 4가지(줄바꿈 · 탭 · 붙어 있음 · 한 줄로 뭉개짐)를 넣어 성함·상품·매장·신청일시·예약일시가 같게 읽히는지,
--   같은 메일 두 번 → duplicate, 같은 예약번호 다른 메일 → duplicate_ref, 손으로 넣은 줄 → adopted, 확정이 아닌 메일 → not_confirm(명단 그대로).
-- GAS 는 사용자가 붙여넣어야 돈다: tools/gmail/gmail_booking.gs (bookingRunOnce → setupBookingTriggers)

-- ─── 8. 전달(Fwd)된 메일 (mvp_333b · 같은 날) ───
-- 예약 메일이 다른 지메일 계정으로 와서 GAS 가 있는 계정으로 전달해 쓴다. 전달 메일의 글자 본문은 굵은 글씨가 *라벨* 처럼 별표로 감싸져 올 수 있어
-- 라벨 뒤·값 앞뒤의 별표를 떼고 읽는다(성함 가운데의 * 는 그대로 — 값 양끝만 뗀다). 제목 앞의 'Fwd:' 는 f_booking_parse 가 원래 무시한다.
create or replace function core.f_booking_field(p_raw text, p_labels text) returns text
language sql immutable as $$
  select nullif(btrim(regexp_replace(
           (regexp_match(p_raw, '(?:' || p_labels || ')\**[ \t]*[:：]?\s*([^\n]+)'))[1],
           '\s+\**(?:예약자\s*명|예약\s*신청|예약\s*내역|예약\s*번호|예약\s*상품|이용\s*일시|결제\s*상태|결제\s*수단|결제\s*예상|요청\s*사항).*$', ''),
         E' \t *'), '')
$$;
-- 확인(저장 없는 시험): 전달 메일 모양 2가지(한 줄에 라벨+값 · 별표로 감싼 굵은 글씨) → 둘 다 inserted · 성함·상품·매장·신청일시·예약일시 같음.
