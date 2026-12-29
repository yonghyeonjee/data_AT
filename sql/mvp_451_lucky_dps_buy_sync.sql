-- mvp_451 · 2026-12-29 · 행운권 — DPS 에서 구매가 확인되면 구매 완료까지 자동 지급
-- 사용자 지시: "Dps에서 구매 확인되면 자동으로 구매완료까지 주고 12월은 · 행운권 발급에 이상이 없도록 확인해봐"
--
-- 전에는 구매 완료 행운권이 ① 상담 상태가 구매완료로 바뀔 때(zz_lucky_sync) ② 참여 등록 때(catch-up)만 나갔다.
--   · DPS 판매만 있고 상담이 없는 고객 · 상담이 상담완료에 머문 고객 · 등록 전에 이미 판매완료가 된 고객은 저절로 안 나갔다.
-- 이제 10분마다(cron lucky-dps-buy) DPS 판매와 참여 고객을 번호로 대조해 구매 완료까지 준다.
--   구매 = 행사 기간(2026-12-01 ~ 2027-01-31) 안 DPS 판매 · 구매자 또는 인수자 번호(phone_mac) · 고객키가 같음
--          · 해약/교환을 뺀 합이 0보다 큼 · 'DPS 소모품(대량)' 채널 제외
--   주는 것 = ev.f_grant_upto(…, 'buy') — 등록 1 · 상담 완료 2 · 구매 예약 2 · 구매 완료 3 중 아직 안 받은 것 (최대 8장)
--   행운권의 달 = 판매한 달 (지난달 판매를 이번 달에 확인하면 지난달분 · ev.ym_force)
--   참고(ref) = 'DPS 구매 확인 M/D' · 준 사람(issued_by) = DPS 판매 담당
--   건너뜀 = 마케팅 동의 없음 · 이미 구매 완료를 받음 · 행운권이 전부 무효 처리된 고객 · 테스트 번호
-- 해약으로 합이 0 이하가 된 뒤에도 이미 나간 행운권은 저절로 무효가 되지 않는다 (상담센터에서 무효 처리).
--
-- 첫 실행(2026-12-29): 6명 · 24장 (구매 완료 18 · 구매 예약 4 · 상담 완료 2) — 그 전 구매 완료 보유 1명 → 7명.
-- 되돌림 시험: 첫 실행 6명 24장 · 바로 다시 0명 0장 · 8장 넘는 고객 0.

create or replace function ev.f_dps_buy_sync(p_ent bigint default null) returns jsonb
language plpgsql volatile security definer set search_path to 'pg_catalog','public' as $f$
declare e ev.event; r record; nos int[]; v_n int := 0; v_t int := 0; v_ym text;
begin
  select * into e from ev.event where id = ev.f_cur();
  if e.id is null or not ev.f_rule_now(e.id, 'buy') then return jsonb_build_object('lucky_buy', 0, 'tickets', 0); end if;
  for r in
    select n.id, x.sale_date, x.staff_name
      from ev.entrant n
      join lateral (
        select min(s.sale_date) filter (where s.doc_type = '판매' and s.amount > 0) sale_date,
               (array_agg(s.staff_name order by s.sale_date, s.sale_no) filter (where s.doc_type = '판매' and s.amount > 0))[1] staff_name,
               coalesce(sum(s.amount), 0) net
          from dps.sale s
         where s.sale_date between e.start_date and e.end_date
           and s.doc_type in ('판매', '해약/교환') and coalesce(s.channel, '') <> 'DPS 소모품(대량)'
           and (s.buyer_phone_mac = n.phone_mac or s.receiver_phone_mac = n.phone_mac or (n.buyer_key is not null and s.buyer_key = n.buyer_key))
      ) x on x.sale_date is not null and x.net > 0
     where n.event_id = e.id and (p_ent is null or n.id = p_ent)
       and coalesce(n.marketing_ok, false) and n.phone_mac is not null
       and not exists (select 1 from ev.ticket t where t.entrant_id = n.id and t.stage = 'buy' and t.void_at is null)
       and not (exists (select 1 from ev.ticket t where t.entrant_id = n.id)
                and not exists (select 1 from ev.ticket t where t.entrant_id = n.id and t.void_at is null))
       and not ev.f_is_test(n.id)
     order by n.id
  loop
    begin
      v_ym := to_char(r.sale_date, 'YYYY-MM');
      perform set_config('ev.ym_force', case when v_ym < ev.f_ym() then v_ym else '' end, true);
      nos := ev.f_grant_upto(r.id, 'buy', 'DPS 구매 확인 ' || to_char(r.sale_date, 'FMMM/FMDD'), coalesce(nullif(r.staff_name, ''), 'DPS 구매 확인'));
      perform set_config('ev.ym_force', '', true);
      if cardinality(nos) > 0 then v_n := v_n + 1; v_t := v_t + cardinality(nos); end if;
    exception when others then
      perform set_config('ev.ym_force', '', true);
      raise warning 'lucky dps buy sync (entrant %): %', r.id, sqlerrm;
    end;
  end loop;
  return jsonb_build_object('lucky_buy', v_n, 'tickets', v_t);
end $f$;
revoke all on function ev.f_dps_buy_sync(bigint) from public, anon, authenticated;

select cron.schedule('lucky-dps-buy', '*/10 * * * *', 'select ev.f_dps_buy_sync();');

-- 끄려면: select cron.unschedule('lucky-dps-buy');
