-- mvp_462 (2026-12-31) 광주은행BC 제휴카드 1월 값 — 월 6,000원 추가 캐시백·장기 무이자 종료 (자료만)
-- ① SDP 판 261231-1 = 261103-1 에서 CARD 의 광주은행BC t 만 기본 금액(10,000/12,000/14,000)으로. 다른 카드·변수 21개는 그대로
-- 되돌리기: select fn_sdp_publish(4);  (관리자) + sub.policy_log 의 광주은행BC before
do $$
declare p jsonb := public.fn_sdp_export(); v_body text; v_new text; fs jsonb; r jsonb;
begin
  if p->>'ver' <> '261103-1' then raise exception '지금 판이 261103-1 이 아닙니다: %', p->>'ver'; end if;
  select v->>'body' into v_body from jsonb_array_elements(p->'files') f, jsonb_array_elements(f->'vars') v where v->>'name' = 'CARD';
  v_new := regexp_replace(v_body, '("광주은행BC": \{\s*"m": 36,\s*"t": \{\s*"30만↑": )16000(,\s*"70만↑": )18000(,\s*"100만↑": )20000', '\110000\212000\314000');
  if v_new = v_body or ((v_new::jsonb) - '광주은행BC') <> ((v_body::jsonb) - '광주은행BC') then raise exception '카드표가 예상과 다릅니다'; end if;
  select jsonb_agg(case when f->>'file' = 'data_cards' then jsonb_set(jsonb_set(f, '{vars,0,body}', to_jsonb(v_new)), '{head}', to_jsonb(
      E'/* ===== SDP 구독 계산기 데이터 — 카드사 청구할인 혜택 | 버전 2701 | 변수: CARD ===== */\n/*   2701 갱신: 광주은행BC 월 6,000원 프로모션 종료(기본 금액만) · 나머지 카드는 1103 과 같음 */\n'::text)) else f end order by o)
    into fs from jsonb_array_elements(p->'files') with ordinality t(f, o);
  r := core.f_sdp_save(jsonb_build_object('ver', '261231-1', 'note', '1월 제휴카드 — 광주은행BC 프로모션 종료', 'files', fs), 'mvp_462', true);
  if (r->'diff'->>'vars_changed')::int is distinct from 1 then raise exception '카드표 말고 다른 것도 바뀝니다: %', r; end if;
end $$;
-- ② 유의사항 문구
select sub.f_card_save(jsonb_build_object('card', '광주은행BC', 'note', '2026-12-31 본사 1월 자료 기준',
  'notes', jsonb_build_array(
    '실적 구간별 기본 캐시백만 적용됩니다. (월 6,000원 추가 캐시백은 2026년 12월 종료)',
    '결제 건이 여러 건이면 합산해 월 한도를 적용합니다.',
    '캐시백 지급일: 고객별 차월 결제일 D+2영업일 · 연회비 2.9만원(국내)')), 'claude@2026-12-31');
