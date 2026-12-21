-- mvp_416 행운권 · 고객 화면에 '배송 주소 있음' 여부(has_addr) 추가 (2026-12-21)
-- 세부 내용을 주소 없이 등록한 고객에게 「경품 배송 주소」 입력 칸을 다시 보여 주기 위함 · 주소 자체는 여전히 직원 · 본인 전체 보기에서만
create or replace function ev.f_me(p_ent bigint, p_staff boolean default false, p_full boolean default false)
 returns jsonb
 language sql
 stable security definer
 set search_path to 'pg_catalog', 'public'
as $function$
  select jsonb_build_object(
    'id', n.id, 'name', n.name,
    'phone', case when p_full then pii.f_get('ev.entrant', n.id::text, 'phone') when p_staff then ev.f_mask_phone(pii.f_get('ev.entrant', n.id::text, 'phone')) else null end,
    'phone4', right(n.phone,4), 'memo', case when p_staff then n.memo end,
    'created_at', n.created_at, 'created_by', case when p_staff then n.created_by end, 'channel', n.channel,
    'member_answer', n.member_answer, 'privacy', n.privacy_at is not null, 'marketing_ok', n.marketing_ok, 'member_consent', n.member_consent,
    'self_reg', n.self_reg, 'consent_by', case when p_staff then n.consent_by end, 'consent_at', n.consent_at,
    'interest', n.interest, 'detail_at', n.detail_at,
    'address', case when p_full or p_staff then pii.f_get('ev.entrant', n.id::text, 'address') end,
    'has_addr', coalesce(pii.f_get('ev.entrant', n.id::text, 'address'), '') <> '',
    'consult_id', case when p_staff then n.consult_id end, 'consult_at', n.consult_at,
    'dps', case when p_staff then ev.f_dps(pii.f_get('ev.entrant', n.id::text, 'phone')) end,
    'dps_done_at', n.dps_done_at, 'dps_done_by', case when p_staff then n.dps_done_by end,
    'need', ev.f_ok(n.id),
    'got', (select coalesce(jsonb_agg(distinct t.stage), '[]'::jsonb) from ev.ticket t where t.entrant_id = n.id and (t.ym = ev.f_ym() or ev.f_rule_once(n.event_id, t.stage)) and t.void_at is null),
    'test', ev.f_is_test(n.id),
    'tickets', (select coalesce(jsonb_agg(jsonb_build_object('id',t.id,'no',t.no,'reason',t.reason,'stage',t.stage,'ym',t.ym,'ref',case when p_staff then t.ref end,
                       'issued_at',t.issued_at,'issued_by',case when p_staff then t.issued_by end,
                       'rank', case when e.drawn_at is not null then coalesce(t.draw_rank,0) end,
                       'label', (select x->>'label' from jsonb_array_elements(e.draw_prizes) x where e.drawn_at is not null and (x->>'rank')::int = t.draw_rank limit 1),
                       'redeemed_at',t.redeemed_at,'void',t.void_at is not null) order by t.issued_at, t.no),'[]'::jsonb)
                  from ev.ticket t where t.entrant_id=n.id and (p_staff or t.void_at is null))
  ) from ev.entrant n join ev.event e on e.id=n.event_id where n.id=p_ent $function$;
