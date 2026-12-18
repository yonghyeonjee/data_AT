-- mvp_390 · 2026-12-18 · 행운권 세부 내용 — 주소는 선택 (사용자 「주소 몰라도 등록은 되야하지 않나?」)
-- 세부 내용 = 관심 상품군(필수) · 주소(선택, 삼성멤버십 등록 때 직원이 받아도 됨)
-- 추첨 대상 조건(ev.f_ok)의 detail = 관심 상품군 등록(detail_at) — 주소 없어도 추첨 대상
-- 주소만 나중에 적어도 저장 (관심 상품군을 이미 등록했거나, 담당자가 주소만 넣을 때)

create or replace function ev.f_detail_save(p_ent bigint, p_data jsonb, p_by text) returns void
language plpgsql security definer set search_path to 'pg_catalog', 'public' as $$
declare v_int text; v_adr text := btrim(regexp_replace(coalesce(p_data->>'address',''),'\s+',' ','g')); n ev.entrant; v_key char(16); v_ph text;
begin
  select string_agg(distinct btrim(x), ', ') into v_int
    from jsonb_array_elements_text(case when jsonb_typeof(p_data->'interest')='array' then p_data->'interest' else to_jsonb(regexp_split_to_array(coalesce(p_data->>'interest',''), '\s*,\s*')) end) x
   where btrim(x) <> '';
  select * into n from ev.entrant where id = p_ent for update;
  if n.id is null then raise exception '참여 고객을 찾지 못했습니다' using errcode='22023'; end if;
  if p_data ? 'interest' and v_int is null and v_adr = '' and n.detail_at is null then
    raise exception '관심 상품군을 하나 이상 골라 주세요' using errcode='22023';
  end if;
  update ev.entrant set
         interest = coalesce(left(v_int, 300), interest),
         detail_at = case when v_int is not null then coalesce(detail_at, now()) else detail_at end,
         detail_by = case when v_int is not null or v_adr <> '' then p_by else detail_by end,
         member_answer = coalesce(nullif(p_data->>'member_answer',''), member_answer),
         member_consent = coalesce((p_data->>'member_consent')::boolean, member_consent)
   where id = p_ent;
  if v_adr <> '' then   -- 주소는 적었을 때만 (안 바뀐 칸은 암호화 트리거가 건너뜀)
    update ev.entrant set address = left(v_adr, 200) where id = p_ent;
    v_ph := pii.f_get('ev.entrant', n.id::text, 'phone');
    v_key := core.f_buyer_key(n.name, v_ph, null);
    if v_key is not null then
      update crm.customer set address = coalesce(nullif(address,''), left(v_adr,200)), updated_at = now()
       where buyer_key = v_key and coalesce(address,'') = '';
    end if;
  end if;
  if (p_data->>'marketing')::boolean then perform ev.f_consent_save(p_ent, jsonb_build_object('marketing', true), p_by); end if;
end $$;
revoke all on function ev.f_detail_save(bigint, jsonb, text) from public, anon, authenticated;

-- 상담사 [링크 문자] 문구 — 추첨 대상 줄 (관리자가 고치지 않았을 때만)
update crm.sms_template
   set body = replace(body, '· 추첨 대상: 세부 내용(관심 상품군 · 주소) + 삼성멤버십 회원 + 마케팅 동의', '· 추첨 대상: 관심 상품군 등록 + 삼성멤버십 회원 + 마케팅 동의'),
       updated_at = now()
 where code = 'lucky_link' and body like '%세부 내용(관심 상품군 · 주소)%';
