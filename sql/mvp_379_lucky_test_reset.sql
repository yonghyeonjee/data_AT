-- mvp_379 — 행운 이벤트 시험용 초기화 (2026-12-17)
--  · 시험 번호로 [내 행운 확인]을 하면 고객 화면에 [행운권 초기화][즉석뽑기 초기화] 버튼이 보인다
--  · 시험 번호는 core.app_setting 'lucky_test_mac' 에 번호 해시(pii.f_mac(번호,'p'))로만 둔다
--    번호 원문은 코드·화면·이 파일에 없다. 설정(적용 때 한 번, SQL 편집기에서):
--      insert into core.app_setting(key, value, updated_at) values ('lucky_test_mac', pii.f_mac('<시험 번호>','p'), now())
--      on conflict (key) do update set value = excluded.value, updated_at = now();
--  · 시험 번호의 행운권은 추첨(fn_lucky_draw_run)에서 빠진다
--  · 행운권 초기화 = 그 사람 행운권 전부 삭제 후 매장 방문 행운권만 다시(처음 등록 상태)
--  · 즉석뽑기 초기화 = 쓴 뽑기를 사용 전으로(결과·쿠폰·받음 지움), 뽑기가 없으면 1회 넣기

create or replace function ev.f_is_test(p_ent bigint)
returns boolean language sql stable security definer
set search_path to 'pg_catalog', 'public'
as $$
  select exists (select 1 from ev.entrant n
                   join core.app_setting s on s.key = 'lucky_test_mac' and coalesce(s.value,'') <> ''
                  where n.id = p_ent and n.phone_mac = s.value)
$$;
revoke all on function ev.f_is_test(bigint) from public, anon, authenticated;

-- f_me: 'test' 한 칸 추가 (나머지 그대로)
create or replace function ev.f_me(p_ent bigint, p_staff boolean default false, p_full boolean default false)
returns jsonb language sql stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  select jsonb_build_object(
    'id', n.id, 'name', n.name,
    'phone', case when p_full then pii.f_get('ev.entrant', n.id::text, 'phone') when p_staff then ev.f_mask_phone(pii.f_get('ev.entrant', n.id::text, 'phone')) else null end,
    'phone4', right(n.phone,4), 'memo', case when p_staff then n.memo end,
    'created_at', n.created_at, 'created_by', case when p_staff then n.created_by end,
    'member_answer', n.member_answer, 'privacy', n.privacy_at is not null, 'marketing_ok', n.marketing_ok, 'member_consent', n.member_consent,
    'self_reg', n.self_reg, 'consent_by', case when p_staff then n.consent_by end, 'consent_at', n.consent_at,
    'dps', case when p_staff then ev.f_dps(pii.f_get('ev.entrant', n.id::text, 'phone')) end,
    'dps_done_at', n.dps_done_at, 'dps_done_by', case when p_staff then n.dps_done_by end,
    'test', ev.f_is_test(n.id),
    'spins_left', (select count(*) from ev.spin s where s.entrant_id=n.id and s.used_at is null and s.void_at is null),
    'spins', (select coalesce(jsonb_agg(jsonb_build_object('id',s.id,'reason',s.reason,'granted_at',s.granted_at,'granted_by',case when p_staff then s.granted_by end,
                       'used_at',s.used_at,'rank',s.prize_rank,'label',s.prize_label,'coupon',s.coupon,'redeemed_at',s.redeemed_at,
                       'void',s.void_at is not null) order by s.id),'[]'::jsonb)
                from ev.spin s where s.entrant_id=n.id and (p_staff or s.void_at is null)),
    'tickets', (select coalesce(jsonb_agg(jsonb_build_object('id',t.id,'no',t.no,'mode',t.mode,'reason',t.reason,'ref',case when p_staff then t.ref end,
                       'issued_at',t.issued_at,'issued_by',case when p_staff then t.issued_by end,
                       'revealed', t.revealed_at is not null, 'revealed_at', t.revealed_at,
                       'rank', case when t.mode='instant' then (case when t.revealed_at is not null or p_full then t.instant_rank end)
                                    when e.drawn_at is not null then coalesce(t.draw_rank,0) end,
                       'label', (select x->>'label' from jsonb_array_elements(e.draw_prizes) x
                                  where (x->>'rank')::int = case when t.mode='instant' then (case when t.revealed_at is not null or p_full then t.instant_rank end)
                                                                 when e.drawn_at is not null then t.draw_rank end limit 1),
                       'redeemed_at',t.redeemed_at,'void',t.void_at is not null) order by t.no),'[]'::jsonb)
                  from ev.ticket t where t.entrant_id=n.id and (p_staff or t.void_at is null))
  ) from ev.entrant n join ev.event e on e.id=n.event_id where n.id=p_ent
$function$;

create or replace function public.fn_lucky_test_reset(p_name text, p_phone text, p_what text)
returns jsonb language plpgsql security definer
set search_path to 'pg_catalog', 'public'
as $$
declare w record; v_n int := 0;
begin
  select * into w from ev.f_who(p_name, p_phone);
  if w.err is not null then return jsonb_build_object('ok',false,'error',w.err); end if;
  if not ev.f_is_test(w.ent) then return jsonb_build_object('ok',false,'error','시험용 번호만 초기화할 수 있습니다'); end if;
  if p_what = 'ticket' then
    delete from ev.ticket where entrant_id = w.ent;
    get diagnostics v_n = row_count;
    perform ev.f_welcome(w.ent, '시험 초기화', false);   -- 매장 방문 행운권만 (즉석뽑기는 건드리지 않음)
  elsif p_what = 'spin' then
    update ev.spin set used_at = null, prize_rank = null, prize_label = null, coupon = null, redeemed_at = null, redeemed_by = null
     where entrant_id = w.ent and void_at is null;
    get diagnostics v_n = row_count;
    if v_n = 0 then
      insert into ev.spin(event_id, entrant_id, reason, granted_by)
      select n.event_id, n.id, '멤버십 가입', '시험 초기화' from ev.entrant n where n.id = w.ent;
      v_n := 1;
    end if;
  else
    return jsonb_build_object('ok',false,'error','초기화할 대상을 골라 주세요');
  end if;
  return jsonb_build_object('ok',true,'n',v_n,'event',ev.f_pub(ev.f_cur()),'me',ev.f_me(w.ent));
end $$;
revoke all on function public.fn_lucky_test_reset(text, text, text) from public;
grant execute on function public.fn_lucky_test_reset(text, text, text) to anon, authenticated;

-- 추첨에서 시험 번호 행운권 빼기 (나머지 그대로)
create or replace function public.fn_lucky_draw_run(p_event integer, p_one_per_person boolean default true)
returns jsonb language plpgsql security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare e ev.event; p jsonb; v_t bigint; n int := 0;
begin
  if core.f_role() <> 'admin' then raise exception '추첨은 관리자만 할 수 있습니다' using errcode='42501'; end if;
  select * into e from ev.event where id = p_event for update;
  if e.id is null then raise exception '회차를 찾지 못했습니다' using errcode='22023'; end if;
  if e.drawn_at is not null then raise exception '이미 추첨했습니다 (%)', to_char(e.drawn_at at time zone 'Asia/Seoul','MM-DD HH24:MI') using errcode='22023'; end if;
  for p in select x from jsonb_array_elements(e.draw_prizes) x order by (x->>'rank')::int loop
    for k in 1..coalesce((p->>'qty')::int,1) loop
      select t.id into v_t from ev.ticket t
       where t.event_id = e.id and t.mode = 'draw' and t.void_at is null and t.draw_rank is null
         and not ev.f_is_test(t.entrant_id)
         and (not p_one_per_person or not exists (select 1 from ev.ticket w where w.event_id = e.id and w.entrant_id = t.entrant_id and w.draw_rank is not null))
       order by random() limit 1;
      exit when v_t is null;
      update ev.ticket set draw_rank = (p->>'rank')::int where id = v_t; n := n + 1;
    end loop;
  end loop;
  if n = 0 then raise exception '추첨할 행운권(1회 확인 방식)이 없습니다' using errcode='22023'; end if;
  update ev.event set drawn_at = now(), drawn_by = coalesce(auth.jwt()->>'email','admin') where id = e.id;
  return public.fn_lucky_admin(e.id, null);
end $function$;
