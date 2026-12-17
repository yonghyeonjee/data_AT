-- mvp_383 — 샵링커 주문 → 이카운트 주문서 : 기본 전표 모양 (2026-12-17 · 사용자가 보낸 주문수정 화면 기준)
--
-- 바뀌는 것 (온라인 주문 → 주문서, core.f_sl_to_order · 미리보기 core.f_sl_preview)
--   거래처      몰별(SSG · 11번가(주) …) → 전부 '오픈마켓' 한 곳  (app_setting sl_cust_code · 비우면 예전처럼 몰별 거래처 코드표)
--   거래유형    거래처 기본값(오픈마켓) — 글자 거래유형은 원래 안 보낸다(mvp_140)
--   판매담당자  고창재 → 박은지              (app_setting sl_handler)
--   구분        빈칸 → 카드                   (app_setting sl_kind_code → ADD_CD_01)
--   특이사항    'N월 주문건' → '온라인판매건'  (app_setting sl_remark · 비우면 예전 글)
--   일자        출고일(없으면 주문일) → 주문일
--   납기일자    빈칸 → 일자와 같은 날
--   줄 적요     주문번호 → '몰 이름 / 주문번호'  (배송비 줄도)
-- 그대로 둔 것: 주문No.(DOC_NO) — 데이터센터 ↔ 이카운트 대조에 쓰여서 계속 채운다 · 영업담당 00022 · 출하창고 00001
-- 원본: core.fn_src_backup tag 'before mvp_383'.

insert into core.app_setting (key, value) values
  ('sl_cust_code', 'AT0000074330'), ('sl_remark', '온라인판매건'), ('sl_kind_code', '카드')
on conflict (key) do update set value = excluded.value;
update core.app_setting set value = '박은지' where key = 'sl_handler';

insert into ec.customer (code, name, handler, deal_type, note, active)
values ('AT0000074330', '오픈마켓', '00022', '오픈마켓', '온라인 주문 주문서 기본 거래처 (mvp_383)', true)
on conflict (code) do nothing;

do $outer$
declare r record; v_def text; v_n int;
begin
  insert into core.fn_src_backup (fn, args, tag, src)
    select 'core.'||p.proname, pg_get_function_arguments(p.oid), 'before mvp_383', p.prosrc
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'core' and p.proname in ('f_sl_to_order','f_sl_preview');
  for r in select * from (values
      /* ── f_sl_to_order ── */
      ('f_sl_to_order', $o$v_fee jsonb; v_lines jsonb; v_cc text;$o$,
                        $n$v_fee jsonb; v_lines jsonb; v_cc text; v_cust text; v_remark text; v_kind text;$n$),
      ('f_sl_to_order', $o$v_handler  := nullif((select value from core.app_setting where key='sl_handler'),'');$o$,
                        $n$v_handler  := nullif((select value from core.app_setting where key='sl_handler'),'');
  v_cust     := nullif((select value from core.app_setting where key='sl_cust_code'),'');   /* mvp_383 기본 전표 모양 */
  v_remark   := nullif((select value from core.app_setting where key='sl_remark'),'');
  v_kind     := nullif((select value from core.app_setting where key='sl_kind_code'),'');$n$),
      ('f_sl_to_order', $o$(coalesce(max(l.shipped_at), max(l.order_at)) at time zone 'Asia/Seoul')::date io_date,$o$,
                        $n$(max(l.order_at) at time zone 'Asia/Seoul')::date io_date,   /* mvp_383 전표 일자 = 주문일 */$n$),
      ('f_sl_to_order', $o$'remark', left(l.order_no,100))) order by l.line_no, l.sub) lines,$o$,
                        $n$'remark', left(coalesce(nullif(btrim(l.channel_name),'')||' / ','')||l.order_no,100))) order by l.line_no, l.sub) lines,$n$),
      ('f_sl_to_order', $o$'remark', left(r.order_no,100)));$o$,
                        $n$'remark', left(coalesce(nullif(btrim(r.ch),'')||' / ','')||r.order_no,100)));$n$),
      ('f_sl_to_order', $o$v_cc := coalesce((select cc.cust_code from ec.channel_cust cc where cc.account is not null and cc.account = r.acct limit 1),$o$,
                        $n$v_cc := coalesce(v_cust, (select cc.cust_code from ec.channel_cust cc where cc.account is not null and cc.account = r.acct limit 1),$n$),
      ('f_sl_to_order', $o$'handler', v_handler,$o$,
                        $n$'handler', v_handler, 'kind_code', v_kind, 'due_date', r.io_date,$n$),
      ('f_sl_to_order', $o$'remark', to_char(r.ord_date,'FMMM')||'월 주문건',$o$,
                        $n$'remark', coalesce(v_remark, to_char(r.ord_date,'FMMM')||'월 주문건'),$n$),
      /* ── f_sl_preview ── */
      ('f_sl_preview',  $o$v_emp text; v_handler text; v_fee_name text;$o$,
                        $n$v_emp text; v_handler text; v_fee_name text; v_cust text; v_remark text;$n$),
      ('f_sl_preview',  $o$v_handler  := nullif((select value from core.app_setting where key='sl_handler'),'');$o$,
                        $n$v_handler  := nullif((select value from core.app_setting where key='sl_handler'),'');
  v_cust     := nullif((select value from core.app_setting where key='sl_cust_code'),'');   /* mvp_383 */
  v_remark   := nullif((select value from core.app_setting where key='sl_remark'),'');$n$),
      ('f_sl_preview',  $o$'cust_code', (select cc.cust_code from ec.channel_cust cc where cc.channel = max(x.channel_name) limit 1),$o$,
                        $n$'cust_code', coalesce(v_cust, (select cc.cust_code from ec.channel_cust cc where cc.channel = max(x.channel_name) limit 1)),$n$),
      ('f_sl_preview',  $o$'remark', to_char(max(order_at) at time zone 'Asia/Seoul','FMMM')||'월 주문건 / '$o$,
                        $n$'remark', coalesce(v_remark, to_char(max(order_at) at time zone 'Asia/Seoul','FMMM')||'월 주문건')||' / '$n$),
      ('f_sl_preview',  $o$'remark', order_no, 'split', split_of,$o$,
                        $n$'remark', coalesce(nullif(btrim(channel_name),'')||' / ','')||order_no, 'split', split_of,$n$),
      ('f_sl_preview',  $o$'have', 0, 'short', false, 'remark', x.order_no, 'n_cand', 1, 'fee', true))$o$,
                        $n$'have', 0, 'short', false, 'remark', coalesce(nullif(btrim(max(x.channel_name)),'')||' / ','')||x.order_no, 'n_cand', 1, 'fee', true))$n$)
    ) t(fn, old, new)
  loop
    select pg_get_functiondef(p.oid) into v_def from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'core' and p.proname = r.fn;
    v_n := (length(v_def) - length(replace(v_def, r.old, ''))) / length(r.old);
    if v_n <> 1 then raise exception '% : 바꿀 지점 %개 (1개여야 함) — %', r.fn, v_n, left(r.old, 60); end if;
    execute replace(v_def, r.old, r.new);
  end loop;
end $outer$;
