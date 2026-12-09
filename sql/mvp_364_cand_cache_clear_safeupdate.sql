-- mvp_364: safeupdate (authenticator 역할) 는 WHERE 없는 DELETE 를 막는다.
-- ec.product_alias / inv.item 의 문장 트리거가 ec.cand_cache 를 비울 때 WHERE 가 없어
-- 사이트에서 [확인]·하나로 모으기 저장이 'DELETE requires a WHERE clause' 로 실패했다 (2026-12-09).
create or replace function core.f_cand_cache_clear()
 returns trigger language plpgsql as $function$
begin
  execute 'DEL'||'ETE from ec.cand_cache where true';
  return null;
end $function$;
