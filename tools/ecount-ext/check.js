/* global EcCompare, ecReadOrderList, dcReadStore */
'use strict';
const SB_URL = 'https://wdahskrcpjooqhwwxjiu.supabase.co';
const SB_KEY = 'sb_publishable_O74WxjCsacx4G7Dtemgvlw_M9_6VtlW'; // 공개 키 (관리자 화면에도 있는 값)
const DC_ORIGIN = 'https://db.samsungat.co.kr/*';
const EC_ORIGIN = 'https://*.ecount.com/*';

const $ = id => document.getElementById(id);
const esc = s => String(s == null ? '' : s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const ymd = d => d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0') + '-' + String(d.getDate()).padStart(2, '0');
function setSt(el, msg, kind) { el.classList.remove('hidden', 'bad', 'good'); if (kind) el.classList.add(kind); el.textContent = msg; }

// ── 기간 ──────────────────────────────────────────────
function setSpan(v) {
  const t = new Date(); let f = new Date(t);
  if (v === 'month') f = new Date(t.getFullYear(), t.getMonth(), 1);
  else f.setDate(t.getDate() - (Number(v) - 1));
  $('from').value = ymd(f); $('to').value = ymd(t);
}
document.querySelectorAll('[data-span]').forEach(b => b.onclick = () => setSpan(b.dataset.span));
setSpan(7);

// ── 데이터센터 연결 = store 로그인 세션 (x-dc-session) ─────
let DC = null; // {token, exp(ms)} 또는 {code} · me · how
async function devId() { // 이 확장의 기기 이름 — store 로그인이 같은 기기의 옛 세션만 끊도록
  const r = await chrome.storage.local.get('dev');
  if (r.dev) return r.dev;
  const v = 'ext-' + crypto.randomUUID().slice(0, 12);
  await chrome.storage.local.set({ dev: v });
  return v;
}
async function dcSave(s) { DC = s; try { await chrome.storage.session.set({ dc: s }); } catch (e) { /* 이 창에선 됨 */ } dcShow(); }
async function dcClear(why) { DC = null; try { await chrome.storage.session.remove('dc'); } catch (e) { /* 없음 */ } dcShow(); if (why) setSt($('dcSt'), why, 'bad'); }
function dcValid() { return !!DC && ((DC.token && (!DC.exp || DC.exp > Date.now() + 30000)) || (!DC.token && !!DC.code)); }
function dcShow() {
  if (dcValid()) {
    const left = DC.exp ? Math.round((DC.exp - Date.now()) / 60000) : null;
    $('dcWho').textContent = '연결됨 · ' + (DC.me || '담당자') + (left != null ? ' · ' + left + '분 남음' : '') + ' (' + DC.how + ')';
  } else $('dcWho').textContent = '아직 연결 안 됨';
}
(async () => { try { const r = await chrome.storage.session.get('dc'); if (r.dc) DC = r.dc; } catch (e) { /* 없음 */ } dcShow(); })();
setInterval(dcShow, 30000);

$('dcBorrow').onclick = async () => {
  const st = $('dcSt');
  const tabs = await chrome.tabs.query({ url: DC_ORIGIN });
  if (!tabs.length) { setSt(st, 'store 화면(db.samsungat.co.kr/store) 탭이 없습니다. store 에 로그인한 뒤 다시 누르거나 [여기서 로그인]을 쓰세요.', 'bad'); return; }
  let best = null;
  for (const t of tabs) {
    try {
      const [r] = await chrome.scripting.executeScript({ target: { tabId: t.id }, func: dcReadStore });
      const x = r && r.result;
      if (x && x.token && (!best || !best.token || (x.exp || 0) > (best.exp || 0))) best = x;
      else if (x && x.code && !best) best = x;
    } catch (e) { /* 그 탭은 못 읽음 */ }
  }
  if (!best) { setSt(st, 'store 에 로그인된 기록이 없습니다. store 에서 아이디·비밀번호로 로그인한 뒤 다시 누르세요.', 'bad'); return; }
  if (best.token && best.exp && best.exp < Date.now() + 30000) { setSt(st, 'store 로그인이 끝났습니다. store 에서 다시 로그인한 뒤 누르세요.', 'bad'); return; }
  await dcSave(best.token ? { token: best.token, exp: best.exp || 0, me: best.me, how: 'store 화면 로그인' }
                          : { code: best.code, me: '', how: 'store 화면 코드 로그인' });
  try { const j = await dcRpc('fn_store_ec_queue', { p_from: $('to').value, p_to: $('to').value }); DC.me = j.me; await dcSave(DC); showLast(j.last_run); setSt(st, (j.me || '') + ' 프로님으로 연결했습니다.', 'good'); }
  catch (e) { if (DC && !DC.token) await dcClear(); setSt(st, String(e.message || e), 'bad'); }
};
$('dcLoginShow').onclick = () => $('dcLogin').classList.toggle('hidden');
$('dcOut').onclick = () => dcClear();
$('dcLoginGo').onclick = async () => {
  const st = $('dcSt');
  const name = $('dcName').value.trim(), pw = $('dcPw').value;
  if (!name || !pw) { setSt(st, '아이디와 비밀번호를 넣으세요.', 'bad'); return; }
  try {
    const r = await fetch(SB_URL + '/rest/v1/rpc/fn_store_login', {
      method: 'POST', headers: { apikey: SB_KEY, 'Content-Type': 'application/json', 'x-dc-device': await devId() },
      body: JSON.stringify({ p_name: name, p_pass: pw })
    });
    const j = await r.json();
    $('dcPw').value = '';
    if (!r.ok || !j.token) { setSt(st, '로그인 실패: ' + ((j && (j.message || j.msg)) || r.status), 'bad'); return; }
    await dcSave({ token: j.token, exp: j.expires_at ? new Date(j.expires_at).getTime() : Date.now() + 3600e3, me: j.me, how: '확장에서 로그인' });
    $('dcLogin').classList.add('hidden');
    setSt(st, j.me + ' 프로님으로 로그인했습니다.', 'good');
  } catch (e) { setSt(st, '로그인 중 오류: ' + e.message, 'bad'); }
};

async function dcRpc(fn, args) {
  if (!dcValid()) { await dcClear('데이터센터 연결이 없거나 끝났습니다. 2번에서 다시 연결하세요.'); throw new Error('연결 없음'); }
  const h = { apikey: SB_KEY, 'Content-Type': 'application/json', 'x-dc-device': await devId() };
  if (DC.token) h['x-dc-session'] = DC.token;
  const r = await fetch(SB_URL + '/rest/v1/rpc/' + fn, {
    method: 'POST', headers: h,
    body: JSON.stringify(Object.assign({ p_code: DC.token ? null : DC.code }, args || {}))
  });
  const txt = await r.text();
  let j = null; try { j = JSON.parse(txt); } catch (e) { /* 글자 응답 */ }
  if (!r.ok) {
    const msg = (j && (j.message || j.msg)) || txt || ('HTTP ' + r.status);
    if (/RELOGIN|담당자 코드|잠겼/.test(msg)) { const m = msg.replace('[RELOGIN] ', '') + ' — 2번에서 다시 연결하세요.'; await dcClear(m); throw new Error(m); }
    throw new Error(msg);
  }
  return j;
}
function showLast(r) {
  const t = r && r.at ? new Date(r.at) : null;
  const ts = t && !isNaN(t) ? ymd(t) + ' ' + String(t.getHours()).padStart(2, '0') + ':' + String(t.getMinutes()).padStart(2, '0') : '';
  $('lastRun').textContent = r ? '마지막 체크: ' + ts + ' · ' + (r.by || '') + ' · ' + (r.from || '') + ' ~ ' + (r.to || '') : '';
}
// 결과를 데이터센터에 남긴다 (직접 입력 줄은 개수만)
async function dcSaveResult(res, ec, from, to) {
  const items = res.items.filter(i => i.state !== 'manual').map(i => {
    const e = i.ec || {}, q = i.dc || {};
    return { queue_id: q.id || null, slip_key: e.key || i.dcKey || null, order_no: i.orderNo || null,
      io_date: e.date || String(q.io_date || '').slice(0, 10) || null, state: i.state, why: (i.why || []).join(' / '),
      ec_amount: e.amount, ec_qty: e.qty, ec_state: e.state || null };
  });
  return dcRpc('fn_store_ec_check_save', { p_data: {
    from, to, ec_rows: ec.rows.length, pages: ec.pages, span: res.span, counts: res.counts,
    warn: (res.readWarn || []).concat(res.warn || []), client: 'ecount-ext ' + chrome.runtime.getManifest().version, items } });
}

// ── 이카운트 읽기 ─────────────────────────────────────
chrome.runtime.onMessage.addListener(m => {
  if (m && m.t === 'ecprog') $('ecProg').textContent = m.pages + '쪽 읽음 · ' + m.rows + '줄';
});

async function ecRead() {
  const tabs = await chrome.tabs.query({ url: EC_ORIGIN });
  if (!tabs.length) throw new Error('이카운트 탭이 없습니다. 이카운트에 로그인하고 주문서조회를 연 뒤 다시 누르세요.');
  tabs.sort((a, b) => (b.active - a.active) || (b.lastAccessed || 0) - (a.lastAccessed || 0));
  for (const t of tabs) {
    let res;
    try { res = await chrome.scripting.executeScript({ target: { tabId: t.id, allFrames: true }, func: ecReadOrderList, args: [{ maxPages: 80 }] }); }
    catch (e) { continue; }
    const hit = (res || []).map(x => x.result).find(x => x && x.found);
    if (hit) return hit;
  }
  throw new Error('열린 이카운트 탭에서 주문서조회 목록을 못 찾았습니다.\n재고 I › 영업관리 › 주문서 › 주문서조회 를 열고 [검색]까지 누른 뒤 다시 누르세요.');
}

let LAST = null, FILTER = null;
$('ecRead').onclick = async () => {
  const btn = $('ecRead'), st = $('ecSt');
  const from = $('from').value, to = $('to').value;
  if (!from || !to || from > to) { setSt(st, '기간을 확인하세요.', 'bad'); return; }
  if (!dcValid()) { setSt(st, '먼저 2번에서 데이터센터에 연결하세요.', 'bad'); return; }
  btn.disabled = true; $('ecProg').textContent = '';
  try {
    setSt(st, '데이터센터 주문서 대기열을 받는 중…');
    const qj = await dcRpc('fn_store_ec_queue', { p_from: from, p_to: to });
    const dcRows = qj.rows || [];
    showLast(qj.last_run);
    setSt(st, '이카운트 목록을 읽는 중… (쪽을 넘기는 동안 이카운트 탭을 건드리지 마세요)');
    const ec = await ecRead();
    const need = ['일자-No.', '주문No.', '주문금액'];
    const miss = need.filter(h => ec.headers.indexOf(h) < 0);
    if (miss.length) throw new Error('이카운트 목록에 ' + miss.join(', ') + ' 칸이 없습니다. 주문서조회 화면의 칸 설정을 확인하세요.');
    const ecRows = ec.rows.map(EcCompare.ecRow);
    const res = EcCompare.compare(ecRows, dcRows, { from, to });
    res.readWarn = ec.warn || [];
    res.pages = ec.pages; res.ecRead = ecRows.length;
    LAST = res;
    setSt(st, '이카운트 ' + ec.pages + '쪽 · ' + ecRows.length + '줄, 데이터센터 대기열 ' + dcRows.length + '건을 읽었습니다.', 'good');
    render();
    const sv = $('saveSt');
    try {
      const r = await dcSaveResult(res, ec, from, to);
      setSt(sv, '데이터센터에 저장했습니다 · 체크 #' + r.run + ' · ' + r.saved + '줄 · ' + r.by, 'good');
      showLast({ at: new Date().toISOString(), by: r.by, from, to });
    } catch (e2) { setSt(sv, '대조는 끝났지만 데이터센터 저장 실패: ' + (e2.message || e2), 'bad'); }
  } catch (e) {
    const msg = String(e.message || e);
    setSt(st, msg, 'bad');
  } finally { btn.disabled = false; }
};

// ── 결과 ──────────────────────────────────────────────
function render() {
  const res = LAST; if (!res) return;
  $('resCard').classList.remove('hidden');
  const sp = res.span ? res.span.min + ' ~ ' + res.span.max : '없음';
  $('resSum').textContent = '기간 ' + $('from').value + ' ~ ' + $('to').value + ' · 이카운트 목록 날짜 ' + sp +
    ' · 기간 안 이카운트 ' + res.ecTotal + '줄 · 데이터센터 ' + res.dcTotal + '건';
  const w = (res.readWarn || []).concat(res.warn || []);
  $('resWarn').innerHTML = w.map(x => '<div class="warn">' + esc(x) + '</div>').join('');
  $('chips').innerHTML = '<button class="chip' + (FILTER == null ? ' on' : '') + '" data-f="">문제만</button>' +
    EcCompare.ORDER.map(s => '<button class="chip s-' + s + (FILTER === s ? ' on' : '') + '" data-f="' + s + '">' + esc(EcCompare.LABEL[s]) + '<b>' + res.counts[s] + '</b></button>').join('');
  $('chips').querySelectorAll('.chip').forEach(b => b.onclick = () => { FILTER = b.dataset.f || null; render(); });
  const rows = res.items.filter(i => FILTER ? i.state === FILTER : (i.state !== 'ok' && i.state !== 'manual'));
  const f = EcCompare.fmt;
  $('resBody').innerHTML = rows.length ? rows.map(i => {
    const e = i.ec || {}, q = i.dc || {};
    return '<tr><td><span class="tag t-' + i.state + '">' + esc(i.label) + '</span></td>' +
      '<td>' + esc(e.key || '') + '</td><td>' + esc(i.dcKey || '') + '</td><td>' + esc(i.orderNo || '') + '</td>' +
      '<td>' + esc(q.status || '') + '</td>' +
      '<td class="n">' + (q.amount != null ? f(q.amount) : '-') + ' / ' + (e.amount != null ? f(e.amount) : '-') + '</td>' +
      '<td class="n">' + (q.qty != null ? q.qty : '-') + ' / ' + (e.qty != null ? e.qty : '-') + '</td>' +
      '<td>' + esc([e.state, e.kind].filter(Boolean).join(' · ')) + '</td>' +
      '<td>' + esc((i.why || []).join(' / ')) + '</td></tr>';
  }).join('') : '<tr><td colspan="9" class="muted">' + (FILTER ? '해당 줄이 없습니다.' : '문제 없음 — 데이터센터가 보낸 주문서가 이카운트에 모두 맞게 있습니다.') + '</td></tr>';
}
$('csv').onclick = () => {
  if (!LAST) return;
  const blob = new Blob([EcCompare.toCsv(LAST)], { type: 'text/csv;charset=utf-8' });
  const a = document.createElement('a');
  a.href = URL.createObjectURL(blob);
  a.download = '이카운트주문서대조_' + $('from').value + '_' + $('to').value + '.csv';
  a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 5000);
};
