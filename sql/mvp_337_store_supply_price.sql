-- mvp_337 (2026-12-03) — 상담센터(/store)에서 소모품·필터 공급가 입력 · 박은지 프로 권한
--
-- 사용자: "이거 입력 store에 연동해줘 박은지 프로님이 입력하실 거야" · "store에 재고랑 주문서 모두 살려놓고"
--   관리자 콘솔 › 대시보드 › [손익 설정] › 제품가 데이터의 '공급가 직접 입력'(dps.price_sim.manual_supply)을
--   상담센터에서도 넣게 한다. 같은 칸을 쓰므로 어느 쪽에서 넣어도 대시보드 손익 원가(공급가 × 1.1 × 수량)에 바로 반영된다.
--
-- 바뀌는 것
--   1. 권한 'supply' (소모품 공급가 입력) — 기본 꺼짐. 점장 권한(mgr)이 있어도 열린다.
--   2. 박은지: supply · stock(재고 조회) · order(주문서 등록) 켬
--   3. dps.price_sim.manual_by — 누가 넣었는지 (상담센터 = 담당자 이름 · 관리자 콘솔 = 'admin')
--   4. fn_store_supply_list(p_code, p_month) · fn_store_supply_save(p_code, p_month, p_model, p_manual_supply, p_memo)

insert into core.perm_def (code, label, scope, note, sort, default_on)
values ('supply', '소모품 공급가 입력', 'store',
        '소모품·필터 1개당 공급가(VAT 별도)를 넣는 화면 — 대시보드 손익 원가 = 공급가 × 1.1 × 수량. 관리자 콘솔 [손익 설정] 제품가 데이터와 같은 값', 115, false)
on conflict (code) do update set label = excluded.label, note = excluded.note, sort = excluded.sort;

insert into core.staff_perm (staff_id, perm)
select s.id, p.perm from core.staff s cross join (values ('supply'), ('stock'), ('order')) p(perm)
 where s.name = '박은지' and s.active
   and not exists (select 1 from core.staff_perm x where x.staff_id = s.id and x.perm = p.perm);

alter table dps.price_sim add column if not exists manual_by text;

create or replace function public.fn_store_supply_list(p_code text, p_month date default null)
returns jsonb language plpgsql stable security definer set search_path to 'public', 'core', 'dps' as $$
declare v_me text := core.f_staff(p_code); v_mo date;
begin
  if v_me is null or not (core.f_has_perm(v_me, 'supply') or core.f_staff_is_mgr(v_me)) then
    raise exception '소모품 공급가 입력 권한이 없습니다' using errcode = '42501'; end if;
  v_mo := coalesce(date_trunc('month', p_month)::date, (select max(month) from dps.price_sim));
  return jsonb_build_object(
    'me', v_me,
    'months', (select coalesce(jsonb_agg(to_char(m, 'YYYY-MM') order by m desc), '[]'::jsonb) from (select distinct month m from dps.price_sim) x),
    'month', to_char(v_mo, 'YYYY-MM'),
    -- [모델, 품목, 상품명, 조회됨, 에누리후 출고가, 에누리후 공급가, 공급가 직접 입력, 메모, 넣은 때, 넣은 사람, 판매 수량, 매출]
    'rows', (select coalesce(jsonb_agg(jsonb_build_array(s.model, core.f_pnl_cat(s.model, pp.matkl_name), pp.maktx, s.found, s.out_net, s.supply_net,
                     s.manual_supply, s.manual_memo, to_char(s.manual_at at time zone 'Asia/Seoul', 'MM-DD HH24:MI'), s.manual_by,
                     coalesce(l.q, 0), coalesce(l.a, 0)) order by coalesce(l.a, 0) desc, s.model), '[]'::jsonb)
               from dps.price_sim s
               left join lateral (select matkl_name, maktx from dps.product_price p where upper(p.matnr) = s.model order by (matkl_name is null) limit 1) pp on true
               left join (select upper(model) m, sum(qty) q, sum(amount) a from dps.perf_line
                           where perf_date >= v_mo and perf_date < (v_mo + interval '1 month')::date group by 1) l on l.m = s.model
              where s.month = v_mo));
end $$;

create or replace function public.fn_store_supply_save(p_code text, p_month date, p_model text, p_manual_supply bigint, p_memo text default null)
returns jsonb language plpgsql security definer set search_path to 'public', 'core', 'dps' as $$
declare v_me text := core.f_staff(p_code); v_mo date := date_trunc('month', p_month)::date; n int;
begin
  if v_me is null or not (core.f_has_perm(v_me, 'supply') or core.f_staff_is_mgr(v_me)) then
    raise exception '소모품 공급가 입력 권한이 없습니다' using errcode = '42501'; end if;
  if p_manual_supply is not null and p_manual_supply < 0 then raise exception '공급가는 0 이상으로 넣어 주세요'; end if;
  update dps.price_sim set manual_supply = p_manual_supply, manual_memo = nullif(trim(p_memo), ''), manual_at = now(), manual_by = v_me
   where month = v_mo and model = upper(trim(p_model));
  get diagnostics n = row_count;
  if n = 0 then raise exception '그 달에 없는 모델입니다'; end if;
  return jsonb_build_object('ok', true, 'by', v_me);
end $$;

revoke all on function public.fn_store_supply_list(text, date) from public;
revoke all on function public.fn_store_supply_save(text, date, text, bigint, text) from public;
grant execute on function public.fn_store_supply_list(text, date) to anon, authenticated;
grant execute on function public.fn_store_supply_save(text, date, text, bigint, text) to anon, authenticated;

-- 관리자 콘솔 저장도 넣은 사람을 남긴다
create or replace function public.fn_pnl_price_set(p_month date, p_model text, p_manual_supply bigint, p_memo text default null)
returns jsonb language plpgsql security definer set search_path to 'public', 'core', 'dps' as $$
declare v_mo date := date_trunc('month', p_month)::date; n int;
begin
  if core.f_role() <> 'admin' then raise exception '권한이 없습니다' using errcode = '42501'; end if;
  if p_manual_supply is not null and p_manual_supply < 0 then raise exception '공급가는 0 이상으로 넣어 주세요'; end if;
  update dps.price_sim set manual_supply = p_manual_supply, manual_memo = nullif(trim(p_memo), ''), manual_at = now(), manual_by = 'admin'
   where month = v_mo and model = upper(trim(p_model));
  get diagnostics n = row_count;
  if n = 0 then raise exception '그 달에 없는 모델입니다'; end if;
  return jsonb_build_object('ok', true);
end $$;
