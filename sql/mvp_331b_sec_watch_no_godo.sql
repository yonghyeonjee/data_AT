-- mvp_331b · 2026-12-02 · 삼성닷컴 수집 대상에서 고도몰 상품 뺌 (적용 기록 · DB 적용됨)
-- 사용자: "고도몰 상품을 받으면 안돼, 무조건 삼성닷컴걸로 해야해"
-- mvp_331 의 sec.v_watch 는 구독 활성 + 고도몰 상품 + sec.watch 였다 → 구독 활성 + sec.watch(진열 260 등)만.
-- 적용 직후 관심 모델: 구독 1,037 · 진열 188 · 구독+진열 72 (전엔 고도몰 412개가 더 있었다)
-- sec.v_compare 의 godo_price 열(고도몰 판매가 나란히 보기)은 읽기 비교용이라 그대로 둠.
create or replace view sec.v_watch as
  select m, string_agg(distinct why, ',') why from (
    select upper(model) m, '구독' why from dps.sub_model where active
    union all
    select upper(model), why from sec.watch) x
  group by m;
comment on view sec.v_watch is '관심 모델 = 구독 활성 + sec.watch(진열 등). 고도몰 상품은 넣지 않는다 — 2026-12-02 사용자 "고도몰 상품을 받으면 안돼, 무조건 삼성닷컴"';
revoke all on sec.v_watch from public, anon, authenticated;
