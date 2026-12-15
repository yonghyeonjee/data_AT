-- mvp_366 · 코드 확인(/store/code/) — 확인한 줄 기록 · 재확인 목록 (2026-12-15)
-- 확인한 줄이 원래 칸(확인만 · 후보 여럿 · 직접 입력 …)에 '확인함'으로 남게 칸 이름을 기록
-- 재확인 목록: 잘못 확인한 것 같은 모델을 빨간 테두리로 표시 · [확인] 하면 재확인 완료

create table if not exists core.code_match_mark (
  k text primary key,              -- core.f_mkey_k(모델)
  model text,
  view text,                       -- 확인한 칸 chk · alt · man · idle · ok (null = 옛 기록, 화면이 후보로 추정)
  code text,                       -- 확인한 이카운트 품목코드
  by_user text,
  at timestamptz,
  rc boolean not null default false,   -- 재확인 목록에 있음
  rc_note text, rc_by text, rc_at timestamptz,
  rc_done_by text, rc_done_at timestamptz
);
alter table core.code_match_mark enable row level security;
revoke all on core.code_match_mark from anon, authenticated;

-- 옛 확인 기록(별칭 기록의 '코드 맞추기' 추가 · 지금도 연결이 남은 것) → 확인함
insert into core.code_match_mark (k, model, view, code, by_user, at)
select distinct on (l.model_k) l.model_k, l.alias, null, l.ec_code, l.by_user, l.at
  from ec.product_alias_log l
 where l.action = 'add' and l.note = '코드 맞추기' and coalesce(l.model_k, '') <> ''
   and exists (select 1 from ec.product_alias a where a.ec_code = l.ec_code and core.f_mkey_k(a.alias) = l.model_k)
 order by l.model_k, l.at desc
on conflict (k) do nothing;

-- 저장 함수: 저장한 줄마다 확인 기록 (칸은 처음 확인한 칸 유지) · 재확인 목록에 있으면 재확인 완료
create or replace function public.fn_store_code_match_set(p_code text, p_rows jsonb, p_dry boolean)
 returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public'
as $function$
declare v_me text := core.f_staff(p_code); v_res jsonb;
begin
  if v_me is null then raise exception '상담센터에 로그인해야 저장할 수 있습니다' using errcode = '42501'; end if;
  v_res := core.f_code_match_set(p_rows, p_dry, v_me);
  if not coalesce(p_dry, false) then
    insert into core.code_match_mark as m (k, model, view, code, by_user, at)
    select core.f_mkey_k(r->>'model'), r->>'model',
           nullif(p_rows->((r->>'ord')::int - 1)->>'view', ''), r->>'code', v_me, now()
      from jsonb_array_elements(v_res->'rows') r
     where (r->>'ok')::boolean and core.f_mkey_k(r->>'model') <> ''
    on conflict (k) do update set model = excluded.model, code = excluded.code, by_user = excluded.by_user, at = now(),
      view = coalesce(m.view, excluded.view),
      rc_done_by = case when m.rc then excluded.by_user else m.rc_done_by end,
      rc_done_at = case when m.rc then now() else m.rc_done_at end;
  end if;
  return v_res;
end $function$;

-- 재확인 목록 넣기 · 빼기
create or replace function public.fn_store_code_recheck(p_code text, p_models jsonb, p_on boolean, p_note text default null)
 returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public'
as $function$
declare v_me text := core.f_staff(p_code); v_n int := 0;
begin
  if v_me is null then raise exception '상담센터에 로그인해야 바꿀 수 있습니다' using errcode = '42501'; end if;
  if jsonb_typeof(p_models) <> 'array' or jsonb_array_length(p_models) = 0 then return jsonb_build_object('n', 0); end if;
  if jsonb_array_length(p_models) > 2000 then raise exception '한 번에 2,000개까지'; end if;
  if p_on then
    insert into core.code_match_mark as m (k, model, rc, rc_note, rc_by, rc_at)
    select distinct on (core.f_mkey_k(x)) core.f_mkey_k(x), trim(x), true, nullif(trim(coalesce(p_note, '')), ''), v_me, now()
      from jsonb_array_elements_text(p_models) x where core.f_mkey_k(x) <> ''
    on conflict (k) do update set rc = true, rc_note = excluded.rc_note, rc_by = excluded.rc_by, rc_at = now(),
      rc_done_by = null, rc_done_at = null;
  else
    update core.code_match_mark set rc = false
     where k in (select core.f_mkey_k(x) from jsonb_array_elements_text(p_models) x);
  end if;
  get diagnostics v_n = row_count;
  return jsonb_build_object('n', v_n);
end $function$;
revoke all on function public.fn_store_code_recheck(text, jsonb, boolean, text) from public;
grant execute on function public.fn_store_code_recheck(text, jsonb, boolean, text) to anon, authenticated;

-- 불러오기에 mk 추가: k → [칸, 코드, 누가, 언제, 재확인, 재확인 메모, 재확인 누가, 재확인 완료 누가, 재확인 완료 언제]
create or replace function public.fn_store_code_match(p_code text default null::text)
 returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public'
as $function$
declare v_me text := core.f_staff(p_code); v_d jsonb;
begin
  if v_me is null then raise exception '상담센터에 로그인해야 볼 수 있습니다' using errcode = '42501'; end if;
  v_d := core.f_code_match_data();
  return jsonb_build_object('me', v_me, 'd', v_d, 'g', core.f_code_match_guess(v_d),
    'im', (select coalesce(jsonb_object_agg(code, jsonb_build_array(coalesce(model, ''), coalesce(name, ''))), '{}'::jsonb)
             from inv.item where active and not coalesce(excluded, false)),
    'nx', (select coalesce(jsonb_object_agg(k, jsonb_build_array(by_user, to_char(at at time zone 'Asia/Seoul', 'YYYY-MM-DD'))), '{}'::jsonb)
             from core.sl_model_noorder),
    'mk', (select coalesce(jsonb_object_agg(k, jsonb_build_array(view, code, by_user,
                     to_char(at at time zone 'Asia/Seoul', 'MM-DD HH24:MI'), rc, rc_note, rc_by,
                     rc_done_by, to_char(rc_done_at at time zone 'Asia/Seoul', 'MM-DD HH24:MI'))), '{}'::jsonb)
             from core.code_match_mark),
    'nw', core.f_code_new_suggest());
end $function$;

-- 재확인 목록 첫 묶음: 사용자가 사진으로 짚은 7개 (샵링커 제품명 속 색 · 모델과 다름 등)
insert into core.code_match_mark as m (k, model, rc, rc_note, rc_by, rc_at)
select core.f_mkey_k(x), x, true, '샵링커 모델명 · 제품명 다시 보기', '재확인 요청', now()
  from unnest(array['CLT-C2430L','CLT-M406S','INK-M200','CFX-H1405D','CLT-K808S 4색 패키지','AX142N9081SD','CLT-K806S']) x
on conflict (k) do update set rc = true, rc_note = excluded.rc_note, rc_by = excluded.rc_by, rc_at = now(), rc_done_by = null, rc_done_at = null;
