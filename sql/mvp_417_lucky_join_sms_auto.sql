-- 파일 번호 mvp_417 (main 번호 겹침으로 머지 때 바꿈) · DB 적용 이름은 mvp_410_lucky_join_sms_auto
-- mvp_410 행운권 등록 완료 안내 문자 — 자동 발송 (2026-12-21 사용자 "오케이 자동 발송 붙여")
--   문구 = crm.sms_template 'lucky_join_done' (mvp_409 · 시험 번호 1통 확인 뒤)
--   누구에게 = 이 마이그레이션 적용 뒤 새로 등록한 참여 고객 중 마케팅 수신 동의 고객 (고객 화면 · 매장 등록 모두)
--             · 한 사람에게 한 번 (ev.entrant.join_sms_at) · 이미 등록한 고객(적용 전)에게는 안 보냄
--             · 등록 뒤 하루 안에 동의한 고객도 동의한 때 보냄
--   언제 = 기존 자동 발송 엔진(cron auto-send · 매분)의 대기열 crm.auto_send_queue 에 넣는다
--          → 09:00~20:00 KST 에만 나감 (밤 등록은 다음 날 9시) · 센드온 실제 발송(auto_live)
--   끄기 = 관리자 › 자동 발송 대상 › 자동 발송 설정 의 [행운권 등록 완료 안내] 스위치 (crm.auto_rule 'lucky_join')
--          꺼져 있으면 대기열에 안 넣고, 이미 들어간 줄도 '규칙이 꺼짐' 으로 건너뜀
--   등록이 문자 때문에 실패하지 않게 트리거 안의 오류는 경고만 남김
-- 되돌리기:
--   drop trigger zz_lucky_join_sms on ev.entrant ; drop function ev.tg_join_sms() ;
--   update crm.auto_rule set enabled=false, archived_at=now() where code='lucky_join' ;
--   (f_auto_plan 의 'event' 건너뛰기 한 줄은 두어도 무해)

alter table crm.auto_rule drop constraint if exists auto_rule_kind_check;
alter table crm.auto_rule add constraint auto_rule_kind_check
  check (kind = any (array['sub_expire','quote_follow','product_cycle','product_age','after_purchase','segment','event']));

/* 'event' 규칙은 명단을 날마다 뽑지 않고(트리거가 바로 대기열에 넣음) — 계획 단계에서 건너뛴다 */
do $do$
declare d text := pg_get_functiondef('core.f_auto_plan()'::regprocedure);
        a text := $a$    if r.kind not in ('product_cycle','after_purchase','segment') then$a$;
begin
  if position('r.kind = ''event''' in d) > 0 then return; end if;
  if (length(d) - length(replace(d, a, ''))) / length(a) <> 1 then raise exception 'f_auto_plan 지점을 찾지 못함'; end if;
  execute replace(d, a, $b$    if r.kind = 'event' then continue; end if;   /* mvp_410 — 트리거가 바로 대기열에 넣는 규칙 */
$b$ || a);
end $do$;

insert into crm.auto_rule (code, label, kind, params, template_code, enabled, send_time, weekday, note, sort, category, updated_by)
values ('lucky_join', '행운권 등록 완료 안내', 'event', '{"event":"lucky_join"}', 'lucky_join_done', true, '09:00', 'daily',
        '행운권 참여 등록 즉시 · 마케팅 수신 동의 고객 · 09~20시 (밤 등록은 다음 날 9시) · 한 사람에게 한 번 · mvp_410', 5, '행운권', 'mvp_410')
on conflict (code) do nothing;

alter table ev.entrant add column if not exists join_sms_at timestamptz;
comment on column ev.entrant.join_sms_at is '등록 완료 안내 문자를 대기열에 넣은 때 (한 사람에게 한 번) — mvp_410';

insert into core.app_setting (key, value) values ('lucky_join_sms_from', to_char(now(), 'YYYY-MM-DD"T"HH24:MI:SSOF'))
on conflict (key) do nothing;

create or replace function ev.tg_join_sms() returns trigger
language plpgsql security definer set search_path to 'pg_catalog', 'public' as $$
declare v_ph text; v_sb text; v_from timestamptz;
begin
  if NEW.join_sms_at is not null or not coalesce(NEW.marketing_ok, false) then return null; end if;
  if TG_OP = 'UPDATE' and coalesce(OLD.marketing_ok, false) then return null; end if;   -- 동의가 새로 켜질 때만
  begin
    v_from := nullif((select value from core.app_setting where key = 'lucky_join_sms_from'), '')::timestamptz;
    if v_from is null or NEW.created_at < v_from or NEW.created_at < now() - interval '1 day' then return null; end if;
    if NEW.event_id is distinct from ev.f_cur() then return null; end if;
    if not exists (select 1 from crm.auto_rule a where a.code = 'lucky_join' and a.enabled and a.archived_at is null) then return null; end if;
    v_ph := pii.f_get('ev.entrant', NEW.id::text, 'phone');
    if coalesce(v_ph, '') = '' then return null; end if;
    v_sb := coalesce((select value from core.app_setting where key = 'short_base'), '');
    insert into crm.auto_send_queue (rule_code, run_date, campaign, phone, name, vars, not_before)
    values ('lucky_join', (now() at time zone 'Asia/Seoul')::date, '2612_lucky_sms', v_ph, NEW.name,
            jsonb_build_object('내행운권링크', ev.f_look_url(NEW.id), '구독링크', v_sb || 'lksub', '혼수링크', v_sb || 'lkwed'), now())
    on conflict do nothing;
    update ev.entrant set join_sms_at = now() where id = NEW.id;
  exception when others then
    raise warning '행운권 등록 완료 문자 대기열 실패 (entrant %): %', NEW.id, sqlerrm;
  end;
  return null;
end $$;
revoke all on function ev.tg_join_sms() from public, anon, authenticated;

drop trigger if exists zz_lucky_join_sms on ev.entrant;
create trigger zz_lucky_join_sms after insert or update of marketing_ok on ev.entrant
  for each row execute function ev.tg_join_sms();
