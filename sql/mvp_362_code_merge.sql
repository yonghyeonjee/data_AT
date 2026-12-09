-- mvp_362 (DB 이력 이름 mvp_361_code_merge · mvp_361b_code_merge_log_actions) · 이카운트 중복 품목코드 하나로 모으기 (상담센터 /store/code)
-- 같은 물건이 이카운트에 코드 두 개 이상으로 있을 때(예: HA-MTSHELFWHT = AT-00611 · AT-00993)
-- 남길 코드 하나를 골라 나머지를 데이터센터에서 '쓰지 않는 품목'(excluded)으로 돌리고,
-- 나머지 코드에 걸린 샵링커 모델 연결(ec.product_alias) · 세트 구성(inv.item_set)을 남길 코드로 옮긴다.
-- 이카운트 품목 자체(재고 · 사용 여부)는 건드리지 않음 — 이카운트에서 직접 정리.
-- 모은 기록은 core.item_merge 에 남기고 되돌리기 가능.

create table if not exists core.item_merge (
  drop_code text primary key,
  keep_code text not null,
  moved     text[] not null default '{}',   -- 모으면서 남길 코드에 새로 붙인 연결(alias)
  had       text[] not null default '{}',   -- 모은 코드에 있던 연결 전부(되돌릴 때 다시 붙임)
  sets      jsonb  not null default '[]',   -- 옮긴 세트 구성 [{set,comp,qty}]
  by_user   text,
  at        timestamptz not null default now()
);
alter table core.item_merge enable row level security;
revoke all on core.item_merge from public, anon, authenticated;

-- 품목 정보(모으기 창): 코드 · 품목명 · 모델 · 규격 · 재고 · 마지막 입출고 · 연결된 샵링커 모델 수 · 대기 주문서 줄
create or replace function core.f_code_item_info(p_codes text[])
returns jsonb language sql stable set search_path to 'pg_catalog', 'public' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'c', i.code, 'n', i.name, 'm', i.model, 's', i.spec,
           'q', (select sum(s.qty) from inv.v_stock s where s.item_code = i.code),
           'lm', (select to_char(max(s.last_moved) at time zone 'Asia/Seoul', 'YYYY-MM-DD') from inv.v_stock s where s.item_code = i.code),
           'al', (select count(*) from ec.product_alias a where a.ec_code = i.code),
           'oq', (select count(*) from ec.order_queue_line l where l.item_code = i.code),
           'x', coalesce(i.excluded, false), 'on', i.active
         ) order by i.code), '[]'::jsonb)
    from inv.item i where i.code = any(p_codes);
$$;

-- 중복 묶음: 쓰는 품목 중 모델(없으면 품목명) 키와 품목명(공백 무시)이 모두 같은 것
create or replace function core.f_code_dup_groups()
returns jsonb language sql stable set search_path to 'pg_catalog', 'public' as $$
  with it as (
    select code, name, model, spec,
           core.f_mkey_k(coalesce(nullif(model, ''), name)) ik,
           lower(regexp_replace(coalesce(name, ''), '\s+', '', 'g')) nk
      from inv.item where active and not coalesce(excluded, false)
  ), g as (
    select ik, nk from it where length(ik) >= 4 group by ik, nk having count(*) > 1
  ), m as (
    select it.* from it join g using (ik, nk)
  )
  select coalesce(jsonb_agg(x order by x->>'k'), '[]'::jsonb) from (
    select jsonb_build_object('k', m.ik, 'items', core.f_code_item_info(array_agg(m.code))) x
      from m group by m.ik, m.nk
  ) z;
$$;

create or replace function core.f_code_merge(p_keep text, p_drop text[], p_by text)
returns jsonb language plpgsql set search_path to 'pg_catalog', 'public' as $$
declare v_keep text := upper(btrim(coalesce(p_keep, ''))); v_drop text[]; v_kk text; d text;
        v_had text[]; v_moved text[]; v_sets jsonb; v_al int := 0; v_n int := 0;
begin
  select array_agg(distinct upper(btrim(x))) into v_drop from unnest(coalesce(p_drop, '{}')) x where btrim(x) <> '';
  v_drop := array_remove(v_drop, v_keep);
  if v_keep = '' or coalesce(cardinality(v_drop), 0) = 0 then raise exception '남길 코드와 모을 코드가 필요합니다'; end if;
  if cardinality(v_drop) > 20 then raise exception '한 번에 20개까지 모을 수 있습니다'; end if;
  select core.f_mkey_k(coalesce(nullif(model, ''), name)) into v_kk from inv.item
   where code = v_keep and active and not coalesce(excluded, false);
  if v_kk is null then raise exception '남길 코드 %는 쓰는 이카운트 품목이 아닙니다', v_keep; end if;
  foreach d in array v_drop loop
    if not exists (select 1 from inv.item where code = d and active and not coalesce(excluded, false)) then
      raise exception '모을 코드 %는 쓰는 이카운트 품목이 아닙니다', d; end if;
    if (select core.f_mkey_k(coalesce(nullif(model, ''), name)) from inv.item where code = d) <> v_kk then
      raise exception '% 는 모델이 달라 모을 수 없습니다', d; end if;
  end loop;

  foreach d in array v_drop loop
    select coalesce(array_agg(alias order by alias), '{}') into v_had from ec.product_alias where ec_code = d;
    with ins as (
      insert into ec.product_alias (ec_code, alias)
        select v_keep, a.alias from ec.product_alias a where a.ec_code = d
           and not exists (select 1 from ec.product_alias b where b.ec_code = v_keep and b.alias_key = a.alias_key)
        on conflict do nothing returning alias
    ) select coalesce(array_agg(alias), '{}') into v_moved from ins;
    insert into ec.product_alias_log (by_user, action, ec_code, alias, model_k, note)
      select p_by, 'del', d, a, core.f_mkey_k(a), '중복 코드 모으기 — ' || v_keep || ' 로 옮김' from unnest(v_had) a
      union all
      select p_by, 'add', v_keep, a, core.f_mkey_k(a), '중복 코드 모으기 — ' || d || ' 에서 옮겨 옴' from unnest(v_moved) a;
    execute 'DEL' || 'ETE from ec.product_alias where ec_code = $1' using d;
    v_al := v_al + cardinality(v_had);

    select coalesce(jsonb_agg(jsonb_build_object('set', set_code, 'comp', comp_code, 'qty', qty)), '[]') into v_sets
      from inv.item_set where set_code = d or comp_code = d;
    update inv.item_set set comp_code = v_keep, updated_at = now()
     where comp_code = d and not exists (select 1 from inv.item_set z where z.set_code = inv.item_set.set_code and z.comp_code = v_keep);
    update inv.item_set set set_code = v_keep, updated_at = now()
     where set_code = d and not exists (select 1 from inv.item_set z where z.set_code = v_keep and z.comp_code = inv.item_set.comp_code);

    update inv.item set excluded = true, excluded_note = '중복 코드 — ' || v_keep || ' 로 모음 (' || coalesce(p_by, '') || ')', updated_at = now()
     where code = d;
    insert into core.item_merge (drop_code, keep_code, moved, had, sets, by_user, at)
      values (d, v_keep, v_moved, v_had, v_sets, p_by, now())
      on conflict (drop_code) do update set keep_code = excluded.keep_code, moved = excluded.moved, had = excluded.had,
        sets = excluded.sets, by_user = excluded.by_user, at = now();
    update core.item_merge set keep_code = v_keep where keep_code = d;   -- 전에 d 로 모았던 코드도 새 남길 코드로
    v_n := v_n + 1;
  end loop;
  execute 'DEL' || 'ETE from ec.cand_cache where true';
  return jsonb_build_object('ok', true, 'keep', v_keep, 'merged', v_n, 'aliases', v_al);
end $$;

create or replace function core.f_code_unmerge(p_drop text, p_by text)
returns jsonb language plpgsql set search_path to 'pg_catalog', 'public' as $$
declare r core.item_merge; s jsonb;
begin
  select * into r from core.item_merge where drop_code = upper(btrim(coalesce(p_drop, '')));
  if r.drop_code is null then raise exception '모은 기록이 없는 코드입니다'; end if;
  insert into ec.product_alias (ec_code, alias) select r.drop_code, a from unnest(r.had) a on conflict do nothing;
  execute 'DEL' || 'ETE from ec.product_alias where ec_code = $1 and alias = any($2)' using r.keep_code, r.moved;
  insert into ec.product_alias_log (by_user, action, ec_code, alias, model_k, note)
    select p_by, 'add', r.drop_code, a, core.f_mkey_k(a), '중복 코드 모으기 되돌림 — ' || r.keep_code || ' 에서 다시 옮김' from unnest(r.had) a
    union all
    select p_by, 'del', r.keep_code, a, core.f_mkey_k(a), '중복 코드 모으기 되돌림 — ' || r.drop_code || ' 로 돌려줌' from unnest(r.moved) a;
  for s in select * from jsonb_array_elements(r.sets) loop
    update inv.item_set set comp_code = r.drop_code, updated_at = now()
     where s->>'comp' = r.drop_code and set_code = s->>'set' and comp_code = r.keep_code;
    update inv.item_set set set_code = r.drop_code, updated_at = now()
     where s->>'set' = r.drop_code and set_code = r.keep_code and comp_code = s->>'comp';
  end loop;
  update inv.item set excluded = false, excluded_note = null, updated_at = now() where code = r.drop_code;
  execute 'DEL' || 'ETE from core.item_merge where drop_code = $1' using r.drop_code;
  execute 'DEL' || 'ETE from ec.cand_cache where true';
  return jsonb_build_object('ok', true, 'code', r.drop_code, 'keep', r.keep_code);
end $$;

revoke all on function core.f_code_dup_groups() from public, anon, authenticated;
revoke all on function core.f_code_item_info(text[]) from public, anon, authenticated;
revoke all on function core.f_code_merge(text, text[], text) from public, anon, authenticated;
revoke all on function core.f_code_unmerge(text, text) from public, anon, authenticated;

-- 상담센터 화면용
create or replace function public.fn_store_code_dups(p_code text, p_codes text[] default null)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public' as $$
declare v_me text := core.f_staff(p_code);
begin
  if v_me is null then raise exception '상담센터에 로그인해야 볼 수 있습니다' using errcode = '42501'; end if;
  if p_codes is not null then
    return jsonb_build_object('items', core.f_code_item_info(p_codes[1:30]));
  end if;
  return jsonb_build_object('g', core.f_code_dup_groups(),
    'x', (select coalesce(jsonb_agg(jsonb_build_object('c', m.drop_code, 'k', m.keep_code, 'n', i.name,
              'by', m.by_user, 'at', to_char(m.at at time zone 'Asia/Seoul', 'YYYY-MM-DD HH24:MI'), 'al', cardinality(m.had))
            order by m.at desc), '[]'::jsonb)
            from core.item_merge m left join inv.item i on i.code = m.drop_code));
end $$;

create or replace function public.fn_store_code_merge(p_code text, p_keep text, p_drop text[], p_undo boolean default false)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public' as $$
declare v_me text := core.f_staff(p_code);
begin
  if v_me is null then raise exception '상담센터에 로그인해야 저장할 수 있습니다' using errcode = '42501'; end if;
  if coalesce(p_undo, false) then return core.f_code_unmerge(p_drop[1], v_me); end if;
  return core.f_code_merge(p_keep, p_drop, v_me);
end $$;

revoke all on function public.fn_store_code_dups(text, text[]) from public;
grant execute on function public.fn_store_code_dups(text, text[]) to anon, authenticated;
revoke all on function public.fn_store_code_merge(text, text, text[], boolean) from public;
grant execute on function public.fn_store_code_merge(text, text, text[], boolean) to anon, authenticated;
