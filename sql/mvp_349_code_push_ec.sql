-- mvp_349 — 코드 맞추기 › 이카운트로 보낼 목록 (읽기 전용)
-- 맞춘 결과(core.f_code_match_data 의 맞음·TND만 줄)를 이카운트 품목코드 기준으로 묶어
-- 품목마다 보낼 모델번호와 지금 이카운트 규격을 나란히 보여 준다.
-- 이카운트 OAPI 는 기존 품목 수정이 안 되므로(매뉴얼 FAQ) 실제 반영은
-- 이카운트 품목등록 › 웹자료올리기 › '품목 등록자료 변경하기' 표에 붙여 넣는 방식.
-- 상태: fill(규격 비어 있음) · same(규격 = 모델) · diff(규격에 다른 내용) · multi(모델 여럿 — 보내지 않음)

create or replace function core.f_code_push_ec()
returns jsonb language sql stable set search_path to 'pg_catalog', 'public' as $$
with d as (select core.f_code_match_data() j),
r as (select x from d, jsonb_array_elements(d.j->'rows') x),
w as (
  select x->>'want' c, x->>'m' m, coalesce((x->>'no')::int, 0) no, coalesce((x->>'sp')::int, 0) sp
    from r where x->>'want' is not null and x->>'st' in ('ok', 'tnd')
), g as (
  select c, array_agg(m order by no desc, m) ms, sum(no)::int no, sum(sp)::int sp from w group by c
), o as (
  select g.c, it.name, it.spec, g.ms, g.no, g.sp,
         case when cardinality(g.ms) > 1 then 'multi'
              when coalesce(btrim(it.spec), '') = '' then 'fill'
              when upper(btrim(it.spec)) = upper(g.ms[1]) then 'same'
              else 'diff' end st
    from g join inv.item it on it.code = g.c
)
select jsonb_build_object(
  'at', now(),
  'rows', coalesce(jsonb_agg(jsonb_build_object(
      'c', c, 'n', name, 'spec', spec, 'm', ms[1], 'ms', to_jsonb(ms), 'no', no, 'sp', sp, 'st', st)
    order by case st when 'fill' then 0 when 'diff' then 1 when 'multi' then 2 else 3 end, no desc, c), '[]'::jsonb))
from o;
$$;

create or replace function public.fn_code_push_ec()
returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog', 'public' as $$
begin
  if core.f_role() not in ('admin', 'user') then raise exception '권한이 없습니다' using errcode = '42501'; end if;
  return core.f_code_push_ec();
end $$;

revoke all on function core.f_code_push_ec() from public, anon, authenticated;
revoke all on function public.fn_code_push_ec() from public, anon;
grant execute on function public.fn_code_push_ec() to authenticated;
