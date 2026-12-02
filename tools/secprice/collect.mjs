/* 삼성닷컴 제품 주소·가격·포인트 수집기 (mvp_331 · 2026-12-02)
   무엇: 삼성닷컴 분류마다 상품 찾기(PF) 목록 /sec/cxhr/pf/goodsList 를 일반(aiscCtgYn=N)·구독(Y) 두 번씩 받아
         모델 ↔ 상품번호(goodsId) · 판매 주소 · 구독 주소 · 정가 · 판매가 · 공용 쿠폰 할인 · 적립 포인트를 sec.page / sec.price 에 넣는다.
         관심 모델(구독 활성 · 고도몰 상품 · sec.watch 진열 재고)인데 목록에 없거나 색상·크기 옵션 형제라 가격이 없는 모델은
         판매 페이지 원본 HTML(JSON-LD offers.price · 숨은 goodsId)로 보충한다.
   왜:  DPS 본사가(dps.product_price)와 삼성닷컴 판매가가 다르다(RS84DB5602CW 2,290,000 ↔ 2,090,000). 매장 POP 일반가·구독센터·견적에서 쓴다.
   어디서: GitHub Actions sec-price.yml (매일 05:20 KST) · PC 에서는 --dry --out 결과.json 으로 DB 없이 돌려 볼 수 있다.
   환경변수: SUPABASE_URL · SUPABASE_SERVICE_ROLE_KEY (Actions Secrets · 코드·표에 넣지 않는다)
   사용:
     node tools/secprice/collect.mjs                        # 전 분류 목록 + 관심 모델 보충(최대 400쪽)
     node tools/secprice/collect.mjs --dry --out r.json     # DB 에 쓰지 않음 (DB 키 없으면 보충 단계는 --models 로만)
     node tools/secprice/collect.mjs --models A,B --no-list # 지정 모델만 판매 페이지로
     --pages N (보충 페이지 상한 · 기본 400) · --cats refrigerators,tvs (분류 일부만)
     --support N (고객지원 길 보충 상한 · 기본 2500 · mvp_334) · --no-support (그 단계 건너뜀)
   목록에서 알아낸 것 (2026-12-02 확인):
     · 분류 번호 = 각 '모두 보기' 페이지 HTML 의 dispClsfNo (8~9자리 · 세탁기·건조기 100043932). 사진 주소의 숫자는 쓰지 말 것.
     · rows=200 이면 냉장고 139개가 한 번에 · count 로 쪽을 이어 받는다.
     · priceStr = '가격번호|10|정가|정가|판매가' · salePrice = 판매가 · goodsDetailVo.cpAllDcAmt = 공용 쿠폰 할인 · membershipPoint = (판매가−쿠폰)의 0.1%
     · goodsOptStr 한 줄 = '…|색상|이름|…|모델|goodsId|color|…' — 옵션 형제(색상·크기)는 가격이 다를 수 있어(75형 469만 ↔ 100형 1,070만) 가격을 붙이지 않는다.
       형제 주소 = 대표 판매 주소의 마지막 모델 칸만 바꾼 것 (/sec/tvs/micro-rgb-rh85-d2c/KMR75RH85AFXKR/ 가 열린다).
   예의: 목록 요청 사이 0.4초 · 판매 페이지 동시 2 · 0.5초 · 식별 가능한 UA · 일시 오류는 다음 실행에 다시 본다 */
import fs from 'node:fs';

const args = process.argv.slice(2);
const opt = (k, d) => { const i = args.indexOf(k); return i >= 0 ? (args[i + 1] ?? d) : d; };
const has = k => args.includes(k);
const URL_ = process.env.SUPABASE_URL, KEY = process.env.SUPABASE_SERVICE_ROLE_KEY;
const DRY = has('--dry'), NO_LIST = has('--no-list'), NO_SUPPORT = has('--no-support');
const SUPPORT_MAX = Math.max(0, Number(opt('--support', 2500)) || 0);   // 고객지원 길 보충 상한 (mvp_334)
const OUT = opt('--out', ''), MODELS = opt('--models', ''), PAGES = Math.max(0, Number(opt('--pages', 400)) || 0);
const ONLY_CATS = opt('--cats', '') ? opt('--cats', '').split(',') : null;

const BASE = 'https://www.samsung.com';
const UA = 'Mozilla/5.0 (compatible; samsungsh-datacenter-price/1.0; +https://www.samsungsh.co.kr)';
const TIMEOUT_MS = 30000, LIST_SLEEP = 400, PAGE_SLEEP = 500, PAGE_CONC = 2, SUPPORT_CONC = 3;
const SEED = '/sec/refrigerators/all-refrigerators/';
const sleep = ms => new Promise(r => setTimeout(r, ms));
const norm = m => String(m || '').replace(/\s+/g, '').toUpperCase();
const MODEL_RE = /^[A-Z0-9][A-Z0-9/-]{3,40}$/;

const fetchT = (url, init = {}) => fetch(url.startsWith('http') ? url : BASE + url, {
  ...init, redirect: 'follow', signal: AbortSignal.timeout(TIMEOUT_MS),
  headers: { 'user-agent': UA, 'accept-language': 'ko-KR,ko;q=0.9', ...(init.headers || {}) },
});
async function rpc(fn, body) {
  const r = await fetch(`${URL_}/rest/v1/rpc/${fn}`, { method: 'POST', headers: { apikey: KEY, authorization: 'Bearer ' + KEY, 'content-type': 'application/json' }, body: JSON.stringify(body || {}) });
  const t = await r.text(); if (!r.ok) throw new Error(`${fn} ${r.status} ${t.slice(0, 300)}`); return t ? JSON.parse(t) : null;
}

/* ---------- 분류 ---------- */
export async function findCategories(log = console.log) {
  const html = await (await fetchT(SEED)).text();
  const slugs = [...new Set([...html.matchAll(/href="(?:https:\/\/www\.samsung\.com)?\/sec\/([a-z0-9-]+)\/all-\1\/"/g)].map(m => m[1]))];
  const cats = [];
  for (const slug of slugs) {
    if (ONLY_CATS && !ONLY_CATS.includes(slug)) continue;
    try {
      const t = await (await fetchT(`/sec/${slug}/all-${slug}/`)).text();
      const no = (t.match(/dispClsfNo\s*[:=]\s*["']?(\d{8,10})/) || [])[1];
      const name = ((t.match(/<title>([^<|]+)/) || [])[1] || slug).trim();
      if (no) cats.push({ slug, disp_no: no, name }); else log(`  ! ${slug}: 분류 번호 없음`);
    } catch (e) { log(`  ! ${slug}: ${e.message}`); }
    await sleep(LIST_SLEEP);
  }
  return cats;
}

/* ---------- 분류 목록 → 줄 ---------- */
const listUrl = (no, aisc, page) => `/sec/cxhr/pf/goodsList?searchFilter=&dispClsfNo=${no}&sortType=10&page=${page}&rows=200&ehcacheYn=Y&soldOutExceptYn=N&pfFasterUseYn=Y&secApp=false&secIos=false&aiscCtgYn=${aisc}&tcPlantCode=&onlyAiscGoods=${aisc}`;
const img = u => (u ? String(u).replace(/^\/\//, 'https://').split('?')[0] : null);

export function productRows(p, cat, aisc) {
  const model = norm(p.mdlCode); if (!MODEL_RE.test(model)) return [];
  const ps = String(p.priceStr || '').split('|');
  const sub = aisc === 'Y';
  const url = p.goodsDetailUrl ? String(p.goodsDetailUrl).replace(/^\/?(sec\/)?/, '') : null;
  const base = {
    model, goods_id: p.goodsId || null, name: p.goodsNm || null, disp_no: cat.disp_no, cat: cat.slug,
    url_sale: sub ? null : url, url_subs: sub ? url : null, sale_stat: p.saleStatCd || null,
    image: img(p.imgPath1), usp: Array.isArray(p.uspDescList) ? p.uspDescList.slice(0, 5) : null,
    price_org: Number(ps[2]) || null, price_sale: Number(p.salePrice) || null,
    cp_dc: Number(p.goodsDetailVo && p.goodsDetailVo.cpAllDcAmt) || 0, point: Number(p.membershipPoint) || null,
    src: sub ? 'list-subs' : 'list',
  };
  const out = [base];
  // 옵션 형제 — 주소·상품번호만 (가격은 보충 단계에서 자기 페이지로)
  for (const line of String(p.goodsOptStr || '').split('\n')) {
    const f = line.split('|'); const om = norm(f[8]);
    if (!MODEL_RE.test(om) || om === model) continue;
    const gid = (String(f[9] || '').match(/G\d{6,12}/) || [])[0] || null;
    const ourl = url ? url.replace(/[^/]+\/$/, om.split('/').map(encodeURIComponent).join('/') + '/') : null;
    out.push({ model: om, goods_id: gid, name: p.goodsNm || null, disp_no: cat.disp_no, cat: cat.slug,
      url_sale: sub ? null : ourl, url_subs: sub ? ourl : null, rep_model: model, color: f[5] || null, src: sub ? 'list-subs' : 'list' });
  }
  return out;
}

export async function scanLists(cats, log = console.log) {
  const rows = []; const stat = [];
  for (const cat of cats) {
    const c = { disp_no: cat.disp_no, slug: cat.slug, name: cat.name, n_sale: 0, n_subs: 0 };
    for (const aisc of ['N', 'Y']) {
      try {
        let got = 0, count = 0;
        for (let page = 1; page <= 20; page++) {
          const r = await fetchT(listUrl(cat.disp_no, aisc, page), { headers: { accept: 'application/json, text/javascript, */*; q=0.01', 'x-requested-with': 'XMLHttpRequest', referer: `${BASE}/sec/${cat.slug}/all-${cat.slug}/` } });
          if (!r.ok) throw new Error(`HTTP ${r.status}`);
          const j = await r.json(); const list = Array.isArray(j.products) ? j.products : [];
          count = Number(j.count) || 0; got += list.length;
          for (const p of list) rows.push(...productRows(p, cat, aisc));
          if (!list.length || got >= count) break;
          await sleep(LIST_SLEEP);
        }
        if (aisc === 'N') c.n_sale = got; else c.n_subs = got;
      } catch (e) { log(`  ! ${cat.slug} ${aisc}: ${e.message}`); }
      await sleep(LIST_SLEEP);
    }
    stat.push(c);
    log(`  ${cat.slug.padEnd(26)} ${cat.disp_no}  일반 ${c.n_sale} · 구독 ${c.n_subs}`);
  }
  return { rows, cats: stat };
}

/* ---------- 판매 페이지 원본 HTML → 가격 ---------- */
export function parseSalePage(html, model) {
  let prod = null;
  for (const m of html.matchAll(/<script type="application\/ld\+json">([\s\S]*?)<\/script>/g)) {
    try { const j = JSON.parse(m[1]); if (j && j['@type'] === 'Product') { prod = j; break; } } catch { /* 다음 */ }
  }
  const sku = norm(prod && prod.sku);
  if (!prod || (sku && sku !== norm(model) && sku !== norm(model).split('/')[0])) return null;   // 다른 모델 페이지로 떨어짐
  const price = Number(prod.offers && prod.offers.price) || Number((html.match(/id="salePrc"[^>]*value="(\d+)"/) || [])[1]) || null;
  const goods = (html.match(/id="goodsId"[^>]*value="(G\d{6,12})"/) || html.match(/data-goods-id="(G\d{6,12})"/) || [])[1] || null;
  const image = img((html.match(/<meta property="og:image" content="([^"]+)"/) || [])[1]);
  return { price, goods, name: prod.name ? String(prod.name).replace(/\s+/g, ' ').trim() : null, image: image && !/kdp\/st\//.test(image) ? image : null };
}

async function sitemapIndex(log) {
  const map = {};
  try {
    const idx = await (await fetchT('/sec/sitemap.xml')).text();
    const subs = [...idx.matchAll(/<loc><!\[CDATA\[([^\]]+)\]\]><\/loc>/g)].map(m => m[1]).filter(u => !/support/.test(u));
    for (const s of subs) {
      const t = await (await fetchT(s)).text();
      for (const m of t.matchAll(/<loc><!\[CDATA\[https:\/\/www\.samsung\.com\/sec\/([^\]]+)\]\]><\/loc>/g)) {
        const path = m[1]; const k = norm(path.replace(/\/$/, '').split('/').pop());
        if (MODEL_RE.test(k) && !map[k]) map[k] = path;
      }
      await sleep(LIST_SLEEP);
    }
  } catch (e) { log(`  ! 사이트맵: ${e.message}`); }
  return map;
}

export async function fillPages(targets, log = console.log) {
  const rows = []; let i = 0, found = 0, miss = 0, err = 0;
  async function worker() {
    while (i < targets.length) {
      const t = targets[i++];
      try {
        const r = await fetchT('/sec/' + t.url);
        if (r.status === 404 || r.status === 500) { miss++; continue; }
        if (!r.ok) throw new Error(`HTTP ${r.status}`);
        const p = parseSalePage(await r.text(), t.model);
        if (!p || !p.price) { miss++; continue; }
        found++;
        rows.push({ model: t.model, goods_id: p.goods, name: p.name, url_sale: t.url, image: p.image, price_sale: p.price, cp_dc: 0, src: 'page' });
      } catch (e) { err++; if (err <= 5) log(`  ! ${t.model}: ${e.message}`); }
      await sleep(PAGE_SLEEP);
    }
  }
  await Promise.all(Array.from({ length: PAGE_CONC }, worker));
  return { rows, found, miss, err };
}

/* ---------- 고객지원 모델 페이지 → 상품번호 → 상품 상세 응답 → 가격 (mvp_334 · 2026-12-02) ----------
   판매 주소(slug)를 몰라도 모델번호만으로 간다. 옵션 형제(색상·크기)·구독 전용 모델(…T·…Z)·분류 목록에 없는 모델용.
     1) /sec/support/model/<모델>/ 의 goodsManual 호출 자리에 mdlCode : "모델" , goodsId : "G…" (판매 상품번호 — 구독 상품번호와 다르다)
     2) POST /sec/xhr/goods/goodsRevampDetail (goodsId) → HTML 조각: #originalPrice(기준가) · #lastPrice(혜택가) · #DupCpAmt data-cpamt(쿠폰 할인)
        · data-mdl-code · data-sale-stat · data-goods-nm.  화면의 '최대 혜택가'(카드 혜택 반영)는 브라우저가 계산해서 여기 없다.
   null = 그 모델 페이지 없음(404·500) 또는 가격 없음(판매 종료) */
export function parseSupportGoods(html, model) {
  for (const m of html.matchAll(/mdlCode\s*:\s*"([^"]+)"\s*,\s*goodsId\s*:\s*"(G\d{6,12})"/g)) if (norm(m[1]) === norm(model) || norm(m[1]) === norm(model).split('/')[0]) return m[2];   // 'HW-Q800H/KR' 는 여기서 'HW-Q800H' — 상세 응답의 data-mdl-code 로 다시 확인한다
  return null;
}
export function parseDetail(html, model) {
  const mdl = norm((html.match(/data-mdl-code="([^"]+)"/) || [])[1]);
  if (!mdl || mdl !== norm(model)) return null;
  const num = re => { const m = html.match(re); return m ? Number(m[1]) || null : null; };
  const sale = num(/id="lastPrice"[^>]*value="(\d+)"/);
  if (!sale) return null;
  const name = ((html.match(/data-goods-nm="([^"]*)"/) || [])[1] || '').replace(/&amp;/g, '&').replace(/&quot;/g, '"').replace(/&#39;/g, "'").replace(/\s+/g, ' ').trim();
  return { price_org: num(/id="originalPrice"[^>]*value="(\d+)"/) || sale, price_sale: sale, cp_dc: num(/data-cpamt="(\d+)"/) || 0,
    sale_stat: (html.match(/data-sale-stat="(\d+)"/) || [])[1] || null, name: name || null };
}
export async function fillSupport(models, log = console.log) {
  const rows = []; let i = 0, found = 0, miss = 0, err = 0;
  async function worker() {
    while (i < models.length) {
      const model = models[i++];
      try {
        const r = await fetchT(`/sec/support/model/${model.split('/').map(encodeURIComponent).join('/')}/`);
        if (r.status === 404 || r.status === 500) { miss++; await sleep(PAGE_SLEEP); continue; }
        if (!r.ok) throw new Error(`HTTP ${r.status}`);
        const gid = parseSupportGoods(await r.text(), model);
        if (!gid) { miss++; await sleep(PAGE_SLEEP); continue; }
        await sleep(PAGE_SLEEP / 2);
        const d = await fetchT('/sec/xhr/goods/goodsRevampDetail', { method: 'POST', body: new URLSearchParams({ goodsId: gid }),
          headers: { 'x-requested-with': 'XMLHttpRequest', 'content-type': 'application/x-www-form-urlencoded; charset=UTF-8' } });
        if (!d.ok) throw new Error(`상세 HTTP ${d.status}`);
        const p = parseDetail(await d.text(), model);
        if (!p) { miss++; await sleep(PAGE_SLEEP); continue; }
        found++; rows.push({ model, goods_id: gid, ...p, src: 'support' });
      } catch (e) { err++; if (err <= 5) log(`  ! ${model}: ${e.message}`); }
      await sleep(PAGE_SLEEP);
    }
  }
  await Promise.all(Array.from({ length: SUPPORT_CONC }, worker));
  return { rows, found, miss, err };
}

/* ---------- 실행 ---------- */
if (process.argv[1] && /secprice[\\/]collect\.mjs$/.test(process.argv[1])) {
  const started = new Date().toISOString();
  const db = !!(URL_ && KEY);
  if (!db && !DRY) { console.log('SUPABASE_URL · SUPABASE_SERVICE_ROLE_KEY 가 없습니다 (DB 없이 보려면 --dry)'); process.exit(1); }
  let listRows = [], cats = [];
  if (!NO_LIST) {
    console.log('분류 찾는 중…');
    const found = await findCategories();
    console.log(`분류 ${found.length}개 · 목록 받는 중…`);
    ({ rows: listRows, cats } = await scanLists(found));
    console.log(`목록 줄 ${listRows.length}개 · 모델 ${new Set(listRows.map(r => r.model)).size}개`);
  }
  const save = async (rows, cs, meta) => {
    if (DRY || !db) return null;
    let total = null;
    for (let k = 0; k < rows.length || (k === 0 && cs.length); k += 500) {
      const res = await rpc('fn_sec_upsert', { p_rows: rows.slice(k, k + 500), p_cats: k === 0 ? cs : [], p_meta: k + 500 >= rows.length ? meta : { started_at: started, note: 'chunk' } });
      total = total ? { rows: total.rows + res.rows, models: total.models + res.models, new: total.new + res.new, changed: total.changed + res.changed } : res;
      if (!rows.length) break;
    }
    return total;
  };
  const r1 = await save(listRows, cats, { started_at: started, note: `목록 ${cats.length}분류` });
  if (r1) console.log(`저장 (목록): ${JSON.stringify(r1)}`);

  // 보충: 관심 모델 중 오늘 못 본 것 + 목록에 있지만 가격 없는 형제
  let targets = [];
  if (MODELS) targets = MODELS.split(',').map(norm).filter(Boolean).map(m => ({ model: m, url: null }));
  else if (db) targets = (await rpc('fn_sec_watch_targets', {})).map(r => ({ model: norm(r.model), url: r.url_sale, why: r.why }));
  const priced = new Set(listRows.filter(r => r.price_sale).map(r => r.model));
  const urlOf = Object.fromEntries(listRows.filter(r => r.url_sale).map(r => [r.model, r.url_sale]));
  if (!MODELS && db) {   // 목록에서 오늘 본 형제(가격 없음)도 관심 모델이면 보충
    for (const r of listRows) if (!r.price_sale && r.url_sale && !priced.has(r.model)) urlOf[r.model] = urlOf[r.model] || r.url_sale;
  }
  targets = targets.filter(t => !priced.has(t.model));
  const needMap = targets.some(t => !t.url && !urlOf[t.model]);
  const sm = needMap ? await sitemapIndex(console.log) : {};
  const withUrl = targets.map(t => ({ ...t, url: t.url || urlOf[t.model] || sm[t.model] || sm[t.model.split('/')[0]] || null }));
  const go = withUrl.filter(t => t.url).slice(0, PAGES);
  const noUrl = withUrl.filter(t => !t.url).length;
  console.log(`보충 대상 ${targets.length}개 · 주소 있음 ${withUrl.length - noUrl} · 이번에 볼 것 ${go.length} · 주소 없음 ${noUrl}`);
  const fp = go.length ? await fillPages(go) : { rows: [], found: 0, miss: 0, err: 0 };
  console.log(`보충: 가격 찾음 ${fp.found} · 없음 ${fp.miss} · 오류 ${fp.err}`);
  const r2 = await save(fp.rows, [], { started_at: started, n_watch_miss: noUrl + fp.miss, note: `보충 ${go.length}쪽 · 찾음 ${fp.found}` });
  if (r2) console.log(`저장 (보충): ${JSON.stringify(r2)}`);

  // 보충 2 (mvp_334): 아직 오늘 가격이 없는 대상(구독 활성 · 진열 · 시흥몰 상품) → 고객지원 페이지 길
  const done = new Set([...priced, ...fp.rows.map(r => r.model)]);
  let rest = [];
  if (MODELS) rest = targets.map(t => t.model).filter(m => !done.has(m));
  else if (db && !NO_SUPPORT) rest = (await rpc('fn_sec_price_targets', {})).map(r => norm(r.model)).filter(m => MODEL_RE.test(m) && !done.has(m));
  rest = [...new Set(rest)].slice(0, SUPPORT_MAX);
  console.log(`보충 2 (고객지원 길) 대상 ${rest.length}개`);
  const fs2 = rest.length ? await fillSupport(rest) : { rows: [], found: 0, miss: 0, err: 0 };
  console.log(`보충 2: 가격 찾음 ${fs2.found} · 없음 ${fs2.miss} · 오류 ${fs2.err}`);
  const r3 = await save(fs2.rows, [], { started_at: started, n_watch_miss: fs2.miss, note: `보충 2 고객지원 ${rest.length}개 · 찾음 ${fs2.found}` });
  if (r3) console.log(`저장 (보충 2): ${JSON.stringify(r3)}`);

  if (OUT) fs.writeFileSync(OUT, JSON.stringify({ started, cats, list: listRows, pages: fp.rows, support: fs2.rows }, null, 1));
}
