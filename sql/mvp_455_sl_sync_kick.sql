-- mvp_455 (2026-12-30) 샵링커 정기 수집을 정시에 — pg_cron → core.f_sl_sync_kick → Edge Function sub-deploy(wf=shoplinker-sync) → GitHub Actions shoplinker-sync.yml
-- 왜: GitHub 의 예약 실행(schedule)이 낮에 6~10시간씩 밀린다 (12/28 04:47→14:54 · 12/29 09:11→15:53 · 12/30 06:49 뒤 12시까지 없음).
--     담당자 확인 시각(10 · 12 · 15 · 18 · 00시)에 맞춰 둔 슬롯이 제때 돌지 않아, 데이터센터가 직접 workflow_dispatch 를 건다.
-- 어떻게: core.f_godo_goods_kick · sub.f_deploy_kick 과 같은 방식 (익명키는 core.app_setting 'anon_key' · GitHub 토큰은 Edge Function Secrets 의 GITHUB_DISPATCH_TOKEN).
--         함수 sub-deploy 는 shoplinker-sync 가 이미 돌고 있거나 10분 안에 돌았으면 건너뛴다 (RECENT_BY_WF).
--         workflow 의 schedule 은 그대로 둔다 (뒤늦게 돌아도 upsert 라 해가 없고, 데이터센터 쪽이 실패할 때의 대비).
-- 시각 (pg_cron 은 UTC): KST 09:05 · 13:05 · 17:05 · 20:05 · 23:05 / 10:15 · 12:15 · 15:15 · 18:15 · 00:15 — shoplinker-sync.yml 의 슬롯과 같다.

create or replace function core.f_sl_sync_kick(p_by text default 'pg_cron') returns bigint
language plpgsql security definer set search_path to 'pg_catalog','public' as $$
declare v_key text;
begin
  select value into v_key from core.app_setting where key = 'anon_key';
  if coalesce(v_key,'') = '' then raise exception 'app_setting.anon_key 없음'; end if;
  return net.http_post(
    url := 'https://wdahskrcpjooqhwwxjiu.supabase.co/functions/v1/sub-deploy?wf=shoplinker-sync&by=' || p_by,
    headers := jsonb_build_object('Authorization', 'Bearer ' || v_key, 'Content-Type', 'application/json'),
    body := '{}'::jsonb,
    timeout_milliseconds := 20000);
end $$;

revoke all on function core.f_sl_sync_kick(text) from public, anon, authenticated;

select cron.schedule('sl-sync-kick-05', '5 0,4,8,11,14 * * *', $c$select core.f_sl_sync_kick('pg_cron');$c$);
select cron.schedule('sl-sync-kick-15', '15 1,3,6,9,15 * * *', $c$select core.f_sl_sync_kick('pg_cron');$c$);

-- 확인: select core.f_sl_sync_kick('test');  →  select status_code, content from net._http_response order by id desc limit 1;
--       "dispatched": true 면 GitHub Actions 에 workflow_dispatch 실행이 생긴다. "Bad credentials" 면 GITHUB_DISPATCH_TOKEN 이 만료된 것.
