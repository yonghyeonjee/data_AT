-- mvp_456 · 2026-12-30 · 잔디 [수집 미도착] 알림 줄임 (사용자 직접 지시 "여기서 불필요한거 이제 빼줘")
-- ① '매장 건별 판매'(core.data_source key store)는 2026-11-01 뒤로 입력이 없다 — 매장 판매는 DPS 수집기로 들어온다 → 알림에서 뺌(alert=false).
--    되돌리기: update core.data_source set alert = true where key = 'store';
-- ② core.f_source_check 알림 글: 줄마다 한 줄(이름 · 며칠째 · 기준 · 담당) · '대체 담당 미지정' 뺌(정해져 있을 때만 '대체 ○○')
--    · 하는 법(how)은 첫 마디(' · ' 앞)가 60자 안일 때만 한 줄 — 긴 기술 설명은 관리자 › 데이터 상태 화면에서 본다 · 날수는 소수 없이.
--    직전 판은 core.fn_src_backup tag 'before mvp_456'.
-- 안 바꾼 것: 홈페이지 문의(web_inquiry · 기준 7일) · 고도몰 회원(godo_member · 기준 95일)은 그대로 알린다.

insert into core.fn_src_backup (fn, args, tag, src)
select 'core.f_source_check', '', 'before mvp_456', p.prosrc
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'core' and p.proname = 'f_source_check';

create or replace function core.f_source_check()
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'pg_catalog', 'public'
as $function$
declare r record; n int := 0; lines text := ''; keys text[] := '{}'; v_how text;
begin
  for r in select * from core.f_source_overdue() loop
    if exists (select 1 from core.data_source d
                where d.key = r.key and d.last_alert_at > now() - interval '20 hours') then
      continue;
    end if;
    /* mvp_456 — 알림은 짧게: 대체 담당은 정해져 있을 때만 · 하는 법은 첫 마디가 60자 안일 때만 (긴 설명은 관리자 › 데이터 상태 화면에) */
    v_how := btrim(split_part(coalesce(r.how,''), ' · ', 1));
    if length(v_how) > 60 then v_how := ''; end if;
    lines := lines || format(E'· %s — %s일째 안 들어옴 (기준 %s일) · 담당 %s%s\n%s',
               r.label, round(r.days_late)::int, r.expect_days, coalesce(r.owner,'미지정'),
               case when coalesce(r.backup_owner,'') = '' then '' else ' · 대체 ' || r.backup_owner end,
               case when v_how = '' then '' else '  ' || v_how || E'\n' end);
    keys := keys || r.key; n := n + 1;
  end loop;

  if n > 0 then
    perform core.f_notify('source.stale', jsonb_build_object(
      'count', n::text,
      'list',  lines,
      'at',    to_char(now() at time zone 'Asia/Seoul','MM-DD HH24:MI')));
    update core.data_source set last_alert_at = now() where key = any(keys);
  end if;
  return jsonb_build_object('overdue', n, 'keys', to_jsonb(keys));
end $function$;

update core.data_source set alert = false where key = 'store';
