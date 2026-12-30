-- mvp_453 · 2026-12-30 · 잠재고객(문의 + 프로모션)의 프로모션 참여 — 행사 시작 전 등록은 행사 시작일로 센다
-- 상담 현황 11월에 '프로모션(행운권 참여) 1명' 이 보였다 (행사는 12/1 시작).
-- 원인: 11/10 에 고객 화면에서 미리 등록한 참여 고객 1명(ev.entrant 141 · 나머지 1명은 테스트 번호라 원래 빠짐)을
--       core.f_lead_promo 가 등록 시각(created_at) 그대로 11월에 세었다.
-- 고침: 등록 시각이 그 행사 시작일보다 앞이면 시작일(12/1)로 본다 — 11월 0명 · 12/1 에 1명.
--       참여 고객 자료(ev.entrant · ev.ticket)는 손대지 않았다.
-- 적용: 서버 원본을 읽어 부분 치환 4곳 (원본 core.fn_src_backup tag 'before mvp_453')
do $outer$
declare v_src text; v_args text; v_new text;
  a1 text := $q$select e.id, e.phone_mac, (e.created_at at time zone 'Asia/Seoul')::date d,$q$;
  b1 text := $q$select e.id, e.phone_mac, greatest((e.created_at at time zone 'Asia/Seoul')::date, vv.start_date) d,   /* mvp_453 행사 시작 전 등록은 시작일로 */$q$;
  a2 text := $q$from ev.entrant e cross join tm$q$;
  b2 text := $q$from ev.entrant e join ev.event vv on vv.id = e.event_id cross join tm$q$;
  a3 text := $q$and e.created_at >= (v_from::timestamp at time zone 'Asia/Seoul')$q$;
  b3 text := $q$and greatest(e.created_at, vv.start_date::timestamp at time zone 'Asia/Seoul') >= (v_from::timestamp at time zone 'Asia/Seoul')$q$;
  a4 text := $q$and e.created_at <  ((v_to + 1)::timestamp at time zone 'Asia/Seoul')$q$;
  b4 text := $q$and greatest(e.created_at, vv.start_date::timestamp at time zone 'Asia/Seoul') <  ((v_to + 1)::timestamp at time zone 'Asia/Seoul')$q$;
  x text[]; i int;
begin
  select p.prosrc, pg_get_function_arguments(p.oid) into v_src, v_args from pg_proc p join pg_namespace n on n.oid=p.pronamespace and n.nspname='core' where p.proname='f_lead_promo';
  foreach x slice 1 in array array[[a1,b1],[a2,b2],[a3,b3],[a4,b4]] loop
    i := (length(v_src) - length(replace(v_src, x[1], ''))) / length(x[1]);
    if i <> 1 then raise exception '지점 수 % : %', i, left(x[1], 40); end if;
  end loop;
  insert into core.fn_src_backup(fn, args, tag, src) values ('core.f_lead_promo', v_args, 'before mvp_453', v_src);
  v_new := replace(replace(replace(replace(v_src, a1, b1), a2, b2), a3, b3), a4, b4);
  execute format('create or replace function core.f_lead_promo(%s) returns jsonb language plpgsql stable security definer set search_path to ''pg_catalog'',''public'' as %L', v_args, v_new);
end $outer$;
-- 확인(12-30): 10월 0 · 11월 0 · 12/1 하루 1 · 12/1~12/30 241
