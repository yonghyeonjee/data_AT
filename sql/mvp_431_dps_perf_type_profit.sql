-- mvp_431 (2026-12-22 · v641) 대시보드 사원 표를 DPS 사원별목표/실적 화면과 똑같이 — 달 단위는 화면 숫자 그대로
-- 화면 숫자 관계(2024-10~2026-12 294줄 모두 성립): 실적 = 매장 + 기타 · 매입원가 = 실적 − 판매이익 → 이익 한 칸만 더 저장하면 화면을 그대로 그릴 수 있다.
alter table dps.perf_type_month add column if not exists profit_amt numeric;
comment on column dps.perf_type_month.profit_amt is 'DPS 화면 판매이익 금액(장려금 반영 매입원가 기준). 매입원가 = (store_amt+etc_amt) − profit_amt. null 이면 대시보드가 실적 줄 이익을 씀 (mvp_431)';
-- 값: DPS 화면에서 읽은 사원·달 판매이익(수집기 화면합계.json 10-23 + 12-22 다시 읽음) — 개인별 금액이라 저장소엔 안 넣음.

-- public.fn_dps_perf_type_upsert: 행에 profit_amt 가 있으면 저장, 없으면 null (원본 tag 'before mvp_431')
--   insert 칸에 profit_amt 추가 · 값 nullif(r->>'profit_amt','')::numeric · on conflict 에 profit_amt = excluded.profit_amt
-- core.f_dash_extra_build: 'etc' 앞에 'scr' 추가 (원본 tag 'before mvp_431')
--   'scr', (select jsonb_agg(jsonb_build_array(ym, nm, a, p, m) order by ym, nm) from (select ym, staff_name nm, sum(store_amt + etc_amt) a, sum(profit_amt) p, sum(store_amt) m
--           from dps.perf_type_month group by ym, staff_name having bool_and(profit_amt is not null)) s),
-- 화면(dash/index.html sfRows): 고른 기간이 달을 통째로 덮으면(이번 달은 1일~마지막 자료일) 그 달은 scr 값, 일부만 덮으면 실적 줄(매장분).
