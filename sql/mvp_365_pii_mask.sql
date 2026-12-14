-- mvp_365 · 2026-12-14 · 고객 개인정보 암호화 4~6단계 — 함수 전환 · 평문 가리기 · 정리 (적용 기록 — DB 에는 이미 반영됨)
-- 앞 단계: mvp_345_pii_encrypt.sql. DB 함수 주석에는 이 작업이 'mvp_353' 으로 적혀 있다(작업 중 번호) — 같은 작업이다.
-- 키·비밀값·고객 정보는 여기에 없다. 키는 Vault(pii_enc_key · pii_mac_key · sl_fn_key), 값은 어디에도 출력하지 않았다.
--
-- 결과 (2026-12-14 기준)
--   · 17개 표 · 사본(pii.field) 539,725칸 · 전환한 함수 101개(원본은 pii.fn_orig 에 보관) · pii.err 0
--   · 평문 칸은 전부 가린 값(가운데 *)으로 덮였다. 읽는 함수는 pii.f_get / f_getj 로 원래 값을, 찾기는 _mac(전체)·_m8(뒤 8자리) 지문으로.
--   · 정리 전 백업표 5개(7,455줄)는 pii.archive 에 암호화해 넣고 지웠다(pii.f_unarchive 로 되살림 — 되살림 대조 일치).
--
-- 표와 칸 (pii.spec · 종류 p 번호 · e 이메일 · t 글 · d 날짜(가린 뒤 null) · j json(f_scrub + {"_pii":"m"}))
--   core.orders          recv_phone:p, recv_address:t, raw_payload:j
--   crm.customer         phone:p, phone_alt:p, email:e, address:t, birth:d
--   crm.consult          phone:p, raw_payload:j
--   crm.quote            phone:p, summary:j, quote:j, region:t (region 은 견적서 주소가 평문으로 들어가던 칸 — 2026-12-14 추가)
--   crm.auto_send_queue  phone:p          crm.sms_message phone:p      crm.sms_optout phone:p
--   crm.rental_contract  phone:p, address:t, raw:j      crm.submission customer_phone:p, raw_payload:j
--   crm.web_inquiry      phone:p, email:e
--   dps.sale             buyer_phone:p, receiver_phone:p, buyer_address:t      dps.sale_item address:t
--   ec.customer          phone:p, mobile:p, addr:t      ec.order_queue phone:p, addr:t      ec.order_request cust_phone:p
--   ev.entrant           phone:p          raw.godo_order_hist data:j
--
-- 트리거
--   zy_pii_macs  BEFORE  pii.f_macs('<번호칸들>')  — 평문 번호에서 <칸>_mac · <칸>_m8 · <칸>_len · <칸>_mob 을 채운다(가린 값이면 그대로).
--   zz_pii_mask  BEFORE  pii.f_capture (BEFORE 모드) — 사본을 쓰고 행에는 가린 값을 넣는다. upsert 는 GUC 'pii.pend' 로 넘긴다.
--   표마다 pii.f_mask_trigger_on(src) 로 켜고 pii.f_mask_trigger_off(src) 로 끈다(capture 트리거 복원 · setting 'masked:src' 지움).
--
-- 가리기 순서 (큰 표는 나눠서)
--   select pii.f_missing('core.orders');                  -- 사본 없는 평문 칸 수 — 모두 0 이어야 시작
--   select pii.f_save_snap('pre', 't_d_4_snap');          -- 대조용 스냅샷(md5 만 · 고객 값 없음)
--   select pii.f_mask_trigger_on('core.orders');
--   select pii.f_mask_all('core.orders', 25000);          -- 0 이 될 때까지 · 같은 문장에 그 표를 읽는 select 를 섞지 않는다(ALTER 충돌)
--   select pii.f_save_snap('post', 't_d_4_snap');         -- 앞뒤 비교 · 순서만 다른 것은 pii.f_canon 으로 걸러 본다
--   되돌리기: pii.f_unmask_chunk(src, lim) 를 0 이 될 때까지 → pii.f_mask_trigger_off(src)  (crm.consult 로 왕복 시험 — md5 동일)
--   대조용(되돌리는 블록 안에서만): pii.f_unmask_where(src, '조건')
--
-- 앞뒤 대조에서 본 것 (고객 값 없이 건수·md5 만)
--   · 다른 것은 모두 동점 순서(같은 시각 · limit 경계)이거나 스냅샷이 평문 칸으로 검색어를 고르던 것 — 되돌려 대조하면 같다.
--   · 번호 가운데 1~3자리 검색은 더 안 된다(합의). 4자리 이상 · 8자리 · 전체 번호 검색은 같다.
--   · f_sms_send 시험 모드 앞뒤 같음(실제 발송 없음) · DPS→원장 동기화 6건 사본 평문 일치 · 샵링커 배송비 300건 같음.
--
-- 이번에 고친 것
--   · crm.auto_send_queue 유일 색인: 가린 번호끼리 겹쳐 (rule_code, run_date, phone) → (rule_code, run_date, phone_mac) where not is_test
--   · crm.customer.phone_len / phone_mob 칸(트리거가 채움) — '10자리 이상' · '휴대폰' 판정을 복호화 없이.
--       core.f_home_build · fn_crm_funnel · fn_crm_pool · core.f_customer_stats_build · fn_crm_targets_v2 · core.f_auto_rule_ext ·
--       core.f_vms_payload_build 가 이 칸을 쓴다 — 결과 같음, VMS 집계 19.7→5.0초 · 퍼널 5.4→0.4초.
--   · 숫자 없는 검색어가 모든 행을 맞히던 오래된 버그(가리기 전부터): fn_customer_list · fn_order_list · fn_order_summary
--       'when v_d = '''' then true / phone is not null' → 'then false'. 없는 이름 검색 85,253건 → 0건, 이름·번호·뒤4자리 검색은 그대로.
--   · fn_sms_log: STABLE → VOLATILE (기록을 쓰는 함수).
--   · fn_submit_inquiry: botVerify 병합이 가린 excluded.raw_payload 대신 들어온 평문을 쓴다.
--   · 가린 값만 담게 된 색인 정리: crm.ix_cust_d8 · crm.ix_cust_email · ec.ec_customer_mobile_idx 지움, crm.ix_cust_phone 다시 만듦,
--     가린 표 전부 VACUUM (지운 행에 남은 옛 평문 정리). WAL·PITR 백업에는 보관 기간 동안 옛 평문이 남는다.
--   · 샵링커 edge 함수 접근 키를 코드에서 뺐다 — Vault 'sl_fn_key' 를 service_role 전용 public.fn_sl_fn_key() 로 읽는다(값은 그대로라 GitHub 설정 그대로).
--
--   · crm.quote.region(견적서 주소 57건)도 가림: 읽는 곳 fn_quote_public · core.f_quote_customer_lookup · 뷰 crm.v_inquiry(→ fn_inquiry_list)는
--     coalesce(pii.f_get('crm.quote', id, 'region'), region) · core.f_quote_store upsert 는 excluded.region 대신 평문 v_addr.
--     앞뒤 대조(pii.t_region_snap · 문의 목록 지역 · 공개 견적서 33개 · 고객 찾기 40건) md5 같음.
--   · 에이전트 묶음 e: ec.order_request.cust_phone · raw.godo_order_hist.data(39,713행) · crm.quote summary/quote json 가림 —
--     fn_store_requests · core.f_godo_hist_apply · core.f_dps_godo_keys_refresh · fn_quote_public/page_list/page_get/feed · core.f_quote_store 전환.
--   · upsert 함정: 'col = coalesce(excluded.col, 옛것)' 은 새 값과 옛 값의 가린 모양이 같으면 새 평문을 놓친다 → 들어온 평문 변수를 쓸 것.
--   · 고객 정보만 가린다(사용자 결정 2026-12-14): pii.f_scrub 의 휴대폰 찾기를 앞뒤가 숫자가 아닌 곳으로 좁힘
--     '(?<![0-9])01[016789][- .]?[0-9]{3,4}[- .]?[0-9]{4}(?![0-9])' — 주문번호·PG 거래 번호·송장(invoice·ship_no)·외부채널주문번호·
--     카테고리명·입금계좌 같은 긴 숫자 안의 010… 은 더 안 가린다. 이미 잘못 가린 json 은 pii.f_rescrub(src, f, lim) 으로 사본에서 다시 가림
--     (고도몰 이력 7,100행 · 주문 원장 6,865행 · 나머지 표 0). 고객 번호·주소·이메일·생일은 그대로 가려져 있다.
--
-- 아래는 이번에 새로 만든 작은 것들의 정의다. 큰 함수 본문은 DB 가 원본(select pg_get_functiondef('pii.f_mask_all'::regproc)).
--   pii.f_missing · f_unmask_chunk · f_mask_trigger_on/off · f_mask_all · f_mask_chunk · f_canon · mask_snap · f_save_snap ·
--   f_archive / f_unarchive · f_sweep · t_*_snap(대조 스냅샷)

alter table crm.customer add column if not exists phone_len smallint, add column if not exists phone_mob boolean;

create unique index if not exists ux_auto_send_q_mac on crm.auto_send_queue (rule_code, run_date, phone_mac) where not is_test;

create or replace function public.fn_sl_fn_key() returns text language sql stable security definer set search_path = '' as $f$
  /* mvp_353 — 샵링커 edge 함수가 접근 키를 읽는 곳. service_role 만 */
  select decrypted_secret from vault.decrypted_secrets where name = 'sl_fn_key' limit 1
$f$;
revoke all on function public.fn_sl_fn_key() from public, anon, authenticated;
grant execute on function public.fn_sl_fn_key() to service_role;
-- 키 넣기(이미 했다 · 값은 기존 edge 함수 상수를 옮김 — 여기 적지 않는다):
-- select vault.create_secret('<값>', 'sl_fn_key', '샵링커 수집 함수 접근 키(k)');

create or replace function pii.f_sweep_all() returns jsonb language plpgsql as $f$
/* mvp_353 — 원본 행이 사라진 사본(고아)을 표마다 치운다 */
declare r record; o jsonb := '{}'; n int; t0 timestamptz;
begin
  for r in select src from pii.spec order by src loop
    t0 := clock_timestamp();
    begin n := pii.f_sweep(r.src); o := o || jsonb_build_object(r.src, jsonb_build_object('n', n, 's', round(extract(epoch from clock_timestamp() - t0)::numeric, 1)));
    exception when others then o := o || jsonb_build_object(r.src, 'ERR ' || left(sqlerrm, 80));
      insert into pii.err (src, k, msg) values (r.src, null, 'f_sweep_all: ' || sqlerrm);
    end;
  end loop;
  return o;
end $f$;
revoke all on function pii.f_sweep_all() from public, anon, authenticated;
-- 매일 03:30 KST 돌리기 — 2026-12-14 등록함(job 26): select cron.schedule('pii-sweep', '30 18 * * *', $$select pii.f_sweep_all()$$);

create or replace function pii.f_fill_len(p_lim int) returns int language plpgsql as $f$
/* phone_len / phone_mob 옛 자료 채우기 (0 이 될 때까지) */
declare n int;
begin
  alter table crm.customer disable trigger user;
  with z as (select c.id, pii.f_dec(f.enc) v from crm.customer c join pii.field f on f.src = 'crm.customer' and f.f = 'phone' and f.k = c.id::text
             where c.phone is not null and c.phone_len is null limit p_lim)
  update crm.customer c set phone_len = length(z.v), phone_mob = regexp_replace(coalesce(z.v,''), '[^0-9]', '', 'g') ~ '^01[016789][0-9]{7,8}$' from z where c.id = z.id;
  get diagnostics n = row_count;
  alter table crm.customer enable trigger user;
  return n;
end $f$;
revoke all on function pii.f_fill_len(int) from public, anon, authenticated;
