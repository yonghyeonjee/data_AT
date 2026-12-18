-- mvp_392 · 2026-12-18 · 행운권 등록은 행사 중 1번 (사용자 결정 A안)
-- 전: 모든 항목 달마다 한 번 → 12월 등록 고객이 1월에 화면만 열어도 등록 1장이 또 나감(「등록을 2번」)
-- 후: 규칙에 "once":true 인 항목 = 행사 중 1번 (등록 join) · 상담 완료 · 구매 예약은 12월 · 1월 각 1번 · 구매 완료 1월부터
--     1인 최대 = 등록 1 + 12월(2+2) + 1월(2+2+3) = 12장 · 이미 나간 행운권은 그대로
-- 관리자 프로모션 관리에서 항목마다 「달마다 / 행사 중 1번」 선택 (rules[].once)

update ev.event set rules = (select jsonb_agg(case when x->>'code' = 'join' then x || '{"once":true}'::jsonb else x end order by o)
                               from jsonb_array_elements(rules) with ordinality a(x, o))
 where id = ev.f_cur();

create or replace function ev.f_rule_once(p_ev int, p_code text) returns boolean language sql stable set search_path = '' as $$
  select coalesce((select coalesce((x->>'once')::boolean, false)
                     from ev.event e, jsonb_array_elements(coalesce(e.rules,'[]'::jsonb)) x
                    where e.id = p_ev and x->>'code' = p_code limit 1), false) $$;
revoke all on function ev.f_rule_once(int, text) from public, anon, authenticated;

do $m$
declare f record; d text; d2 text; n int := 0;
begin
  -- 1) f_grant: once 항목은 이 회차 전체에서 한 번
  d := pg_get_functiondef('ev.f_grant(bigint,text,text,text)'::regprocedure);
  d2 := replace(d, 'and t.stage = p_stage and t.ym = v_ym and t.void_at is null',
                   'and t.stage = p_stage and (t.ym = v_ym or coalesce((r->>''once'')::boolean, false)) and t.event_id = n.event_id and t.void_at is null');
  if d2 = d then raise exception 'f_grant 바꿀 곳 없음'; end if;
  execute d2;
  -- 2) 받은 항목(got) — once 항목은 지난달에 받았어도 받은 것으로 (store 단추 흐리게 · 고객 화면)
  for f in select p.oid from pg_proc p where p.pronamespace in ('ev'::regnamespace,'public'::regnamespace) and p.proname in ('f_me','fn_store_lucky_check') loop
    d := pg_get_functiondef(f.oid);
    d2 := replace(replace(d, 'and t.ym = ev.f_ym() and t.void_at is null', 'and (t.ym = ev.f_ym() or ev.f_rule_once(n.event_id, t.stage)) and t.void_at is null'),
                             'and t.ym=ev.f_ym() and t.void_at is null', 'and (t.ym=ev.f_ym() or ev.f_rule_once(n.event_id, t.stage)) and t.void_at is null');
    if d2 = d then raise exception '% got 바꿀 곳 없음', f.oid::regprocedure; end if;
    execute d2; n := n + 1;
  end loop;
  -- 3) f_pub: 규칙에 once 표시
  d := pg_get_functiondef('ev.f_pub(integer)'::regprocedure);
  d2 := replace(d, '''now'',coalesce(x->>''from'','''') <= ev.f_ym())', '''now'',coalesce(x->>''from'','''') <= ev.f_ym(),''once'',coalesce((x->>''once'')::boolean,false))');
  if d2 = d then raise exception 'f_pub 바꿀 곳 없음'; end if;
  execute d2;
  -- 4) 관리자 저장: once 는 true/false 만
  d := pg_get_functiondef('public.fn_lucky_admin_save(jsonb)'::regprocedure);
  d2 := replace(d, 'if x->>''code'' = ''join'' and coalesce(x->>''from'','''') <> '''' then',
                   'if x ? ''once'' and jsonb_typeof(x->''once'') <> ''boolean'' then raise exception ''반복(once)은 true/false 로 적어 주세요'' using errcode=''22023''; end if;
      if x->>''code'' = ''join'' and coalesce(x->>''from'','''') <> '''' then');
  if d2 = d then raise exception 'admin_save 바꿀 곳 없음'; end if;
  execute d2;
end $m$;
