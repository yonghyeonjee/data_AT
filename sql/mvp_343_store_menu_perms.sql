-- mvp_343 (2026-12-03) — 상담센터 메뉴를 모두 권한으로 켜고 끄기 · 박은지는 매장 일 안 함
--
-- 사용자: (박은지 권한 화면 · 메뉴 화면) "이거 없애도 있는거 좀 불편해 매장 안해도 되는거면"
--   권한이 없던 메뉴(상담 · 구독 관리 · 내 고객 · CRM · 상담 현황 · 디스플레이 · 행운 이벤트 · 가격표 관리)는 권한을 꺼도 늘 보였다.
--   화면(store) 탭에 권한을 붙인다:
--     상담 · 구독 관리 · 상담 현황 → consult  ·  CRM → callback  ·  내 고객 → customer
--     디스플레이 관리 · 행운 이벤트 · 가격표 관리 → shop (새 권한 '매장 진열·행사')
--   지금 박은지 말고는 모두 consult · callback · customer 가 켜져 있어 다른 직원 메뉴는 그대로다.
--   shop 은 박은지 말고 권한을 직접 정한 직원(perm_set) 모두에게 켜고, 기본값(default_on)도 켠다.

insert into core.perm_def (code, label, scope, note, sort, default_on)
values ('shop', '매장 진열·행사', 'store', '상담센터 매장 묶음: 디스플레이 관리 · 행운 이벤트 · 가격표 관리. 끄면 메뉴에서 사라짐', 12, true)
on conflict (code) do update set label = excluded.label, note = excluded.note, sort = excluded.sort;
insert into core.staff_perm (staff_id, perm)
select s.id, 'shop' from core.staff s
 where s.active and s.perm_set and s.name <> '박은지'
   and not exists (select 1 from core.staff_perm x where x.staff_id = s.id and x.perm = 'shop');
update core.perm_def set label = '상담 (문의·현황·구독)', note = '상담센터 상담 · 구독 관리 · 상담 현황 메뉴와 상담 등록. 끄면 메뉴에서 사라짐' where code = 'consult';
update core.perm_def set label = 'CRM · 콜백', note = '상담센터 CRM(알림 · 콜백) 메뉴. 끄면 메뉴에서 사라짐' where code = 'callback';
update core.perm_def set label = '내 고객', note = '상담센터 내 고객(고객 조회) 메뉴. 끄면 메뉴에서 사라짐' where code = 'customer';
