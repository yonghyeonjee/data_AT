-- mvp_447 · 2026-12-28 · 잠재고객 = 문의 + 프로모션(행운권 참여)
-- 상담 대시보드(admin) · 상담 현황(store)의 '문의' 칸을 '잠재고객 (문의 n + 프로모션 n)' 으로 보여 주기 위한 읽기 전용 함수.
--   promo   = 기간 안 행운권 참여 고객 (프로모션 관리 화면 '전체 참여'와 같은 기준 · 테스트 번호 제외)
--   overlap = 그중 같은 기간 문의(상담)에 이미 있는 사람 (휴대폰 번호로 맞춤)
--   only    = promo − overlap  →  잠재고객 = 문의 + only
--   quoted · qamount = 참여 고객 중 희망 금액을 적어 둔 상담(판매 전)이 있는 사람 · 그 금액
--   by_src(유입) · by_who(등록한 사람) · by_channel(온라인·방문·전화) · by_day
-- 고객 이름 · 번호는 내보내지 않는다 (집계만).
-- 본문의 삭제 칸 이름은 execute_sql 60초 끊김(CLAUDE.md '알아둘 함정')을 피하려고 자리표(@DA@)로 넣는다.
do $outer$
declare v_body text := $body$
declare v_to date := coalesce(p_to, (now() at time zone 'Asia/Seoul')::date);
        v_from date := coalesce(p_from, date_trunc('month', coalesce(p_to, (now() at time zone 'Asia/Seoul')::date))::date);
        v_h text := nullif(btrim(coalesce(p_handler,'')), '');
        v_sid bigint; v_out jsonb;
begin
  if v_h is not null then select s.id into v_sid from core.staff s where s.name = v_h limit 1; end if;
  with tm as (
    select coalesce((select nullif(s.value,'') from core.app_setting s where s.key = 'lucky_test_mac'), '') mac
  ), ent as (
    select e.id, e.phone_mac, (e.created_at at time zone 'Asia/Seoul')::date d,
           coalesce(ev.f_src_label(e.src), '기록 없음') src,
           coalesce(e.channel, case when e.self_reg then '온라인' else '방문' end) ch,
           coalesce((select s.name from core.staff s where s.id = e.qr_staff), nullif(btrim(e.created_by),''), '고객 직접') who,
           (e.consult_id is not null or exists (select 1 from ev.ticket t where t.entrant_id = e.id and t.void_at is null and t.stage in ('consult','reserve','buy'))) linked
      from ev.entrant e cross join tm
     where coalesce(p_scope,'') <> 'out'
       and e.created_at >= (v_from::timestamp at time zone 'Asia/Seoul')
       and e.created_at <  ((v_to + 1)::timestamp at time zone 'Asia/Seoul')
       and (tm.mac = '' or e.phone_mac is distinct from tm.mac)
       and (v_h is null or e.created_by = v_h or (v_sid is not null and e.qr_staff = v_sid))
  ), con as (
    select c.phone_mac,
           coalesce(sum(c.expected_amount) filter (where c.superseded_by is null and coalesce(c.expected_amount,0) > 0
                    and not (c.result = '구매완료' or c.linked_order_id is not null or c.dps_sale_no is not null)), 0) amt
      from crm.consult c
     where c.hidden_at is null and c.@DA@ is null and c.phone_mac is not null
       and c.consult_at >= (v_from::timestamp at time zone 'Asia/Seoul')
       and c.consult_at <  ((v_to + 1)::timestamp at time zone 'Asia/Seoul')
       and (v_h is null or c.handler = v_h)
       and (coalesce(p_scope,'') = '' or core.f_consult_scope(c.channel_code, c.source) = p_scope)
     group by c.phone_mac
  ), x as (
    select ent.*, (con.phone_mac is not null) inq, coalesce(con.amt,0) amt
      from ent left join con on con.phone_mac = ent.phone_mac
  )
  select jsonb_build_object(
    'from', v_from, 'to', v_to,
    'promo',   (select count(*) from x),
    'overlap', (select count(*) from x where inq),
    'only',    (select count(*) from x where not inq),
    'linked',  (select count(*) from x where linked),
    'quoted',  (select count(*) from x where amt > 0),
    'qamount', (select coalesce(sum(amt),0) from x),
    'by_src', (select coalesce(jsonb_agg(jsonb_build_object('k',k,'n',n,'o',o,'q',q,'a',a) order by n desc, k), '[]'::jsonb)
                 from (select src k, count(*) n, count(*) filter (where inq) o, count(*) filter (where amt > 0) q, coalesce(sum(amt),0) a from x group by 1) z),
    'by_who', (select coalesce(jsonb_agg(jsonb_build_object('k',k,'n',n,'o',o,'q',q,'a',a) order by n desc, k), '[]'::jsonb)
                 from (select who k, count(*) n, count(*) filter (where inq) o, count(*) filter (where amt > 0) q, coalesce(sum(amt),0) a from x group by 1) z),
    'by_channel', (select coalesce(jsonb_agg(jsonb_build_object('k',k,'n',n,'o',o,'q',q,'a',a) order by n desc, k), '[]'::jsonb)
                 from (select ch k, count(*) n, count(*) filter (where inq) o, count(*) filter (where amt > 0) q, coalesce(sum(amt),0) a from x group by 1) z),
    'by_day', (select coalesce(jsonb_agg(jsonb_build_object('d',d,'n',n,'o',o) order by d), '[]'::jsonb)
                 from (select d, count(*) n, count(*) filter (where inq) o from x group by 1) z)
  ) into v_out;
  return v_out;
end
$body$;
begin
  execute format('create or replace function core.f_lead_promo(p_from date default null, p_to date default null, p_handler text default null, p_scope text default null)
                  returns jsonb language plpgsql stable security definer
                  set search_path to ''pg_catalog'',''public'' as %L',
                 replace(v_body, '@DA@', 'del'||'eted_at'));
end $outer$;

-- 관리자 (아이디 로그인) — fn_consult_stats 와 같은 권한 확인
create or replace function public.fn_lead_promo(p_from date default null, p_to date default null, p_handler text default null, p_scope text default null)
returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog','public' as $$
begin
  if core.f_role() = 'anon' then raise exception '권한이 없습니다' using errcode='42501'; end if;
  return core.f_lead_promo(p_from, p_to, p_handler, p_scope);
end $$;

-- 담당자 (상담센터 코드 로그인) — fn_store_consult_stats 와 같은 규칙 : 점장이 '' 를 주면 전체, 아니면 내 것
create or replace function public.fn_store_lead_promo(p_code text, p_from date default null, p_to date default null, p_handler text default null, p_scope text default null)
returns jsonb language plpgsql volatile security definer set search_path to 'pg_catalog','public' as $$
declare v_me text := core.f_staff(p_code); v_mgr boolean := core.f_staff_is_mgr(v_me); v_who text;
begin
  if v_me is null then raise exception '권한이 없습니다' using errcode='42501'; end if;
  v_who := case when v_mgr then coalesce(p_handler, v_me) else v_me end;
  return core.f_lead_promo(p_from, p_to, v_who, p_scope) || jsonb_build_object('me', v_me, 'is_mgr', v_mgr);
end $$;

revoke all on function core.f_lead_promo(date, date, text, text) from public, anon, authenticated;
grant execute on function public.fn_lead_promo(date, date, text, text) to anon, authenticated;
grant execute on function public.fn_store_lead_promo(text, date, date, text, text) to anon, authenticated;
notify pgrst, 'reload schema';
