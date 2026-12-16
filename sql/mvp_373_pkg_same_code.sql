-- mvp_373 코드 여러 개 — 같은 품목코드를 여러 번 (1+1 · 2EA 같은 상품: 같은 물건 2개 → 재고 2개)
--   · fn_store_code_pkg_set: '같은 품목코드가 두 번' 막던 것을 뺌
--   · core.f_sl_split_lines: 같은 코드는 주문서에 한 줄로 합침(수량 합 · 금액 합) — 코드가 없는 낱개 줄은 안 합침

create or replace function core.f_sl_split_lines(p_sp jsonb, p_qty numeric, p_total numeric)
returns table(ord integer, code text, name text, qty numeric, line_total numeric, tag text)
language sql immutable set search_path to 'pg_catalog', 'public' as $function$
  with e as (
    select t.o::int ord, t.e->>'code' code, t.e->>'name' name, coalesce((t.e->>'mult')::numeric, 1) mult
      from jsonb_array_elements(p_sp->'parts') with ordinality t(e, o)
  ), g as (   -- 같은 코드는 한 줄
    select min(e.ord) o0, e.code, max(e.name) name, sum(e.mult) mult
      from e group by e.code, case when e.code is null then e.ord end
  ), s as (select (row_number() over (order by g.o0))::int ord, g.code, g.name, g.mult, sum(g.mult) over () tm, count(*) over () n from g),
  r as (select s.*, case when p_total is null then null else round(p_total * s.mult / s.tm) end lt from s)
  select r.ord, r.code, r.name, coalesce(p_qty, 1) * r.mult,
         case when p_total is null then null when r.ord = 1 then r.lt + (p_total - sum(r.lt) over ()) else r.lt end,
         '낱개 ' || r.ord || '/' || r.n || ' · ' || coalesce(p_sp->>'model', '')
    from r order by r.ord;
$function$;

do $mig$
declare v_def text := pg_get_functiondef('public.fn_store_code_pkg_set(text,text,jsonb,text)'::regprocedure);
        v_old text := '  if v_n <> (select count(distinct c) from unnest(v_codes) c) then raise exception ''같은 품목코드가 두 번 들어 있습니다''; end if;';
begin
  if position(v_old in v_def) > 0 then execute replace(v_def, v_old, '  -- 같은 품목코드 여러 번 허용 (mvp_373 · 1+1 · 2EA)');
  elsif position('mvp_373' in v_def) = 0 then raise exception 'fn_store_code_pkg_set: 바꿀 자리를 못 찾음'; end if;
end $mig$;
