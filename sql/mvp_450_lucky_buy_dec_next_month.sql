-- mvp_450 · 2026-12-29 · 행운권 — 12월에도 구매 완료(한 번에 8장) · 다음 달분 미리 부여  (v709)
-- "등록, 상담완료, 구매예약, 구매를 12월하면 8장을 주는 거잖아? 그게 가능하도록 하고 · 1월에하면 4장 더 잖아 그것도 임의로 처리해줄 수 있게"
--
-- 규칙(1인 최대 12장은 그대로):
--   등록 1(행사 중 1번) · 상담 완료 2(달마다) · 구매 예약 2(달마다) · 구매 완료 3(행사 중 1번 — 전엔 '1월부터 · 달마다')
--   12월에 구매까지 = 1+2+2+3 = 8장 · 1월에 상담 완료 + 구매 예약 한 번 더 = +4장 = 12장
--   12월에 구매하지 않았으면 12월 5장 + 1월 7장 = 12장 (전과 같음)
--
-- ① ev.event(id 1).rules — buy 의 from('2027-01') 뺌 · once true
--      옛 값: {"n":3,"on":true,"code":"buy","from":"2027-01","label":"구매 완료"}
-- ② ev.f_grant_upto — 구매 완료 경로에 구매 예약 포함 (join · consult · reserve · buy)
-- ③ ev.f_consult_sync · ev.f_consult_catchup — 상담 결과 구매완료 → f_grant('buy') 대신 f_grant_upto('buy') (구매 예약까지)
-- ④ ev.f_grant — 달(ym)을 거래 안 설정 ev.ym_force 로 덮을 수 있게 (⑤ 만 쓴다)
-- ⑤ public.fn_store_lucky_issue — p_data.next = true 면 다음 달분(달마다 받는 단계: 상담 완료 · 구매 예약)을 지금 부여.
--      표의 ym 이 다음 달이라 그 달이 되면 다시 안 나간다. 다음 달이 행사 기간 밖이면 거절.
-- ⑥ public.fn_store_lucky_check — entrant.got_next (다음 달분으로 이미 받은 단계)
-- 원본은 core.fn_src_backup tag 'before mvp_450'. DB 에는 이미 적용됨 — 이 파일은 기록용.

do $outer$
declare r record; v_def text; v_new text; a text; i int;
begin
  for r in select * from (values
    ('ev.f_grant_upto(bigint,text,text,text)'::regprocedure,
      array[$a$when 'buy' then array['join','consult','buy']$a$],
      array[$b$when 'buy' then array['join','consult','reserve','buy']   /* mvp_450 구매 완료 = 구매 예약까지 */$b$]),
    ('ev.f_grant(bigint,text,text,text)'::regprocedure,
      array[$a$v_ym text := ev.f_ym();$a$],
      array[$b$v_ym text := coalesce(nullif(current_setting('ev.ym_force', true), ''), ev.f_ym());   /* mvp_450 다음 달분 미리 부여 */$b$]),
    ('ev.f_consult_sync()'::regprocedure,
      array[$a$perform ev.f_grant(v_ent, 'buy', '상담 #' || new.id, v_by);$a$],
      array[$b$perform ev.f_grant_upto(v_ent, 'buy', '상담 #' || new.id, v_by);   /* mvp_450 */$b$]),
    ('ev.f_consult_catchup(bigint)'::regprocedure,
      array[$a$nos := nos || ev.f_grant(n.id, 'buy', '상담 #' || c.id, v_by);$a$],
      array[$b$nos := nos || ev.f_grant_upto(n.id, 'buy', '상담 #' || c.id, v_by);   /* mvp_450 */$b$]),
    ('public.fn_store_lucky_issue(text,jsonb)'::regprocedure,
      array[$a$nos int[] := '{}'; v_cs jsonb;$a$,
            $a$  if coalesce((p_data->>'consult')::boolean,false) then v_cs := ev.f_consult_req($a$],
      array[$b$nos int[] := '{}'; v_cs jsonb; v_nx text; s text;$b$,
            $b$  -- mvp_450 다음 달분 미리 부여 (직원 재량 · 달마다 받는 단계만 · 그 달이 되면 다시 안 나감)
  if coalesce((p_data->>'next')::boolean, false) and v_stage <> 'join' then
    v_nx := to_char((now() at time zone 'Asia/Seoul') + interval '1 month', 'YYYY-MM');
    if v_nx > to_char(e.end_date, 'YYYY-MM') then raise exception '다음 달은 행사 기간이 아닙니다' using errcode='22023'; end if;
    perform set_config('ev.ym_force', v_nx, true);
    foreach s in array (case v_stage when 'consult' then array['consult'] else array['consult','reserve'] end) loop
      if ev.f_rule_now(e.id, s) and not ev.f_rule_once(e.id, s) then
        nos := nos || ev.f_grant(v_ent, s, ltrim(right(v_nx, 2), '0') || '월분 미리 부여', v_me);
      end if;
    end loop;
    perform set_config('ev.ym_force', '', true);
  end if;
  if coalesce((p_data->>'consult')::boolean,false) then v_cs := ev.f_consult_req($b$]),
    ('public.fn_store_lucky_check(text,text)'::regprocedure,
      array[$a$'consult_id',n.consult_id,$a$],
      array[$b$'got_next',(select coalesce(jsonb_agg(distinct t.stage),'[]'::jsonb) from ev.ticket t where t.entrant_id=n.id and t.ym=to_char((now() at time zone 'Asia/Seoul') + interval '1 month','YYYY-MM') and t.void_at is null),   /* mvp_450 */
                 'consult_id',n.consult_id,$b$])
  ) t(fn, olds, news) loop
    v_def := pg_get_functiondef(r.fn);
    if position('mvp_450' in v_def) > 0 then raise exception '% already patched', r.fn; end if;
    v_new := v_def;
    for i in 1..array_length(r.olds, 1) loop a := r.olds[i];
      if (length(v_def) - length(replace(v_def, a, ''))) / length(a) <> 1 then raise exception '% anchor % count', r.fn, i; end if;
      v_new := replace(v_new, a, r.news[i]);
    end loop;
    insert into core.fn_src_backup(fn, args, tag, src)
      select r.fn::regproc::text, pg_get_function_identity_arguments(r.fn), 'before mvp_450', p.prosrc from pg_proc p where p.oid = r.fn;
    execute v_new;
  end loop;

  update ev.event e set rules = (select jsonb_agg(case when x->>'code' = 'buy' then (x - 'from') || '{"once":true}'::jsonb else x end order by ord)
                                   from jsonb_array_elements(e.rules) with ordinality t(x, ord)),
         updated_at = now(), updated_by = 'mvp_450'
   where e.id = 1 and exists (select 1 from jsonb_array_elements(e.rules) x where x->>'code' = 'buy' and x->>'from' = '2027-01');
end $outer$;
