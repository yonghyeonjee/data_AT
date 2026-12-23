-- mvp_438 (2026-12-23 · v665) DPS 사원별목표/실적 화면을 판매·매출 두 기준 그대로 — 매입원가(장려금반영 gubun5=3) · VAT 포함
-- 수집기(v661)가 이 함수들로 올림: 본 표 사원 줄 → fn_dps_perf_screen_upsert · 매출 기준 팝업 줄 → fn_dps_perf_rev_upsert
-- 화면 숫자 관계(두 기준 모두): 실적 = 매장 + 기타 · 매입원가 = 실적 − 판매이익

create table if not exists dps.perf_screen_month (
  ym text not null, basis text not null check (basis in ('sale','rev')),
  staff_code text not null, staff_name text not null, staff_group text,
  target_amt numeric, actual_amt numeric not null, store_amt numeric, etc_amt numeric,
  cost_amt numeric, profit_amt numeric, src text, fetched_at timestamptz not null default now(),
  primary key (ym, basis, staff_code));
alter table dps.perf_screen_month enable row level security;
comment on table dps.perf_screen_month is 'mvp_438 DPS 사원별목표/실적(bm010_0028) 본 표 사원 줄 · basis sale=판매 rev=매출 · gubun5=3 장려금반영 · VAT 포함';

create table if not exists dps.perf_line_rev (like dps.perf_line including defaults);
alter table dps.perf_line_rev enable row level security;
create index if not exists perf_line_rev_date on dps.perf_line_rev (perf_date);
comment on table dps.perf_line_rev is 'mvp_438 DPS 사원별 팝업 줄 · 실적기준 매출(gubun1=2) · 매출로 잡힌 날 기준';

-- public.fn_dps_perf_screen_upsert(p_ym text, p_basis text, p_rows jsonb)  security definer · admin/uploader
--   그 달·기준을 지우고 p_rows 로 다시 넣음 · public/anon 실행 권한 없음
-- public.fn_dps_perf_rev_upsert(p_from date, p_to date, p_rows jsonb, p_check jsonb default null)
--   fn_dps_perf_upsert 와 같은 꼴 · perf_line_rev 에 씀 (perf_fetch · mark_dirty 없음)
-- (본문은 DB 에 있는 그대로 · pg_get_functiondef 로 확인)

-- core.f_dash_extra_build — 부분 치환 (백업 core.fn_src_backup tag 'before mvp_438')
--   nm  : pl 이름 + perf_line_rev · perf_screen_month 이름
--   scr : perf_screen_month basis='sale' (없는 달은 perf_type_month)
--   scrr: perf_screen_month basis='rev'   [ym, 이름, 실적, 판매이익, 매장]
--   perfr: perf_line_rev 날짜·사원 [di, si, 금액, 이익]
-- core.f_dash_extra_tick — 바뀜 신호에 max(perf_screen_month.fetched_at) · max(perf_line_rev.fetched_at) 추가 (security definer 유지)

-- 처음 채움: 2024-10 ~ 2026-12(12-23) 두 기준 · DPS 조회(bm010_0028List.do) 결과 그대로 · src 'dps screen 12-23'
