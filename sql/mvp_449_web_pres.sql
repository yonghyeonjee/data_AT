-- mvp_449 (2026-12-28) — 웹 발표 올리기 (상담센터 [웹 발표] · 지용현만) + 공개 주소 /p/?경로
--
-- 사용자: "웹발표 url 지용현 store에는 보여지게 html올리고 도메인 경로랑 비번 설정하게 하면될듯"
--   · 권한 'pres' 가 있는 사람만 (점장 권한으로는 안 열림) — 지금은 지용현만
--   · 비밀번호는 bcrypt 해시만 남긴다. 틀린 횟수로 잠근다: 같은 네트워크 10분에 10번 · 주소 하나에 10분에 60번
--   · 표는 직접 못 읽는다(RLS · 권한 회수). 내용은 fn_pres_open 이 비밀번호를 확인한 뒤에만 준다
--   · 지우기 = 목록에서 빼고 주소를 비우는 것(gone_at). 줄은 남는다

insert into core.perm_def (code, label, note, default_on, sort, scope)
values ('pres', '웹 발표 올리기', '발표 HTML 을 올리고 주소 경로 · 비밀번호를 정한다 (db.samsungat.co.kr/p/?경로) · 권한이 있는 사람만 (점장 권한으로는 안 열림)', false, 117, 'store')
on conflict (code) do nothing;

insert into core.staff_perm (staff_id, perm)
select s.id, 'pres' from core.staff s where s.name = '지용현' and s.active
   and not exists (select 1 from core.staff_perm x where x.staff_id = s.id and x.perm = 'pres');

create table if not exists core.web_pres (
  id bigint generated always as identity primary key,
  title text not null,
  path text,                       -- /p/?path (소문자)
  ext_url text,                    -- 따로 만든 주소(바로 가기만). 이 줄은 path · html 이 없다
  file_name text, html text, bytes int, pass_hash text,
  is_on boolean not null default true,
  views int not null default 0, last_view timestamptz,
  created_by text, created_at timestamptz not null default now(),
  updated_by text, updated_at timestamptz not null default now(),
  gone_at timestamptz,
  check ((ext_url is not null) or (path is not null and html is not null and pass_hash is not null))
);
create unique index if not exists web_pres_path_u on core.web_pres (path) where gone_at is null;
create table if not exists core.web_pres_try (
  id bigint generated always as identity primary key, path text not null, ip text, at timestamptz not null default now());
create index if not exists web_pres_try_i on core.web_pres_try (path, at);
alter table core.web_pres enable row level security;
alter table core.web_pres_try enable row level security;
revoke all on core.web_pres, core.web_pres_try from public, anon, authenticated;

insert into core.web_pres (title, ext_url, created_by, updated_by)
select '본사 방문 발표 (12/29)', 'https://db.samsungat.co.kr/hq/', '지용현', '지용현'
 where not exists (select 1 from core.web_pres where ext_url = 'https://db.samsungat.co.kr/hq/');

create or replace function public.fn_store_pres_list(p_code text)
returns jsonb language plpgsql volatile security definer set search_path to 'pg_catalog','public' as $f$
declare v_me text := core.f_staff(p_code);
begin
  if v_me is null or not core.f_has_perm(v_me, 'pres') then raise exception '웹 발표 권한이 없습니다' using errcode='42501'; end if;
  return jsonb_build_object('me', v_me, 'rows', (select coalesce(jsonb_agg(jsonb_build_object(
      'id', w.id, 'title', w.title, 'path', w.path, 'ext', w.ext_url, 'file', w.file_name, 'bytes', w.bytes, 'on', w.is_on, 'views', w.views,
      'last', to_char(w.last_view at time zone 'Asia/Seoul','MM.DD HH24:MI'), 'at', to_char(w.updated_at at time zone 'Asia/Seoul','MM.DD HH24:MI')) order by w.updated_at desc), '[]'::jsonb)
    from core.web_pres w where w.gone_at is null));
end $f$;

create or replace function public.fn_store_pres_save(p_code text, p_id bigint, p_title text, p_path text, p_pass text default null, p_file text default null, p_html text default null)
returns jsonb language plpgsql volatile security definer set search_path to 'pg_catalog','public' as $f$
declare v_me text := core.f_staff(p_code); v_path text := lower(btrim(coalesce(p_path,''))); v_title text := btrim(coalesce(p_title,'')); v_pass text := nullif(btrim(coalesce(p_pass,'')),''); v_html text := nullif(p_html,''); v_id bigint;
begin
  if v_me is null or not core.f_has_perm(v_me, 'pres') then raise exception '웹 발표 권한이 없습니다' using errcode='42501'; end if;
  if v_title = '' or length(v_title) > 80 then raise exception '제목을 80자 안으로 적어 주세요' using errcode='22023'; end if;
  if v_path !~ '^[a-z0-9가-힣][a-z0-9가-힣_-]{1,39}$' then raise exception '주소 경로는 영문 소문자 · 숫자 · 한글 · - · _ 로 2~40자입니다' using errcode='22023'; end if;
  if v_pass is not null and (length(v_pass) < 6 or octet_length(v_pass) > 72) then raise exception '비밀번호는 6자 이상으로 적어 주세요' using errcode='22023'; end if;
  if v_html is not null and octet_length(v_html) > 8*1024*1024 then raise exception 'HTML 파일은 8MB 까지 올릴 수 있습니다' using errcode='22023'; end if;
  if v_html is not null and v_html !~* '<(!doctype|html|body|head)' then raise exception 'HTML 파일이 아닙니다' using errcode='22023'; end if;
  if exists (select 1 from core.web_pres w where w.path = v_path and w.gone_at is null and w.id is distinct from p_id) then raise exception '이미 쓰는 주소입니다. 다른 경로를 적어 주세요' using errcode='23505'; end if;
  if p_id is null then
    if v_html is null then raise exception 'HTML 파일을 골라 주세요' using errcode='22023'; end if;
    if v_pass is null then raise exception '비밀번호를 정해 주세요' using errcode='22023'; end if;
    insert into core.web_pres (title, path, file_name, html, bytes, pass_hash, created_by, updated_by)
    values (v_title, v_path, left(p_file,120), v_html, octet_length(v_html), extensions.crypt(v_pass, extensions.gen_salt('bf',8)), v_me, v_me) returning id into v_id;
  else
    update core.web_pres w set title = v_title, path = v_path, updated_by = v_me, updated_at = now(),
           file_name = case when v_html is null then w.file_name else left(p_file,120) end,
           html = coalesce(v_html, w.html), bytes = case when v_html is null then w.bytes else octet_length(v_html) end,
           pass_hash = case when v_pass is null then w.pass_hash else extensions.crypt(v_pass, extensions.gen_salt('bf',8)) end
     where w.id = p_id and w.gone_at is null and w.ext_url is null returning id into v_id;
    if v_id is null then raise exception '고칠 발표를 찾지 못했습니다' using errcode='22023'; end if;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id, 'path', v_path);
end $f$;

create or replace function public.fn_store_pres_state(p_code text, p_id bigint, p_act text)
returns jsonb language plpgsql volatile security definer set search_path to 'pg_catalog','public' as $f$
declare v_me text := core.f_staff(p_code); v_n int;
begin
  if v_me is null or not core.f_has_perm(v_me, 'pres') then raise exception '웹 발표 권한이 없습니다' using errcode='42501'; end if;
  if p_act not in ('on','off','gone') then raise exception '상태 값이 틀렸습니다' using errcode='22023'; end if;
  update core.web_pres set is_on = case p_act when 'on' then true when 'off' then false else is_on end,
         gone_at = case when p_act = 'gone' then now() end, updated_by = v_me, updated_at = now()
   where id = p_id and gone_at is null and ext_url is null;
  get diagnostics v_n = row_count;
  if v_n = 0 then raise exception '발표를 찾지 못했습니다' using errcode='22023'; end if;
  return jsonb_build_object('ok', true);
end $f$;

-- 공개: 비밀번호가 맞을 때만 HTML 을 준다. 틀림 기록이 남아야 하므로 예외 대신 값으로 답한다
create or replace function public.fn_pres_open(p_path text, p_pass text)
returns jsonb language plpgsql volatile security definer set search_path to 'pg_catalog','public' as $f$
declare v_path text := left(lower(btrim(coalesce(p_path,''))),40); v_ip text; w core.web_pres%rowtype; n_ip int; n_all int;
begin
  select coalesce(r.ip,'?') into v_ip from core.f_req_ident() r;
  select count(*) filter (where t.ip = v_ip), count(*) into n_ip, n_all from core.web_pres_try t where t.path = v_path and t.at > now() - interval '10 minutes';
  if n_ip >= 10 or n_all >= 60 then return jsonb_build_object('ok', false, 'why', 'lock'); end if;
  select * into w from core.web_pres where path = v_path and gone_at is null and is_on;
  if w.id is null then return jsonb_build_object('ok', false, 'why', 'none'); end if;
  if extensions.crypt(left(coalesce(p_pass,''),72), w.pass_hash) <> w.pass_hash then
    insert into core.web_pres_try (path, ip) values (v_path, v_ip);
    return jsonb_build_object('ok', false, 'why', 'pass', 'left', 9 - n_ip);
  end if;
  update core.web_pres set views = views + 1, last_view = now() where id = w.id;
  return jsonb_build_object('ok', true, 'title', w.title, 'html', w.html);
end $f$;

revoke all on function public.fn_store_pres_list(text), public.fn_store_pres_save(text,bigint,text,text,text,text,text), public.fn_store_pres_state(text,bigint,text), public.fn_pres_open(text,text) from public;
grant execute on function public.fn_store_pres_list(text), public.fn_store_pres_save(text,bigint,text,text,text,text,text), public.fn_store_pres_state(text,bigint,text), public.fn_pres_open(text,text) to anon, authenticated, service_role;
