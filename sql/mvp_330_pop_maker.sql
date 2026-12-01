-- mvp_330 매장 POP 메이커 (/store/tag/) — 작업 저장·불러오기 + 모델별 사진 보관함(담당자 모두 함께 씀)
-- 신원: core.f_staff(p_code) — 담당자 화면 로그인 세션(x-dc-session) 또는 담당자 코드. 표는 core 에 두고 화면은 RPC 로만.
create table if not exists core.pop_doc(
  id bigserial primary key, title text not null, data jsonb not null, n_cards int not null default 0,
  created_by text not null, created_at timestamptz not null default now(),
  updated_by text not null, updated_at timestamptz not null default now(), deleted_at timestamptz);
create table if not exists core.pop_image(
  model text primary key, data text not null, bytes int not null,
  updated_by text not null, updated_at timestamptz not null default now());
alter table core.pop_doc enable row level security;
alter table core.pop_image enable row level security;
revoke all on core.pop_doc, core.pop_image from anon, authenticated;

create or replace function public.fn_pop_list(p_code text default null)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','public' as $$
declare v_me text := core.f_staff(p_code);
begin
  if v_me is null then raise exception '담당자 로그인이 필요합니다' using errcode='42501'; end if;
  return jsonb_build_object('me', v_me,
    'docs', coalesce((select jsonb_agg(jsonb_build_object('id',d.id,'title',d.title,'n',d.n_cards,'by',d.updated_by,'at',d.updated_at) order by d.updated_at desc)
                        from core.pop_doc d where d.deleted_at is null), '[]'::jsonb),
    'images', coalesce((select jsonb_agg(i.model) from core.pop_image i), '[]'::jsonb));
end $$;

create or replace function public.fn_pop_get(p_code text, p_id bigint)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','public' as $$
declare v_me text := core.f_staff(p_code); v jsonb;
begin
  if v_me is null then raise exception '담당자 로그인이 필요합니다' using errcode='42501'; end if;
  select jsonb_build_object('id',id,'title',title,'data',data,'by',updated_by,'at',updated_at) into v
    from core.pop_doc where id = p_id and deleted_at is null;
  if v is null then raise exception '저장된 작업을 찾지 못했습니다'; end if;
  return v;
end $$;

create or replace function public.fn_pop_save(p_code text, p_id bigint, p_title text, p_data jsonb)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','public' as $$
declare v_me text := core.f_staff(p_code); v_id bigint; v_n int;
begin
  if v_me is null then raise exception '담당자 로그인이 필요합니다' using errcode='42501'; end if;
  if coalesce(btrim(p_title),'') = '' then raise exception '이름을 넣어 주세요'; end if;
  if p_data is null or jsonb_typeof(p_data) <> 'object' then raise exception '저장할 내용이 없습니다'; end if;
  if octet_length(p_data::text) > 2000000 then raise exception '작업이 너무 큽니다 (사진은 보관함에 따로 저장됩니다)'; end if;
  v_n := coalesce(jsonb_array_length(p_data->'cards'), 0);
  if p_id is not null then
    update core.pop_doc set title=left(btrim(p_title),80), data=p_data, n_cards=v_n, updated_by=v_me, updated_at=now()
     where id = p_id and deleted_at is null returning id into v_id;
  end if;
  if v_id is null then
    insert into core.pop_doc(title,data,n_cards,created_by,updated_by) values (left(btrim(p_title),80),p_data,v_n,v_me,v_me) returning id into v_id;
  end if;
  return jsonb_build_object('id', v_id, 'by', v_me, 'at', now());
end $$;

create or replace function public.fn_pop_delete(p_code text, p_id bigint)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','public' as $$
declare v_me text := core.f_staff(p_code);
begin
  if v_me is null then raise exception '담당자 로그인이 필요합니다' using errcode='42501'; end if;
  update core.pop_doc set deleted_at = now(), updated_by = v_me where id = p_id and deleted_at is null;
  return jsonb_build_object('ok', found);
end $$;

create or replace function public.fn_pop_images(p_code text, p_models text[])
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','public' as $$
declare v_me text := core.f_staff(p_code);
begin
  if v_me is null then raise exception '담당자 로그인이 필요합니다' using errcode='42501'; end if;
  return coalesce((select jsonb_object_agg(model, data) from core.pop_image
     where model = any (select upper(btrim(x)) from unnest(coalesce(p_models,'{}')) x limit 60)), '{}'::jsonb);
end $$;

create or replace function public.fn_pop_image_save(p_code text, p_model text, p_data text)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','public' as $$
declare v_me text := core.f_staff(p_code); v_m text := upper(btrim(coalesce(p_model,'')));
begin
  if v_me is null then raise exception '담당자 로그인이 필요합니다' using errcode='42501'; end if;
  if v_m !~ '^[A-Z0-9][A-Z0-9/-]{3,40}$' then raise exception '모델명이 올바르지 않습니다'; end if;
  if coalesce(p_data,'') = '' then delete from core.pop_image where model = v_m; return jsonb_build_object('ok',true,'deleted',true); end if;
  if p_data !~ '^(data:image/(jpeg|png|webp);base64,|https://)' then raise exception '사진 형식이 올바르지 않습니다'; end if;
  if octet_length(p_data) > 900000 then raise exception '사진이 너무 큽니다'; end if;
  insert into core.pop_image(model,data,bytes,updated_by) values (v_m,p_data,octet_length(p_data),v_me)
    on conflict (model) do update set data=excluded.data, bytes=excluded.bytes, updated_by=excluded.updated_by, updated_at=now();
  return jsonb_build_object('ok', true);
end $$;

revoke all on function public.fn_pop_list(text), public.fn_pop_get(text,bigint), public.fn_pop_save(text,bigint,text,jsonb),
  public.fn_pop_delete(text,bigint), public.fn_pop_images(text,text[]), public.fn_pop_image_save(text,text,text) from public;
grant execute on function public.fn_pop_list(text), public.fn_pop_get(text,bigint), public.fn_pop_save(text,bigint,text,jsonb),
  public.fn_pop_delete(text,bigint), public.fn_pop_images(text,text[]), public.fn_pop_image_save(text,text,text) to anon, authenticated;
