-- mvp_351 — 코드 맞추기 추측값 (읽기 전용)
-- 추천 코드(want)가 없는 줄에 추측 코드를 채워 사용자는 확인만 누르게 한다.
-- · 여러 개(후보 여럿): 모델 일치 근거가 강한 후보 → 이카운트 품목 조회에 나오는 코드 → 최근 1년 입출고 많은 코드 → 앞 번호
-- · 없음: 이카운트 품목의 모델이 앞부분까지 같거나(6자 이상) 품목명에 모델번호가 들어 있는 품목
--   /2EA · 패키지 · 1+1 처럼 묶음 상품은 낱개 코드로 추측하지 않는다(수량이 달라짐).
-- 돌려주는 값: { 모델키: {c 코드, n 품목명, why 근거, alt 후보 수} }

create or replace function core.f_code_match_guess()
returns jsonb language sql stable set search_path to 'pg_catalog', 'public' as $$
with d as (select core.f_code_match_data() j),
r as (select x from d, jsonb_array_elements(d.j->'rows') x where x->>'want' is null and x->>'st' in ('many', 'none')),
act as (select item_code c, count(*) n from inv.movement where moved_at >= now() - interval '365 days' group by 1),
-- 여러 개
mc as (
  select r.x->>'k' k, c->>'c' c, c->>'n' n,
         (select max(case s when 'alias' then 5 when 'item' then 4 when 'alias_tnd' then 3 when 'item_tnd' then 3 else 1 end)
            from jsonb_array_elements_text(c->'s') s) - case when (c->>'off')::boolean then 10 else 0 end sc
    from r, jsonb_array_elements(r.x->'c') c where r.x->>'st' = 'many'
), mr as (
  select mc.*, core.f_item_in_ec(mc.c) inec, coalesce(act.n, 0) na,
         count(*) over (partition by mc.k) alt,
         row_number() over (partition by mc.k order by mc.sc desc, core.f_item_in_ec(mc.c) desc, coalesce(act.n, 0) desc, mc.c) rn,
         count(*) over (partition by mc.k, mc.sc) same_sc
    from mc left join act on act.c = mc.c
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
), it as (
  select code c, name n, core.f_mkey_k(coalesce(model, '')) ik, upper(regexp_replace(name, '[^A-Za-z0-9]', '', 'g')) nk
    from inv.item where active and not coalesce(excluded, false)
), nc as (
  select nr.k, it.c, it.n, '이카운트 모델 앞부분 같음' why, least(length(nr.k), length(it.ik)) ln
    from nr join it on length(it.ik) >= 6 and (nr.k like it.ik || '%' or it.ik like nr.k || '%')
  union
  select nr.k, it.c, it.n, '품목명에 모델번호 포함', length(nr.k)
    from nr join it on position(nr.k in it.nk) > 0
), nc1 as (
  select k, c, n, min(why) why, max(ln) ln from nc group by k, c, n
), ng as (
  select k, c, n, why, alt from (
    select nc1.*, count(*) over (partition by nc1.k) alt,
           row_number() over (partition by nc1.k order by nc1.ln desc, core.f_item_in_ec(nc1.c) desc, coalesce(act.n, 0) desc, nc1.c) rn
      from nc1 left join act on act.c = nc1.c) z where rn = 1
)
select coalesce(jsonb_object_agg(k, jsonb_build_object('c', c, 'n', n, 'why', why, 'alt', alt)), '{}'::jsonb)
  from (select k, c, n, why, alt from mg union all select k, c, n, why, alt from ng) g;
$$;

create or replace function public.fn_code_match_guess()
returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog', 'public' as $$
begin
  if core.f_role() not in ('admin', 'user') then raise exception '권한이 없습니다' using errcode = '42501'; end if;
  return core.f_code_match_guess();
end $$;

revoke all on function core.f_code_match_guess() from public, anon, authenticated;
revoke all on function public.fn_code_match_guess() from public, anon;
grant execute on function public.fn_code_match_guess() to authenticated;
