-- mvp_468 · 2027-01-02 · 삼성닷컴 구독 상품 목록·화면에 없는 모델의 멤버십 포인트는 '문의 후 확인' (적용됨)
-- 사용자 방침(2027-01-02 저녁): 삼성닷컴에 있는 것 중심 · 없으면 매장 문의 · 애매하면 매장 문의 · 혜택이 적게 보이더라도 과대 표시 금지.
--
-- 배경: 전 모델(요금표 1,171개)을 삼성닷컴에 다시 물어 대조(PF 구독 상품 목록 + 상품 페이지 → goodsId → membershipPolicy).
--   값이 있던 829개 중 781개는 지금 값과 같음(다른 값 0). 나머지 48개는 목록에도 상품 페이지에도 없다
--   (에어컨 21 · TV 21 · 세탁·건조 3 · 오디오 1 · 제습기 1 · 모니터 1). 수집기는 DB 에 남은 옛 goodsId 로 포인트 API 를 불러
--   값을 계속 받아 왔다(정률 7% + 기본 0.1% · 추가분 0) — 화면으로 확인할 수 없는 값이라 '문의 후 확인' 으로 돌린다.
--
-- 방법: sub.model_point.note 가 '[매장문의]' 로 시작하는 줄은 sub.f_point_export 가 값 없는 모델(est)처럼 내보낸다.
--   fn_sub_point_upsert(수집기)는 note 를 건드리지 않아 다음 수집 뒤에도 표시가 남는다.
--   풀려면: update sub.model_point set note = null where model = '<모델>';   (→ trg_deploy_kick 이 배포를 부른다)
--   새로 목록에서 빠진 모델은 저절로 표시되지 않는다(수집기는 옛 goodsId 로 값을 받으면 '찾음' 으로 본다) — 다시 대조해 손으로 표시.

-- ① sub.f_point_export 부분 치환 2곳 (원본 core.fn_src_backup tag 'before mvp_468' · 표시 전 결과 md5 동일 확인)
do $outer$
declare v_src text; v_new text;
  v_a  text := 'from sub.model_point where coalesce(aisc_rate, 0) > 0 or coalesce(mdl_add_point, 0) > 0)';
  v_b  text := 'where not exists (select 1 from sub.model_point p where p.model = a.model))';
  v_a2 text := 'from sub.model_point where (coalesce(aisc_rate, 0) > 0 or coalesce(mdl_add_point, 0) > 0) and coalesce(note, '''') not like ''[매장문의]%'')';
  v_b2 text := 'where not exists (select 1 from sub.model_point p where p.model = a.model and coalesce(p.note, '''') not like ''[매장문의]%''))';
  m1 text; m2 text;
begin
  select p.prosrc into v_src from pg_proc p join pg_namespace n on n.oid=p.pronamespace and n.nspname='sub' where p.proname='f_point_export';
  if (length(v_src) - length(replace(v_src, v_a, ''))) / length(v_a) <> 1 then raise exception '지점 A 개수 다름'; end if;
  if (length(v_src) - length(replace(v_src, v_b, ''))) / length(v_b) <> 1 then raise exception '지점 B 개수 다름'; end if;
  select md5(sub.f_point_export()::text) into m1;
  insert into core.fn_src_backup (at, fn, args, tag, src) values (now(), 'sub.f_point_export', '', 'before mvp_468', v_src);
  v_new := replace(replace(v_src, v_a, v_a2), v_b, v_b2);
  execute format('create or replace function sub.f_point_export() returns jsonb language sql stable security definer set search_path to ''pg_catalog'',''public'' as %L', v_new);
  select md5(sub.f_point_export()::text) into m2;
  if m1 is distinct from m2 then raise exception '표시 전인데 결과가 달라짐 % %', m1, m2; end if;
end $outer$;

-- ② 48개 모델 표시 (전부 src samsung.com · note 비어 있던 줄임을 확인하고)
do $outer$
declare n int; v_m text[] := array['AF60F17D11WT','AF60F17D11WZ','AF60F19D12WT','AF60F19D12WZ','AF60H17D12BRT1','AF60H17D12BRZ1','AF60H17D12BT1','AF60H17D12BZ1','AF70F17D11WT','AF70F17D11WZ','AF70F17D24I1T','AF70F17D24I1Z','AF70F19D11BT','AF70F19D11BZ','AF70F19D24I1T','AF70F19D24I1Z','AF90H17D35WT','AF90H17D35WZ','AF90H19D35WT','AF90H19D35WZ','AR60F07C14WT','AY70H23100GVD','HW-LS60D/KR','KMR65RH85-W','KMR75RH85-W','KMR75RH85AFXKR','KMR85RH85AFXKR','KQ42SH90AEXKR','KQ55SH85-W','KQ65QNH70AFXKR','KQ65SH85-W','KQ65SH90-W','KQ75QNH70AFXKR','KQ75QNH80-6','KQ75QNH80AFXKR','KQ77SH90-W','KQ83SH85-W','KQ83SH85AEXKR','KQ83SH90-W','KQ83SH90AEXKR','KQ85QNH80AFXKR','KU55UH8000FXKR','KU65UH8000FXKR','KU75UH8000FXKR','LS32HG532EKXKR','WH90F2522AAHS','WH90F2522AAHT','WH90F2522AAHY'];
begin
  select count(*) into n from sub.model_point where model = any(v_m) and src = 'samsung.com' and coalesce(note,'') = '';
  if n <> 48 then raise exception '대상 % 줄 (48 이어야 함)', n; end if;
  update sub.model_point set note = '[매장문의] 삼성닷컴 구독 상품 목록·화면에 없음 (2027-01-02 확인)' where model = any(v_m);
  insert into sub.policy_log (kind, key, before, after, by_user) values ('point', 'mvp_468', null, jsonb_build_object('hold', to_jsonb(v_m), 'why', '삼성닷컴 구독 상품 목록·화면에 없음 → 문의 후 확인'), 'claude:mvp_468');
end $outer$;

-- 확인(적용 뒤): 내보내는 모델 1,269 그대로 · 값 없는 모델(est) 342 → 390 · 표시 48 · 다른 모델 값 그대로.
