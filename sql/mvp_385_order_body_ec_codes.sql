-- mvp_385 · 주문서 전송 — 거래유형·구분을 이카운트 코드로 보낸다 (2026-12-17)
--
-- 왜: 새 기본 모양(mvp_383)으로 처음 보낸 전표 20261208-38 이 거래유형 'VMS', 구분 빈칸으로 들어갔다.
--   · 거래유형: 글자 거래유형('오픈마켓')은 보내지 않아(mvp_140) 이카운트가 기본값(VMS)을 넣었다.
--   · 구분: ADD_CD_01 에 글자 '카드' 를 보냈는데 이카운트는 코드('04')만 받는다 → 빈칸.
-- 코드는 이카운트 주문수정 화면의 선택 상자에서 직접 읽었다 (2026-12-17):
--   거래유형  VMS 10 · 자체VMS 13 · 직판 14 · 임대 15 · 오픈마켓 16 · 유통 17 · 기타 18 · 프린터 19 · 부가세율 적용 11 · 미적용 12
--             직판1 1A · 에스몰 1B · 앤텍몰 1C · 위메프 1D · 스마트스토어 AT 1E · 옥션 1F · 지마켓 1G · 프라자몰 1H · 11번가 1I
--             쿠팡 1J · 카카오 1K · 티몬 1L · 카카오채널 1M · 기타1 1N · 스마트스토어 B2B 1O · 스마트스토어 가전시장 1P
--             SSG 1Q · 롯데온 1R · 토스쇼핑 1S · SK스토어 1T · 시흥몰 1U · HMALL 1V
--   구분      카드 04 · 현금 05 · 포인트 06 · 폐카 07 · 교환 08 · 반품 09 · 취소 10 · 임대중 11 · 착불 12 · 신용 13
--
-- 무엇: ec.code 에 새 종류 두 개 — 'io_type_ec'(거래유형 글자 → 이카운트 코드) · 'kind_ec'(구분 글자 → 코드).
--   core.f_order_body 가 여기에 등록된 글자만 코드로 바꿔 보낸다. 등록 안 된 글자 거래유형은 전처럼 안 보낸다.
--   지금 등록: 오픈마켓 → 16 · 카드 → 04 (온라인 주문 기본 모양에 쓰는 것만). 다른 것은 쓸 때 한 줄씩 넣는다.
--   기존 종류 'io_type'·'kind' 줄은 그대로 둔다 (11~14 '과세…' 는 이 계정 코드가 아니다 — 꺼져 있음).
-- 되돌리기: core.fn_src_backup 의 tag 'before mvp_385' 본문으로 f_order_body 를 다시 만든다.

insert into ec.code (kind, code, label, sort, active) values
  ('io_type_ec', '16', '오픈마켓', 1, true),
  ('kind_ec',    '04', '카드',     1, true)
on conflict (kind, code) do update set label = excluded.label, active = true;

do $outer$
declare v_src text; v_args text; v_new text;
  a1 text := $a$when 'kind' then q.kind_code$a$;
  b1 text := $b$when 'kind' then coalesce((select ck.code from ec.code ck where ck.kind = 'kind_ec' and ck.label = q.kind_code limit 1), q.kind_code)   /* 글자 구분 → 이카운트 코드 (mvp_385) */$b$;
  a2 text := $a$when 'deal_type' then case when coalesce(q.deal_type,'') ~ '^[0-9]+$' then q.deal_type end$a$;
  b2 text := $b$when 'deal_type' then coalesce((select ct.code from ec.code ct where ct.kind = 'io_type_ec' and ct.label = q.deal_type limit 1), case when coalesce(q.deal_type,'') ~ '^[0-9]+$' then q.deal_type end)   /* 등록된 글자 거래유형 → 이카운트 코드 (mvp_385) */$b$;
begin
  select p.prosrc, pg_get_function_arguments(p.oid) into v_src, v_args
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace and n.nspname = 'core'
   where p.proname = 'f_order_body';
  if (length(v_src) - length(replace(v_src, a1, ''))) / length(a1) <> 1 then raise exception 'kind 지점이 1개가 아닙니다'; end if;
  if (length(v_src) - length(replace(v_src, a2, ''))) / length(a2) <> 1 then raise exception 'deal_type 지점이 1개가 아닙니다'; end if;
  insert into core.fn_src_backup (fn, args, tag, src) values ('core.f_order_body', v_args, 'before mvp_385', v_src);
  v_new := replace(replace(v_src, a1, b1), a2, b2);
  execute format('create or replace function core.f_order_body(%s) returns jsonb
                  language plpgsql stable security definer
                  set search_path to ''pg_catalog'',''public'' as %L', v_args, v_new);
end $outer$;

-- (같은 날 덧붙임) 구분 칸 이름 — 머리(전표) 칸은 뒤에 _T 가 붙는다.
--   ec_field_map 의 kind 가 줄용 'ADD_CD_01' 이라 코드 04 를 보내도 구분이 빈칸이었다 (전표 20261208-39).
--   특이사항(remark)은 처음부터 머리용 'ADD_TXT_01_T'. 이카운트 주문수정 화면의 구분 선택 상자 이름도 ADD_CD_01_T.
update core.app_setting set value = jsonb_set(value::jsonb, '{kind}', '"ADD_CD_01_T"')::text
 where key = 'ec_field_map' and value::jsonb->>'kind' = 'ADD_CD_01';
