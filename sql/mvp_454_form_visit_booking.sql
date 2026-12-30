-- mvp_454 (2026-12-30) 삼세페 폼 '매장 방문 예약' → 상담센터 방문 예약(crm.consult.visit_at) 자동 등록
-- 폼(SUB v1.7.9)이 visitDate(YYYY-MM-DD) · visitTime(HH:MI) 을 보낸다. GAS 는 받은 칸을 그대로 넘긴다.
-- 새 접수에만 넣는다(on conflict 쪽은 안 건드림 → 담당자가 고친 방문 시각 유지). 잘못된 날짜·60일 밖은 비워 둔다.
do $mig$
declare s text := pg_get_functiondef('public.fn_submit_inquiry(text,jsonb)'::regprocedure);
  a1 text := 'raw_payload, channel_code, type_code, type_codes)';
  a2 text := E'core.f_inq_types_from_form(p_data))\n  on conflict (source, source_ref)';
begin
  if position('visitDate' in s) > 0 then raise notice '이미 반영됨'; return; end if;
  if (length(s)-length(replace(s,a1,'')))/length(a1) <> 1 or (length(s)-length(replace(s,a2,'')))/length(a2) <> 1 then
    raise exception 'fn_submit_inquiry 원문이 달라졌습니다'; end if;
  s := replace(s, a1, 'raw_payload, channel_code, type_code, type_codes, visit_at)');
  s := replace(s, a2, E'core.f_inq_types_from_form(p_data),\n'
    || E'    (select v from (select core.f_kst_ts((p_data->>''visitDate'') || '' '' || (p_data->>''visitTime'')) v) q   /* 폼 매장 방문 예약 (mvp_454) */\n'
    || E'      where p_data->>''visitDate'' ~ ''^\\d{4}-\\d{2}-\\d{2}$'' and p_data->>''visitTime'' ~ ''^\\d{2}:\\d{2}$''\n'
    || E'        and v between now() - interval ''1 hour'' and now() + interval ''60 days''))\n  on conflict (source, source_ref)');
  execute s;
end $mig$;
