-- mvp_390 · 2026-12-18 · 주문서는 수집된 주문 전체가 대상 (송장 없는 미발송 주문도 올린다)
-- core.f_sl_to_order 가 sl_require_ship='on' 이면 미발송 주문을 건너뛰던 것을 끈다. 되돌리려면 'on'.
update core.app_setting set value='off' where key='sl_require_ship';
