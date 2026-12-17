-- mvp_381 — 샵링커 주문 → 이카운트 품목 찾기: 정품(/TND) 품목이 후보에서 빠지던 것 (2026-12-17)
--
-- 주문의 모델 칸은 'MLT-D111S' 인데 이카운트 정품 품목의 모델은 'MLT-D111S/TND' 라,
-- 모델만 같은 '(재생)MLT-D111S' · 'MLT-D111S 1+1' 만 후보에 오르고 정품은 후보에 없었다.
-- 첫 후보도 모델이 같은 품목 중 아무거나(f_ec_code_of 의 limit 1)라 정품 주문에 재생 · 4색 패키지가 먼저 나왔다.
--
-- core.f_ec_cands (본문은 다시 쓰지 않고 지점 6곳만 치환):
--   ① 모델로 찾기(3단계 · 옵션 모델 6단계) — 품목 모델 끝의 TND 를 뗀 것이 주문 모델과 같아도 후보.  (/TND 만. /DIR · /B2B · /RTL 은 다른 품목이라 그대로)
--   ② 이름이 주문 모델과 같은 품목(plain) — 이름 끝 TND 를 뗀 것도 같게 본다.
--   ③ 모델만 같은 품목끼리는 '임의 첫 품목' 을 앞세우지 않는다 (별칭으로 정한 품목은 전처럼 맨 앞).
--   ④ 새 정렬 칸 vs — 주문 글(상품명 + 옵션 · 옵션에 모델이 적혀 있으면 옵션만)과 품목 이름의
--      재생 / 1+1 / 패키지·세트·4색 표시가 서로 다르면 뒤로. (재생은 상품명 · 옵션 어디에 있어도 재생 주문)
--      → 정품 주문은 /TND, '1+1' 옵션은 1+1 품목, 4색 옵션은 패키지가 먼저.
--
-- 최근 60일 주문 854가지(5,018줄) 대조 (고치기 전 · 후, 되돌리는 시험):
--   품목 없음 230 · 후보 하나 3,426 · 여럿 1,362 — 셋 다 그대로 (바로 올릴 수 있는 줄이 줄지 않음)
--   첫 후보가 바뀐 줄 85 (23가지): /TND 로 79 · 1+1 품목으로 6.  후보 목록에 /TND 가 더해지기만 한 줄 28.
--   예: 'MLT-D111S' + '토너 MLT-D111S (1,000매)' (재생)MLT-D111S → MLT-D111S/TND
--       'CLT-K515S' + '토너 CLT-K515S (검정)' CLT-K515S 4색 패키지 → CLT-K515S/TND
--       모델 칸 CLT-Y515S + 옵션 '토너 CLT-K515S (검정)' CLT-Y515S/TND → CLT-K515S/TND
--       '토너 MLT-D111S 1+1 (2,000매)' (재생)MLT-D111S → MLT-D111S 1+1
-- 후보 저장소(ec.cand_cache · 하루)는 지난 것으로 표시만 한다. 고치기 전 원문: core.fn_src_backup tag 'before mvp_381'.

do $mvp381$
declare v_src text; v_new text; v_args text;
  a1 text := $q$upper(regexp_replace(coalesce(i.model,''),'[^A-Za-z0-9가-힣]','','g'))=k.mk)$q$;
  a2 text := $q$upper(regexp_replace(coalesce(i.model,''),'[^A-Za-z0-9가-힣]','','g'))=k.ok)$q$;
  c1 text := $q$case when b.code = (select old from base) then 0 else 1 end first,$q$;
  d1 text := $q$= coalesce(nullif((select mk from k),''), (select ok from k)) then 0 else 1 end plain,$q$;
  e1 text := $q$order by z.first, z.tier, z.ord, z.plain, z.ln, z.code limit 1$q$;
  e2 text := $q$order by opf, first, tier, ord, plain, ln, code$q$;
begin
  select p.prosrc, pg_get_function_arguments(p.oid) into v_src, v_args
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'core' and p.proname = 'f_ec_cands';
  if (length(v_src)-length(replace(v_src,a1,'')))/length(a1) <> 1 or (length(v_src)-length(replace(v_src,a2,'')))/length(a2) <> 1
     or (length(v_src)-length(replace(v_src,c1,'')))/length(c1) <> 1 or (length(v_src)-length(replace(v_src,d1,'')))/length(d1) <> 1
     or (length(v_src)-length(replace(v_src,e1,'')))/length(e1) <> 1 or (length(v_src)-length(replace(v_src,e2,'')))/length(e2) <> 2 then
    raise exception 'mvp_381: 치환 지점 개수가 다릅니다 (이미 적용했거나 본문이 바뀜)';
  end if;
  insert into core.fn_src_backup (fn, args, tag, src) values ('core.f_ec_cands', v_args, 'before mvp_381', v_src);

  v_new := replace(v_src, a1, $q$upper(regexp_replace(coalesce(i.model,''),'[^A-Za-z0-9가-힣]','','g'))=k.mk
          or regexp_replace(upper(regexp_replace(coalesce(i.model,''),'[^A-Za-z0-9가-힣]','','g')),'TND$','')=k.mk)   /* mvp_381 정품 /TND */$q$);
  v_new := replace(v_new, a2, $q$upper(regexp_replace(coalesce(i.model,''),'[^A-Za-z0-9가-힣]','','g'))=k.ok
          or regexp_replace(upper(regexp_replace(coalesce(i.model,''),'[^A-Za-z0-9가-힣]','','g')),'TND$','')=k.ok)   /* mvp_381 정품 /TND */$q$);
  v_new := replace(v_new, c1, $q$case when b.code = (select old from base) and b.tier <> 3 then 0 else 1 end first,   /* mvp_381 모델만 같은 품목끼리는 임의 첫 품목을 앞세우지 않음 */$q$);
  v_new := replace(v_new, d1, $q$= any(array[coalesce(nullif((select mk from k),''), (select ok from k)), coalesce(nullif((select mk from k),''), (select ok from k))||'TND']) then 0 else 1 end plain,
         /* mvp_381 주문 글과 품목 이름의 종류(재생 · 1+1 · 패키지/세트)가 다르면 뒤로 */
         (case when (coalesce(i.name,'') ~ '재생') <> ((coalesce(p_name,'')||' '||coalesce(p_option,'')) ~ '재생') then 1 else 0 end
          + case when (coalesce(i.name,'') ~ '1\s*\+\s*1') <> ((case when (select ok from k) <> '' then coalesce(p_option,'') else coalesce(p_name,'')||' '||coalesce(p_option,'') end) ~ '1\s*\+\s*1') then 1 else 0 end
          + case when (upper(coalesce(i.name,'')) ~ '패키지|세트|4색|(^|[^A-Z])SET([^A-Z]|$)') <> (upper(case when (select ok from k) <> '' then coalesce(p_option,'') else coalesce(p_name,'')||' '||coalesce(p_option,'') end) ~ '패키지|세트|4색|(^|[^A-Z])SET([^A-Z]|$)') then 1 else 0 end) vs,$q$);
  v_new := replace(v_new, e1, $q$order by z.first, z.tier, z.ord, z.vs, z.plain, z.ln, z.code limit 1$q$);
  v_new := replace(v_new, e2, $q$order by opf, first, tier, ord, vs, plain, ln, code$q$);

  execute format('create or replace function core.f_ec_cands(%s) returns jsonb language sql stable set search_path to pg_catalog, public as %L', v_args, v_new);
  update ec.cand_cache set computed_at = now() - interval '2 days' where true;
end $mvp381$;
