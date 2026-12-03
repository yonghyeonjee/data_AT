-- mvp_340 (2026-12-03) — 출고가 한꺼번에 넣기(엑셀·시트 붙여넣기) · 상담센터에서 채널 수수료·카드 수수료 입력
--
-- 사용자: "공급가 넣는거 모델번호만 맞으면 들어갈 수 있게 엑셀 업로드 되게 하고 예시 엑셀 다운로드 · 시트 붙여 넣기 등"
--         "오픈마켓 채널별 수수료, 카드 수수료도 store 에서 입력할 수 있게 · 판매 및 재고 관리로 메뉴를 만들어주고"
--
-- 1. core.f_price_manual_bulk — [{m, o, memo}] 중 DPS 제품가(product_price)나 가격시뮬(price_sim)에 있는 모델번호만 저장, 나머지는 unknown 으로 돌려줌
--    fn_pnl_out_bulk(관리자) · fn_store_out_bulk(상담센터 · 권한 supply 또는 점장)
-- 2. 권한 'fee' (채널·카드 수수료 입력, 기본 꺼짐 · 점장 권한이면 열림)
--    fn_store_fee_get / fn_store_fee_set — 관리자 콘솔 [손익 설정] 채널 수수료와 같은 표(core.pnl_fee)

create or replace function core.f_price_manual_bulk(p_rows jsonb, p_by text)
returns jsonb language plpgsql security definer set search_path to 'core', 'dps', 'public' as $$
declare v_n int; v_un jsonb; v_bad int;
begin
  if jsonb_typeof(coalesce(p_rows, '[]'::jsonb)) <> 'array' then raise exception '줄 목록이 아닙니다'; end if;
  if jsonb_array_length(coalesce(p_rows, '[]'::jsonb)) > 3000 then raise exception '한 번에 3,000줄까지 넣을 수 있습니다'; end if;
  create temp table if not exists _ob (m text primary key, o bigint, memo text) on commit drop;
  truncate _ob;
  insert into _ob (m, o, memo)
  select distinct on (m) m, o, memo from (
    select upper(regexp_replace(coalesce(r->>'m', ''), '\s', '', 'g')) m,
           round(nullif(regexp_replace(coalesce(r->>'o', ''), '[^0-9.]', '', 'g'), '')::numeric)::bigint o,
           nullif(trim(r->>'memo'), '') memo, ord
      from jsonb_array_elements(p_rows) with ordinality t(r, ord)) x
   where m <> '' and o is not null and o >= 0
   order by m, ord desc;
  select count(*) into v_bad from jsonb_array_elements(p_rows) r where nullif(regexp_replace(coalesce(r->>'o', ''), '[^0-9.]', '', 'g'), '') is null;
  select coalesce(jsonb_agg(m order by m), '[]'::jsonb) into v_un from _ob b
   where not exists (select 1 from dps.product_price p where upper(p.matnr) = b.m)
     and not exists (select 1 from dps.price_sim s where s.model = b.m);
  insert into dps.price_manual as t (model, out_price, memo, updated_at, updated_by)
  select b.m, b.o, b.memo, now(), p_by from _ob b
   where not (to_jsonb(b.m) <@ v_un)
  on conflict (model) do update set out_price = excluded.out_price, memo = coalesce(excluded.memo, t.memo), updated_at = now(), updated_by = excluded.updated_by;
  get diagnostics v_n = row_count;
  return jsonb_build_object('saved', v_n, 'unknown', v_un, 'no_price', v_bad, 'by', p_by);
end $$;
revoke all on function core.f_price_manual_bulk(jsonb, text) from public, anon, authenticated;

create or replace function public.fn_pnl_out_bulk(p_rows jsonb)
returns jsonb language plpgsql security definer set search_path to 'public', 'core', 'dps' as $$
begin
  if core.f_role() <> 'admin' then raise exception '권한이 없습니다' using errcode = '42501'; end if;
  return core.f_price_manual_bulk(p_rows, 'admin');
end $$;

create or replace function public.fn_store_out_bulk(p_code text, p_rows jsonb)
returns jsonb language plpgsql security definer set search_path to 'public', 'core', 'dps' as $$
declare v_me text := core.f_staff(p_code);
begin
  if v_me is null or not (core.f_has_perm(v_me, 'supply') or core.f_staff_is_mgr(v_me)) then
    raise exception '출고가 입력 권한이 없습니다' using errcode = '42501'; end if;
  return core.f_price_manual_bulk(p_rows, v_me);
end $$;

-- ── 채널 수수료 · 카드 수수료 (core.pnl_fee) 공통 저장 ──
create or replace function core.f_pnl_fee_save(p_channel text, p_cat text, p_rate numeric, p_card_rate numeric, p_note text, p_delete boolean, p_by text)
returns jsonb language plpgsql security definer set search_path to 'core', 'public' as $$
declare v_ch text := nullif(trim(p_channel), ''); v_cat text := coalesce(trim(p_cat), '');
begin
  if v_ch is null then raise exception '판매 채널을 넣어 주세요'; end if;
  if p_delete then delete from core.pnl_fee where channel = v_ch and cat = v_cat; return jsonb_build_object('ok', true, 'deleted', true); end if;
  if coalesce(p_rate, 0) < 0 or coalesce(p_rate, 0) > 100 or coalesce(p_card_rate, 0) < 0 or coalesce(p_card_rate, 0) > 100 then raise exception '수수료율은 0~100 사이로 넣어 주세요'; end if;
  insert into core.pnl_fee as t (channel, cat, rate, card_rate, note, updated_at, updated_by)
  values (v_ch, v_cat, coalesce(p_rate, 0), coalesce(p_card_rate, 0), nullif(trim(p_note), ''), now(), p_by)
  on conflict (channel, cat) do update set rate = excluded.rate, card_rate = excluded.card_rate, note = excluded.note, updated_at = now(), updated_by = excluded.updated_by;
  return jsonb_build_object('ok', true);
end $$;
revoke all on function core.f_pnl_fee_save(text, text, numeric, numeric, text, boolean, text) from public, anon, authenticated;

insert into core.perm_def (code, label, scope, note, sort, default_on)
values ('fee', '채널·카드 수수료 입력', 'store',
        '오픈마켓 등 판매 채널별 수수료율 · 카드 수수료율 — 대시보드 손익 수수료 = 매출 × (채널 + 카드). 관리자 콘솔 [손익 설정] 채널 수수료와 같은 값', 116, false)
on conflict (code) do update set label = excluded.label, note = excluded.note, sort = excluded.sort;

create or replace function public.fn_store_fee_get(p_code text)
returns jsonb language plpgsql volatile security definer set search_path to 'public', 'core', 'dps' as $$
declare v_me text := core.f_staff(p_code);
begin
  if v_me is null or not (core.f_has_perm(v_me, 'fee') or core.f_staff_is_mgr(v_me)) then
    raise exception '수수료 입력 권한이 없습니다' using errcode = '42501'; end if;
  return jsonb_build_object('me', v_me,
    'fees', (select coalesce(jsonb_agg(jsonb_build_object('channel', channel, 'cat', cat, 'rate', rate, 'card_rate', card_rate, 'note', note,
                      'at', to_char(updated_at at time zone 'Asia/Seoul', 'MM-DD HH24:MI'),
                      'by', case when updated_by like '%@%' then 'admin' else updated_by end) order by channel, cat), '[]'::jsonb) from core.pnl_fee),
    'channels', (select coalesce(jsonb_agg(c order by c), '[]'::jsonb) from (
                   select channel c from core.pnl_fee union select channel from dps.sale where channel is not null
                   union select unnest(array['시흥몰', '매장(시흥)', '매장구독(시흥)'])) q),
    'cats', (select coalesce(jsonb_agg(c order by c), '[]'::jsonb) from (
               select distinct matkl_name c from dps.product_price where nullif(matkl_name, '') is not null union select '필터' union select '분류 없음') q));
end $$;

create or replace function public.fn_store_fee_set(p_code text, p_channel text, p_cat text, p_rate numeric, p_card_rate numeric, p_note text default null, p_delete boolean default false)
returns jsonb language plpgsql security definer set search_path to 'public', 'core' as $$
declare v_me text := core.f_staff(p_code);
begin
  if v_me is null or not (core.f_has_perm(v_me, 'fee') or core.f_staff_is_mgr(v_me)) then
    raise exception '수수료 입력 권한이 없습니다' using errcode = '42501'; end if;
  return core.f_pnl_fee_save(p_channel, p_cat, p_rate, p_card_rate, p_note, p_delete, v_me);
end $$;

revoke all on function public.fn_pnl_out_bulk(jsonb), public.fn_store_out_bulk(text, jsonb), public.fn_store_fee_get(text),
                       public.fn_store_fee_set(text, text, text, numeric, numeric, text, boolean) from public;
grant execute on function public.fn_pnl_out_bulk(jsonb) to authenticated;
grant execute on function public.fn_store_out_bulk(text, jsonb), public.fn_store_fee_get(text),
                          public.fn_store_fee_set(text, text, text, numeric, numeric, text, boolean) to anon, authenticated;
