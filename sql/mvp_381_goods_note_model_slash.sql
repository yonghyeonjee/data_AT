-- mvp_381 · 2026-12-17 · 상품 안내 문구 — 「/KR」처럼 "/" 가 붙은 모델번호도 맞게
-- 상품 페이지(goods_note.js)는 상품명을 "/" 에서 잘라 HW-Q990H 만 보내는데
-- 등록값은 HW-Q990H/KR 이라 글자가 같지 않아 문구가 안 나왔다.
-- 양쪽 다 공백을 지우고 대문자로 바꾼 뒤 "/" 앞부분만 견준다. 나머지는 그대로.
create or replace function public.fn_goods_note(p_mall text, p_goods text default null::text, p_models text[] default '{}'::text[], p_test boolean default false)
 returns jsonb
 language sql
 stable security definer
 set search_path to 'pg_catalog', 'public'
as $function$
  select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
           'id', n.id, 'title', n.title, 'body', n.body, 'tone', n.tone, 'btn', n.btn_label, 'url', n.btn_url, 'btnTone', n.btn_tone, 'pos', n.pos, 'img', n.img,
           'test', case when n.status = 'test' then true end)) order by n.sort, n.id), '[]'::jsonb)
  from sub.goods_note n
  where (lower(coalesce(p_mall, 'pm')) = any(n.malls) or '*' = any(n.malls))
    and (n.status = 'on' or (n.status = 'test' and coalesce(p_test, false)))
    and (n.from_d is null or n.from_d <= (now() at time zone 'Asia/Seoul')::date)
    and (n.to_d   is null or n.to_d   >= (now() at time zone 'Asia/Seoul')::date)
    and (n.scope = 'all' or (p_goods is not null and btrim(p_goods) = any(n.goods))
      or exists (
        select 1
        from unnest(n.models) m, unnest(coalesce(p_models, '{}')) x
        where split_part(upper(regexp_replace(m, '\s', '', 'g')), '/', 1) <> ''
          and split_part(upper(regexp_replace(m, '\s', '', 'g')), '/', 1)
            = split_part(upper(regexp_replace(x, '\s', '', 'g')), '/', 1)))
$function$;
