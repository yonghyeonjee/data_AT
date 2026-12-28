-- mvp_448 · 2026-12-28 · core.f_lead_promo 에 by_path 더함 (읽기 전용 · 돌려주는 값에 키 하나 추가)
-- 상담 대시보드 [고객 유입 경로] (v701) 가 행운권 참여 고객의 경로를 정확히 나누는 데 쓴다.
--   by_path = [{s 유입(ev.entrant.src 원래 값 · 없으면 ''), v 거친 자리(src_via · blog · gift_btn …), c 참여 채널(온라인 · 방문 · 전화), n 참여, o 그중 문의에도 있는 고객}]
-- 본문을 다시 쓰지 않고 서버 원본을 읽어 두 곳만 고친다 (지점 개수 검증 · 이미 적용돼 있으면 그대로 둠).
-- 확인: 2026-12-01 ~ 12-28 → by_path 의 n 합 195 = promo, o 합 23 = overlap.
do $mvp448$
declare d text;
  a text := $a$coalesce(e.channel, case when e.self_reg then '온라인' else '방문' end) ch,$a$;
  b text := $b$'by_day', (select$b$;
  n1 int; n2 int;
begin
  d := pg_get_functiondef('core.f_lead_promo(date,date,text,text)'::regprocedure);
  if position('by_path' in d) > 0 then raise notice 'already applied'; return; end if;
  n1 := (length(d) - length(replace(d, a, ''))) / length(a);
  n2 := (length(d) - length(replace(d, b, ''))) / length(b);
  if n1 <> 1 or n2 <> 1 then raise exception 'anchor count % %', n1, n2; end if;
  d := replace(d, a, a || $x$ coalesce(e.src,'') rsrc, coalesce(e.src_via,'') via,$x$);
  d := replace(d, b, $y$'by_path', (select coalesce(jsonb_agg(jsonb_build_object('s',s,'v',v,'c',c,'n',n,'o',o) order by n desc, s, v, c), '[]'::jsonb)
                 from (select rsrc s, via v, ch c, count(*) n, count(*) filter (where inq) o from x group by 1,2,3) z),
    $y$ || b);
  execute d;
end $mvp448$;
