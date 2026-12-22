-- mvp_425 (2026-12-22 · 적용됨) 이카운트 발행 기록 상태 — 다시 보낸 앞 전표는 '삭제됨'
-- 12/08 -81 을 지우고 같은 주문 33건을 -82 로 다시 보냈더니 두 기록이 같은 큐 줄(status sent)을 가리켜 -81 도 '발행' 으로 보였다.
-- fn_store_ec_issues 의 live = 큐 줄 중 void 가 아니고 그 줄의 ec_slip_no 가 이 기록의 전표번호인 것만 (부분 치환 1곳 · 원본 core.fn_src_backup tag 'before mvp_425')
--   filter (where q.status <> 'void') live
--   → filter (where q.status <> 'void' and q.ec_slip_no is not distinct from i.slip_no) live

-- 같은 날 추가: 자동 검증의 '이카운트' 칸 — [이카운트와 대조](scan)는 날짜별 장수·합계(ec.day_seen)만 남겨 발행 기록 검증(ec.slip_check)이 늘 '대조 전' 이었다.
-- core.f_slip_issue_verify : ec.slip_check 가 없으면 그 전표의 마지막 확인 명령(ec.slip_cmd kind check · done · 발행 뒤) 결과로
--   (found · mismatch 0 · 이카운트 화면 금액 = 보낸 합계 → ok · src 'check')
-- public.fn_store_ec_cmd_finish : 확인 명령이 끝나면 그 전표 f_slip_issue_verify 다시 (원본 tag 'before mvp_425')
