-- mvp_334 · 2026-12-02 · 삼성닷컴 일시불가 — 고객지원 길 보충 대상 (DB 적용됨)
-- 사용자: 삼성닷컴 일시불가를 "구독 모델 1,108개 그리고 시흥몰 전상품" 수집.
-- 배경: mvp_331 수집기는 분류 목록 + 판매 페이지(주소를 아는 것만)라 구독 활성 1,109 모델 중 416개만 가격이 있었다
--       (옵션 형제·구독 전용 모델은 목록에 가격이 없고, 목록 저장 뒤엔 last_seen 이 오늘이라 보충 대상에서도 빠졌다).
-- 방법: 모델번호만으로 열리는 고객지원 모델 페이지에서 판매 상품번호를 읽고 상품 상세 응답(goodsRevampDetail)에서
--       기준가(price_org) · 혜택가(price_sale) · 쿠폰 할인(cp_dc) 을 받는다 — tools/secprice/collect.mjs fillSupport (src 'support').
-- 대상: 관심 모델(sec.v_watch = 구독 활성 + 진열) + 시흥몰(고도몰) 활성 상품의 모델번호 중, 최근 12시간 안에 받은 가격이 없는 것.
--       sec.v_watch 는 그대로 둔다(mvp_331b) — 고도몰에서 가져오는 것은 "어떤 모델을 볼지"뿐이고 가격은 전부 삼성닷컴 값이다.
create or replace function public.fn_sec_price_targets(p_key text default null)
returns table(model text, why text)
language plpgsql stable security definer set search_path to 'pg_catalog','public' as $$
begin
  if not sec.f_api_ok(p_key) then raise exception '키가 맞지 않습니다' using errcode = '42501'; end if;
  return query
    select t.m, string_agg(distinct t.why, ',')
      from (select w.m, w.why from sec.v_watch w
            union all
            select upper(btrim(coalesce(nullif(g.model_no,''), g.goods_cd))), '시흥몰'
              from core.godo_goods g where g.active and coalesce(nullif(g.model_no,''), g.goods_cd) is not null) t
      left join sec.price p on p.model = t.m
     where t.m ~ '^[A-Z0-9][A-Z0-9/-]{3,40}$'
       and (p.model is null or p.fetched_at < now() - interval '12 hours')
     group by t.m
     order by t.m;
end $$;
revoke all on function public.fn_sec_price_targets(text) from public;
grant execute on function public.fn_sec_price_targets(text) to anon, authenticated, service_role;
comment on function public.fn_sec_price_targets(text) is '삼성닷컴 일시불가 보충 대상(구독 활성·진열·시흥몰 상품 중 최근 12시간 가격 없는 모델) — 수집기 고객지원 길 (mvp_334)';
