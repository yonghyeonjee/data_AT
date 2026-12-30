-- mvp_458 · 광고비 현황을 잔디 발신 웹훅(/광고비)으로 바로 조회  (2026-12-30)
-- "어쨋든 발신 웹훅으로 현황을 바로 조회할 수 있게"
--   시트 '홈페이지 문의_광고비' 의 report_monthly 를 Apps Script(tools/gas/ad_report_push.gs)가 1시간마다 보내 준다
--     → public.fn_ad_report_ingest(p_key, p_ym, p_rows, p_meta)   · 키 core.api_key 'ad_report'
--   잔디에서 /광고비 를 치면 잔디가 Edge Function `ad-hook?k=<키>` 를 부른다 (tools/edge/ad-hook.ts)
--     → public.fn_ad_hook(p_key, p_body, p_meta) (service_role 만)  · 키 core.api_key 'ad_hook'
--     → core.f_ad_status('' | '2611' | '11월' | '지난달') 이 잔디 답장 모양(body · connectColor · connectInfo)을 만든다
--   받은 요청은 raw.webhook_log (hook 'ad_status') 에 남는다 — 잔디 토큰 · 쓴 사람 메일 · 전화는 남기지 않는다.
--     ok 를 넣으면서 한 번에 insert 한다 (ok 를 나중에 update 하면 trg_webhook_log_alert 가 잔디 알림을 보낸다).
--   키 값은 저장소에 없다 (_secrets.local.md).  문자 한 통 · 잔디 알림 하나도 보내지 않는다(물은 사람에게 답만 돌려준다).
--   문자 비용은 시트에 아직 없을 때 데이터센터 발송 완료 알림(core.notify_log sms_done%)의 비용 합으로 보여 준다
--     — 광고비 시트가 쓰는 것과 같은 방법 (11월 104,147원 일치).

create table if not exists core.ad_report (
  ym        text        not null,          -- '2612'
  seq       int         not null,          -- 시트 report_monthly 의 줄 순서
  channel   text        not null,          -- 채널 (네이버(pcnik)-홈페이지 · 구글 · META · 문자 · Tool · 광고비 총계 …)
  kind      text,                          -- 유형 (파워링크 · 소계 · ADVoost …)
  cost      numeric,
  clicks    numeric,
  conv      numeric,
  conv_amt  numeric,
  note      text,
  built     text,                          -- 시트가 그 줄을 만든 때
  gen       bigint      not null,          -- 보낸 묶음 번호 — ad_report_meta.gen 과 같은 줄만 살아 있는 줄
  synced_at timestamptz not null default now(),
  primary key (ym, seq)
);
create table if not exists core.ad_report_meta (
  ym             text primary key,
  gen            bigint      not null,
  n              int,
  last_collected date,                     -- 네이버 자동 수집이 끝난 마지막 날 (시트 config LAST_COLLECTED)
  sheet_url      text,                     -- '월별 보고' 탭 주소 (시트가 보내 준다 · 저장소에는 적지 않는다)
  synced_at      timestamptz not null default now()
);
alter table core.ad_report      enable row level security;
alter table core.ad_report_meta enable row level security;

create or replace function core.f_ad_num(p text)
 returns numeric language sql immutable
 set search_path to 'pg_catalog'
as $function$
  select nullif(regexp_replace(coalesce(p,''), '[^0-9.\-]', '', 'g'), '')::numeric
$function$;

create or replace function core.f_ad_won(p numeric)
 returns text language sql immutable
 set search_path to 'pg_catalog'
as $function$
  select btrim(to_char(round(coalesce(p,0)), 'FM999,999,999,990'))
$function$;

-- 그 달 줄을 통째로 새로 받는다 · 예전 묶음의 남은 줄은 gen 이 달라 읽히지 않는다
create or replace function core.f_ad_report_put(p_ym text, p_rows jsonb, p_meta jsonb default '{}'::jsonb)
 returns jsonb language plpgsql security definer
 set search_path to 'pg_catalog', 'public'
as $function$
declare v_gen bigint := (extract(epoch from clock_timestamp()) * 1000)::bigint; v_i int := 0; r jsonb;
begin
  if coalesce(p_ym,'') !~ '^\d{4}$' or p_rows is null or jsonb_typeof(p_rows) <> 'array'
     or jsonb_array_length(p_rows) = 0 or jsonb_array_length(p_rows) > 400 then
    return jsonb_build_object('ok', false, 'reason', 'shape');
  end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    v_i := v_i + 1;
    insert into core.ad_report (ym, seq, channel, kind, cost, clicks, conv, conv_amt, note, built, gen, synced_at)
    values (p_ym, v_i, left(coalesce(r->>'channel',''), 80), left(r->>'kind', 80),
            core.f_ad_num(r->>'cost'), core.f_ad_num(r->>'clicks'), core.f_ad_num(r->>'conv'), core.f_ad_num(r->>'conv_amt'),
            left(nullif(r->>'note',''), 300), left(r->>'built', 40), v_gen, now())
    on conflict (ym, seq) do update set channel = excluded.channel, kind = excluded.kind, cost = excluded.cost,
      clicks = excluded.clicks, conv = excluded.conv, conv_amt = excluded.conv_amt, note = excluded.note,
      built = excluded.built, gen = excluded.gen, synced_at = excluded.synced_at;
  end loop;
  insert into core.ad_report_meta (ym, gen, n, last_collected, sheet_url, synced_at)
  values (p_ym, v_gen, v_i, core.f_dt(p_meta->>'last_collected'), left(nullif(p_meta->>'sheet_url',''), 300), now())
  on conflict (ym) do update set gen = excluded.gen, n = excluded.n,
    last_collected = coalesce(excluded.last_collected, core.ad_report_meta.last_collected),
    sheet_url = coalesce(excluded.sheet_url, core.ad_report_meta.sheet_url), synced_at = excluded.synced_at;
  return jsonb_build_object('ok', true, 'ym', p_ym, 'rows', v_i);
end $function$;
revoke all on function core.f_ad_report_put(text, jsonb, jsonb) from public, anon, authenticated;

-- 시트(Apps Script) → 데이터센터
create or replace function public.fn_ad_report_ingest(p_key text, p_ym text, p_rows jsonb, p_meta jsonb default '{}'::jsonb)
 returns jsonb language plpgsql security definer
 set search_path to 'pg_catalog', 'public'
as $function$
begin
  if not core.f_api_ok('ad_report', p_key) then raise exception '키가 맞지 않습니다' using errcode = '42501'; end if;
  return core.f_ad_report_put(p_ym, p_rows, p_meta);
end $function$;
revoke all on function public.fn_ad_report_ingest(text, text, jsonb, jsonb) from public;
grant execute on function public.fn_ad_report_ingest(text, text, jsonb, jsonb) to anon, authenticated, service_role;

-- 살아 있는 줄 + 묶음 이름
--   grp   = 네이버 / Tool / 그 밖은 채널 이름('-' 앞)
--   acct  = 네이버 계정 (pcnik · p몰 · 시흥몰)
--   is_sum = 소계 · 합계 줄 (더할 때 뺀다)
create or replace function core.f_ad_rows(p_ym text)
 returns table (seq int, channel text, kind text, grp text, acct text, adv boolean, is_sum boolean,
                cost numeric, clicks numeric, conv numeric, conv_amt numeric, note text)
 language sql stable
 set search_path to 'pg_catalog'
as $function$
  select r.seq, r.channel, r.kind,
         case when r.channel like '네이버%' then '네이버' when r.channel = 'Tool' then 'Tool'
              else split_part(r.channel, '-', 1) end,
         (regexp_match(r.channel, '^네이버\(([^)]+)\)'))[1],
         coalesce(r.kind,'') ilike 'advoost%',
         (coalesce(r.kind,'') = '소계' or r.channel in ('네이버 합계','Tool 합계','총계') or r.channel like '%광고비 총계'),
         coalesce(r.cost,0), coalesce(r.clicks,0), coalesce(r.conv,0), coalesce(r.conv_amt,0), r.note
    from core.ad_report r
    join core.ad_report_meta m on m.ym = r.ym and m.gen = r.gen
   where r.ym = p_ym
$function$;

-- 잔디 답장 만들기 · p_arg = '' 이번 달 / '2611' / '11월' / '지난달'
create or replace function core.f_ad_status(p_arg text default '')
 returns jsonb language plpgsql stable security definer
 set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_now   timestamp := now() at time zone 'Asia/Seoul';
  v_this  date := date_trunc('month', v_now)::date;
  v_d     date := v_this;
  v_arg   text := btrim(coalesce(p_arg, ''));
  v_ym    text; v_pym text; v_mm int; v_mon int; v_pmon int;
  v_meta  core.ad_report_meta; v_pmeta core.ad_report_meta;
  v_total numeric; v_all numeric; v_tool numeric; v_ptotal numeric; v_pall numeric; v_ptool numeric;
  v_ncost numeric; v_nclk numeric; v_nconv numeric; v_namt numeric; v_adv numeric;
  v_prog  boolean; v_info jsonb := '[]'::jsonb; v_body text; v_t text; v_has_sms boolean;
  v_sms   numeric; v_smsn int;
begin
  if v_arg ~ '^\d{4}$' and substr(v_arg, 3, 2)::int between 1 and 12 then
    v_d := to_date('20' || v_arg || '01', 'YYYYMMDD');
  elsif v_arg ~ '(지난|저번|전)\s*달|전월' then
    v_d := (v_this - interval '1 month')::date;
  elsif v_arg ~ '\d{1,2}\s*월' then
    v_mm := (regexp_match(v_arg, '(\d{1,2})\s*월'))[1]::int;
    if v_mm between 1 and 12 then
      v_d := make_date(extract(year from v_this)::int, v_mm, 1);
      if v_d > v_this then v_d := (v_d - interval '1 year')::date; end if;
    end if;
  end if;
  v_ym   := to_char(v_d, 'YYMM');
  v_pym  := to_char(v_d - interval '1 month', 'YYMM');
  v_mon  := extract(month from v_d)::int;
  v_pmon := extract(month from v_d - interval '1 month')::int;
  select * into v_meta  from core.ad_report_meta where ym = v_ym;
  select * into v_pmeta from core.ad_report_meta where ym = v_pym;

  if v_meta.ym is null then
    select string_agg(substr(ym, 3, 2)::int || '월', ' · ' order by ym) into v_t
      from (select ym from core.ad_report_meta order by ym desc limit 12) a;
    return jsonb_build_object(
      'body', format('[광고비 현황] %s월 자료가 데이터센터에 없습니다.', v_mon)
              || case when v_t is not null then E'\n볼 수 있는 달: ' || v_t else E'\n시트에서 아직 한 번도 받지 못했습니다.' end,
      'connectColor', '#9E9E9E');
  end if;

  select max(cost) filter (where channel like '%광고비 총계'), max(cost) filter (where channel = '총계'),
         max(cost) filter (where channel = 'Tool 합계'),
         coalesce(bool_or(channel = '총계' and coalesce(note,'') like '%진행중%'), false),
         max(cost) filter (where channel = '네이버 합계'), max(clicks) filter (where channel = '네이버 합계'),
         max(conv) filter (where channel = '네이버 합계'), max(conv_amt) filter (where channel = '네이버 합계'),
         sum(cost) filter (where adv and not is_sum),
         coalesce(bool_or(grp = '문자' and not is_sum and cost > 0), false)
    into v_total, v_all, v_tool, v_prog, v_ncost, v_nclk, v_nconv, v_namt, v_adv, v_has_sms
    from core.f_ad_rows(v_ym);
  if v_total is null then
    select sum(cost) into v_total from core.f_ad_rows(v_ym) where not is_sum and grp <> 'Tool';
  end if;
  if v_tool is null then
    select sum(cost) into v_tool from core.f_ad_rows(v_ym) where not is_sum and grp = 'Tool';
  end if;
  v_prog := v_prog or v_ym = to_char(v_this, 'YYMM');

  -- ① 네이버
  if coalesce(v_ncost, 0) > 0 then
    select string_agg(acct || ' ' || core.f_ad_won(c), ' · ' order by c desc) into v_t
      from (select acct, sum(cost) c from core.f_ad_rows(v_ym)
             where grp = '네이버' and not is_sum and acct is not null group by acct having sum(cost) > 0) a;
    v_info := v_info || jsonb_build_object(
      'title', '네이버 ' || core.f_ad_won(v_ncost) || '원',
      'description', coalesce(v_t, '')
        || E'\n클릭 ' || core.f_ad_won(v_nclk) || ' · 전환 ' || core.f_ad_won(v_nconv)
        || ' · 전환매출 ' || core.f_ad_won(v_namt) || '원 · ROAS ' || core.f_ad_won(v_namt / v_ncost * 100) || '%'
        || case when coalesce(v_adv, 0) > 0 then E'\nADVoost ' || core.f_ad_won(v_adv) || '원 포함' else '' end);
  end if;

  -- ② 그 밖의 광고비 (구글 · META · 문자 …)
  select string_agg(grp || ' ' || core.f_ad_won(c), ' · ' order by c desc) into v_t
    from (select grp, sum(cost) c from core.f_ad_rows(v_ym)
           where not is_sum and grp not in ('네이버', 'Tool') group by grp having sum(cost) > 0) a;
  if v_t is not null then
    v_info := v_info || jsonb_build_object('title', '그 밖의 광고비', 'description', v_t);
  end if;
  if coalesce(v_tool, 0) > 0 then
    v_info := v_info || jsonb_build_object('title', 'Tool ' || core.f_ad_won(v_tool) || '원',
      'description', '광고비 총계에는 안 들어가고 총계에만 들어갑니다');
  end if;

  -- ③ 지난달엔 있었는데 이 달엔 아직 0 인 것
  if v_pmeta.ym is not null then
    select string_agg(p.g || ' ' || core.f_ad_won(p.pc), ' · ' order by (p.g = 'Tool'), p.pc desc) into v_t
      from (select case when adv then '네이버 ADVoost' else grp end g, sum(cost) pc
              from core.f_ad_rows(v_pym) where not is_sum and (grp <> '네이버' or adv)
             group by 1 having sum(cost) > 0) p
      left join (select case when adv then '네이버 ADVoost' else grp end g, sum(cost) cc
                   from core.f_ad_rows(v_ym) where not is_sum and (grp <> '네이버' or adv) group by 1) c on c.g = p.g
     where coalesce(c.cc, 0) = 0;
    if v_t is not null then
      v_info := v_info || jsonb_build_object(
        'title', case when v_prog then '아직 안 들어온 것' else v_pmon || '월엔 있었고 이 달엔 없는 것' end,
        'description', v_t || format(' (%s월 금액)', v_pmon));
    end if;
  end if;

  -- ④ 문자 — 시트에 아직 없으면 데이터센터 발송 완료 알림의 비용 합 (부가세 포함)
  if not v_has_sms then
    select count(*), sum(replace(x.m, ',', '')::numeric) into v_smsn, v_sms
      from (select (regexp_match(coalesce(l.message,'') || ' ' || coalesce(l.body::text,''),
                                 '([0-9][0-9,\.]*)원 ?\(부가세 포함\)'))[1] m
              from core.notify_log l
             where l.rule_code like 'sms_done%' and l.ok
               and l.at >= (v_d::timestamp at time zone 'Asia/Seoul')
               and l.at <  ((v_d + interval '1 month')::timestamp at time zone 'Asia/Seoul')) x
     where x.m is not null;
    if coalesce(v_sms, 0) > 0 then
      v_info := v_info || jsonb_build_object(
        'title', '문자 약 ' || core.f_ad_won(v_sms) || '원 (시트에는 아직 없음)',
        'description', format('데이터센터 발송 완료 알림 %s건의 비용 합 · 부가세 포함 · 위 금액에는 안 들어 있습니다', v_smsn));
    end if;
  end if;

  -- ⑤ 지난달
  if v_pmeta.ym is not null then
    select max(cost) filter (where channel like '%광고비 총계'), max(cost) filter (where channel = '총계'),
           max(cost) filter (where channel = 'Tool 합계')
      into v_ptotal, v_pall, v_ptool from core.f_ad_rows(v_pym);
    if v_ptotal is not null then
      v_info := v_info || jsonb_build_object(
        'title', format('지난달(%s월) 광고비 총계 %s원', v_pmon, core.f_ad_won(v_ptotal)),
        'description', case when coalesce(v_ptool, 0) > 0 and v_pall is not null
                            then 'Tool 포함 ' || core.f_ad_won(v_pall) || '원' else '한 달 전체 금액' end);
    end if;
  end if;

  v_body := format('[광고비 현황] %s월 %s', v_mon, case when v_prog then '(진행 중)' else '(확정)' end)
    || case when v_prog and v_meta.last_collected is not null
            then ' · 네이버 ' || to_char(v_meta.last_collected, 'MM-DD') || ' 까지 수집' else '' end
    || E'\n' || case when v_prog then '지금까지 ' else '광고비 총계 ' end || '**' || core.f_ad_won(v_total) || '원**'
    || case when coalesce(v_tool, 0) > 0
            then ' · Tool 포함 ' || core.f_ad_won(coalesce(v_all, v_total + v_tool)) || '원' else '' end
    || E'\n' || case when v_meta.sheet_url is not null then '[월별 보고 시트 열기](' || v_meta.sheet_url || ') · ' else '' end
    || '시트에서 받은 때 ' || to_char(v_meta.synced_at at time zone 'Asia/Seoul', 'MM-DD HH24:MI')
    || E'\n다른 달은 뒤에 붙여서: 지난달 · ' || v_pmon || '월';

  return jsonb_build_object('body', v_body,
    'connectColor', case when v_prog then '#FAC11B' else '#2E7D32' end,
    'connectInfo', v_info);
end $function$;
revoke all on function core.f_ad_status(text) from public, anon, authenticated;

-- 잔디 발신 웹훅 → Edge Function ad-hook → 여기
create or replace function public.fn_ad_hook(p_key text, p_body jsonb, p_meta jsonb default '{}'::jsonb)
 returns jsonb language plpgsql security definer
 set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_keep  jsonb := jsonb_strip_nulls(jsonb_build_object(
            'keyword', left(p_body->>'keyword', 40), 'data', left(p_body->>'data', 200),
            'roomName', left(p_body->>'roomName', 80), 'writer', left(p_body#>>'{writer,name}', 40),
            'platform', left(p_body->>'platform', 20), 'createdAt', left(p_body->>'createdAt', 40)));
  v_reply jsonb; v_err text;
begin
  if not core.f_api_ok('ad_hook', p_key) then
    insert into raw.webhook_log (hook, ok, dry, ip, ua, ctype, body, error)
    values ('ad_status', false, false, left(p_meta->>'ip', 64), left(p_meta->>'ua', 200), left(p_meta->>'ctype', 80), v_keep, 'key');
    return jsonb_build_object('ok', false, 'reason', 'key');
  end if;
  begin
    v_reply := core.f_ad_status(coalesce(p_body->>'data', ''));
  exception when others then
    v_err := left(sqlerrm, 300);
  end;
  insert into raw.webhook_log (hook, ok, dry, ip, ua, ctype, body, result, error)
  values ('ad_status', v_err is null, false, left(p_meta->>'ip', 64), left(p_meta->>'ua', 200), left(p_meta->>'ctype', 80),
          v_keep, jsonb_build_object('line', split_part(coalesce(v_reply->>'body', ''), E'\n', 1)), v_err);
  return jsonb_build_object('ok', true, 'reply', coalesce(v_reply, jsonb_build_object(
    'body', '[광고비 현황] 지금은 만들지 못했습니다. 잠시 뒤 다시 불러 주세요.', 'connectColor', '#9E9E9E')));
end $function$;
revoke all on function public.fn_ad_hook(text, jsonb, jsonb) from public, anon, authenticated;
grant execute on function public.fn_ad_hook(text, jsonb, jsonb) to service_role;

-- 키 두 개 (값은 저장소에 없다 · 해시만)
insert into core.api_key (name, key_hash, note)
select v.name, v.key_hash, v.note
  from (values
    ('ad_report', '14b2a3a05a5485226b66519ed66fa683e98983623bbb720feb6ff32578c073aa', '광고비 시트 Apps Script → fn_ad_report_ingest (mvp_458)'),
    ('ad_hook',   '54e6e557dfe3904c1f793e719a313ea567ff209b95cac9e516c9c50784670542', '잔디 발신 웹훅 /광고비 → Edge ad-hook → fn_ad_hook (mvp_458)')
  ) v(name, key_hash, note)
 where not exists (select 1 from core.api_key k where k.name = v.name);
