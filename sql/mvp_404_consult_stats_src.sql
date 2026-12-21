/* mvp_404 — 상담 현황 : 온라인 문의 / 매장 입력 구분 (2026-12-21)

   "문의가 온라인 구독 문의 / 매장 입력을 구분해줘 · 동일 컬럼이더라도 구분되게"
   core.f_consult_stats 의 total · periods[] · handlers[] 에 src = {online:{…}, store:{…}} 를 더한다.
     · store  = 상담센터에서 직접 입력한 상담 (첫 줄의 source = 'store')
     · online = 그 밖 — 구독 문의 폼 · 홈페이지 문의 · B2B 폼 · 행운 이벤트 등 바깥에서 들어온 문의
     · 안의 칸은 같은 이름 : total · open · hold · done · reject · bought · quoted · rate
   이어진 상담은 전처럼 한 건 — 어느 쪽인지는 처음 들어온 건(root) 기준.
   고치기 전 원본은 core.fn_src_backup tag 'before mvp_404'. */
do $$
declare s text; p text;
begin
  insert into core.fn_src_backup (fn, args, tag, src)
  select f.proname, pg_get_function_arguments(f.oid), 'before mvp_404', pg_get_functiondef(f.oid)
    from pg_proc f where f.pronamespace = 'core'::regnamespace and f.proname = 'f_consult_stats';

  select pg_get_functiondef(f.oid) into s from pg_proc f where f.pronamespace = 'core'::regnamespace and f.proname = 'f_consult_stats';
  if position('st_in' in s) > 0 then raise exception 'already patched'; end if;

  p := 'to_char(r.consult_at at time zone ''Asia/Seoul'', v_fmt) p,';
  if (length(s) - length(replace(s, p, ''))) / length(p) <> 1 then raise exception 'P1'; end if;
  s := replace(s, p, p || E'\n           (r.source = ''store'') st_in,   /* 매장 입력(상담센터에서 직접) / 온라인 문의(폼) — mvp_404 */');

  p := E'  ), intr as (';
  if (length(s) - length(replace(s, p, ''))) / length(p) <> 1 then raise exception 'P2'; end if;
  s := replace(s, p,
       E'  ), sx as (   /* 온라인 문의 / 매장 입력 나눔 (mvp_404) — kd p = 기간 · h = 담당자 · t = 전체 */\n'
    || E'    select g.kd, g.ky, case when cs.st_in then ''store'' else ''online'' end sk, count(*) total,\n'
    || E'           count(*) filter (where bucket=''open'') open, count(*) filter (where bucket=''hold'') hold,\n'
    || E'           count(*) filter (where bucket=''done'') done, count(*) filter (where bucket=''reject'') reject,\n'
    || E'           count(*) filter (where bought) bought, count(distinct cust) filter (where quoted) quoted\n'
    || E'      from cs cross join lateral (values (''p'', cs.p), (''h'', cs.handler), (''t'', ''''::text)) g(kd, ky)\n'
    || E'     group by 1, 2, 3\n'
    || E'  ), sxo as (\n'
    || E'    select kd, ky, jsonb_object_agg(sk, jsonb_build_object(''total'', total, ''open'', open, ''hold'', hold, ''done'', done, ''reject'', reject,\n'
    || E'             ''bought'', bought, ''quoted'', quoted, ''rate'', case when total > 0 then round(100.0 * bought / total, 1) else 0 end)) j\n'
    || E'      from sx group by kd, ky\n'
    || E'  ), intr as (');

  p := 'else 0 end) order by p), ''[]''::jsonb) from agg)';
  if (length(s) - length(replace(s, p, ''))) / length(p) <> 1 then raise exception 'P3'; end if;
  s := replace(s, p, 'else 0 end, ''src'', (select sxo.j from sxo where sxo.kd = ''p'' and sxo.ky = agg.p)) order by p), ''[]''::jsonb) from agg)');

  p := 'else 0 end) order by total desc), ''[]''::jsonb) from hd)';
  if (length(s) - length(replace(s, p, ''))) / length(p) <> 1 then raise exception 'P4'; end if;
  s := replace(s, p, 'else 0 end, ''src'', (select sxo.j from sxo where sxo.kd = ''h'' and sxo.ky = hd.handler)) order by total desc), ''[]''::jsonb) from hd)');

  p := '''rate'', case when sum(total) > 0 then round(100.0 * sum(bought) / sum(total), 1) else 0 end), ''{}''::jsonb) from agg)';
  if (length(s) - length(replace(s, p, ''))) / length(p) <> 1 then raise exception 'P5'; end if;
  s := replace(s, p, '''rate'', case when sum(total) > 0 then round(100.0 * sum(bought) / sum(total), 1) else 0 end, ''src'', (select sxo.j from sxo where sxo.kd = ''t'')), ''{}''::jsonb) from agg)');
  execute s;
end $$;
