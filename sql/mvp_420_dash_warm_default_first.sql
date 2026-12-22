-- mvp_420 · 2026-12-22 · 판매 대시보드가 "statement timeout" 으로 안 열리던 것
-- 원인: 대시보드 기본 창은 '2024-10-01 ~ 오늘' 키인데, 워머(core.f_dash_warm)가 앞의 11개월·23개월 키를
--       굽느라 회차마다 80초 예산을 다 써서 날짜가 바뀐 뒤 이 키를 한 번도 못 구웠다.
--       → 화면이 열 때 그 자리에서 굽다가 authenticated 8초 / anon 3초 제한에 걸림.
-- 고침 1: 워머가 기본 창 키를 맨 먼저 굽는다 (부분 교체 · 한 번만 있는지 확인).
-- 고침 2: f_dash_payload_get — 맞는 키가 없으면 같은 시작일·기준의 가장 최근 키(3일 안)를 stale 로 바로 주고
--         다시 굽기를 요청(dash-warm-req 가 1분 안에 처리). 화면은 stale 이면 '새 자료 반영 중' 을 띄우고 새 판을 기다린다.

do $do$
declare src text; a text; b text;
begin
  src := pg_get_functiondef('core.f_dash_warm'::regproc);
  a := E'      ((date_trunc(''month'', d) - interval ''11 months'')::date, d),\n      ((date_trunc(''month'', d) - interval ''23 months'')::date, d),\n      (date ''2024-10-01'', d),   /* DPS 수집 시작 — 대시보드 기본 창 (2026-11-11) */\n';
  b := E'      (date ''2024-10-01'', d),   /* DPS 수집 시작 — 대시보드 기본 창 (2026-11-11) · 맨 먼저 굽는다 (mvp_420) */\n      ((date_trunc(''month'', d) - interval ''11 months'')::date, d),\n      ((date_trunc(''month'', d) - interval ''23 months'')::date, d),\n';
  if (length(src) - length(replace(src, a, ''))) / length(a) <> 1 then raise exception 'f_dash_warm: 바꿀 자리를 정확히 한 번 찾지 못함'; end if;
  execute replace(src, a, b);
end $do$;

create or replace function core.f_dash_payload_get(p_from date, p_to date, p_mode text default 'manual')
returns jsonb language plpgsql set search_path to 'pg_catalog', 'public' as $function$
declare v_key text; v_mode text; v_out jsonb; v_at timestamptz;
begin
  v_mode := coalesce(nullif(p_mode,''), 'manual');
  v_key := p_from::text || '|' || p_to::text || '|' || v_mode;
  select c.payload, c.built_at into v_out, v_at from core.dash_cache c where c.cache_key = v_key;
  if v_out is not null and v_at > now() - interval '24 hours' then
    return v_out || jsonb_build_object('cached', true, 'stale', v_at < core.f_dash_src_at(), 'built_at', v_at);
  end if;
  /* mvp_420 — 오늘 키가 아직 없으면(날이 바뀐 직후 등) 같은 시작일·기준의 가장 최근 키를 먼저 준다 */
  select c.payload, c.built_at into v_out, v_at from core.dash_cache c
   where c.cache_key like p_from::text || '|%|' || v_mode
     and split_part(c.cache_key, '|', 2)::date between p_to - 3 and p_to
     and c.built_at > now() - interval '72 hours'
   order by split_part(c.cache_key, '|', 2)::date desc, c.built_at desc limit 1;
  if v_out is not null then
    update core.dash_cache_state set rebuild_req = true, req_at = now() where id;
    return v_out || jsonb_build_object('cached', true, 'stale', true, 'built_at', v_at);
  end if;
  return core.f_dash_payload_cached(p_from, p_to, p_mode, interval '24 hours')
         || jsonb_build_object('stale', false, 'built_at', now());
end $function$;
