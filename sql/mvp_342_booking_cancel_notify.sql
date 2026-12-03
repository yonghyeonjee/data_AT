-- mvp_342 · 네이버 예약 취소 메일 반영 · 예약 확정/취소 잔디 알림 (2026-12-03)
-- ※ 같은 날 다른 세션이 mvp_341(수수료 입력 권한)을 먼저 써서 기록 파일 번호만 342. DB 에는 'mvp_341_booking_cancel_notify' ·
--   'mvp_341b_booking_parse_strip_comments' 로 적용됐고 규칙 note · core.fn_src_backup tag 도 'mvp_341' 로 남아 있다.
-- 왜: "취소 반영해야하고 방문 및 취소 알림이 잔디로도 갔으면 좋겠어 · 문의 방에 일단은 테스트부터 하고".
--     mvp_333 은 확정 메일만 올렸다(취소 메일은 실물을 못 봐서). 12-02 18:33 실제 취소 메일이 raw.booking_mail 에 들어왔다:
--       제목 '[네이버 예약] 삼성스토어 시흥 고객님이 예약을 취소하셨습니다.'
--       본문 예약자명 · 예약신청 일시 · 예약취소 일시 · (예약취소내역) 예약번호 · 예약상품 · 이용일시 · 환불금액 · 취소사유
-- 하는 일:
--   ① 취소 메일 → 같은 예약번호의 명단 줄을 '예약 취소'(canceled_at) 로 표시하고 매장 화면에서 내린다(hidden). 줄은 지우지 않는다.
--      예약번호 줄이 없으면 손으로 넣은 줄(같은 날 · 네이버 예약 · 가린 이름과 맞음)을 찾고, 그래도 없으면 cancel_no_match 로 기록만.
--   ② 잔디 카드 2종 — 예약 확정(booking.confirm · 명단에 새로 올랐거나 손으로 넣은 줄에 붙었을 때) · 예약 취소(booking.cancel).
--      예약일이 지난 메일(옛 메일 대조분)은 카드를 보내지 않는다. **처음엔 잔디 테스트 방(jandi_test)** — 확인 뒤 문의 방(jandi_crm)으로
--      바꾼다: update core.notify_rule set channel_code = 'jandi_crm' where code in ('booking_confirm','booking_cancel');
--   ③ 전에 '확정 메일 아님' 으로 원문만 남긴 메일은 다시 넣으면 처리한다(같은 메일을 두 번 반영하지는 않는다).
-- GAS(tools/gmail/gmail_booking.gs)는 그대로 — 원문만 보내고 푸는 일은 서버가 한다.

-- ─── 1. 칸 ───
alter table core.signage_guest add column if not exists canceled_at timestamptz;   -- 취소 메일의 예약취소 일시

-- ─── 2. 본문 풀기 — 취소 메일 라벨(예약취소 일시 · 예약취소내역 · 환불 · 취소사유) 앞에서도 값을 끊는다 ───
create or replace function core.f_booking_field(p_raw text, p_labels text) returns text
language sql immutable as $$
  select nullif(btrim(regexp_replace(
           (regexp_match(p_raw, '(?:' || p_labels || ')\**[ \t]*[:：]?\s*([^\n]+)'))[1],
           '\s+\**(?:예약자\s*명|예약\s*신청|예약\s*취소|예약\s*내역|예약\s*번호|예약\s*상품|이용\s*일시|결제\s*상태|결제\s*수단|결제\s*예상|환불\s*금액|환불\s*수수료|취소\s*사유|요청\s*사항).*$', ''),
         ' *' || chr(9) || chr(160)), '')
$$;

create or replace function core.f_booking_when(p_day date, p_tm time) returns text
language sql immutable as $$
  select case when p_day is null then '' else
    to_char(p_day, 'FMMM/FMDD') || '(' || (array['일','월','화','수','목','금','토'])[extract(dow from p_day)::int + 1] || ')'
    || coalesce(' ' || to_char(p_tm, 'HH24:MI'), '') end
$$;

create or replace function core.f_booking_parse(p_subject text, p_raw text) returns jsonb
language plpgsql immutable as $$
declare v_raw text := regexp_replace(translate(replace(coalesce(p_raw,''), chr(13), ''), chr(160), ' '), '<!--.*?-->', ' ', 'g');   -- 본문에 섞인 주석('<!-- 예약 상품 정보 -->')이 라벨로 읽히지 않게 (mvp_341b)
  v_subj text := coalesce(p_subject,'');
  v_name text; v_use text; v_app text; v_can text; v_ad date; v_at time; v_cd date; v_ct time;
begin
  v_name := core.f_booking_field(v_raw, '예약자\s*명');
  -- 네이버가 가운데 글자를 * 로 가려 보낸다 → 매장 화면의 가림 표기(○)와 같게. 끝의 '님' 은 뗀다.
  v_name := nullif(left(btrim(replace(regexp_replace(coalesce(v_name,''), '\s*님\s*$', ''), '*', '○')), 30), '');
  v_use  := core.f_booking_field(v_raw, '이용\s*일시');
  v_app  := core.f_booking_field(v_raw, '예약\s*신청\s*일시');
  v_can  := core.f_booking_field(v_raw, '예약\s*취소\s*일시');
  v_ad   := core.f_booking_day(v_app); v_at := core.f_booking_time(v_app);
  v_cd   := core.f_booking_day(v_can); v_ct := core.f_booking_time(v_can);
  return jsonb_strip_nulls(jsonb_build_object(
    'kind', case when v_subj !~ '\[네이버\s*예약\]' then 'other'
                 when v_subj ~ '예약을\s*취소' then 'cancel'
                 when v_subj ~ '예약이\s*확정' then 'confirm' else 'other' end,
    'name', v_name,
    'product', left(core.f_booking_field(v_raw, '예약\s*상품'), 80),
    'ref', (regexp_match(coalesce(core.f_booking_field(v_raw, '예약\s*번호'),''), '(\d{5,})'))[1],
    'place', case when v_subj ~ '\[네이버\s*예약\]' then
               nullif(left(btrim(regexp_replace(regexp_replace(v_subj, '^.*\[네이버\s*예약\]\s*', ''),
                                                '\s*(?:새로운\s*|고객님이\s*)?예약(?:이|을|\s).*$', '')), 40), '') end,
    'day', core.f_booking_day(v_use),
    'time', to_char(core.f_booking_time(v_use), 'HH24:MI'),
    'applied_at', case when v_ad is not null then ((v_ad + coalesce(v_at, time '00:00')) at time zone 'Asia/Seoul') end,
    'canceled_at', case when v_cd is not null then ((v_cd + coalesce(v_ct, time '00:00')) at time zone 'Asia/Seoul') end));
end $$;

-- ─── 3. 명단에 올리기 · 취소 · 잔디 카드 ───
create or replace function core.f_booking_ingest(p_rows jsonb) returns jsonb
language plpgsql volatile security definer set search_path to 'pg_catalog','public' as $$
declare r jsonb; p jsonb; v_id text; v_old text; v_recv timestamptz; v_kind text; v_name text; v_ref text; v_day date; v_tm time;
  v_gid bigint; v_gcan timestamptz; v_gday date; v_gtm time; v_late timestamptz; v_res text; v_note boolean; v_out jsonb := '[]'::jsonb;
  n_ins int := 0; n_adopt int := 0; n_can int := 0; n_dup int := 0; n_other int := 0; n_skip int := 0;
  c_src constant text := '네이버 예약'; c_by constant text := '네이버 예약 메일';
  v_today date := (now() at time zone 'Asia/Seoul')::date;
begin
  for r in select x from jsonb_array_elements(coalesce(p_rows,'[]'::jsonb)) x order by x->>'received_at' nulls last loop
    v_id := nullif(btrim(coalesce(r->>'msg_id','')),'');
    if v_id is null then n_skip := n_skip + 1; continue; end if;
    -- 같은 메일은 한 번만. 다만 전에 처리하지 못하고 원문만 남긴 메일은 다시 넣으면 처리한다.
    v_old := null;
    select m.result into v_old from raw.booking_mail m where m.msg_id = v_id;
    if v_old is not null and v_old not in ('not_confirm','skipped','cancel_no_match') then n_dup := n_dup + 1; continue; end if;
    begin v_recv := (r->>'received_at')::timestamptz; exception when others then v_recv := null; end;
    v_recv := coalesce(v_recv, now());
    p := core.f_booking_parse(r->>'subject', r->>'raw');
    v_kind := p->>'kind'; v_name := p->>'name'; v_ref := p->>'ref';
    v_day := (p->>'day')::date; v_tm := (p->>'time')::time;
    v_gid := null; v_gcan := null; v_gday := null; v_gtm := null; v_note := false;

    if v_kind = 'cancel' then
      if v_ref is null then
        v_res := 'skipped'; n_skip := n_skip + 1;
      else
        select s.id, s.canceled_at, s.day, s.tm into v_gid, v_gcan, v_gday, v_gtm
          from core.signage_guest s where s.src = c_src and s.ref = v_ref;
        if v_gid is null and v_day is not null and v_name is not null then
          -- 예약번호가 붙지 않은 줄(담당자가 손으로 넣은 예약)을 같은 날 · 가린 이름으로 찾는다
          select s.id, s.canceled_at, s.day, s.tm into v_gid, v_gcan, v_gday, v_gtm from core.signage_guest s
           where s.src = c_src and s.ref is null and s.consult_id is null and s.day = v_day
             and (s.tm is null or v_tm is null or s.tm = v_tm)
             and replace(s.name,' ','') like replace(replace(replace(v_name,'%',''),'_',''),'○','_')
           order by s.id limit 1;
        end if;
        if v_gid is null then
          v_res := 'cancel_no_match'; n_skip := n_skip + 1;             -- 명단에 없는 예약의 취소 — 기록만
        elsif v_gcan is not null then
          v_res := 'duplicate_cancel'; n_dup := n_dup + 1;              -- 이미 취소로 표시된 예약
        else
          update core.signage_guest s set hidden = true, canceled_at = coalesce((p->>'canceled_at')::timestamptz, v_recv),
                 ref = coalesce(s.ref, v_ref), product = coalesce(s.product, p->>'product'), place = coalesce(s.place, p->>'place'),
                 applied_at = coalesce(s.applied_at, (p->>'applied_at')::timestamptz), updated_by = c_by, updated_at = now()
           where s.id = v_gid;
          v_res := 'canceled'; n_can := n_can + 1; v_note := true;
          v_day := coalesce(v_day, v_gday); v_tm := coalesce(v_tm, v_gtm);
        end if;
      end if;

    elsif v_kind <> 'confirm' then
      v_res := 'not_confirm'; n_other := n_other + 1;                   -- 확정·취소가 아닌 메일(변경 등) — 원문만 남긴다

    elsif v_ref is null or v_day is null or v_name is null then
      v_res := 'skipped'; n_skip := n_skip + 1;

    else
      select s.id into v_gid from core.signage_guest s where s.src = c_src and s.ref = v_ref;
      if v_gid is not null then
        v_res := 'duplicate_ref'; n_dup := n_dup + 1;                   -- 같은 예약번호가 이미 명단에 있다 — 그대로 둔다
      else
        -- 담당자가 같은 예약을 손으로 먼저 넣었으면(같은 날 · 네이버 예약 · 가린 이름과 맞음) 그 줄에 붙인다 — 두 줄이 되지 않게.
        select s.id into v_gid from core.signage_guest s
         where s.src = c_src and s.ref is null and s.consult_id is null and s.day = v_day
           and (s.tm is null or v_tm is null or s.tm = v_tm)
           and replace(s.name,' ','') like replace(replace(replace(v_name,'%',''),'_',''),'○','_')
         order by s.id limit 1;
        if v_gid is not null then
          update core.signage_guest s set ref = v_ref, tm = coalesce(s.tm, v_tm), product = p->>'product', place = p->>'place',
                 applied_at = (p->>'applied_at')::timestamptz, mail_id = v_id, updated_at = now()
           where s.id = v_gid;
          v_res := 'adopted'; n_adopt := n_adopt + 1; v_note := true;
        else
          insert into core.signage_guest(day, name, src, tm, sort, created_by, updated_by, product, place, applied_at, ref, mail_id)
          values (v_day, v_name, c_src, v_tm,
                  coalesce((select max(sort) + 1 from core.signage_guest where day = v_day and consult_id is null), 0),
                  c_by, c_by, p->>'product', p->>'place', (p->>'applied_at')::timestamptz, v_ref, v_id)
          returning id into v_gid;
          v_res := 'inserted'; n_ins := n_ins + 1; v_note := true;
        end if;
        -- 이 확정 메일보다 늦은 취소 메일이 먼저 들어와 있었으면(순서가 뒤바뀐 경우) 바로 취소로 표시한다
        select max(coalesce((m.parsed->>'canceled_at')::timestamptz, m.received_at)) into v_late
          from raw.booking_mail m where m.kind = 'cancel' and m.parsed->>'ref' = v_ref and m.msg_id <> v_id and m.received_at >= v_recv;
        if v_late is not null then
          update core.signage_guest s set hidden = true, canceled_at = v_late, updated_at = now() where s.id = v_gid;
          v_res := v_res || '_canceled'; v_note := false;
        end if;
      end if;
    end if;

    insert into raw.booking_mail(msg_id, received_at, subject, kind, raw, parsed, result, guest_id)
    values (v_id, v_recv, left(r->>'subject', 200), v_kind, left(replace(coalesce(r->>'raw',''), chr(13), ''), 6000), p, v_res, v_gid)
    on conflict (msg_id) do update set kind = excluded.kind, parsed = excluded.parsed, result = excluded.result,
                                       guest_id = excluded.guest_id, at = now();

    -- 잔디 카드 — 예약일이 아직 안 지난 예약만 (옛 메일을 대조로 받았을 때 카드가 쏟아지지 않게) · 실패해도 반영은 그대로
    if v_note and v_day is not null and v_day >= v_today then
      begin
        perform core.f_notify(case when v_res = 'canceled' then 'booking.cancel' else 'booking.confirm' end, jsonb_build_object(
          'name', coalesce(v_name, ''), 'product', coalesce(p->>'product', '-'), 'when', core.f_booking_when(v_day, v_tm),
          'place', coalesce(p->>'place', ''),
          'applied', coalesce(to_char((p->>'applied_at')::timestamptz at time zone 'Asia/Seoul', 'FMMM/FMDD HH24:MI'), '-'),
          'canceled', to_char(coalesce((p->>'canceled_at')::timestamptz, v_recv) at time zone 'Asia/Seoul', 'FMMM/FMDD HH24:MI'),
          'ref', coalesce(v_ref, '')));
      exception when others then null;
      end;
    end if;

    v_out := v_out || jsonb_build_object('msg_id', v_id, 'result', v_res, 'name', v_name,
                                         'day', v_day, 'time', p->>'time', 'product', p->>'product',
                                         'subject', left(r->>'subject', 60));
  end loop;
  insert into core.heartbeat (key, at, note) values ('gmail_booking', now(), 'GAS 예약 메일')
    on conflict (key) do update set at = now(), note = excluded.note;
  return jsonb_build_object('ok', true, 'inserted', n_ins, 'adopted', n_adopt, 'canceled', n_can, 'duplicate', n_dup,
                            'other', n_other, 'skipped', n_skip, 'rows', v_out);
end $$;
revoke all on function core.f_booking_ingest(jsonb) from public;

-- ─── 4. 잔디 규칙 2개 — 처음엔 테스트 방 ───
insert into core.notify_rule (code, label, event, channel_code, enabled, template, cond, note, sort, connect, color)
select v.code, v.label, v.event, 'jandi_test', true, v.template, '{}'::jsonb, v.note, v.sort, v.connect::jsonb, v.color
  from (values
    ('booking_confirm', '네이버 예약 확정', 'booking.confirm', '📅 네이버 예약 확정 · {name} 고객님 · {when} 방문',
     '네이버 예약 확정 메일이 방문 예약 명단에 올라갈 때마다 (mvp_341 · 처음엔 테스트 방 — 확인 뒤 문의 방으로)', 62,
     '[{"title":"📦 예약상품","description":"{product}"},{"title":"🕒 방문 예약일시","description":"{when} · {place}"},{"title":"📝 신청","description":"{applied} 신청 · 네이버 예약 · 예약번호 {ref}"},{"title":"📋 명단","description":"[방문 예약 명단 보기](https://db.samsungat.co.kr/store)"}]',
     '#03A94D'),
    ('booking_cancel', '네이버 예약 취소', 'booking.cancel', '❌ 네이버 예약 취소 · {name} 고객님 · {when} 예약',
     '네이버 예약 취소 메일로 명단의 예약이 취소로 바뀔 때마다 (mvp_341 · 처음엔 테스트 방 — 확인 뒤 문의 방으로)', 63,
     '[{"title":"📦 예약상품","description":"{product}"},{"title":"🕒 취소된 방문 예약","description":"{when} · {place}"},{"title":"📝 취소","description":"{canceled} 취소 · {applied} 신청 · 예약번호 {ref}"},{"title":"📋 명단","description":"명단에 예약 취소로 표시하고 매장 화면에서 내렸습니다 · [방문 예약 명단 보기](https://db.samsungat.co.kr/store)"}]',
     '#B42318')
  ) v(code, label, event, template, note, sort, connect, color)
 where not exists (select 1 from core.notify_rule r where r.code = v.code);

-- ─── 5. 명단을 읽는 함수 2개에 '취소' 표시 (원본 백업 · 부분 치환 · 지점마다 1개인지 확인) ───
insert into core.fn_src_backup (fn, args, tag, src)
select ns.nspname || '.' || p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')', pg_get_function_arguments(p.oid),
       'before mvp_341', pg_get_functiondef(p.oid)
  from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace
 where (ns.nspname, p.proname) in (('core','f_signage_list'), ('public','fn_store_visits'));

do $outer$
declare v_def text; i int; n int;
  olds text[] := array[
    $o$null::timestamptz applied_at, null::text ref$o$,
    $o$g.applied_at, g.ref$o$,
    $o$'ref',ref)$o$ ];
  news text[] := array[
    $n$null::timestamptz applied_at, null::text ref, null::timestamptz canceled_at$n$,
    $n$g.applied_at, g.ref, g.canceled_at$n$,
    $n$'ref',ref,'canceled',canceled_at is not null)$n$ ];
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
declare v_def text; n int;
  v_old text := $o$'ref',g.ref)$o$;
  v_new text := $n$'ref',g.ref,'canceled',g.canceled_at is not null)$n$;
begin
  select pg_get_functiondef(p.oid) into v_def from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace
   where ns.nspname = 'public' and p.proname = 'fn_store_visits';
  n := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
  if n <> 1 then raise exception 'fn_store_visits 지점 %개', n; end if;
  execute replace(v_def, v_old, v_new);   -- create or replace → 권한 그대로
end $outer$;

-- ─── 6. 확인 · 적용 뒤 한 일 (따로 보낸 호출) ───
--   · 저장 없는 시험(가짜 이름 · 규칙을 그 안에서만 꺼 카드가 안 나가게 · raise 로 되돌림): 확정 → 취소 → 명단 hidden·canceled ·
--     같은 취소 메일 다시 → 중복 · 예약번호 없는 줄 취소(손으로 넣은 줄) · 명단에 없는 예약의 취소 → cancel_no_match · 순서가 뒤바뀐 확정.
--   · 잔디 테스트 방에 가짜 이름으로 확정·취소 카드 한 장씩.
--   · 12-02 18:33 실제 취소 메일(전에 원문만 남김)을 다시 넣어 그 예약을 취소로 표시.
--   · mvp_341b: 네이버가 직접 보낸 메일의 글자 본문에는 '<!-- 예약 상품 정보 -->' 같은 주석이 그대로 들어 있어 예약상품이 '정보 -->' 로 읽혔다
--     (12-03 자동으로 들어온 예약 1건) → 풀기 전에 주석을 걷어내고 그 줄의 상품명을 원문에서 다시 읽어 고쳤다.
--   · 2026-12-03 사용자 확인 뒤 문의 방으로: update core.notify_rule set channel_code = 'jandi_crm' where code in ('booking_confirm','booking_cancel');
--     그 자리에서 예약일이 안 지난 메일 3통(12/6 14:00 확정 · 같은 예약 취소 · 12/6 12:00 확정)을 받은 순서대로 문의 방에 카드로 보냄(HTTP 200 × 3).
