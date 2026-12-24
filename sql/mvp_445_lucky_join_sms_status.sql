-- mvp_445 행운권 등록 완료 자동 문자 — 발송 상태 보기 (2026-12-25 사용자 "store에서 문자 발송완료된건지 확인하고 싶데 ·
--   알림창을 보여주고 · 현황에도 체크표시로 자동 발송된거 표기해줘" · "상담사가 등록해도 자동 발송되고 있잖아")
--   ev.f_join_sms_st(entrant) = 대기열(crm.auto_send_queue rule lucky_join)에서 그 고객 줄의 최근 상태
--     {st: sent|pending|blocked|failed|skipped|error|none, at, why, eta}
--     · 고객과 대기열은 휴대폰 해시(phone_mac)로 잇는다 — 번호 자체는 안 돌려줌
--   ev.f_staff_list 의 줄 · fn_store_lucky_issue 결과에 sms 를 붙이고
--   fn_store_lucky_sms(p_code, p_id) = 저장 뒤 화면이 발송 완료를 기다리며 다시 묻는 용도
-- 되돌리기: 아래 두 함수 drop + f_staff_list / fn_store_lucky_issue 를 이 파일 앞 정의로 (sms 키만 빠짐 — 화면은 sms 없으면 표시 안 함)

create or replace function ev.f_join_sms_st(p_ent bigint) returns jsonb
language plpgsql stable security definer set search_path to 'pg_catalog', 'public' as $$
declare n ev.entrant; q record; v_from timestamptz; v_on boolean; v_any boolean; v_kst timestamp := now() at time zone 'Asia/Seoul'; v_eta timestamptz;
begin
  select * into n from ev.entrant where id = p_ent;
  if n.id is null then return null; end if;
  select a.enabled and a.archived_at is null, coalesce((a.params->>'any_hour')::boolean, false) into v_on, v_any
    from crm.auto_rule a where a.code = 'lucky_join';
  select x.status, x.sent_at, x.created_at, x.not_before, x.error into q
    from crm.auto_send_queue x
   where x.rule_code = 'lucky_join' and n.phone_mac is not null and x.phone_mac = n.phone_mac
   order by x.id desc limit 1;
  if q.status is not null then
    if q.status = 'pending' then
      /* 자동 발송은 매분 — 시간 제한(09~20시)이 걸린 규칙이면 밤에는 다음 9시 */
      v_eta := greatest(q.not_before, now());
      if not coalesce(v_any, false) and (extract(hour from v_kst) < 9 or extract(hour from v_kst) >= 20) then
        v_eta := ((date_trunc('day', v_kst) + case when extract(hour from v_kst) >= 20 then interval '1 day' else interval '0' end + interval '9 hours') at time zone 'Asia/Seoul');
      end if;
      return jsonb_build_object('st', 'pending', 'at', q.created_at, 'eta', v_eta, 'why', case when coalesce(v_on, false) then null else '자동 발송 꺼짐' end);
    end if;
    return jsonb_build_object('st', q.status, 'at', coalesce(q.sent_at, q.created_at), 'why', q.error);
  end if;
  v_from := nullif((select value from core.app_setting where key = 'lucky_join_sms_from'), '')::timestamptz;
  return jsonb_build_object('st', 'none', 'why',
    case when not coalesce(n.marketing_ok, false) then '마케팅 동의 없음'
         when v_from is null or n.created_at < v_from then '자동 발송 시작(12/21) 전 등록'
         when not coalesce(v_on, false) then '자동 발송 꺼짐'
         when n.created_at < now() - interval '1 day' then '등록 하루 뒤 동의'
         else '대기열 없음' end);
end $$;
revoke all on function ev.f_join_sms_st(bigint) from public, anon, authenticated;

/* 참여 고객 목록 줄에 sms */
do $do$
declare d text := pg_get_functiondef('ev.f_staff_list(integer,text,text,integer,integer,text,text)'::regprocedure);
        a text := $a$jsonb_build_object('owner', f.own, 'self', f.self)$a$;
begin
  if position('f_join_sms_st' in d) > 0 then return; end if;
  if (length(d) - length(replace(d, a, ''))) / length(a) <> 1 then raise exception 'f_staff_list 지점을 찾지 못함'; end if;
  execute replace(d, a, $b$jsonb_build_object('owner', f.own, 'self', f.self, 'sms', ev.f_join_sms_st(pg.id))$b$);
end $do$;

/* 저장 결과에 sms (트리거가 insert 때 이미 대기열에 넣었으므로 바로 pending 이 보임) */
do $do$
declare d text := pg_get_functiondef('public.fn_store_lucky_issue(text,jsonb)'::regprocedure);
        a text := $a$'row',ev.f_me(v_ent, true),$a$;
begin
  if position('f_join_sms_st' in d) > 0 then return; end if;
  if (length(d) - length(replace(d, a, ''))) / length(a) <> 1 then raise exception 'fn_store_lucky_issue 지점을 찾지 못함'; end if;
  execute replace(d, a, $b$'row',ev.f_me(v_ent, true),'sms',ev.f_join_sms_st(v_ent),$b$);
end $do$;

create or replace function public.fn_store_lucky_sms(p_code text, p_id bigint) returns jsonb
language plpgsql stable security definer set search_path to 'pg_catalog', 'public' as $$
begin
  if core.f_staff(p_code) is null then raise exception '권한이 없습니다' using errcode='42501'; end if;
  if not exists (select 1 from ev.entrant where id = p_id and event_id = ev.f_cur()) then return null; end if;
  return ev.f_join_sms_st(p_id);
end $$;
revoke all on function public.fn_store_lucky_sms(text, bigint) from public;
grant execute on function public.fn_store_lucky_sms(text, bigint) to anon, authenticated;
