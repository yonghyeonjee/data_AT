-- mvp_389 행운권 프로모션 정리 (2026-12-18 사용자)
--   · 부여 규칙 = 회차(ev.event.rules) 표 — 등록 1 · 상담 완료 2 · 구매 예약 2 · 구매 완료 3 (단계마다 받는 장수, 같은 단계는 한 달에 한 번)
--     → 12월에 받은 고객도 1월에 같은 단계를 다시 받는다 (1월에 고객 화면에 들어오면 '등록' 1장 자동)
--   · 행운권은 마케팅 수신 동의 고객 누구나 · 추첨 대상 = 세부 내용(관심 상품군 + 주소) 등록 + 삼성멤버십(DPS 고객 등록 확인) + 마케팅 동의
--     (ev.event.need 로 끄고 켬 · 추첨 fn_lucky_draw_run 이 대상만 뽑음)
--   · 주소는 삼성멤버십 등록에 필요 — ev.entrant.address 는 pii 로 암호화(가린 값만 표에)
--   · 고객 화면 [상담 신청] = 구독 문의 (행운권) 로 접수 · 순번 배정 · 잔디 카드 (inquiry.subscription 규칙)
--   · 상담 상태가 상담완료/판매완료가 되면 같은 번호의 참여 고객에게 상담 완료(·구매 완료) 행운권 자동
--   · 등록 경로(온라인·전화·카카오(테스트)·방문) ev.entrant.channel — 매장(방문)은 구독 문의를 만들지 않고 응대한 직원이 바로 상담·부여,
--     온라인·전화·카카오 고객만 [상담 신청]/[구독 문의로 넘기기] → 구독 문의 (행운권)
--   · 즉석뽑기(룰렛)·즉석 복권 흔적 정리 — fn_lucky_spin · fn_lucky_reveal 삭제, 확인 방식은 1회 추첨(draw)만
--   · 관리자 메뉴 이름 '행운 이벤트' → '프로모션 관리'

-- ── 1. 칸 ──
alter table ev.entrant add column if not exists channel text;
alter table ev.entrant add column if not exists interest text;
alter table ev.entrant add column if not exists address text;
alter table ev.entrant add column if not exists detail_at timestamptz;
alter table ev.entrant add column if not exists detail_by text;
alter table ev.entrant add column if not exists consult_id bigint;
alter table ev.entrant add column if not exists consult_at timestamptz;
alter table ev.ticket  add column if not exists stage text;
alter table ev.ticket  add column if not exists ym text;
alter table ev.event   add column if not exists rules jsonb;
alter table ev.event   add column if not exists need jsonb;

update ev.event set rules = '[{"code":"join","label":"등록","n":1,"on":true},
  {"code":"consult","label":"상담 완료","n":2,"on":true},
  {"code":"reserve","label":"구매 예약","n":2,"on":true},
  {"code":"buy","label":"구매 완료","n":3,"on":true}]'::jsonb where rules is null;
update ev.event set need = '{"detail":true,"member":true,"marketing":true}'::jsonb where need is null;
update ev.event set mode = 'draw' where mode <> 'draw' and drawn_at is null;

update ev.ticket set
  stage = case when reason in ('온라인 참여','매장 등록','매장 방문','멤버십 가입') then 'join'
               when reason like '%구매 예약%' then 'reserve' when reason like '%상담%' then 'consult' else 'join' end,
  ym = to_char(issued_at at time zone 'Asia/Seoul', 'YYYY-MM')
 where stage is null;

-- 주소도 암호화 (가린 값만 표에)
drop trigger if exists zz_pii_mask on ev.entrant;
create trigger zz_pii_mask before insert or update on ev.entrant for each row execute function pii.f_capture('id', 'phone:p,address:t');

insert into core.inq_channel(code, label, sort_no, is_etc, active, note, scope)
values ('lucky', '행운권 이벤트', 85, false, true, '고객 화면 /lucky/ [상담 신청] — 구독 문의 (행운권) (mvp_389)', 'out')
on conflict (code) do nothing;

-- 시험 번호의 구독 문의 (행운권) 잔디 카드 = 웹훅 확인 방(jandi_hook) (2026-12-18 사용자 「테스트는 이쪽으로」) · 카드 모양은 구독 문의 시험 규칙 그대로
insert into core.notify_rule(code, label, event, channel_code, enabled, template, cond, note, sort, connect, color)
select 'inquiry_lucky_test', '구독 문의 (행운권) · 시험', 'inquiry.lucky.test', 'jandi_hook', true, template, cond, '행운권 시험 번호 → 웹훅 확인 방 (mvp_389)', sort, connect, color
  from core.notify_rule where code = 'inquiry_subscription_test'
on conflict (code) do nothing;

-- 상담사 [문자 보내기] = 내 폰 문자앱 · 행운권 확인 링크 (관리자 › 문자 템플릿에서 고칠 수 있음)
insert into crm.sms_template(code, label, body, scope, is_ad, sort, active, note)
values ('lucky_link', '행운권 확인 링크',
'[삼성스토어 시흥]
{이름} 고객님, 행운권 등록 완료

▶ 내 행운권 확인
https://db.samsungat.co.kr/lucky/
(이름 · 휴대폰 번호로 확인)

· 1월 31일 추첨
· 추첨 대상: 세부 내용(관심 상품군 · 주소) + 삼성멤버십 회원 + 마케팅 동의
· 삼성멤버십 가입 시 휴대폰 인증이 필요하여 통화나 방문이 필요할 수 있습니다.', 'store', false, 15, true, '행운권 탭 · 상담 저장 후 [문자 보내기] (mvp_389)')
on conflict (code) do nothing;

update core.menu_item set label = '프로모션 관리', note = '행운권 추첨 · 참여 조건 · 부여 규칙 (mvp_389)' where code = 'lucky';

-- ── 2. 이번 달 · 규칙 ──
create or replace function ev.f_ym() returns text language sql stable as $$ select to_char(now() at time zone 'Asia/Seoul', 'YYYY-MM') $$;

create or replace function ev.f_rule(p_ev int, p_code text) returns jsonb
language sql stable security definer set search_path to 'pg_catalog', 'public' as $$
  select x from ev.event e, jsonb_array_elements(coalesce(e.rules,'[]'::jsonb)) x where e.id = p_ev and x->>'code' = p_code limit 1 $$;

-- 한 단계 행운권 주기 — 그 단계를 이번 달에 이미 받았으면 안 줌 · 마케팅 동의 없으면 안 줌 · 받은 번호들 돌려줌
create or replace function ev.f_grant(p_ent bigint, p_stage text, p_ref text, p_by text) returns int[]
language plpgsql security definer set search_path to 'pg_catalog', 'public' as $$
declare n ev.entrant; r jsonb; v_no int; nos int[] := '{}'; v_ym text := ev.f_ym();
begin
  select * into n from ev.entrant where id = p_ent for update;
  if n.id is null or not coalesce(n.marketing_ok, false) then return nos; end if;
  r := ev.f_rule(n.event_id, p_stage);
  if r is null then raise exception '부여 항목(%)이 이 회차에 없습니다', p_stage using errcode='22023'; end if;
  if not coalesce((r->>'on')::boolean, true) then return nos; end if;
  if exists (select 1 from ev.ticket t where t.entrant_id = n.id and t.stage = p_stage and t.ym = v_ym and t.void_at is null) then return nos; end if;
  for i in 1..greatest(coalesce((r->>'n')::int, 1), 0) loop
    v_no := ev.f_ticket_no(n.event_id);
    insert into ev.ticket(event_id, entrant_id, no, mode, reason, ref, issued_by, stage, ym)
    values (n.event_id, n.id, v_no, 'draw', coalesce(r->>'label', p_stage), nullif(left(coalesce(p_ref,''),80),''), p_by, p_stage, v_ym);
    nos := nos || v_no;
  end loop;
  return nos;
end $$;
revoke all on function ev.f_grant(bigint, text, text, text) from public;

-- 예전 이름 그대로 (고객 등록 · DPS 등록 완료 · 시험 초기화) = 이번 달 '등록'
create or replace function ev.f_welcome(p_ent bigint, p_by text, p_member boolean default null) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog', 'public' as $$
declare v_nos int[];
begin
  v_nos := ev.f_grant(p_ent, 'join', null, p_by);
  return jsonb_build_object('spin', 0, 'tickets', to_jsonb(v_nos), 'ticket', v_nos[1]);
end $$;

-- 추첨 대상 판단 — detail(관심 상품군·주소) · member(DPS 등록 확인 또는 직원 [DPS 등록 완료]) · marketing
create or replace function ev.f_ok(p_ent bigint) returns jsonb
language sql stable security definer set search_path to 'pg_catalog', 'public' as $$
  with z as (
    select n.*, coalesce(e.need, '{}'::jsonb) need,
           (n.dps_done_at is not null or coalesce((ev.f_dps(pii.f_get('ev.entrant', n.id::text, 'phone'))->>'reg')::boolean, false)) mem
      from ev.entrant n join ev.event e on e.id = n.event_id where n.id = p_ent)
  select jsonb_build_object('detail', detail_at is not null, 'member', mem, 'marketing', coalesce(marketing_ok,false),
    'ok', (detail_at is not null or not coalesce((need->>'detail')::boolean,true))
      and (mem or not coalesce((need->>'member')::boolean,true))
      and (coalesce(marketing_ok,false) or not coalesce((need->>'marketing')::boolean,true)))
  from z $$;

-- ── 3. 화면에 주는 한 사람 (즉석뽑기 칸 뺌 · 세부 내용 · 추첨 대상 · 이번 달 받은 단계) ──
create or replace function ev.f_me(p_ent bigint, p_staff boolean default false, p_full boolean default false) returns jsonb
language sql stable security definer set search_path to 'pg_catalog', 'public' as $$
  select jsonb_build_object(
    'id', n.id, 'name', n.name,
    'phone', case when p_full then pii.f_get('ev.entrant', n.id::text, 'phone') when p_staff then ev.f_mask_phone(pii.f_get('ev.entrant', n.id::text, 'phone')) else null end,
    'phone4', right(n.phone,4), 'memo', case when p_staff then n.memo end,
    'created_at', n.created_at, 'created_by', case when p_staff then n.created_by end, 'channel', n.channel,
    'member_answer', n.member_answer, 'privacy', n.privacy_at is not null, 'marketing_ok', n.marketing_ok, 'member_consent', n.member_consent,
    'self_reg', n.self_reg, 'consent_by', case when p_staff then n.consent_by end, 'consent_at', n.consent_at,
    'interest', n.interest, 'detail_at', n.detail_at,
    'address', case when p_full or p_staff then pii.f_get('ev.entrant', n.id::text, 'address') end,
    'consult_id', case when p_staff then n.consult_id end, 'consult_at', n.consult_at,
    'dps', case when p_staff then ev.f_dps(pii.f_get('ev.entrant', n.id::text, 'phone')) end,
    'dps_done_at', n.dps_done_at, 'dps_done_by', case when p_staff then n.dps_done_by end,
    'need', ev.f_ok(n.id),
    'got', (select coalesce(jsonb_agg(distinct t.stage), '[]'::jsonb) from ev.ticket t where t.entrant_id = n.id and t.ym = ev.f_ym() and t.void_at is null),
    'test', ev.f_is_test(n.id),
    'tickets', (select coalesce(jsonb_agg(jsonb_build_object('id',t.id,'no',t.no,'reason',t.reason,'stage',t.stage,'ym',t.ym,'ref',case when p_staff then t.ref end,
                       'issued_at',t.issued_at,'issued_by',case when p_staff then t.issued_by end,
                       'rank', case when e.drawn_at is not null then coalesce(t.draw_rank,0) end,
                       'label', (select x->>'label' from jsonb_array_elements(e.draw_prizes) x where e.drawn_at is not null and (x->>'rank')::int = t.draw_rank limit 1),
                       'redeemed_at',t.redeemed_at,'void',t.void_at is not null) order by t.issued_at, t.no),'[]'::jsonb)
                  from ev.ticket t where t.entrant_id=n.id and (p_staff or t.void_at is null))
  ) from ev.entrant n join ev.event e on e.id=n.event_id where n.id=p_ent $$;

create or replace function ev.f_pub(p_ev integer) returns jsonb
language sql stable security definer set search_path to 'pg_catalog', 'public' as $$
  select jsonb_build_object(
    'id', e.id, 'name', e.name, 'start_date', e.start_date, 'end_date', e.end_date, 'draw_date', e.draw_date,
    'mode', 'draw', 'today', ev.f_today(), 'ym', ev.f_ym(), 'open', e.keep_open or ev.f_today() between e.start_date and e.end_date, 'keep_open', e.keep_open,
    'rules', (select coalesce(jsonb_agg(jsonb_build_object('code',x->>'code','label',x->>'label','n',(x->>'n')::int)) filter (where coalesce((x->>'on')::boolean,true)),'[]'::jsonb)
                from jsonb_array_elements(coalesce(e.rules,'[]'::jsonb)) x),
    'need', coalesce(e.need,'{}'::jsonb),
    'draw_prizes', (select coalesce(jsonb_agg(jsonb_build_object('rank',(x->>'rank')::int,'label',x->>'label','sub',x->>'sub','img',x->>'img','qty',coalesce((x->>'qty')::int,1))
                                              order by (x->>'rank')::int),'[]'::jsonb)
                      from jsonb_array_elements(e.draw_prizes) x),
    'drawn', e.drawn_at is not null, 'drawn_at', e.drawn_at,
    'tickets', (select count(*) from ev.ticket t where t.event_id=e.id and t.void_at is null),
    'entrants', (select count(*) from ev.entrant n where n.event_id=e.id),
    'winners', case when e.drawn_at is null then '[]'::jsonb else (
        select coalesce(jsonb_agg(jsonb_build_object('rank',t.draw_rank,'no',t.no,'name',ev.f_mask_name(n.name),'phone4',right(n.phone,4),
                  'label',(select x->>'label' from jsonb_array_elements(e.draw_prizes) x where (x->>'rank')::int=t.draw_rank limit 1))
                  order by t.draw_rank, t.no),'[]'::jsonb)
          from ev.ticket t join ev.entrant n on n.id=t.entrant_id
         where t.event_id=e.id and t.draw_rank is not null and t.void_at is null) end
  ) from ev.event e where e.id = p_ev $$;

create or replace function ev.f_stats(p_ev integer) returns jsonb
language sql stable security definer set search_path to 'pg_catalog', 'public' as $$
  with n as (select n.*, ev.f_ok(n.id) ok from ev.entrant n where n.event_id = p_ev and not ev.f_is_test(n.id))
  select jsonb_build_object(
    'entrants', (select count(*) from n),
    'entrants_today', (select count(*) from n where (created_at at time zone 'Asia/Seoul')::date = ev.f_today()),
    'self_reg', (select count(*) from n where self_reg),
    'marketing_ok', (select count(*) from n where marketing_ok),
    'detail', (select count(*) from n where detail_at is not null),
    'member', (select count(*) from n where (ok->>'member')::boolean),
    'eligible', (select count(*) from n where (ok->>'ok')::boolean),
    'consult_req', (select count(*) from n where consult_id is not null),
    'dps_need', (select count(*) from n where (member_consent or member_answer='join') and not (ok->>'member')::boolean),
    'member_consent', (select count(*) from n where member_consent),
    'dps_done', (select count(*) from n where dps_done_at is not null),
    'by_channel', (select coalesce(jsonb_object_agg(k, c), '{}'::jsonb) from (select coalesce(channel, case when self_reg then '온라인' else '방문' end) k, count(*) c from n group by 1) z),
    'tickets', (select count(*) from ev.ticket t where t.event_id=p_ev and t.void_at is null and not ev.f_is_test(t.entrant_id)),
    'tickets_today', (select count(*) from ev.ticket t where t.event_id=p_ev and t.void_at is null and not ev.f_is_test(t.entrant_id) and (t.issued_at at time zone 'Asia/Seoul')::date = ev.f_today()),
    'tickets_eligible', (select count(*) from ev.ticket t join n on n.id = t.entrant_id where t.void_at is null and (n.ok->>'ok')::boolean),
    'by_month', (select coalesce(jsonb_object_agg(ym, s), '{}'::jsonb) from (
        select ym, jsonb_object_agg(stage, c) s from (select t.ym, coalesce(t.stage,'join') stage, count(*) c from ev.ticket t
          where t.event_id=p_ev and t.void_at is null and not ev.f_is_test(t.entrant_id) group by 1,2) a group by ym) b)
  ) $$;

-- ── 4. 고객 화면 ──
-- 조회 = 이번 달 '등록' 행운권이 아직 없으면 자동 (12월 고객이 1월에 들어오면 1월 등록 1장)
create or replace function public.fn_lucky_me(p_name text, p_phone text) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog', 'public' as $$
declare w record; e ev.event; v_new int[] := '{}';
begin
  select * into w from ev.f_who(p_name, p_phone);
  if w.err is not null then return jsonb_build_object('ok',false,'error',w.err); end if;
  select * into e from ev.event where id = ev.f_cur();
  if e.id is not null and e.drawn_at is null and (e.keep_open or ev.f_today() between e.start_date and e.end_date) then
    v_new := ev.f_grant(w.ent, 'join', null, '고객 화면');
  end if;
  return jsonb_build_object('ok',true,'event',ev.f_pub(ev.f_cur()),'me',ev.f_me(w.ent),'new',to_jsonb(v_new));
end $$;

-- 세부 내용 등록 (추첨 대상) — 관심 상품군 · 주소 · 삼성멤버십 · (마케팅 동의 추가)
create or replace function ev.f_detail_save(p_ent bigint, p_data jsonb, p_by text) returns void
language plpgsql security definer set search_path to 'pg_catalog', 'public' as $$
declare v_int text; v_adr text := btrim(regexp_replace(coalesce(p_data->>'address',''),'\s+',' ','g')); n ev.entrant; v_key char(16); v_ph text;
begin
  -- 세부 내용을 이미 등록했고 이번엔 멤버십·마케팅 동의만 보낸 경우
  if not (p_data ? 'interest') and v_adr = '' and exists (select 1 from ev.entrant where id = p_ent and detail_at is not null) then
    update ev.entrant set member_answer = coalesce(nullif(p_data->>'member_answer',''), member_answer),
           member_consent = coalesce((p_data->>'member_consent')::boolean, member_consent) where id = p_ent;
    if (p_data->>'marketing')::boolean then perform ev.f_consent_save(p_ent, jsonb_build_object('marketing', true), p_by); end if;
    return;
  end if;
  select string_agg(distinct btrim(x), ', ') into v_int
    from jsonb_array_elements_text(case when jsonb_typeof(p_data->'interest')='array' then p_data->'interest' else to_jsonb(regexp_split_to_array(coalesce(p_data->>'interest',''), '\s*,\s*')) end) x
   where btrim(x) <> '';
  if v_int is null then raise exception '관심 상품군을 하나 이상 골라 주세요' using errcode='22023'; end if;
  if char_length(v_adr) < 6 then raise exception '주소를 동·호수까지 적어 주세요 (삼성멤버십 등록에 필요)' using errcode='22023'; end if;
  update ev.entrant set interest = left(v_int, 300), address = left(v_adr, 200), detail_at = coalesce(detail_at, now()), detail_by = p_by,
         member_answer = coalesce(nullif(p_data->>'member_answer',''), member_answer),
         member_consent = coalesce((p_data->>'member_consent')::boolean, member_consent)
   where id = p_ent returning * into n;
  if (p_data->>'marketing')::boolean then perform ev.f_consent_save(p_ent, jsonb_build_object('marketing', true), p_by); end if;
  -- 고객 통합 표에도 주소 (비어 있을 때만)
  v_ph := pii.f_get('ev.entrant', n.id::text, 'phone');
  v_key := core.f_buyer_key(n.name, v_ph, null);
  if v_key is not null then
    update crm.customer set address = coalesce(nullif(address,''), left(v_adr,200)), updated_at = now()
     where buyer_key = v_key and coalesce(address,'') = '';
  end if;
end $$;
revoke all on function ev.f_detail_save(bigint, jsonb, text) from public;

create or replace function public.fn_lucky_detail(p_name text, p_phone text, p_data jsonb) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog', 'public' as $$
declare w record;
begin
  select * into w from ev.f_who(p_name, p_phone);
  if w.err is not null then return jsonb_build_object('ok',false,'error',w.err); end if;
  begin perform ev.f_detail_save(w.ent, p_data, '고객 화면');
  exception when sqlstate '22023' then return jsonb_build_object('ok',false,'error',sqlerrm); end;
  perform ev.f_grant(w.ent, 'join', null, '고객 화면');
  return jsonb_build_object('ok',true,'event',ev.f_pub(ev.f_cur()),'me',ev.f_me(w.ent));
end $$;

-- 구독 문의 (행운권) 접수 — 상담 1건 · 순번 배정(트리거) · 잔디 카드. 진행 중인 문의가 있으면 새로 안 만듦
create or replace function ev.f_consult_req(p_ent bigint, p_memo text, p_by text) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog', 'public' as $$
declare n ev.entrant; v_ph text; v_key char(16); v_test boolean; v_id bigint; v_hand text; v_ref text; v_new boolean; v_detail text; v_adr text;
begin
  select * into n from ev.entrant where id = p_ent for update;
  if n.id is null then raise exception '참여 고객을 찾지 못했습니다' using errcode='22023'; end if;
  if n.consult_id is not null and exists (select 1 from crm.consult c where c.id = n.consult_id and c.result in ('진행전','진행중','보류') and c.deleted_at is null) then
    return jsonb_build_object('ok',true,'already',true,'id',n.consult_id);
  end if;
  v_ph := pii.f_get('ev.entrant', n.id::text, 'phone');
  v_adr := pii.f_get('ev.entrant', n.id::text, 'address');
  v_test := ev.f_is_test(n.id);
  v_key := case when v_test then null else core.f_buyer_key(n.name, v_ph, null) end;
  v_ref := 'LK' || n.id || '-' || to_char(clock_timestamp() at time zone 'Asia/Seoul', 'YYMMDDHH24MISSMS');   -- 같은 초에 두 번이어도 안 겹치게
  v_detail := concat_ws(' | ', nullif(n.interest,''), nullif(array_to_string((regexp_split_to_array(coalesce(v_adr,''), '\s+'))[1:3], ' '),''),
                case n.member_answer when 'member' then '멤버십 회원' when 'no' then '멤버십 미가입' when 'join' then '멤버십 가입' when 'unknown' then '멤버십 모름' end,
                nullif(left(btrim(coalesce(p_memo,'')),100),''));
  if not v_test and v_key is not null then
    insert into crm.customer (buyer_key, name, phone, first_seen_at, last_seen_at, consent_marketing, consent_source, source_channels, address)
    values (v_key, n.name, v_ph, now(), now(), coalesce(n.marketing_ok,false), 'web', array['lucky'], nullif(left(coalesce(v_adr,''),200),''))
    on conflict (buyer_key) do update set last_seen_at = now(),
      consent_marketing = crm.customer.consent_marketing or excluded.consent_marketing,
      address = coalesce(nullif(crm.customer.address,''), excluded.address),
      source_channels = (select array_agg(distinct x) from unnest(coalesce(crm.customer.source_channels,'{}'::text[]) || excluded.source_channels) x);
  end if;
  insert into crm.consult (source, source_ref, consult_at, handler, customer_name, phone, buyer_key, inflow_route, interest_category,
      membership_status, result, content, consent_marketing, channel_code, type_code, type_codes, raw_payload)
  values ('web_subscription', v_ref, now(), case when v_test then '지용현' end, n.name, v_ph, v_key, '행운권 이벤트 (/lucky/)', left(n.interest,200),
      case n.member_answer when 'member' then '회원' when 'no' then '미가입' when 'join' then '가입 동의' end, '진행전',
      concat_ws(' / ', '구독 문의 (행운권) — 상담 완료 시 행운권 2장', case when n.interest is not null then '관심: '||n.interest end,
                case when v_adr is not null then '주소: '||v_adr end, nullif(left(btrim(coalesce(p_memo,'')),300),'')),
      coalesce(n.marketing_ok,false), 'lucky', 'subscribe', array['subscribe'], jsonb_build_object('lucky_entrant', n.id, 'by', p_by))
  returning id, handler into v_id, v_hand;
  update ev.entrant set consult_id = v_id, consult_at = now() where id = n.id;
  perform core.f_notify(case when v_test then 'inquiry.lucky.test' else 'inquiry.subscription' end, jsonb_build_object(
    'id', v_id, 'name', case when v_test then '🧪 테스트 · ' else '' end || n.name, 'kind', '구독 문의 (행운권)', 'icon', '🍀',
    'phone', regexp_replace(v_ph, '^(\d{3})(\d{3,4})(\d{4})$', '\1-\2-\3'),
    'handler', coalesce(v_hand,'미배정') || case when v_test then ' (테스트)' else '' end,
    'reassign', coalesce((select ' (같은 고객이 다시 문의 · 앞 문의 담당자에게 · 순번 그대로)' from crm.consult k where k.id = v_id and k.notes like '%같은 담당자에게 배정%'), ''),
    'detail', coalesce(nullif(v_detail,''), '행운권 이벤트 고객'), 'ref', v_ref));
  return jsonb_build_object('ok',true,'already',false,'id',v_id,'handler',v_hand);
end $$;
revoke all on function ev.f_consult_req(bigint, text, text) from public;

create or replace function public.fn_lucky_consult(p_name text, p_phone text, p_data jsonb default '{}'::jsonb) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog', 'public' as $$
declare w record; v_ip text; r jsonb;
begin
  select * into w from ev.f_who(p_name, p_phone);
  if w.err is not null then return jsonb_build_object('ok',false,'error',w.err); end if;
  select coalesce(nullif(x.ip,''), x.key) into v_ip from core.f_req_ident() x;
  if (select count(*) from ev.join_log j where j.ip = v_ip and j.at > now() - interval '1 hour') >= 10 then
    return jsonb_build_object('ok',false,'error','신청을 너무 많이 했습니다. 매장으로 연락 주세요'); end if;
  insert into ev.join_log(ip) values (v_ip);
  r := ev.f_consult_req(w.ent, p_data->>'memo', '고객 화면');
  return r || jsonb_build_object('me', ev.f_me(w.ent));
end $$;

-- 고객 등록 (예전 그대로 + 등록 경로 온라인)
create or replace function public.fn_lucky_join(p_name text, p_phone text, p_data jsonb) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog', 'public' as $$
declare e ev.event; v_ip text; v_nm text := btrim(regexp_replace(coalesce(p_name,''),'\s+',' ','g')); v_ph text := ev.f_phone(p_phone);
  v_ent bigint; v_old text;
begin
  select coalesce(nullif(r.ip,''), r.key) into v_ip from core.f_req_ident() r;
  if (select count(*) from ev.join_log j where j.ip = v_ip and j.at > now() - interval '1 hour') >= 10 then
    return jsonb_build_object('ok',false,'error','등록을 너무 많이 시도했습니다. 직원에게 말씀해 주세요'); end if;
  select * into e from ev.event where id = ev.f_cur();
  if e.id is null then return jsonb_build_object('ok',false,'error','진행 중인 이벤트가 없습니다'); end if;
  if ev.f_today() > e.end_date and not e.keep_open then return jsonb_build_object('ok',false,'error','이벤트 기간이 끝났습니다'); end if;
  if v_nm = '' or char_length(v_nm) > 20 then return jsonb_build_object('ok',false,'error','이름을 적어 주세요'); end if;
  if v_ph !~ '^01[0-9]{8,9}$' then return jsonb_build_object('ok',false,'error','휴대폰 번호를 확인해 주세요'); end if;
  if coalesce((p_data->>'privacy')::boolean,false) = false then return jsonb_build_object('ok',false,'error','개인정보 수집·이용 동의(필수)에 체크해 주세요'); end if;
  insert into ev.join_log(ip) values (v_ip);
  select id, name into v_ent, v_old from ev.entrant where event_id = e.id and phone_mac = pii.f_mac(v_ph, 'p');
  if v_ent is null then
    insert into ev.entrant(event_id, name, phone, created_by, self_reg, channel) values (e.id, v_nm, v_ph, '고객 직접', true,
      case when p_data->>'channel' = '방문' then '방문' else '온라인' end) returning id into v_ent;   -- 매장 QR(?at=store) = 방문
  elsif ev.f_name(v_old) <> ev.f_name(v_nm) then
    return jsonb_build_object('ok',false,'error','이 번호는 다른 이름으로 등록돼 있습니다. 직원에게 말씀해 주세요');
  end if;
  perform ev.f_consent_save(v_ent, p_data, '고객 화면'); perform ev.f_welcome(v_ent, '고객 화면', null);
  return jsonb_build_object('ok',true,'event',ev.f_pub(e.id),'me',ev.f_me(v_ent));
end $$;

-- 시험 초기화 — 행운권만 (즉석뽑기 없음) · 세부 내용·상담 신청도 비움
create or replace function public.fn_lucky_test_reset(p_name text, p_phone text, p_what text) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog', 'public' as $$
declare w record; v_n int := 0;
begin
  select * into w from ev.f_who(p_name, p_phone);
  if w.err is not null then return jsonb_build_object('ok',false,'error',w.err); end if;
  if not ev.f_is_test(w.ent) then return jsonb_build_object('ok',false,'error','시험용 번호만 초기화할 수 있습니다'); end if;
  delete from ev.ticket where entrant_id = w.ent;
  get diagnostics v_n = row_count;
  if p_what = 'all' then
    update ev.entrant set interest = null, address = null, detail_at = null, detail_by = null, consult_id = null, consult_at = null, dps_done_at = null, dps_done_by = null where id = w.ent;
  end if;
  perform ev.f_welcome(w.ent, '시험 초기화', false);
  return jsonb_build_object('ok',true,'n',v_n,'event',ev.f_pub(ev.f_cur()),'me',ev.f_me(w.ent));
end $$;

drop function if exists public.fn_lucky_spin(text, text);
drop function if exists public.fn_lucky_reveal(text, text, integer);

-- ── 5. 상담사 화면 (store) ──
-- 등록·부여 한 번에: stage = 규칙 코드(join·consult·reserve·buy·…) · channel 등록 경로 · interest·address 세부 내용 · consult=true 면 구독 문의 (행운권) 접수
create or replace function public.fn_store_lucky_issue(p_code text, p_data jsonb) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog', 'public' as $function$
declare v_me text := core.f_staff(p_code); e ev.event; v_ent bigint; v_old text; n ev.entrant;
  v_nm text := btrim(regexp_replace(coalesce(p_data->>'name',''),'\s+',' ','g'));
  v_ph text := ev.f_phone(p_data->>'phone');
  v_reason text := left(btrim(coalesce(p_data->>'reason','')), 40);
  v_ref text := left(btrim(coalesce(p_data->>'ref','')), 80);
  v_stage text := coalesce(nullif(p_data->>'stage',''), case when v_reason like '%구매 예약%' then 'reserve' when v_reason like '%상담%' then 'consult' else 'join' end);
  v_ch text := nullif(left(btrim(coalesce(p_data->>'channel','')),20),'');
  v_has_consent boolean := p_data ? 'privacy';
  nos int[] := '{}'; v_cs jsonb;
begin
  if v_me is null then raise exception '권한이 없습니다' using errcode='42501'; end if;
  select * into e from ev.event where id = ev.f_cur() for update;
  if e.id is null then raise exception '진행 중인 이벤트가 없습니다' using errcode='22023'; end if;
  if ev.f_today() > e.end_date and not e.keep_open then raise exception '이벤트 기간(%까지)이 끝났습니다', e.end_date using errcode='22023'; end if;
  if v_nm = '' or char_length(v_nm) > 20 then raise exception '고객 이름을 적어 주세요 (20자까지)' using errcode='22023'; end if;
  if v_ph !~ '^01[0-9]{8,9}$' then raise exception '휴대폰 번호를 확인해 주세요 (010 으로 시작하는 10~11자리)' using errcode='22023'; end if;
  if coalesce(nullif(p_data->>'spins','')::int,0) <> 0 then raise exception '이번 행사는 행운권만 드립니다' using errcode='22023'; end if;
  if ev.f_rule(e.id, v_stage) is null then raise exception '부여 항목을 골라 주세요' using errcode='22023'; end if;
  if v_ch is not null and v_ch not in ('온라인','전화','카카오','방문') then raise exception '등록 경로가 잘못됐습니다' using errcode='22023'; end if;

  select id, name into v_ent, v_old from ev.entrant where event_id = e.id and phone_mac = pii.f_mac(v_ph, 'p');
  if v_ent is null then
    if not (v_has_consent and coalesce((p_data->>'privacy')::boolean,false)) then
      raise exception '개인정보 수집·이용 동의(필수)를 받아 주세요' using errcode='22023'; end if;
    insert into ev.entrant(event_id, name, phone, memo, created_by, channel) values (e.id, v_nm, v_ph, nullif(left(btrim(coalesce(p_data->>'memo','')),100),''), v_me, coalesce(v_ch,'방문'))
    returning id into v_ent;
  elsif ev.f_name(v_old) <> ev.f_name(v_nm) then
    raise exception '이 번호는 다른 이름(%)으로 등록돼 있습니다. 이름을 확인해 주세요', ev.f_mask_name(v_old) using errcode='22023';
  elsif v_ch is not null then
    update ev.entrant set channel = coalesce(channel, v_ch) where id = v_ent;
  end if;
  if v_has_consent then perform ev.f_consent_save(v_ent, p_data, '담당자 ' || v_me); end if;
  select * into n from ev.entrant where id = v_ent;
  if n.privacy_at is null then raise exception '개인정보 수집·이용 동의(필수)를 받아 주세요' using errcode='22023'; end if;
  if nullif(p_data->>'address','') is not null or jsonb_typeof(p_data->'interest') = 'array' and jsonb_array_length(p_data->'interest') > 0 then
    perform ev.f_detail_save(v_ent, p_data, '담당자 ' || v_me);
  end if;

  nos := ev.f_grant(v_ent, 'join', null, v_me);
  if v_stage <> 'join' then nos := nos || ev.f_grant(v_ent, v_stage, nullif(concat_ws(' · ', nullif(v_reason,''), nullif(v_ref,'')),''), v_me); end if;
  if coalesce((p_data->>'consult')::boolean,false) then v_cs := ev.f_consult_req(v_ent, v_ref, '담당자 ' || v_me); end if;
  select * into n from ev.entrant where id = v_ent;

  return jsonb_build_object('ok',true,'new_tickets',to_jsonb(nos),'stage',v_stage,
    'already', cardinality(nos) = 0 and coalesce(n.marketing_ok,false),
    'no_marketing', not coalesce(n.marketing_ok,false), 'consult', v_cs,
    'have',(select count(*) from ev.ticket where entrant_id = v_ent and void_at is null),
    'row',ev.f_me(v_ent, true),'stats',ev.f_stats(e.id));
end $function$;

create or replace function public.fn_store_lucky_check(p_code text, p_phone text) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog', 'public' as $function$
declare v_me text := core.f_staff(p_code); v_ph text := ev.f_phone(p_phone); v_ent bigint;
begin
  if v_me is null then raise exception '권한이 없습니다' using errcode='42501'; end if;
  if v_ph !~ '^01[0-9]{8,9}$' then return jsonb_build_object('ok',false); end if;
  select id into v_ent from ev.entrant where event_id = ev.f_cur() and phone_mac = pii.f_mac(v_ph, 'p');
  return jsonb_build_object('ok',true,'dps',ev.f_dps(v_ph),
    'entrant', case when v_ent is null then null else (select jsonb_build_object('id',n.id,'name',ev.f_mask_name(n.name),'name_len',char_length(n.name),
                 'member_answer',n.member_answer,'privacy',n.privacy_at is not null,'marketing_ok',n.marketing_ok,'member_consent',n.member_consent,
                 'self_reg',n.self_reg,'channel',n.channel,'interest',n.interest,'detail',n.detail_at is not null,'need',ev.f_ok(n.id),
                 'got',(select coalesce(jsonb_agg(distinct t.stage),'[]'::jsonb) from ev.ticket t where t.entrant_id=n.id and t.ym=ev.f_ym() and t.void_at is null),
                 'consult_id',n.consult_id,
                 'tickets',(select count(*) from ev.ticket t where t.entrant_id=n.id and t.void_at is null)) from ev.entrant n where n.id=v_ent) end);
end $function$;

create or replace function public.fn_store_lucky_mark(p_code text, p_data jsonb) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog', 'public' as $function$
declare v_me text := core.f_staff(p_code); v_kind text := p_data->>'kind'; v_op text := p_data->>'op'; v_id bigint := nullif(p_data->>'id','')::bigint;
  v_ent bigint; t ev.ticket; e ev.event; n ev.entrant; v_rs text := left(btrim(coalesce(p_data->>'reason','')),60);
begin
  if v_me is null then raise exception '권한이 없습니다' using errcode='42501'; end if;
  if v_kind = 'entrant' then
    select * into n from ev.entrant where id = v_id for update;
    if n.id is null then raise exception '참여 고객을 찾지 못했습니다' using errcode='22023'; end if;
    v_ent := n.id;
    if v_op = 'dps_done' then update ev.entrant set dps_done_at = now(), dps_done_by = v_me where id = v_id; perform ev.f_welcome(v_id, v_me, true);
    elsif v_op = 'dps_undo' then update ev.entrant set dps_done_at = null, dps_done_by = null where id = v_id;
    elsif v_op = 'consult' then perform ev.f_consult_req(v_id, v_rs, '담당자 ' || v_me);
    else raise exception '알 수 없는 동작' using errcode='22023'; end if;
  elsif v_kind = 'ticket' then
    select * into t from ev.ticket where id = v_id for update;
    if t.id is null then raise exception '행운권을 찾지 못했습니다' using errcode='22023'; end if;
    select * into e from ev.event where id = t.event_id;
    v_ent := t.entrant_id;
    if v_op = 'redeem' then
      if t.draw_rank is null then raise exception '당첨된 행운권만 지급 완료로 표시합니다' using errcode='22023'; end if;
      update ev.ticket set redeemed_at = now(), redeemed_by = v_me where id = v_id;
    elsif v_op = 'unredeem' then update ev.ticket set redeemed_at = null, redeemed_by = null where id = v_id;
    elsif v_op = 'void' then
      if e.drawn_at is not null then raise exception '추첨이 끝난 뒤에는 취소할 수 없습니다' using errcode='22023'; end if;
      update ev.ticket set void_at = now(), void_by = v_me, void_reason = nullif(v_rs,'') where id = v_id;
    else raise exception '알 수 없는 동작' using errcode='22023'; end if;
  else raise exception '알 수 없는 종류' using errcode='22023'; end if;
  return jsonb_build_object('ok',true,'row',ev.f_me(v_ent, true));
end $function$;

-- 상담 입력과 연동 — 상담완료 = 상담 완료 행운권 · 판매완료(구매완료) = 상담 완료 + 구매 완료 (같은 번호의 이번 회차 참여 고객만, 실패해도 상담 저장은 그대로)
create or replace function ev.f_consult_sync() returns trigger
language plpgsql security definer set search_path to 'pg_catalog', 'public' as $$
declare v_ent bigint; v_by text;
begin
  if new.result not in ('상담완료','구매완료') or new.phone_mac is null or new.hidden_at is not null or new.deleted_at is not null then return new; end if;
  if tg_op = 'UPDATE' and old.result is not distinct from new.result then return new; end if;
  begin
    select n.id into v_ent from ev.entrant n where n.event_id = ev.f_cur() and n.phone_mac = new.phone_mac limit 1;
    if v_ent is null then return new; end if;
    v_by := coalesce(nullif(new.handler,''), '상담 연동');
    perform ev.f_grant(v_ent, 'consult', '상담 #' || new.id, v_by);
    if new.result = '구매완료' then perform ev.f_grant(v_ent, 'buy', '상담 #' || new.id, v_by); end if;
  exception when others then
    raise warning 'lucky consult sync %: %', new.id, sqlerrm;
  end;
  return new;
end $$;
drop trigger if exists zz_lucky_sync on crm.consult;
create trigger zz_lucky_sync after insert or update of result on crm.consult for each row execute function ev.f_consult_sync();

-- ── 6. 관리자 ──
create or replace function public.fn_lucky_admin_save(p_data jsonb) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog', 'public' as $function$
declare v_id int := nullif(p_data->>'id','')::int; v_by text := coalesce(auth.jwt()->>'email','admin'); x jsonb;
begin
  if core.f_role() <> 'admin' then raise exception '프로모션 설정은 관리자만 바꿀 수 있습니다' using errcode='42501'; end if;
  if jsonb_typeof(p_data->'draw_prizes') <> 'array' then raise exception '경품 표가 비어 있습니다' using errcode='22023'; end if;
  if p_data ? 'rules' then
    if jsonb_typeof(p_data->'rules') <> 'array' or jsonb_array_length(p_data->'rules') = 0 then raise exception '부여 규칙이 비어 있습니다' using errcode='22023'; end if;
    for x in select * from jsonb_array_elements(p_data->'rules') loop
      if coalesce(x->>'code','') !~ '^[a-z][a-z0-9_]{1,19}$' or coalesce(btrim(x->>'label'),'') = '' or coalesce((x->>'n')::int,-1) not between 0 and 20 then
        raise exception '부여 규칙 줄을 확인해 주세요 (코드 영문 소문자 · 이름 · 장수 0~20)' using errcode='22023'; end if;
    end loop;
    if not exists (select 1 from jsonb_array_elements(p_data->'rules') x where x->>'code' = 'join') then raise exception '등록(join) 줄은 지울 수 없습니다' using errcode='22023'; end if;
  end if;
  if v_id is null then
    insert into ev.event(name, start_date, end_date, draw_date, mode, expect_tickets, spin_prizes, draw_prizes, goal, active, keep_open, updated_by, rules, need)
    values (coalesce(nullif(btrim(p_data->>'name'),''),'행운권 추첨'), (p_data->>'start_date')::date, (p_data->>'end_date')::date, nullif(p_data->>'draw_date','')::date,
            'draw', coalesce(nullif(p_data->>'expect_tickets','')::int,400), '[]'::jsonb, p_data->'draw_prizes', coalesce(p_data->'goal','{}'::jsonb),
            coalesce((p_data->>'active')::boolean,true), coalesce((p_data->>'keep_open')::boolean,false), v_by,
            coalesce(p_data->'rules', (select rules from ev.event where id = ev.f_cur())), coalesce(p_data->'need', '{"detail":true,"member":true,"marketing":true}'::jsonb))
    returning id into v_id;
  else
    update ev.event set name = coalesce(nullif(btrim(p_data->>'name'),''), name),
      start_date = coalesce((p_data->>'start_date')::date, start_date), end_date = coalesce((p_data->>'end_date')::date, end_date),
      draw_date = nullif(p_data->>'draw_date','')::date, mode = 'draw',
      expect_tickets = coalesce(nullif(p_data->>'expect_tickets','')::int, expect_tickets),
      draw_prizes = p_data->'draw_prizes', goal = coalesce(p_data->'goal', goal),
      rules = coalesce(p_data->'rules', rules), need = coalesce(p_data->'need', need),
      active = coalesce((p_data->>'active')::boolean, active), keep_open = coalesce((p_data->>'keep_open')::boolean, keep_open), updated_at = now(), updated_by = v_by
     where id = v_id;
  end if;
  return public.fn_lucky_admin(v_id, null);
end $function$;

-- 추첨 = 추첨 대상(ev.f_ok)인 고객의 행운권만
create or replace function public.fn_lucky_draw_run(p_event integer, p_one_per_person boolean default true) returns jsonb
language plpgsql security definer set search_path to 'pg_catalog', 'public' as $function$
declare e ev.event; p jsonb; v_t bigint; n int := 0; v_ok bigint[];
begin
  if core.f_role() <> 'admin' then raise exception '추첨은 관리자만 할 수 있습니다' using errcode='42501'; end if;
  select * into e from ev.event where id = p_event for update;
  if e.id is null then raise exception '회차를 찾지 못했습니다' using errcode='22023'; end if;
  if e.drawn_at is not null then raise exception '이미 추첨했습니다 (%)', to_char(e.drawn_at at time zone 'Asia/Seoul','MM-DD HH24:MI') using errcode='22023'; end if;
  select array_agg(n.id) into v_ok from ev.entrant n where n.event_id = e.id and not ev.f_is_test(n.id) and (ev.f_ok(n.id)->>'ok')::boolean;
  for p in select x from jsonb_array_elements(e.draw_prizes) x order by (x->>'rank')::int loop
    for k in 1..coalesce((p->>'qty')::int,1) loop
      select t.id into v_t from ev.ticket t
       where t.event_id = e.id and t.void_at is null and t.draw_rank is null and t.entrant_id = any(coalesce(v_ok,'{}'))
         and (not p_one_per_person or not exists (select 1 from ev.ticket w where w.event_id = e.id and w.entrant_id = t.entrant_id and w.draw_rank is not null))
       order by random() limit 1;
      exit when v_t is null;
      update ev.ticket set draw_rank = (p->>'rank')::int where id = v_t; n := n + 1;
    end loop;
  end loop;
  if n = 0 then raise exception '추첨 대상 고객의 행운권이 없습니다 (세부 내용 · 삼성멤버십 · 마케팅 동의 확인)' using errcode='22023'; end if;
  update ev.event set drawn_at = now(), drawn_by = coalesce(auth.jwt()->>'email','admin') where id = e.id;
  return public.fn_lucky_admin(e.id, null);
end $function$;

grant execute on function public.fn_lucky_detail(text, text, jsonb), public.fn_lucky_consult(text, text, jsonb) to anon, authenticated;
revoke all on function ev.f_grant(bigint, text, text, text), ev.f_detail_save(bigint, jsonb, text), ev.f_consult_req(bigint, text, text) from anon, authenticated;
