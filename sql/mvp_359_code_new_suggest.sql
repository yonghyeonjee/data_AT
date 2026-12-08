-- mvp_359 — 코드 확인: 이카운트에 품목이 없는 모델에 새 품목코드 추천 (읽기 전용)
-- 이카운트 코드 규칙 = 앞글자-번호(5자리). 앞글자는 모델 앞 3·2글자로 정함(기존 품목에서 가장 많이 쓴 앞글자, 3개 이상일 때)
--   예) CLT→CLT · MLT→MLT · INK→INK · SL→PRT · JC→AS · CFX→AX · AR→AC · 그 밖 가전→AT
-- 번호 = 이어지는 번호의 끝 다음(동떨어진 큰 번호는 무시: 품목 수 × 5 이하인 번호 중 최댓값), 이미 있는 번호는 건너뜀
-- 화면은 줄마다 겹치지 않게 차례로 나눠 줌. 이카운트에 등록한 뒤 품목 동기화(하루 2번)가 돌아야 [확인] 가능.
create or replace function core.f_code_new_suggest()
returns jsonb language sql stable set search_path to 'pg_catalog', 'public' as $$
with p as (
  select substring(upper(coalesce(nullif(model, ''), name)) from '^([A-Z]{2,3})') mp, upper(substring(code from '^([A-Za-z]+)-[0-9]+$')) cp
    from inv.item where code ~ '^[A-Za-z]+-[0-9]+$'
), c as (
  select mp, cp, count(*) n, row_number() over (partition by mp order by count(*) desc, cp) rn from p where mp is not null group by 1, 2
), nums as (
  select upper(substring(code from '^([A-Za-z]+)-')) cp, substring(code from '-([0-9]+)$')::bigint n from inv.item where code ~ '^[A-Za-z]+-[0-9]+$'
), base as (
  select cp, coalesce(max(n) filter (where n <= cnt * 5), 0) b from (select nums.*, count(*) over (partition by cp) cnt from nums) z group by cp
)
select jsonb_build_object(
  'mp', (select coalesce(jsonb_object_agg(mp, cp), '{}'::jsonb) from c where rn = 1 and n >= 3),
  'cp', (select coalesce(jsonb_object_agg(b.cp, jsonb_build_array(b.b, coalesce((select jsonb_agg(distinct n.n) from nums n where n.cp = b.cp and n.n > b.b), '[]'::jsonb))), '{}'::jsonb) from base b));
$$;
revoke all on function core.f_code_new_suggest() from public, anon, authenticated;

create or replace function public.fn_store_code_match(p_code text default null)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public' as $$
declare v_me text := core.f_staff(p_code); v_d jsonb;
begin
  if v_me is null then raise exception '상담센터에 로그인해야 볼 수 있습니다' using errcode = '42501'; end if;
  v_d := core.f_code_match_data();
  return jsonb_build_object('me', v_me, 'd', v_d, 'g', core.f_code_match_guess(v_d),
    'im', (select coalesce(jsonb_object_agg(code, jsonb_build_array(coalesce(model, ''), coalesce(name, ''))), '{}'::jsonb)
             from inv.item where active and not coalesce(excluded, false)),
    'nx', (select coalesce(jsonb_object_agg(k, jsonb_build_array(by_user, to_char(at at time zone 'Asia/Seoul', 'YYYY-MM-DD'))), '{}'::jsonb)
             from core.sl_model_noorder),
    'nw', core.f_code_new_suggest());
end $$;
