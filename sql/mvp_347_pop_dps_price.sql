-- mvp_347 (2026-12-04) — POP 메이커 일반가: 삼성닷컴에 가격이 없으면 DPS 출고가
--
-- 사용자: "비어 있는거 삼성닷컴에 없어서 그런거면 dps 수집해서 가져올때 출고가 조사하니까 그거로 대조해서 하자"
--
-- 대조 (진열 모델 260개 · 12-04):
--   삼성닷컴 판매가 있음 182 · 없음 78 → 그중 DPS 출고가 있음 72 · 둘 다 없음 6
--   (HA-MNS-S43-BK · HA-MNS-S43-WH · HA-MNS-STAND-BK · HA-MTS2S32BLK · HA-MTS2S32WHT · RA-R23DAAW6)
--   DPS 출고가(에누리 전 · dps.product_price.price_out) = price_sec = price_fair = 삼성닷컴 기준가(sec.price.price_org) 120개 같음 ·
--   47개 다름(대부분 끝자리 1~2원 — 699,001 / 2,908,002 · 휴대폰은 삼성닷컴이 33,000원 높음 · KQ100QNH80F 등 몇 개는 가격 변경)
--   → 끝자리 1~9원은 떼고 보낸다.
--   빈 카드 6장은 김치냉장고 도어 패널 RA-K… (삼성닷컴 제품 페이지 없음) — DPS 출고가 50,000 ~ 200,000
--
-- 원가(에누리 반영후 sim_out_net)는 내보내지 않는다 — 그건 fn_store_out_lookup(로그인) 만.

create or replace function public.fn_pop_dps_price(p_models text[])
returns jsonb language sql stable security definer set search_path to 'pg_catalog', 'public' as $$
  select coalesce(jsonb_object_agg(q.m, jsonb_build_object(
           'p', pp.pr - case when pp.pr % 1000 between 1 and 9 then pp.pr % 1000 else 0 end,
           'n', case when pp.maktx ~ '[가-힣]' then pp.maktx end,
           'c', pp.matkl_name, 'at', pp.last_seen)) filter (where pp.pr > 0), '{}'::jsonb)
    from (select distinct upper(btrim(x)) m from unnest(coalesce(p_models, '{}')) x where nullif(btrim(x), '') is not null limit 600) q
    cross join lateral (select coalesce(p.price_out, p.price_sec) pr, p.maktx, p.matkl_name, p.last_seen
                          from dps.product_price p
                         where upper(p.matnr) in (q.m, q.m || '/TND', split_part(q.m, '/', 1))
                         order by (coalesce(p.price_out, p.price_sec) is null), (upper(p.matnr) = q.m) desc, p.last_seen desc nulls last limit 1) pp;
$$;
revoke all on function public.fn_pop_dps_price(text[]) from public;
grant execute on function public.fn_pop_dps_price(text[]) to anon, authenticated;
