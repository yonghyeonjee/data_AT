-- mvp_423 이카운트 테스트 인증키 · 테스트 서버(sboapi) 호출로 API 검증 받기
-- 이카운트 규칙(OAPI 매뉴얼 '오픈 API 이용방법'):
--   새 API 는 테스트 인증키로 Test URL(https://sboapi{ZONE}.ecount.com…)에 보내 성공하면 그 자리에서 검증된다.
--   테스트 키는 2주 유효 · 승인 없이 3번까지 갱신 · IP 등록 필요(이 서버 43.201.156.141 은 이미 등록됨).
--   FAQ: 테스트 전송도 실제 자료가 생긴다(품목등록이면 실제 품목이 만들어짐) — 지울 때는 이카운트 화면에서.
-- 키 값은 저장소에 없다. 관리자 화면 [이카운트 연동 설정]의 '테스트 인증키' 칸에 사람이 넣는다.

alter table ec.config add column if not exists test_cert_key text;
alter table ec.config add column if not exists test_key_at timestamptz;

-- ① 설정 저장: 테스트 인증키 칸 (비워 두면 그대로)
insert into core.fn_src_backup (fn, args, tag, src)
select 'public.fn_ec_config_save', 'p_data jsonb', 'before mvp_423', prosrc from pg_proc
 where oid = 'public.fn_ec_config_save(jsonb)'::regprocedure;

create or replace function public.fn_ec_config_save(p_data jsonb) returns jsonb
language plpgsql security definer set search_path = public, core, ec as $$
declare r jsonb; v_tk text := nullif(btrim(coalesce(p_data->>'test_cert_key','')),'');
begin
  if core.f_role() <> 'admin' then raise exception '관리자만 바꿀 수 있습니다' using errcode='42501'; end if;
  update ec.config set
    com_code = coalesce(nullif(btrim(p_data->>'com_code'),''), com_code),
    user_id  = coalesce(nullif(btrim(p_data->>'user_id'),''), user_id),
    cert_key = coalesce(nullif(btrim(p_data->>'cert_key'),''), cert_key),
    zone     = coalesce(nullif(btrim(p_data->>'zone'),''), zone),
    enabled  = coalesce((p_data->>'enabled')::boolean, enabled),
    test_cert_key = coalesce(v_tk, test_cert_key),
    test_key_at   = case when v_tk is not null then now() else test_key_at end,
    updated_at = now()
  where id = 1;
  if p_data ? 'apis' then
    for r in select value from jsonb_array_elements(p_data->'apis') loop
      update ec.api_def set path = coalesce(nullif(btrim(r->>'path'),''), path), active = coalesce((r->>'active')::boolean, active) where code = r->>'code';
    end loop;
  end if;
  if coalesce((p_data->>'reset_session')::boolean, false) then update ec.session set session_id=null, expires_at=null where id=1; end if;
  return jsonb_build_object('ok', true);
end $$;

-- ② 설정 보기: 테스트 키는 가린 값 · 넣은 날 · 끝나는 날(2주)
insert into core.fn_src_backup (fn, args, tag, src)
select 'public.fn_ec_config', '', 'before mvp_423', prosrc from pg_proc
 where oid = 'public.fn_ec_config()'::regprocedure;

do $do$
declare s text;
begin
  select prosrc into s from pg_proc where oid = 'public.fn_ec_config()'::regprocedure;
  if position('test_key_masked' in s) > 0 then return; end if;
  if (length(s) - length(replace(s, '''cert_key_masked'',', ''))) / length('''cert_key_masked'',') <> 1 then
    raise exception 'fn_ec_config anchor not unique'; end if;
  s := replace(s, '''cert_key_masked'',',
    '''test_key_masked'', case when c.test_cert_key is null then null else left(c.test_cert_key,4)||repeat(''•'',10)||right(c.test_cert_key,4) end, '
    || '''test_key_at'', to_char(c.test_key_at at time zone ''Asia/Seoul'',''YYYY-MM-DD HH24:MI''), '
    || '''test_key_until'', to_char((c.test_key_at at time zone ''Asia/Seoul'') + interval ''14 days'',''YYYY-MM-DD''), '
    || '''test_verified'', (select coalesce(jsonb_agg(jsonb_build_object(''code'',code,''at'',to_char(max_at at time zone ''Asia/Seoul'',''MM-DD HH24:MI''),''ok'',ok_any) order by code),''[]''::jsonb) '
    || 'from (select code, max(at) max_at, bool_or(ok) ok_any from ec.api_log where called_by = ''test-server'' and code <> ''login'' group by code) tv), '
    || '''cert_key_masked'',');
  execute format('create or replace function public.fn_ec_config() returns jsonb language plpgsql security definer set search_path = public, core, ec as %L', s);
end $do$;

-- ③ 테스트 서버 호출 (로그인 → 그 API 1번) · 기록은 ec.api_log called_by='test-server'
create or replace function core.f_ec_test_call(p_code text, p_body jsonb) returns jsonb
language plpgsql security definer set search_path = core, ec, public as $$
declare c ec.config%rowtype; d ec.api_def%rowtype; dl ec.api_def%rowtype; v_host text; v_res record; v_json jsonb;
        v_sid text; v_t timestamptz; v_ok boolean; v_msg text; v_code text; v_quota text; v_html boolean;
        v_login jsonb; v_out jsonb;
begin
  select * into c from ec.config where id = 1;
  if not found or coalesce(c.test_cert_key,'') = '' then raise exception '테스트 인증키가 없습니다 — [이카운트 연동 설정]에 넣어 주세요'; end if;
  if c.test_key_at is not null and c.test_key_at < now() - interval '14 days' then
    raise exception '테스트 인증키 유효기간(2주)이 지났습니다 — 이카운트에서 새로 받아 넣어 주세요'; end if;
  select * into d from ec.api_def where code = p_code;
  if not found then raise exception '등록되지 않은 API 입니다: %', p_code; end if;
  select * into dl from ec.api_def where code = 'login';
  v_host := 'https://sboapi' || lower(coalesce(c.zone,'AC')) || '.ecount.com';

  -- 로그인 (테스트 키)
  v_t := clock_timestamp();
  select status, content into v_res from extensions.http_post(v_host || dl.path,
    jsonb_build_object('COM_CODE',c.com_code,'USER_ID',c.user_id,'API_CERT_KEY',c.test_cert_key,'LAN_TYPE','ko-KR','ZONE',coalesce(c.zone,'AC'))::text,
    'application/json');
  begin v_json := v_res.content::jsonb; exception when others then v_json := jsonb_build_object('_raw', left(v_res.content,300)); end;
  v_sid := v_json#>>'{Data,Datas,SESSION_ID}';
  v_msg := coalesce(v_json#>>'{Data,Message}', v_json#>>'{Error,Message}', v_json#>>'{Message}', v_json->>'_raw', '');
  insert into ec.api_log (code, path, req, http_status, ec_code, message, ok, ms, called_by, quota)
  values ('login', 'TEST ' || dl.path, jsonb_build_object('COM_CODE',c.com_code,'USER_ID',c.user_id,'test',true), v_res.status,
          nullif(coalesce(v_json#>>'{Data,Code}',''),''), nullif(v_msg,''), coalesce(v_sid,'') <> '',
          extract(milliseconds from clock_timestamp()-v_t)::int, 'test-server', v_json#>>'{Data,QUANTITY_INFO}');
  if coalesce(v_sid,'') = '' then
    return jsonb_build_object('ok', false, 'step', 'login', 'http', v_res.status, 'message', coalesce(nullif(v_msg,''),'테스트 서버 로그인 실패'));
  end if;

  perform pg_sleep(1.2);
  v_t := clock_timestamp();
  select status, content into v_res from extensions.http_post(v_host || d.path || '?SESSION_ID=' || v_sid, p_body::text, 'application/json');
  v_html := false;
  begin v_json := v_res.content::jsonb; exception when others then v_html := true; v_json := jsonb_build_object('_raw', left(v_res.content,500)); end;
  v_code := coalesce(v_json#>>'{Data,Code}', v_json#>>'{Error,Code}', '');
  v_msg := coalesce(v_json#>>'{Data,Message}', v_json#>>'{Error,Message}', v_json#>>'{Message}', '');
  v_quota := v_json#>>'{Data,QUANTITY_INFO}';
  v_ok := (not v_html) and v_res.status = 200 and coalesce(v_json->>'Status','') in ('200','') and v_code in ('','00','000')
          and coalesce(nullif(v_json#>>'{Data,FailCnt}',''),'0')::int = 0;
  if v_ok then v_msg := coalesce(nullif(v_msg,''), '성공'); end if;
  if not v_ok and v_msg = '' then
    v_msg := coalesce(nullif(v_json#>>'{Data,ResultDetails,0,TotalError}',''), left(v_json#>>'{Data,ResultDetails}',300), left(v_json::text,300));
  end if;
  insert into ec.api_log (code, path, req, http_status, ec_code, message, ok, ms, called_by, quota)
  values (p_code, 'TEST ' || d.path, p_body, v_res.status, nullif(v_code,''), nullif(v_msg,''), v_ok,
          extract(milliseconds from clock_timestamp()-v_t)::int, 'test-server', v_quota);
  return jsonb_build_object('ok', v_ok, 'step', p_code, 'http', v_res.status, 'message', v_msg, 'quota', v_quota, 'data', v_json->'Data');
end $$;
revoke all on function core.f_ec_test_call(text, jsonb) from public, anon, authenticated;

-- ④ 관리자 단추: 테스트 서버로 품목등록 1건 (검증 받기) — 실제 이카운트에 품목이 생긴다
create or replace function public.fn_ec_test_product_save(p_code text, p_name text) returns jsonb
language plpgsql security definer set search_path = public, core, ec as $$
declare v_cd text := upper(btrim(coalesce(p_code,''))); v_nm text := btrim(coalesce(p_name,''));
begin
  if core.f_role() <> 'admin' then raise exception '관리자만 할 수 있습니다' using errcode='42501'; end if;
  if v_cd !~ '^[A-Z]{1,5}-\d{5}$' then raise exception '품목코드 형식이 아닙니다: % (예: AT-99999)', v_cd; end if;
  if v_nm = '' then raise exception '품목명을 넣어 주세요'; end if;
  if exists (select 1 from inv.item where code = v_cd) then raise exception '이미 있는 품목코드입니다: %', v_cd; end if;
  return core.f_ec_test_call('product_save', jsonb_build_object('ProductList', jsonb_build_array(jsonb_build_object('BulkDatas',
    jsonb_build_object('PROD_CD', v_cd, 'PROD_DES', left(v_nm,100), 'UNIT', 'EA', 'PROD_TYPE', '3')))));
end $$;
revoke all on function public.fn_ec_test_product_save(text, text) from public, anon;
grant execute on function public.fn_ec_test_product_save(text, text) to authenticated;
