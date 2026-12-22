-- mvp_427 · 2026-12-22 · 행운권 참여 고객의 유입 경로 = 'lucky' (DB 에 적용됨 · 기록용)
-- 원인: ev.f_crm_consent(행운권 등록 → 고객 명부)가 source_channels 에 'store'(매장 판매 입력)를 붙였다
--       → 보낼 고객 찾기 › 유입 경로별 표에 행운권이 4명(구독 상담 신청한 사람)만 잡히고 나머지는 '매장 판매 입력' 에 섞였다
-- ① ev.f_crm_consent 부분 치환: array['store'] (2곳) → array['lucky'] · consent_source·동의 이력은 그대로 'store'
--    원본 core.fn_src_backup (fn 'ev.f_crm_consent', tag 'before mvp_427')
do $outer$
declare v_src text; v_args text; c int;
begin
  select p.prosrc, pg_get_function_arguments(p.oid) into v_src, v_args from pg_proc p join pg_namespace n on n.oid=p.pronamespace and n.nspname='ev' where p.proname='f_crm_consent';
  c := (length(v_src)-length(replace(v_src,'array[''store'']','')))/length('array[''store'']');
  if c<>2 then raise exception 'array[store] 지점 % 개', c; end if;
  insert into core.fn_src_backup(fn, tag, src) values ('ev.f_crm_consent','before mvp_427', v_src);
  execute format('create or replace function ev.f_crm_consent(%s) returns void language plpgsql volatile security definer set search_path to ''pg_catalog'',''public'' as %L', v_args, replace(v_src,'array[''store'']','array[''lucky'']'));
end $outer$;

-- ② 이미 들어간 고객: 행운권 참여자(ev.entrant.buyer_key) 전부에 'lucky' 더함 ·
--    행운권으로 처음 생긴 고객(첫 등록 2분 전 이후 생성)이고 매장·DPS 주문도 매장 상담도 없으면 'store' 뺌
--    바꾸기 전 값 core.customer_lucky_src_bak_20261222 (buyer_key, old_channels) · 결과 lucky 63명(그중 store 같이 17)
create table if not exists core.customer_lucky_src_bak_20261222 as
select c.buyer_key, c.source_channels as old_channels, now() as saved_at from crm.customer c
where c.buyer_key in (select buyer_key from ev.entrant where buyer_key is not null);
alter table core.customer_lucky_src_bak_20261222 enable row level security;
with k as (select buyer_key, min(created_at) first_at from ev.entrant where buyer_key is not null group by 1),
t as (select c.buyer_key,
  (c.first_seen_at >= k.first_at - interval '2 minutes'
   and not exists(select 1 from core.orders o where o.buyer_key=c.buyer_key and o.source in ('store','dps'))
   and not exists(select 1 from crm.consult s where s.buyer_key=c.buyer_key and s.source='store')) only_lucky
  from crm.customer c join k using (buyer_key))
update crm.customer c set source_channels = (
   select array_agg(distinct x order by x) from unnest(coalesce(c.source_channels,'{}'::text[]) || array['lucky']) x
   where not (t.only_lucky and x='store'))
from t where t.buyer_key=c.buyer_key;
-- 되돌리기: update crm.customer c set source_channels=b.old_channels from core.customer_lucky_src_bak_20261222 b where b.buyer_key=c.buyer_key;
