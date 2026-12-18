-- (파일 번호 mvp_392 · 처음 적용할 때 이름은 mvp_389 — 번호가 겹쳐 옮김. 백업 태그는 before mvp_389 그대로)
-- mvp_389 (2026-12-18) 주문서 변환 결과(미리보기)의 일자 · 특이사항을 실제 전표와 같게
--
-- 왜: 12/8 수집분 3건을 담당자 순서대로 시험 발행하던 중, 단계별 모드 4단계(변환 결과)에
--     S몰 주문이 일자 12/07(주문일) · 특이사항 '온라인판매건 / 2026-12-18' 로 보였다.
--     실제 전표(core.f_sl_to_order · mvp_388)는 일자 12/08(수집일) · 특이사항 '온라인판매건' 으로 올라간다.
--     담당자가 미리보기에서 본 것과 이카운트에 올라간 것이 달라 보이면 안 된다.
-- 무엇: core.f_sl_preview 부분 치환 3곳 (원문은 core.fn_src_backup · fn 'core.f_sl_preview' · tag 'before mvp_389')
--   1) 임시 표 select 목록에 o.collected_at 추가
--   2) io_date = sl_date_basis 가 'collect' 면 coalesce(collected_at, order_at), 아니면 order_at (KST 날짜)
--   3) remark 끝의 ' / 오늘 날짜' 꼬리 제거 (sl_remark 그대로)
-- 확인: 시험 주문 3건 미리보기 = io 2026-12-08 · 특이사항 온라인판매건 · 담당 박은지 · 거래처 AT0000074330
--       → 전송한 전표 20261208-45~47 과 같음 (시험 뒤 삭제).
-- 적용: 이 파일은 기록용이다. DB 에는 2026-12-18 apply_migration 'mvp_389_sl_preview_collect_date' 로 반영됨.
--       (본문에 temp table … on commit 구문이 있어 MCP 로 보낼 때는 서버 원문을 읽어 치환한다 — CLAUDE.md '함정' 참고)

do $outer$
declare v_src text; v_args text; v_new text;
begin
  select p.prosrc, pg_get_function_arguments(p.oid) into v_src, v_args
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace and n.nspname = 'core'
   where p.proname = 'f_sl_preview';

  insert into core.fn_src_backup (fn, args, tag, src) values ('core.f_sl_preview', v_args, 'before mvp_389', v_src);

  if position('o.channel_name, o.buyer_name_raw, o.order_at, o.alt_order_no,' in v_src) = 0 then raise exception '지점 1 없음'; end if;
  if position('''io_date'', (max(order_at) at time zone ''Asia/Seoul'')::date,' in v_src) = 0 then raise exception '지점 2 없음'; end if;

  v_new := replace(v_src,
    'o.channel_name, o.buyer_name_raw, o.order_at, o.alt_order_no,',
    'o.channel_name, o.buyer_name_raw, o.order_at, o.alt_order_no, o.collected_at,');

  v_new := replace(v_new,
    '''io_date'', (max(order_at) at time zone ''Asia/Seoul'')::date,',
    '''io_date'', (max(case when coalesce((select s.value from core.app_setting s where s.key = ''sl_date_basis''),''order'') = ''collect'' then coalesce(collected_at, order_at) else order_at end) at time zone ''Asia/Seoul'')::date,   /* mvp_389 — 실제 전표(f_sl_to_order)와 같은 날짜 */');

  -- 3) 특이사항 꼬리: || ' / ' || to_char((now() at time zone 'Asia/Seoul')::date,'YYYY-MM-DD')
  v_new := regexp_replace(v_new,
    '\s*\|\|\s*'' / ''\s*\|\|\s*to_char\(\(now\(\) at time zone ''Asia/Seoul''\)::date,\s*''YYYY-MM-DD''\)', '', 'g');

  if v_new = v_src then raise exception '바뀐 것이 없음'; end if;

  execute format('create or replace function core.f_sl_preview(%s) returns jsonb
                  language plpgsql volatile
                  set search_path to ''pg_catalog'',''public'' as %L', v_args, v_new);
end $outer$;
