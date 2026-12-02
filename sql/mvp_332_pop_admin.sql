-- mvp_332 · 2026-12-02 · 관리자 품목 › 가격표(POP) — 상담센터 [가격표 관리](/store/tag/)가 서버에 저장한 목록 보기
-- DB 에는 이미 적용됨 (이 파일은 기록). 읽기만 한다 · 사진 원본(data)은 싣지 않는다.
-- core.pop_doc · core.pop_image 는 mvp_330 — 아직 없으면 ready:false 를 돌려준다(화면이 안내 문구를 보임).

create or replace function public.fn_pop_admin(p_removed boolean default false)
returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog','public' as $fn$
begin
  if core.f_role() = 'anon' then raise exception '권한이 없습니다' using errcode='42501'; end if;
  if to_regclass('core.pop_doc') is null or to_regclass('core.pop_image') is null then
    return jsonb_build_object('ready', false);
  end if;
  return jsonb_build_object('ready', true,
    'docs', coalesce((select jsonb_agg(d.j order by d.at desc) from (
        select p.updated_at as at, jsonb_build_object(
          'id', p.id, 'title', p.title, 'n', p.n_cards,
          'by', p.updated_by, 'at', to_char(p.updated_at at time zone 'Asia/Seoul','YYYY-MM-DD HH24:MI'),
          'made_by', p.created_by, 'made_at', to_char(p.created_at at time zone 'Asia/Seoul','YYYY-MM-DD HH24:MI'),
          'removed', p.deleted_at is not null,
          'ev', coalesce((p.data->>'ev')::boolean, false), 'ev_name', p.data->>'evName',
          'ev_from', p.data->>'d1', 'ev_to', p.data->>'d2',
          'cards', coalesce((select jsonb_agg(jsonb_build_object(
                       'model', c->>'model', 'name', c->>'name', 'cat', c->>'cat',
                       'lump', c->>'lump', 'fin', c->>'fin', 'mon', c->>'mon',
                       'num', c->>'num', 'amt', c->>'amt',
                       'cond', c->>'cond', 'memo', c->>'memo',
                       'img', coalesce(c->>'img','') <> '') order by o)
                     from jsonb_array_elements(case when jsonb_typeof(p.data->'cards') = 'array' then p.data->'cards' else '[]'::jsonb end) with ordinality as t(c, o)), '[]'::jsonb)) as j
          from core.pop_doc p
         where p_removed or p.deleted_at is null
         order by p.updated_at desc limit 300) d), '[]'::jsonb),
    'removed_n', (select count(*) from core.pop_doc where deleted_at is not null),
    'images', jsonb_build_object(
        'n', (select count(*) from core.pop_image),
        'bytes', (select coalesce(sum(bytes),0) from core.pop_image),
        'rows', coalesce((select jsonb_agg(jsonb_build_object('model', i.model, 'bytes', i.bytes, 'link', i.data like 'https://%',
                             'by', i.updated_by, 'at', to_char(i.updated_at at time zone 'Asia/Seoul','YYYY-MM-DD HH24:MI')) order by i.updated_at desc)
                           from (select * from core.pop_image order by updated_at desc limit 300) i), '[]'::jsonb)));
end $fn$;
revoke all on function public.fn_pop_admin(boolean) from public, anon;
grant execute on function public.fn_pop_admin(boolean) to authenticated;

-- 되돌림 실험 (2026-12-02 · mvp_330 과 같은 표를 트랜잭션 안에서 만들어 봄):
--   표가 없을 때 {"ready": false} · 목록 2개(하나는 지움) → 기본 1개 · removed_n 1 · p_removed true 면 2개
--   카드 2장의 모델·일반가·혜택가·월 구독료·조건·사진 유무 · 사진 보관함 1줄(링크)
