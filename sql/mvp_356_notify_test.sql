-- mvp_356 · 2026-12-08 · 새 문의 알림 — 시험 알림 (적용됨)
-- 상담센터 [알림 받기 설정] 의 윈도우 프로그램 줄 [시험 알림] → 그 PC 프로그램이 다음 확인(20초) 때 '데이터센터 알림 시험' 토스트.
-- 계기: 다른 담당자(박은지)로 로그인한 채 설치 파일을 받아 그 PC 프로그램이 그 사람 문의만 알리고, 지용현 목록엔 기기가 없어 "깔아도 안 된다" 로 보였다.
--       설치 파일은 이제 예전 token.txt 를 fn_notify_unregister 로 끊고 새 연결로 바꾼다 (store.html ntBat · 화면 쪽).

alter table core.notify_device add column if not exists test_at timestamptz;

create or replace function public.fn_store_notify_test(p_code text, p_id bigint) returns jsonb
language plpgsql volatile security definer set search_path to 'pg_catalog','public' as $f$
declare v_me text := core.f_staff(p_code); d record;
begin
  if v_me is null then raise exception '담당자 로그인이 필요합니다' using errcode='42501'; end if;
  select * into d from core.notify_device where id = p_id and staff = v_me and revoked_at is null;
  if d.id is null then raise exception '내 기기에서 찾지 못했습니다' using errcode='P0001'; end if;
  update core.notify_device set test_at = now() where id = d.id;
  return jsonb_build_object('ok', true, 'kind', d.kind, 'seen', to_char(d.last_seen at time zone 'Asia/Seoul', 'MM-DD HH24:MI'),
    'alive', d.last_seen > now() - interval '2 minutes');
end $f$;
revoke all on function public.fn_store_notify_test(text,bigint) from public;
grant execute on function public.fn_store_notify_test(text,bigint) to anon, authenticated;

-- fn_notify_feed 부분 치환 (원본 core.fn_src_backup tag 'before mvp_356'):
--   update … last_id = …  →  … , test_at = null
--   'more', greatest(v_n - 5, 0))  →  'more', …, 'test', d.test_at is not null)
-- 옛 notify.ps1 은 test 키를 모른다(무시) — 설치 파일을 다시 받아 실행하면 새 notify.ps1.
