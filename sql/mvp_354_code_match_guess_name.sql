-- mvp_354 — 코드 맞추기 추측: 이카운트 품목의 모델 칸이 비어 있으면 품목명을 모델로 사용
-- 예) 샵링커 WD90H25AHYN1 ↔ 이카운트 AT-00653 품목명 'WD90H25AHY'(모델 칸 비어 있음)
-- 품목명이 모델번호 모양(영문·숫자·/_.- 만, 공백·한글 없음)일 때만 사용.
-- 두 모델을 묶은 샵링커 모델(공백 · + · /모델 로 이어짐)은 낱개 코드로 추측하지 않음(세트). 그 밖은 mvp_353 과 같음.

create or replace function core.f_code_match_guess(p_data jsonb)
returns jsonb language sql stable set search_path to 'pg_catalog', 'public' set enable_nestloop to off as $$
with r as (select x from jsonb_array_elements(p_data->'rows') x where x->>'want' is null and x->>'st' in ('many', 'none')),
ls as (select max(at) - interval '1 day' t from ec.sync_log where kind = 'product' and ok),
it0 as (select i.code c, i.name n, i.model, i.active, i.excluded, coalesce(i.ec_seen_at >= ls.t, false) inec from inv.item i, ls),
act as (select item_code c, count(*) n from inv.movement where moved_at >= now() - interval '365 days' group by 1),
-- 여러 개
mc as (
  select r.x->>'k' k, c->>'c' c, c->>'n' n,
         (select max(case s when 'alias' then 5 when 'item' then 4 when 'alias_tnd' then 3 when 'item_tnd' then 3 else 1 end)
            from jsonb_array_elements_text(c->'s') s) - case when (c->>'off')::boolean then 10 else 0 end sc
    from r, jsonb_array_elements(r.x->'c') c where r.x->>'st' = 'many'
), mr as (
  select mc.*, coalesce(it0.inec, false) inec, coalesce(act.n, 0) na,
         count(*) over (partition by mc.k) alt,
         row_number() over (partition by mc.k order by mc.sc desc, coalesce(it0.inec, false) desc, coalesce(act.n, 0) desc, mc.c) rn,
         count(*) over (partition by mc.k, mc.sc) same_sc
    from mc left join act on act.c = mc.c left join it0 on it0.c = mc.c
), mg as (
  select k, c, n, alt,
         case when same_sc = 1 then '모델이 가장 정확히 맞는 후보'
              when na > 0 then '같은 이름 품목 중 최근 1년 입출고 ' || na || '건'
              when inec then '같은 이름 품목 중 이카운트 품목 조회에 나오는 코드'
              else '같은 이름 품목 중 앞 번호' end why
    from mr where rn = 1
),
-- 없음
nr as (
  select r.x->>'k' k, r.x->>'m' m from r
   where r.x->>'st' = 'none' and length(r.x->>'k') >= 6
     and (r.x->>'m') !~* '/[0-9]+EA\M' and (r.x->>'m') !~ '패키지' and coalesce(r.x->>'nm', '') !~ '1\+1'
     and trim(r.x->>'m') !~ '[ +]' and (r.x->>'m') !~ '/[A-Za-z0-9-]{6,}'
), it as materialized (
  select c, n, inec,
         core.f_mkey_k(case when coalesce(model, '') <> '' then model
                            when n ~ '^\s*[A-Za-z0-9][A-Za-z0-9/_.-]*\s*$' then n else '' end) ik,
         coalesce(model, '') = '' and n ~ '^\s*[A-Za-z0-9][A-Za-z0-9/_.-]*\s*$' byname,
         upper(regexp_replace(n, '[^A-Za-z0-9]', '', 'g')) nk
    from it0 where active and not coalesce(excluded, false)
),
-- 앞부분 비교: 앞 6자 이상 잘라 만든 조각끼리 같은 값으로 짝짓기 (하나씩 비교하지 않음)
np as (select nr.k, left(nr.k, g) p from nr, generate_series(6, length(nr.k)) g),
ip as (select it.c, left(it.ik, g) p from it, generate_series(6, length(it.ik)) g where length(it.ik) >= 6),
pp as (select np.k, it.c from np join it on it.ik = np.p
       union select nr.k, ip.c from nr join ip on ip.p = nr.k),
-- 품목명 포함: 품목명의 6자 조각 중 모델 앞 6자와 같은 것만 골라 확인
is6 as (select it.c, it.nk, substr(it.nk, g, 6) s from it, generate_series(1, greatest(length(it.nk) - 5, 0)) g),
pn as (select distinct nr.k, is6.c from nr join is6 on is6.s = left(nr.k, 6) where position(nr.k in is6.nk) > 0),
nc as (
  select pp.k, it.c, it.n, it.inec,
         case when it.byname then '이카운트 품목명(모델 칸 비어 있음) 앞부분 같음' else '이카운트 모델 앞부분 같음' end why,
         least(length(pp.k), length(it.ik)) ln
    from pp join it on it.c = pp.c
  union
  select pn.k, it.c, it.n, it.inec, '품목명에 모델번호 포함', length(pn.k)
    from pn join it on it.c = pn.c
), nc1 as (
  select k, c, n, bool_or(inec) inec, min(why) why, max(ln) ln from nc group by k, c, n
), ng as (
  select k, c, n, why, alt from (
    select nc1.*, count(*) over (partition by nc1.k) alt,
           row_number() over (partition by nc1.k order by nc1.ln desc, nc1.inec desc, coalesce(act.n, 0) desc, nc1.c) rn
      from nc1 left join act on act.c = nc1.c) z where rn = 1
)
select coalesce(jsonb_object_agg(k, jsonb_build_object('c', c, 'n', n, 'why', why, 'alt', alt)), '{}'::jsonb)
  from (select k, c, n, why, alt from mg union all select k, c, n, why, alt from ng) g;
$$;

revoke all on function core.f_code_match_guess(jsonb) from public, anon, authenticated;
