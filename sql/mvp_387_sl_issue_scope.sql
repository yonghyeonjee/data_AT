-- mvp_387 — 주문서 발행 대상 = 소모품 + 코드 맞추기에서 확인한 대물·기타 (2026-12-17)
-- 사용자: "이번에 따로 확인하지 않은 대물, 기타는 다 빼고 · 소모품 + 대물 일부 + 기타 일부"
--  · 소모품 = 주문 분류(goods_kind) 소모품 + 코드 맞추기 화면의 '무조건 소모품'(CLT- · MLT- · INK- · SL- · CFX · 프린터 · 복합기 — 사용자 기준 2026-12-08)
--  · 대물 · 기타 = 코드 맞추기에서 담당자가 [확인]한 모델(core.code_match_mark · 완료 내역)만
--  · '발행 안함'(mvp_360)은 그대로 먼저 빠진다
--  · 스위치 core.app_setting sl_issue_scope : 'sup_marked'(지금) · 'all'(예전처럼 발행 안함만 빼고 전부)
-- 되돌리기: update core.app_setting set value = 'all' where key = 'sl_issue_scope';

insert into core.app_setting (key, value) values ('sl_issue_scope', 'sup_marked')
on conflict (key) do update set value = excluded.value;

create or replace function core.f_sl_issue_line(p_pc text, p_name text, p_model text, p_option text, p_kind text, p_cat text)
returns boolean language sql stable set search_path to 'pg_catalog', 'public' as $fn$
  select coalesce((select s.value from core.app_setting s where s.key = 'sl_issue_scope'), 'all') <> 'sup_marked'
      or coalesce(p_kind, '') = '소모품'
      or coalesce(p_cat, '') = '프린터·복합기'
      or coalesce(p_name, '') ~ '프린터|복합기'
      or upper(btrim(coalesce(core.f_sl_model(p_model, p_option), p_model, ''))) ~ '^(CLT-|MLT-|INK-|SL-|CFX)'
      or exists (select 1 from core.sl_product_model s join core.code_match_mark x on x.k = core.f_mkey_k(s.model_norm)
                  where s.product_code = p_pc and x.code is not null)
      or exists (select 1 from core.code_match_mark x
                  where x.k = core.f_mkey_k(core.f_sl_model(p_model, p_option)) and x.code is not null);
$fn$;
revoke all on function core.f_sl_issue_line(text, text, text, text, text, text) from public, anon, authenticated;

-- f_sl_range · f_sl_to_order : '발행 안함' 줄 바로 뒤에 한 줄 (서버 원본을 읽어 부분 치환 · 지점 1개 확인 · 원본 백업)
do $outer$
declare v_fn text; v_def text; v_src text; v_args text; v_n int;
        v_anchor text := '/* mvp_360 발행 안함 */';
        v_add text := E'\n       and core.f_sl_issue_line(o.product_code, o.product_name_raw, o.model_code, o.option_text, o.goods_kind, o.category)   /* mvp_387 소모품 + 확인한 대물·기타 */';
begin
  foreach v_fn in array array['f_sl_range', 'f_sl_to_order'] loop
    select pg_get_functiondef(p.oid), p.prosrc, pg_get_function_arguments(p.oid) into v_def, v_src, v_args
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace and n.nspname = 'core' where p.proname = v_fn;
    if position('f_sl_issue_line' in v_src) > 0 then continue; end if;
    v_n := (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor);
    if v_n <> 1 then raise exception '% 지점 %개', v_fn, v_n; end if;
    insert into core.fn_src_backup (fn, args, tag, src) values ('core.' || v_fn, v_args, 'before mvp_387', v_src);
    execute replace(v_def, v_anchor, v_anchor || v_add);
  end loop;
end $outer$;
