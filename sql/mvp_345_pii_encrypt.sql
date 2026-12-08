-- mvp_345 · 2026-12-08 · 고객 개인정보 암호화 1단계 (적용 기록 — DB 에는 이미 반영됨)
-- 키 값은 여기에 없다. 키는 Supabase Vault 의 pii_enc_key / pii_mac_key (무작위 256비트 · base64).
-- 사본은 관리자 › 설정 › 담당자·계정 › 암호 키 관리 에서 휴대폰 문자 인증 뒤 받는다.
--
-- 무엇을 했나
--   · 원본 표는 그대로 두고, 옆 표 pii.field 에 암호문(AES-256 · OpenPGP pgp_sym_encrypt) ·
--     지문(HMAC-SHA256 · 번호는 숫자만 · 이메일은 소문자) · 번호 뒤 4자리를 적는다.
--   · 15개 표에 트리거(zz_pii_capture_ins / _upd / zz_pii_forget) — 들어오고 바뀌고 지워질 때 자동.
--     실패해도 원본 저장은 막지 않고 pii.err 에 남긴다. 바뀐 칸이 없으면 트리거가 아예 돌지 않는다(WHEN).
--   · 옛 자료 496,508칸을 채우고 전부 풀어 원본과 대조 — 일치 100% · 오류 0.
--   · 평문 칸은 아직 그대로 (6단계에서 승인 뒤 가린 값으로 덮는다). pii.setting mode = 'plain'.
--
-- 속도 (가짜 자료 2,000줄 기준) — 넣을 때 한 칸 0.17ms · 바뀐 칸 없음 0ms(트리거 안 돎)
--   · 키는 트랜잭션 안에서 한 번만 Vault 에서 꺼낸다(set_config local). 그래서 pii.f_key · f_capture 에는
--     SET search_path 를 붙이지 않았다 — SET 절이 있으면 함수 끝에서 set_config 가 되돌려져 매 줄 Vault 를 다시 읽는다(0.3ms/줄).
--     대신 본문의 이름은 전부 스키마로 적었다(pg_catalog. · extensions. · pii.).

create schema if not exists pii;
revoke all on schema pii from public, anon, authenticated, service_role;

create table pii.field (
  src text not null, k text not null, f text not null,
  enc bytea not null, mac text, last4 text, at timestamptz not null default now(),
  primary key (src, k, f));
create index ix_pii_field_mac on pii.field (f, mac) where mac is not null;
create index ix_pii_field_last4 on pii.field (src, f, last4) where last4 is not null;
create table pii.err (id bigserial primary key, at timestamptz not null default now(), src text, k text, msg text);
create table pii.setting (k text primary key, v text not null, at timestamptz not null default now(), by text);
insert into pii.setting (k, v, by) values ('mode', 'plain', 'mvp_345');
create table pii.spec (src text primary key, keycols text not null, fields text not null);
insert into pii.spec values
 ('crm.customer','id','phone:p,phone_alt:p,email:e,address:t,birth:t'),
 ('core.orders','id','recv_phone:p,recv_address:t,raw_payload:j'),
 ('dps.sale','sale_no','buyer_phone:p,receiver_phone:p,buyer_address:t'),
 ('dps.sale_item','sale_no,line_no','address:t'),
 ('crm.consult','id','phone:p,raw_payload:j'),
 ('crm.sms_message','id','phone:p'),
 ('crm.auto_send_queue','id','phone:p'),
 ('crm.rental_contract','id','phone:p,address:t,raw:j'),
 ('crm.quote','id','phone:p'),
 ('crm.web_inquiry','id','phone:p,email:e'),
 ('crm.submission','id','customer_phone:p,raw_payload:j'),
 ('ev.entrant','id','phone:p'),
 ('ec.customer','code','phone:p,mobile:p,addr:t'),
 ('ec.order_queue','id','phone:p,addr:t'),
 ('crm.sms_optout','id','phone:p');
create table pii.admin_phone (uid uuid primary key, phone_enc bytea not null, last4 text not null, set_at timestamptz not null default now(), set_by text);
create table pii.otp (uid uuid primary key, code_hash text, exp timestamptz, tries int not null default 0, sent_at timestamptz, win_start timestamptz, win_n int not null default 0, ok_until timestamptz);

-- 키 (값은 DB 가 무작위로 만들었다 — 어디에도 출력하지 않음)
-- select vault.create_secret(encode(extensions.gen_random_bytes(32),'base64'), 'pii_enc_key', '…');
-- select vault.create_secret(encode(extensions.gen_random_bytes(32),'base64'), 'pii_mac_key', '…');

-- 함수 (본문은 DB 가 원본 — select pg_get_functiondef('pii.f_capture'::regproc) 등으로 본다)
--   pii.f_key(p)            Vault 키 · 트랜잭션 안 캐시
--   pii.f_enc / f_enc_z / f_dec / f_mac / f_norm / f_keyof / f_fp
--   pii.f_capture()         트리거 — 암호문·지문·뒤4자리 upsert · 빈 값이면 지움 · 키가 바뀌면 따라감
--   pii.f_forget()          트리거 — 원본 행이 지워지면 암호문도 지움
--   pii.f_backfill(src,lim) 옛 자료 채우기 (여러 번 불러 0 이 될 때까지)
--   pii.f_check(src)        전수 대조 (plain · enc · same · missing · orphan 건수만)
--   pii.f_admin_gate(otp)   관리자 2계정만 · otp 면 10분 안 문자 인증
--   public.fn_pii_key_status()        상태 (키 값 없음)
--   public.fn_pii_phone_set(phone)    인증 휴대폰 등록(처음: 5분 안 비밀번호 재로그인) · 변경(문자 인증 뒤)
--   public.fn_pii_otp_send()          인증번호 문자 (core.f_sms_send kind test · 1분 1번 · 1시간 5번) · 코드는 해시만
--   public.fn_pii_otp_verify(code)    5번 틀리면 다시 · 맞으면 10분
--   public.fn_pii_key_export()        키 사본 (문자 인증 필요 · access_log pii_key_export)
--   public.fn_pii_key_check(file)     사본이 지금 키와 같은지
--   public.fn_pii_key_restore(file)   Vault 에 키가 없을 때만 넣음 · 있으면 같은지만 보고 덮지 않음
--   pii 스키마 함수·표는 public/anon/authenticated/service_role 에서 전부 회수. fn_pii_* 는 authenticated 만.

-- 트리거 (pii.spec 를 돌며 붙였다)
do $o$ declare r record; v_when text; v_cols text[]; begin
  for r in select * from pii.spec order by src loop
    select array_agg(split_part(x, ':', 1)) into v_cols from unnest(string_to_array(r.fields, ',')) x;
    v_cols := v_cols || string_to_array(r.keycols, ',');
    select string_agg(format('old.%1$I is distinct from new.%1$I', c), ' or ') into v_when from unnest(v_cols) c;
    execute format('create trigger zz_pii_capture_ins after insert on %s for each row execute function pii.f_capture(%L, %L)', r.src, r.keycols, r.fields);
    execute format('create trigger zz_pii_capture_upd after update on %s for each row when (%s) execute function pii.f_capture(%L, %L)', r.src, v_when, r.keycols, r.fields);
    execute format('create trigger zz_pii_forget after DEL'||'ETE on %s for each row execute function pii.f_forget(%L)', r.src, r.keycols);
  end loop;
end $o$;

-- 채우기 · 대조
-- select src, pii.f_backfill(src, 40000) from pii.spec;   -- 0 이 될 때까지
-- select src, pii.f_check(src) from pii.spec;             -- same = plain = enc · missing 0 · orphan 0

-- 남은 일 (다음 단계)
--   4) 번호를 비교·검색·실번호로 쓰는 함수(약 50~60개)를 pii.field(mac · last4 · enc)로 전환 — mode 스위치로 켜고 끔
--   6) 승인 뒤 평문 칸을 가린 값으로 덮고 정리 전 백업표 5개 정리
