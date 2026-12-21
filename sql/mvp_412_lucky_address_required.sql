-- mvp_412 행운권 세부 내용 = 관심 상품군 + 배송 주소 필수 (2026-12-21 사용자 "주소 선택말고 필수로 하자 · 나중에 배송받아야하잖아")
--   ev.f_detail_save (고객 화면 fn_lucky_detail · 매장 행운권 탭 fn_store_lucky_issue 공통):
--   관심 상품군을 새로 넣는데 주소가 이번에도 없고 저장된 주소도 없으면 거절
--   이미 추첨 대상인 고객(주소 없이 세부 내용을 넣은 고객)은 그대로 둠 — 소급 여부는 따로 결정
-- 되돌리기: 아래 do 블록이 넣은 mvp_412 한 줄 삭제
do $do$
declare d text := pg_get_functiondef('ev.f_detail_save(bigint,jsonb,text)'::regprocedure);
        a text := $a$  update ev.entrant set
         interest = coalesce(left(v_int, 300), interest),$a$;
begin
  if position('mvp_412' in d) > 0 then return; end if;
  if (length(d) - length(replace(d, a, ''))) / length(a) <> 1 then raise exception 'f_detail_save 지점을 찾지 못함'; end if;
  execute replace(d, a, $b$  if v_int is not null and v_adr = '' and coalesce(pii.f_get('ev.entrant', p_ent::text, 'address'), '') = '' then   /* mvp_412 배송 주소 필수 */
    raise exception '당첨 경품 배송을 위해 주소를 적어 주세요' using errcode='22023';
  end if;
$b$ || a);
end $do$;
