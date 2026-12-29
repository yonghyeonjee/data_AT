#!/usr/bin/env node
/**
 * 샵링커 주문 상세조회 API → Supabase core.orders
 * ───────────────────────────────────────────────────────────────
 * GAS 프로젝트 shoplinker_api_input 의 수집 로직을 GitHub Actions 로 옮긴 것.
 * 구글시트에 쓰지 않고 Supabase RPC(fn_sl_upsert)로 바로 넣는다.
 *
 * 왜 Actions 인가 (조사 결과, 2026-09-03)
 *   · apiweb.shoplinker.co.kr 의 HTTPS 는 DH 파라미터가 취약(1024bit 이하)해서
 *     Deno(rustls) 와 OpenSSL 3.x 는 핸드셰이크 자체를 거부한다.
 *     → Supabase Edge Function / Postgres http 에서는 HTTPS 로 못 붙는다.
 *     Node 는 SECLEVEL 을 낮출 수 있어 HTTPS 를 유지한 채 붙을 수 있다. (아래 TLS_CIPHERS)
 *   · 샵링커 서버는 iteminfo_url 로 *.supabase.co 를 읽지 못한다("could not open XML input").
 *     script.google.com / raw.githubusercontent.com 은 읽는다.
 *     → 조건 XML 은 계속 GAS 웹앱(/exec)이 응답한다. 그 GAS 에는 로직이 없다(에코 전용).
 *
 * 고정 IP 중계 (2026-12-29)
 *   · 샵링커가 2027-01-04 부터 등록된 IP 에서 온 API 요청만 받는다.
 *     GitHub Actions 의 IP 는 돌 때마다 바뀌어 등록할 수 없다.
 *     → SL_RELAY_URL 이 있으면 샵링커를 직접 부르지 않고 우리 호스팅의 sl_relay.php 를 부른다
 *       (가비아 워드프레스호스팅 · Outbound IP 고정). 그 파일이 샵링커를 대신 부른다.
 *     SL_RELAY_URL 이 없으면 예전처럼 직접 부른다.
 *
 * 실행
 *   node collect.mjs                       최근분 (기본)
 *   node collect.mjs --from 20260902 --to 20260930
 *   node collect.mjs --back 202512         2025-12 부터 과거로 빈 달이 이어질 때까지
 *   node collect.mjs --dry                 적재하지 않고 건수만
 *   node collect.mjs --fields              응답 필드 이름 훑기 (배송비 필드 확인용)
 */
import https from "node:https";
import http from "node:http";
import zlib from "node:zlib";

// ── 환경 ────────────────────────────────────────────────────────
const env = (k, d) => {
  const v = process.env[k];
  if (v === undefined || v === "") {
    if (d !== undefined) return d;
    throw new Error(`환경변수 ${k} 가 없습니다. 저장소 Secrets 를 확인하세요.`);
  }
  return v;
};
const CUSTOMER_ID = env("SL_CUSTOMER_ID");
const REQ_URL     = env("SL_REQ_URL");            // 조건 XML 을 응답하는 주소 (GAS /exec)
const SB_URL      = env("SUPABASE_URL");
const SB_KEY      = env("SUPABASE_SERVICE_ROLE_KEY");

const BASE = "https://apiweb.shoplinker.co.kr/ShoplinkerApi/v7/order/detailOrderlist.php";

// 고정 IP 중계 — SL_RELAY_URL = https://<호스팅>/sl_relay.php?k=<키>
// 키(k)는 주소에서 떼어 헤더·본문으로 보낸다 (서버 접속 기록에 주소만 남고 키는 안 남는다).
const RELAY = (() => {
  const raw = (process.env.SL_RELAY_URL || "").trim();
  if (!raw) return null;
  let u;
  try { u = new URL(raw); } catch { throw new Error("SL_RELAY_URL 이 주소 모양이 아닙니다."); }
  const key = u.searchParams.get("k") || "";
  if (!key) throw new Error("SL_RELAY_URL 에 k=키 가 없습니다.");
  if (!/^[\x21-\x7e]+$/.test(key)) throw new Error("SL_RELAY_URL 의 k 값에 빈칸·한글 등 쓸 수 없는 글자가 있습니다 — 값을 다시 붙여 넣으세요.");
  u.search = "";
  return { url: u.toString(), host: u.host, key };
})();
// 중계가 죽었을 때 직접 호출로 대신할지. 1 이면 대신하지 않고 실패한다.
const RELAY_STRICT = process.env.SL_RELAY_STRICT === "1";
// 가비아 호스팅 방화벽은 User-Agent 에 collector 같은 봇 낱말이 있으면 errdoc 403 으로 넘겨 버린다 (2026-12-29 확인)
const RELAY_UA = "Mozilla/5.0 (compatible; samsungat-sync/1.0)";
let VIA_RELAY = 0, VIA_DIRECT = 0;   // 이번 실행에서 샵링커를 부른 길 (끝에 한 줄로 찍는다)
let RELAY_FAILS = 0;          // 연속 실패 횟수 — 2번이면 이번 실행은 중계를 건너뛴다
let RELAY_WARNED = false;
// OpenSSL 3 의 기본 보안수준은 상대의 약한 DH 를 거부한다. 낮은 쪽으로 한 단계씩 물러난다.
// 낮추는 대상은 이 서버 한 곳뿐이고, 통신 자체는 그대로 TLS 로 암호화된다.
// 성공한 단계는 로그에 찍히므로, 샵링커가 TLS 를 고치면 자연히 위쪽으로 돌아간다.
const TLS_LADDER = [null, "DEFAULT@SECLEVEL=1", "DEFAULT@SECLEVEL=0"];
let TLS_PICKED = null;   // 한 번 성공하면 그 단계로 고정

const PAGE_SIZE = 500;
const MAX_PAGE  = 200;
const SLEEP_MS  = Number(process.env.SL_SLEEP_MS ?? 500);
const CHUNK     = 300;
const RETRY     = 3;
const RETRY_WAIT = [4_000, 12_000];   // 샵링커는 우리 조건 XML 을 30초쯤 기다렸다 포기한다 — 바로 다시 부르면 또 걸린다
/* 샵링커가 iteminfo_url(GAS /exec)을 못 읽었을 때 <ResultMessage> 로 돌려주는 일시 오류.
   정상 XML 안에 담겨 오므로 예전 재시도 그물(HTTP·TLS·비XML)에 안 걸려 그대로 실패로 기록됐다
   — 09-04·09-17·09-23 의 '오류'가 전부 이것이다 (2026-09-23). */
const TRANSIENT = /could not open XML input|failed to load external entity|Document is empty|Start tag expected|timeout|다시 시도/i;

// ── 조회 작업 정의 (GAS SL_JOBS 와 동일) ──────────────────────────
// 상태별 "이벤트 날짜"로 조회해야 최근 N일 사이에 변한 건이 잡힌다.
const DAILY_JOBS = [
  { name: "발주확인",      flag: "002", dateType: "002", days: 3 },
  { name: "송장등록",      flag: "015", dateType: "003", days: 3 },
  { name: "송장전송완료",   flag: "003", dateType: "004", days: 3 },
  { name: "신규수집분",     flag: "002", dateType: "001", days: 3 },
  { name: "취소/교환/반품", flag: "999", dateType: "001", days: 90 },   // 2026-09-21: 30→90일. 취소완료(013)·반품완료(008)는 주문 뒤 몇 주 지나 찍힌다
];
// 2026-09-21 --flags 탐색 결과 (샵링커 API 의 한계 — 바꿀 수 없는 것):
//  · 받는 코드는 002·003·015·999 뿐. 001·004~014·016~020 은 "가능한 범위코드 : 002,003,015,999" 로 거부. '신규주문' 코드는 없다.
//  · 002 는 발주확인 '대상'(발주일 빈 주문)도 돌려준다. 주말 주문은 샵링커가 월요일 아침에 몰에서 가져오므로 그 전엔 어느 코드로도 안 보인다.
//  · 999 는 취소완료(013)·반품완료(008)만 준다 — 60일치 5,500건 중 22건. 배송전취소·주문취소요청·반품요청 같은 중간 상태는 API 에 없다.
//    옛 원장 시트(샵링커 웹 내려받기)엔 월 100~260건의 취소가 있었다 → 취소·환불을 제대로 보려면 샵링커 웹 주문목록(취소/반품 상태) 내려받기를 올려야 한다.
const ALL_FLAGS = ["002", "015", "003", "999"];

const FLAG_LABEL = {
  "002": "발주확인", "015": "송장등록", "003": "송장전송완료",
  "013": "취소완료", "005": "교환완료", "008": "반품완료",
};
const REFUND_FLAGS = { "013": 1, "008": 1 };   // 교환완료는 환불이 아니다
const DELIVERY = { delv0094: "CJ대한통운", delv0049: "삼성물류배송" };

// ── 배송비 ──────────────────────────────────────────────────────
// 샵링커는 상품 줄마다 같은 배송비를 붙여 준다. "운송장 1개 = 배송비 1건" 으로 합치는 일은
// DB(core.f_sl_fee) 가 송장번호 기준으로 처리하므로, 여기서는 줄에 실린 값을 그대로 넘긴다.
// 응답 필드 이름이 확실하지 않아 후보를 순서대로 본다. `node collect.mjs --fields` 로 실제 이름을 확인할 수 있다.
// 2026-09-11 실측 확인 : 배송비 = delivery_fee, 구분 = delivery_fee_type (신용 / 유료 …)
// 나머지는 샵링커가 필드명을 바꿨을 때를 대비한 예비 후보다.
const FEE_KEYS = [
  "delivery_fee",
  "delivery_price", "delivery_amt", "delivery_cost", "delivery_charge",
  "deliv_price", "dlv_price", "dlv_cost", "ship_price", "shipping_fee", "shipping_price",
  "order_delivery_price", "mall_delivery_price", "delivery_money",
];
const MONEYISH = /(price|fee|cost|amt|amount|money|charge)/i;
function feeOf(o) {
  for (const k of FEE_KEYS) if (o[k] !== undefined && S(o[k]) !== "") return num(o[k]);
  return null;
}

// ── 유틸 ────────────────────────────────────────────────────────
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const pad = (n) => String(n).padStart(2, "0");
const S = (v) => (v === undefined || v === null ? "" : String(v).trim());
function ymd(d) { return `${d.getUTCFullYear()}${pad(d.getUTCMonth() + 1)}${pad(d.getUTCDate())}`; }
function kstNow() { return new Date(Date.now() + 9 * 3600_000); }
function kstShift(days) { const d = kstNow(); d.setUTCDate(d.getUTCDate() + days); return d; }
function monthRange(ym) {                       // '202512' → ['20251201','20251231']
  const y = +ym.slice(0, 4), m = +ym.slice(4, 6);
  const last = new Date(Date.UTC(y, m, 0)).getUTCDate();
  return [`${y}${pad(m)}01`, `${y}${pad(m)}${pad(last)}`];
}
function prevMonth(ym) {
  let y = +ym.slice(0, 4), m = +ym.slice(4, 6) - 1;
  if (m === 0) { m = 12; y -= 1; }
  return `${y}${pad(m)}`;
}
function num(v) {
  const s = S(v).replace(/[^\d.\-]/g, "");
  if (s === "" || s === "-") return null;
  const n = Number(s);
  return Number.isNaN(n) ? null : n;
}
function toISO(v) {
  const s = S(v).replace(/\D/g, "");
  if (s.length < 8) return null;
  const y = +s.slice(0, 4), mo = +s.slice(4, 6), d = +s.slice(6, 8);
  if (y < 2000 || y > 2100 || mo < 1 || mo > 12 || d < 1 || d > 31) return null;
  const hh = s.length >= 10 ? +s.slice(8, 10) : 0;
  const mi = s.length >= 12 ? +s.slice(10, 12) : 0;
  const ss = s.length >= 14 ? +s.slice(12, 14) : 0;
  return `${y}-${pad(mo)}-${pad(d)}T${pad(hh)}:${pad(mi)}:${pad(ss)}+09:00`;
}

// ── HTTP ────────────────────────────────────────────────────────
/** EUC-KR 응답을 그대로 받아 문자열로 돌려준다 */
function getRaw(urlStr, { ciphers } = {}) {
  return new Promise((resolve, reject) => {
    const u = new URL(urlStr);
    const mod = u.protocol === "http:" ? http : https;
    const req = mod.request(u, {
      method: "GET",
      timeout: 60_000,
      headers: { "User-Agent": "samsungat-collector/1.0", "Accept-Encoding": "gzip, deflate" },
      ...(u.protocol === "https:" && ciphers ? { ciphers, minVersion: "TLSv1" } : {}),
    }, (res) => {
      if ([301, 302, 303, 307, 308].includes(res.statusCode) && res.headers.location) {
        res.resume();
        return resolve(getRaw(new URL(res.headers.location, u).toString(), { ciphers }));
      }
      const chunks = [];
      let stream = res;
      const enc = S(res.headers["content-encoding"]).toLowerCase();
      if (enc === "gzip") stream = res.pipe(zlib.createGunzip());
      else if (enc === "deflate") stream = res.pipe(zlib.createInflate());
      stream.on("data", (c) => chunks.push(c));
      stream.on("end", () => {
        const buf = Buffer.concat(chunks);
        resolve({ status: res.statusCode, buf, text: new TextDecoder("euc-kr").decode(buf) });
      });
      stream.on("error", reject);
    });
    req.on("timeout", () => req.destroy(new Error("timeout")));
    req.on("error", reject);
    req.end();
  });
}

async function postJSON(urlStr, body, headers) {
  const res = await fetch(urlStr, {
    method: "POST",
    headers: { "Content-Type": "application/json", ...headers },
    body: JSON.stringify(body),
  });
  const txt = await res.text();
  if (!res.ok) throw new Error(`HTTP ${res.status} ${txt.slice(0, 400)}`);
  return txt ? JSON.parse(txt) : null;
}
const rpc = (fn, args) =>
  postJSON(`${SB_URL}/rest/v1/rpc/${fn}`, args ?? {}, { apikey: SB_KEY, Authorization: `Bearer ${SB_KEY}` });

// ── XML (평평한 구조라 태그 추출로 충분하다) ──────────────────────
const ENT = { "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": '"', "&apos;": "'" };
function unesc(s) {
  return s.replace(/<!\[CDATA\[([\s\S]*?)\]\]>/g, "$1")
          .replace(/&(amp|lt|gt|quot|apos);/g, (m) => ENT[m])
          .replace(/&#(\d+);/g, (_, d) => String.fromCharCode(+d));
}
function fields(block) {
  const o = {};
  const re = /<([A-Za-z0-9_]+)>([\s\S]*?)<\/\1>/g;
  let m;
  while ((m = re.exec(block))) o[m[1]] = unesc(m[2]).trim();
  return o;
}
function parseResponse(text) {
  const err = text.match(/<ResultMessage>([\s\S]*?)<\/ResultMessage>/);
  if (err && !/<order>/i.test(text)) {
    const f = fields(err[1]);
    return { error: f.message || "알 수 없는 오류", orders: [], totalPage: 0, totalCount: 0 };
  }
  const head = text.match(/<header>([\s\S]*?)<\/header>/);
  const h = head ? fields(head[1]) : {};
  const orders = [];
  const re = /<order>([\s\S]*?)<\/order>/g;
  let m;
  while ((m = re.exec(text))) orders.push(fields(m[1]));
  return {
    error: null, orders,
    totalPage: Number(h.total_page) || (orders.length ? 1 : 0),
    totalCount: Number(h.total_count) || orders.length,
  };
}

// ── 한 페이지 조회 ───────────────────────────────────────────────
function reqUrl(params) {
  const q = new URLSearchParams({ customer_id: CUSTOMER_ID, ...params });
  return `${REQ_URL}${REQ_URL.includes("?") ? "&" : "?"}${q.toString()}`;
}
/** 약한 DH 때문에 핸드셰이크가 깨지면 보안수준을 한 단계 낮춰 다시 시도한다 */
async function getWithTls(target) {
  const start = TLS_PICKED === null ? 0 : TLS_LADDER.indexOf(TLS_PICKED);
  let lastErr;
  for (let i = Math.max(0, start); i < TLS_LADDER.length; i++) {
    try {
      const r = await getRaw(target, { ciphers: TLS_LADDER[i] });
      if (TLS_PICKED !== TLS_LADDER[i]) {
        TLS_PICKED = TLS_LADDER[i];
        console.log(`  TLS: ${TLS_LADDER[i] ?? "기본값"} 으로 연결`);
      }
      return r;
    } catch (e) {
      lastErr = e;
      const m = String(e.message || e);
      if (!/handshake|dh key|SSL|EPROTO|ssl3|alert/i.test(m)) throw e;
    }
  }
  throw new Error(`TLS 연결 실패 — ${lastErr?.message ?? "원인 불명"}`);
}

/** 중계 파일을 한 번 부른다. mode = fetch | ip | ping */
async function relayCall(mode, form = {}) {
  const body = new URLSearchParams({ mode, k: RELAY.key, ...form }).toString();
  let res;
  try {
    res = await fetch(RELAY.url, {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded", "X-SL-Key": RELAY.key, "User-Agent": RELAY_UA },
      body,
      redirect: "error",
      signal: AbortSignal.timeout(90_000),
    });
  } catch (e) {
    // 원인(e.cause)을 같이 찍는다 — 주소·키는 넣지 않는다
    const why = [e.cause?.code, e.cause?.message || e.message].filter(Boolean).join(" · ").replace(/https?:\/\/\S+/g, "(주소)");
    const hint = /redirect/i.test(why) ? " (호스팅 방화벽이 요청을 막아 다른 주소로 넘긴 것 — User-Agent·본문을 확인)" : "";
    throw new Error(`중계 연결 실패 (${RELAY.host}) — ${String(why || e.name).slice(0, 160)}${hint}`);
  }
  const buf = Buffer.from(await res.arrayBuffer());
  return { status: res.status, buf, passed: res.headers.get("x-sl-relay") === "1" };
}

/** 샵링커 주문 상세조회 한 번. 중계가 있으면 중계로, 없으면 직접. */
async function callShoplinker(itemUrl) {
  if (RELAY && RELAY_FAILS < 2) {
    try {
      const r = await relayCall("fetch", { u: Buffer.from(itemUrl, "utf8").toString("base64url") });
      if (r.status === 403 && !r.passed) {
        const e = new Error("중계 키가 맞지 않습니다 — Secrets 의 SL_RELAY_URL k 값과 올린 sl_relay.php 의 KEY 를 맞추세요.");
        e.fatal = true;
        throw e;
      }
      if (!r.passed) throw new Error(`중계 응답 이상 HTTP ${r.status}: ${r.buf.toString("utf8").slice(0, 100)}`);
      RELAY_FAILS = 0;
      VIA_RELAY++;
      return { status: r.status, buf: r.buf, text: new TextDecoder("euc-kr").decode(r.buf) };
    } catch (e) {
      if (e.fatal || RELAY_STRICT) throw e;
      RELAY_FAILS++;
      if (!RELAY_WARNED) {
        RELAY_WARNED = true;
        console.log(`  ⚠ 중계 실패 — 직접 호출로 대신합니다 (2027-01-04 부터는 직접 호출이 차단됩니다): ${e.message}`);
      }
    }
  }
  VIA_DIRECT++;
  return getWithTls(`${BASE}?iteminfo_url=${encodeURIComponent(itemUrl)}`);
}

async function fetchPage(params) {
  const itemUrl = reqUrl(params);
  let lastErr;
  for (let i = 0; i < RETRY; i++) {
    try {
      const r = await callShoplinker(itemUrl);
      if (r.status !== 200) throw new Error(`HTTP ${r.status}`);
      if (!r.text.includes("<Shoplinker") && !r.text.includes("<ResultMessage"))
        throw new Error(`XML 아님: ${r.text.slice(0, 160)}`);
      const res = parseResponse(r.text);
      if (res.error && TRANSIENT.test(res.error)) throw new Error(res.error);   // 일시 오류도 재시도 대상으로
      return res;
    } catch (e) {
      lastErr = e;
      if (e.fatal) throw e;
      if (i < RETRY - 1) {
        console.log(`    ↻ ${e.message.slice(0, 60)} — ${RETRY_WAIT[i] / 1000}초 뒤 다시 (${i + 2}/${RETRY})`);
        await sleep(RETRY_WAIT[i] ?? 12_000);
      }
    }
  }
  throw lastErr;
}

// ── 매핑 ────────────────────────────────────────────────────────
let CH_MAP = [];
function channelOf(mall, acct) {
  return CH_MAP.find((c) => c.mall === mall && c.acct === acct)
      ?? CH_MAP.find((c) => c.mall === mall && c.acct === "*")
      ?? null;
}
function mapRow(o, job) {
  const mall = S(o.mall_name), acct = S(o.seller_admin_id);
  const ch = channelOf(mall, acct);
  const flag = S(o.order_flag);
  const gross = num(o.order_price) ?? 0;
  const isRefund = !!REFUND_FLAGS[flag];
  const deliv = S(o.delivery);
  return {
    source_ref: S(o.pk_order_id),
    order_no: S(o.mall_order_id),
    order_at: toISO(o.custom_order_date) ?? toISO(o.order_reg_date),
    confirmed_at: toISO(o.order_confirm_date),
    shipped_at: toISO(o.delivery_trans_date),
    cancelled_at: isRefund ? toISO(o.order_reg_date) : null,
    // 샵링커 등록(수집) 시각 — 직원 주문서·집계는 주문일이 아니라 이 날짜 기준이다 (mvp_388)
    collected_at: toISO(o.order_reg_date),
    channel_name: ch?.name ?? (mall || "기타"),
    channel_type: ch?.type ?? "오픈마켓",
    channel_account: acct,
    status: FLAG_LABEL[flag] ?? flag,
    product_code: S(o.shoplinker_product_id),
    model_code: (S(o.partner_product_id) || S(o.sku_code)).toUpperCase() || null,
    product_name: S(o.product_name),
    option_text: S(o.sku),
    qty: num(o.quantity) ?? 1,
    unit_price: num(o.sale_price),
    gross_amount: gross,
    shipping_fee: feeOf(o),
    refund_amount: isRefund ? gross : 0,
    payment_method: S(o.channel_type),
    customer_name: S(o.order_name),
    customer_phone: S(o.order_cel) || S(o.order_tel),
    email: S(o.order_email),
    address: S(o.receive_addr),
    notes: S(o.exchange_order_yn) === "Y" ? "교환주문" : null,
    raw: {
      job, mall_id: S(o.mall_id), ship_no: S(o.ship_no),
      delivery: DELIVERY[deliv] ?? deliv, invoice: S(o.invoice),
      item_gubun: S(o.item_gubun), order_input_type: S(o.order_input_type),
      fee_type: S(o.delivery_fee_type),
      exchange_org_id: S(o.exchange_org_id), receive: S(o.receive),
      // 배송비 필드를 못 찾았을 때, 어떤 금액 필드가 오는지 한 번은 남겨 둔다
      ...(feeOf(o) === null ? { fee_dbg: Object.fromEntries(
            Object.keys(o).filter((k) => MONEYISH.test(k) && !["order_price","sale_price"].includes(k))
                          .slice(0, 10).map((k) => [k, S(o[k]).slice(0, 20)])) } : {}),
    },
  };
}

// ── 작업 실행 ───────────────────────────────────────────────────
const DRY = process.argv.includes("--dry");

async function runJob(job, st, ed) {
  let page = 1, totalPage = 1, fetched = 0, ins = 0, upd = 0, nokey = 0;
  let batch = [];
  const flush = async () => {
    if (!batch.length) return;
    if (DRY) { batch = []; return; }
    const r = await rpc("fn_sl_upsert", { p_job: job.name, p_rows: batch });
    ins += r.inserted; upd += r.updated; nokey += r.nokey;
    batch = [];
  };

  while (page <= totalPage && page <= MAX_PAGE) {
    const res = await fetchPage({
      st_date: st, ed_date: ed, date_type: job.dateType, order_flag: job.flag,
      page_no: String(page), total_standard_count: String(PAGE_SIZE),
    });
    if (res.error) {
      // "발주확인 주문이 없습니다" 류는 정상적인 0건 응답이다
      if (/없습니다|없음/.test(res.error)) break;
      throw new Error(res.error);
    }
    if (res.totalPage > 0) totalPage = res.totalPage;
    for (const o of res.orders) {
      fetched++;
      const row = mapRow(o, job.name);
      if (row.source_ref) batch.push(row);
      if (batch.length >= CHUNK) await flush();
    }
    if (!res.orders.length) break;
    page++;
    if (page <= totalPage) await sleep(SLEEP_MS);
  }
  await flush();
  return { pages: page - 1, fetched, ins, upd, nokey };
}

async function runRange(label, st, ed, jobs) {
  let tot = { fetched: 0, ins: 0, upd: 0, nokey: 0 };
  const failed = [];
  /* pass 1 = 정규 순서, pass 2 = 1차에 실패한 것만 다시. 1차 실패는 아직 ERROR 로 기록하지 않는다 */
  const once = async (job, pass) => {
    const jst = job.days ? ymd(kstShift(-job.days)) : st;
    const jed = ed;
    let r;
    try {
      r = await runJob(job, jst, jed);
    } catch (e) {
      console.log(`  ✕ ${job.name} ${jst}~${jed} — ${e.message}${pass > 1 ? "  (재시도도 실패)" : ""}`);
      if (pass === 1) { failed.push(job); return; }
      if (!DRY) await rpc("fn_sl_log", {
        p_status: "ERROR", p_job: job.name, p_period: `${jst}~${jed}`,
        p_pages: 0, p_fetched: 0, p_ins: 0, p_upd: 0,
        p_note: `재시도 뒤에도 실패 — ${String(e.message)}`.slice(0, 400), p_mark_ymd: null,
      });
      return;
    }
    tot.fetched += r.fetched; tot.ins += r.ins; tot.upd += r.upd; tot.nokey += r.nokey;
    console.log(`  · ${job.name.padEnd(12)} ${jst}~${jed}  ${String(r.pages).padStart(2)}p  수신 ${String(r.fetched).padStart(5)}  신규 ${String(r.ins).padStart(5)}  갱신 ${String(r.upd).padStart(5)}${pass > 1 ? "  (재시도 성공)" : ""}`);
    if (!DRY) await rpc("fn_sl_log", {
      p_status: "OK", p_job: job.name, p_period: `${jst}~${jed}`,
      p_pages: r.pages, p_fetched: r.fetched, p_ins: r.ins, p_upd: r.upd,
      p_note: [pass > 1 ? "1차 실패 뒤 재시도 성공" : "", r.nokey ? `고객키없음 ${r.nokey}` : ""].filter(Boolean).join(" · "),
      p_mark_ymd: null,
    });
  };

  for (const job of jobs) await once(job, 1);
  /* 1차 실패는 대개 샵링커가 GAS 를 못 읽은 일시 오류라 조금 쉬었다 다시 부르면 들어온다 */
  if (failed.length) {
    console.log(`  ↻ 1차 실패 ${failed.length}건 (${failed.map((j) => j.name).join(", ")}) — 20초 뒤 다시`);
    await sleep(20_000);
    for (const job of failed) await once(job, 2);
  }
  console.log(`${label} → 수신 ${tot.fetched} · 신규 ${tot.ins} · 갱신 ${tot.upd}`);
  return tot;
}

// ── 상태 코드 탐색 (--flags · 적재 안 함) ───────────────────────
// 9월 주문의 취소·반품이 한 건도 안 잡혀(2026-09-21) 샵링커가 어떤 order_flag 를 돌려주는지 직접 본다.
// 코드 후보마다 최근 N일(주문일 기준) 1페이지를 받아 건수 · 응답 안 order_flag 분포 · 상태처럼 보이는 필드를 찍는다.
async function flagsProbe() {
  const days = Number(arg("days") ?? 21);
  const st = ymd(kstShift(-days)), ed = ymd(kstNow());
  const cands = (arg("codes") ?? "002,003,015,999").split(",");   // 2026-09-21 탐색 결과: 샵링커가 받는 코드는 이 넷뿐 (001·004~014·016~020 은 거부)
  const dtypes = (arg("dtypes") ?? "001").split(",");
  console.log(`상태 코드 탐색 — ${st}~${ed} · 코드 ${cands.length}개 × 날짜기준 ${dtypes.join("/")} · 페이지당 100건`);
  const STATUSISH = /status|flag|cancel|claim|return|refund|exchange|state|gubun|type/i;
  for (const code of cands) for (const dt of dtypes) {
    let res;
    try {
      res = await fetchPage({ st_date: st, ed_date: ed, date_type: dt, order_flag: code, page_no: "1", total_standard_count: "100" });
    } catch (e) { console.log(`  ${code}/dt${dt}  ✕ ${e.message}`); await sleep(SLEEP_MS); continue; }
    if (res.error) { console.log(`  ${code}/dt${dt}  (${res.error})`); await sleep(SLEEP_MS); continue; }
    const hist = {};
    for (const o of res.orders) { const f = S(o.order_flag) || "(빈값)"; hist[f] = (hist[f] ?? 0) + 1; }
    console.log(`  ${code}/dt${dt}  총 ${res.totalCount ?? "?"}건 · 받은 ${res.orders.length}건 · order_flag 분포 ${JSON.stringify(hist)}`);
    const o = res.orders[0];
    if (o) {
      const keys = Object.keys(o).filter((k) => STATUSISH.test(k));
      console.log(`        상태성 필드: ${keys.map((k) => `${k}=${S(o[k]).slice(0, 24)}`).join(" | ")}`);
      console.log(`        예시: ${S(o.mall_name)} ${S(o.mall_order_id)} 주문 ${S(o.custom_order_date) || S(o.order_reg_date)} · 발주 ${S(o.order_confirm_date)} · 송장 ${S(o.delivery_trans_date)} · 금액 ${S(o.order_price)}`);
    }
    await sleep(SLEEP_MS);
  }
  console.log("\n탐색 끝 — 적재하지 않았습니다.");
}

// ── 진입점 ──────────────────────────────────────────────────────
function arg(name) {
  const i = process.argv.indexOf(`--${name}`);
  return i >= 0 ? process.argv[i + 1] : null;
}

/** 스케줄 걸기 전에 한 번 돌려보는 점검. 개인정보가 안 나오도록 결과 0건 기간만 쓴다. */
async function selftest() {
  console.log("⓪ 고정 IP 중계");
  if (!RELAY) {
    console.log("   · SL_RELAY_URL 없음 — 샵링커를 직접 부릅니다 (2027-01-04 부터 차단됩니다)");
  } else {
    const ip = await relayCall("ip");
    const ipTxt = ip.buf.toString("utf8").trim().slice(0, 120);
    if (ip.status === 403) { console.log("   ✕ 중계 키가 맞지 않습니다 (SL_RELAY_URL 의 k 값 ↔ 올린 파일의 KEY)"); process.exit(1); }
    if (ip.status !== 200) { console.log(`   ✕ 중계가 응답하지 않습니다 (${RELAY.host}) — HTTP ${ip.status} ${ipTxt}`); process.exit(1); }
    console.log(`   ✓ 중계 ${RELAY.host} · 샵링커로 나가는 IP ${ipTxt}  ← 샵링커에 등록할 값`);
    const pg = await relayCall("ping");
    console.log(`   ${pg.status === 200 ? "✓" : "✕"} 중계 → 샵링커 연결: ${pg.buf.toString("utf8").trim().slice(0, 160)}`);
    if (pg.status !== 200) process.exit(1);
  }

  console.log("① 조건 XML 주소 확인:", REQ_URL.replace(/\/[^/]{20,}\//, "/…/"));
  const own = await getRaw(reqUrl({ st_date: "19000101", ed_date: "19000102", date_type: "001", order_flag: "002" }));
  console.log(own.text.includes("<customer_id>")
    ? "   ✓ 조건 XML 이 정상 응답합니다"
    : `   ✕ 조건 XML 이 이상합니다:\n${own.text.slice(0, 300)}`);

  console.log("② 샵링커가 그 주소를 읽을 수 있는지 (결과 0건 기간)");
  const res = await fetchPage({ st_date: "19000101", ed_date: "19000102", date_type: "001", order_flag: "002", page_no: "1", total_standard_count: "1" });
  if (res.error && /could not open/i.test(res.error)) {
    console.log(`   ✕ 샵링커가 조건 XML 주소를 못 읽습니다 — ${res.error}`);
    console.log("     SL_REQ_URL 을 샵링커가 접근 가능한 곳으로 바꿔야 합니다.");
    process.exit(1);
  }
  console.log(`   ✓ 읽었습니다 (응답: ${res.error ?? `주문 ${res.totalCount}건`})`);

  console.log("③ Supabase 연결");
  const ctx = await rpc("fn_sl_context", {});
  console.log(`   ✓ 채널 매핑 ${ctx.channel_map?.length ?? 0}건 · 원장 마지막 주문일 ${ctx.last_order_at ?? "(없음)"}`);

  console.log("\n점검 통과. 이제 정기 수집을 켜도 됩니다.");
}

/** 응답에 어떤 필드가 오는지 이름만 훑는다 (배송비 필드 이름 확인용).
 *  값은 금액처럼 보이는 것만 짧게 찍고, 이름·연락처·주소는 찍지 않는다. */
async function fieldscan() {
  const SAFE = /(price|fee|cost|amt|amount|money|charge|qty|quantity|flag|type|date|no$|_no$|id$)/i;
  const seen = new Map();
  const ed = ymd(kstNow()), st = ymd(kstShift(-3));
  for (const job of [{ flag: "003", dateType: "004" }, { flag: "015", dateType: "003" }]) {
    const res = await fetchPage({ st_date: st, ed_date: ed, date_type: job.dateType, order_flag: job.flag,
                                  page_no: "1", total_standard_count: "20" });
    if (res.error) { console.log(`  (${job.flag}) ${res.error}`); continue; }
    for (const o of res.orders) for (const k of Object.keys(o)) {
      if (!seen.has(k)) seen.set(k, []);
      const v = S(o[k]);
      const arr = seen.get(k);
      if (SAFE.test(k) && v && arr.length < 3 && !arr.includes(v)) arr.push(v.slice(0, 24));
    }
  }
  console.log(`\n샵링커 응답 필드 ${seen.size}개 (최근 3일, 최대 40건 기준)\n`);
  for (const [k, v] of [...seen.entries()].sort())
    console.log(`  ${k.padEnd(28)} ${v.length ? v.join(" | ") : ""}`);
  const hit = FEE_KEYS.filter((k) => seen.has(k));
  console.log(hit.length
    ? `\n✓ 배송비로 읽는 필드: ${hit.join(", ")}`
    : `\n✕ 후보(${FEE_KEYS.join(", ")}) 중 응답에 있는 것이 없습니다.\n  위 목록에서 배송비로 보이는 이름을 알려 주시면 FEE_KEYS 에 넣겠습니다.`);
}

async function main() {
  const started = Date.now();
  if (process.argv.includes("--selftest")) return selftest();
  if (process.argv.includes("--fields")) return fieldscan();
  const ctx = await rpc("fn_sl_context", {});
  CH_MAP = ctx.channel_map ?? [];
  console.log(`채널 매핑 ${CH_MAP.length}건 · 원장 마지막 주문일 ${ctx.last_order_at ?? "(없음)"}`);
  if (DRY) console.log("*** DRY RUN — 적재하지 않습니다 ***");

  const back = arg("back");
  if (process.argv.includes("--flags")) { await flagsProbe(); return; }
  const from = arg("from"), to = arg("to");
  const today = ymd(kstNow());
  let grand = { fetched: 0, ins: 0, upd: 0 };

  if (back) {
    // 과거로 한 달씩 내려가며, 빈 달이 연속 EMPTY_STOP 번 나오면 멈춘다
    const EMPTY_STOP = Number(process.env.SL_EMPTY_STOP ?? 2);
    const FLOOR = arg("floor") ?? "201801";
    const jobs = ALL_FLAGS.map((f) => ({ name: `백필 ${FLAG_LABEL[f] ?? f}`, flag: f, dateType: "001", days: 0 }));
    let ym = back, empty = 0;
    while (ym >= FLOOR) {
      const [st, ed] = monthRange(ym);
      console.log(`\n── ${ym} (${st}~${ed}) ──`);
      const t = await runRange(ym, st, ed, jobs);
      grand.fetched += t.fetched; grand.ins += t.ins; grand.upd += t.upd;
      empty = t.fetched === 0 ? empty + 1 : 0;
      if (empty >= EMPTY_STOP) { console.log(`\n빈 달 ${empty}회 연속 → 여기서 멈춥니다 (${ym})`); break; }
      ym = prevMonth(ym);
    }
    if (!DRY) await rpc("fn_sl_log", {
      p_status: "BACKFILL", p_job: "전체", p_period: `${ym}~${back}`,
      p_pages: 0, p_fetched: grand.fetched, p_ins: grand.ins, p_upd: grand.upd,
      p_note: `${((Date.now() - started) / 1000).toFixed(0)}초`, p_mark_ymd: null,
    });
  } else if (from) {
    const jobs = ALL_FLAGS.map((f) => ({ name: `수집 ${FLAG_LABEL[f] ?? f}`, flag: f, dateType: "001", days: 0 }));
    console.log(`\n── ${from} ~ ${to ?? today} ──`);
    grand = await runRange("기간지정", from, to ?? today, jobs);
    if (!DRY) await rpc("fn_sl_log", {
      p_status: "DONE", p_job: "전체", p_period: `${from}~${to ?? today}`,
      p_pages: 0, p_fetched: grand.fetched, p_ins: grand.ins, p_upd: grand.upd,
      p_note: `${((Date.now() - started) / 1000).toFixed(0)}초`, p_mark_ymd: today,
    });
  } else {
    console.log(`\n── 정기 수집 (~${today}) ──`);
    grand = await runRange("정기", today, today, DAILY_JOBS);
    if (!DRY) await rpc("fn_sl_log", {
      p_status: "DONE", p_job: "전체", p_period: `~${today}`,
      p_pages: 0, p_fetched: grand.fetched, p_ins: grand.ins, p_upd: grand.upd,
      p_note: `${((Date.now() - started) / 1000).toFixed(0)}초`, p_mark_ymd: today,
    });
  }

  console.log(`\n합계 — 수신 ${grand.fetched} · 신규 ${grand.ins} · 갱신 ${grand.upd} · ${((Date.now() - started) / 1000).toFixed(0)}초`);
  console.log(`호출 경로 — ${RELAY ? `고정 IP 중계(${RELAY.host}) ${VIA_RELAY}회` : "중계 설정 없음"} · 직접 ${VIA_DIRECT}회${VIA_DIRECT && RELAY ? "  ⚠ 직접 호출은 2027-01-04 부터 차단됩니다" : ""}`);

  // 주문이 들어오면 대시보드 캐시가 비워진다 → 여기서 미리 다시 만들어 두면
  // 사람이 대시보드를 열 때 1초가 아니라 몇 ms 만에 뜬다.
  if (!DRY && (grand.ins > 0 || grand.upd > 0)) {
    try {
      const t = Date.now();
      const r = await rpc("fn_dash_refresh", { p_months: 6 });
      console.log(`대시보드 캐시 예열 — ${((Date.now() - t) / 1000).toFixed(1)}초`, r ?? "");
    } catch (e) { console.log("대시보드 캐시 예열 실패(무시):", e.message); }
  }
}

main().catch((e) => { console.error("실패:", e.message); process.exit(1); });
