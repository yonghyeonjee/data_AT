-- mvp_430 · DPS 사원별목표/실적 '유형별 판매실적 매장·기타' 적재 함수 (2026-12-22)
-- 수집기 tools\perf\perf.playwriter.js 가 사원 줄의 매장(6)·기타(7) 칸을 YYYY-MM.json 의 types 로 저장하고,
-- tools\perf\upload_perf.mjs 가 이 함수로 dps.perf_type_month (mvp_429) 에 달 누계 그대로 upsert 한다.
-- 대시보드: 기타 = 이 표 값 · 매장 = 실적 − 기타 (core.f_dash_extra_tick 이 max(fetched_at) 을 보고 다시 굽는다)
create or replace function public.fn_dps_perf_type_upsert(p_ym text, p_rows jsonb)
returns jsonb language plpgsql security definer
set search_path to 'pg_catalog', 'public'
as $$
declare v_n int; v_etc numeric;
begin
  if core.f_role() not in ('admin','uploader') then raise exception 'DPS 적재는 관리자만 가능합니다' using errcode = '42501'; end if;
  if coalesce(p_ym,'') !~ '^\d{4}-\d{2}$' then raise exception '달(YYYY-MM)이 잘못됐습니다: %', p_ym; end if;
  insert into dps.perf_type_month (ym, staff_code, staff_name, store_amt, etc_amt, src, fetched_at)
  select distinct on (r->>'staff_code') p_ym, r->>'staff_code', r->>'staff_name',
         coalesce((r->>'store_amt')::numeric, 0), coalesce((r->>'etc_amt')::numeric, 0), 'dps', now()
    from jsonb_array_elements(p_rows) r where coalesce(r->>'staff_code','') <> ''
  on conflict (ym, staff_code) do update set staff_name = excluded.staff_name, store_amt = excluded.store_amt,
    etc_amt = excluded.etc_amt, src = 'dps', fetched_at = now();
  get diagnostics v_n = row_count;
  select coalesce(sum(etc_amt), 0) into v_etc from dps.perf_type_month where ym = p_ym;
  return jsonb_build_object('rows', v_n, 'etc', v_etc);
end $$;
revoke all on function public.fn_dps_perf_type_upsert(text, jsonb) from public, anon;
grant execute on function public.fn_dps_perf_type_upsert(text, jsonb) to authenticated, service_role;
