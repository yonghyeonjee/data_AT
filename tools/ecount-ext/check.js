/* global EcCompare, ecReadOrderList, dcReadStore, ecRunCmd, ecLoggedTabs, ecProbe, ecTwoFaRun, ecAfterLogin, ecOtpUrlOk, ecSleep */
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
  const ok = dcValid(), st = $('dcLoginSt');
  st.className = 'lst ' + (ok ? 'ok' : 'no');
  if (ok) {
    const left = DC.exp ? Math.round((DC.exp - Date.now()) / 60000) : null;
    st.textContent = '로그인됨';
    $('dcWho').textContent = (DC.me || '담당자') + ' 프로님' + (left != null ? ' · ' + left + '분 남음' : '') + ' · ' + DC.how;
  } else { st.textContent = '로그인 필요'; $('dcWho').textContent = CRED.dc ? '저장된 계정이 있어 필요할 때 저절로 로그인합니다' : '[계정 · 로그인]에서 로그인하세요'; }
  gate();
}
// 두 시스템 모두 로그인돼야 대조·명령 칸이 열린다
let EC_OK = false;
function gate() { document.body.classList.toggle('locked', !(dcValid() && EC_OK)); }

// ── 저장된 계정 (chrome.storage.sync = 크롬에 로그인한 구글 계정으로 동기화) ──
const CRED = { dc: null, ec: null, otp: '' };
async function credLoad() {
  let how = 'mail';
  try { const r = await chrome.storage.sync.get(['dcCred', 'ecCred', 'ecHow', 'ecOtpUrl']); CRED.dc = r.dcCred || null; CRED.ec = r.ecCred || null; CRED.otp = r.ecOtpUrl || ''; if (r.ecHow === 'sms') how = 'sms'; } catch (e) { /* 동기화 꺼짐 */ }
  if (!CRED.otp) { try { CRED.otp = (await chrome.storage.session.get('ecOtpUrl')).ecOtpUrl || ''; } catch (e) { /* 없음 */ } }
  $(how === 'sms' ? 'ecHowSms' : 'ecHowMail').checked = true; ecHowPaint();
  if (CRED.dc) { $('dcName').value = CRED.dc.id || ''; $('dcSave').checked = true; }
  if (CRED.ec || CRED.otp) $('ecSave').checked = true;
  if (CRED.ec) { $('ecCom').value = CRED.ec.com || ''; $('ecId').value = CRED.ec.id || ''; }
}
async function credSet(k, v) { CRED[k] = v; try { if (v) await chrome.storage.sync.set({ [k + 'Cred']: v }); else await chrome.storage.sync.remove(k + 'Cred'); } catch (e) { /* 동기화 꺼짐 */ } }
(async () => { await credLoad(); try { const r = await chrome.storage.session.get('dc'); if (r.dc) DC = r.dc; } catch (e) { /* 없음 */ } dcShow(); await ecCheck(); if (!dcValid() && CRED.dc) { try { await dcAutoLogin(); } catch (e) { /* 아래 안내 */ } } cmdLoad(); })();
setInterval(() => { dcShow(); ecCheck(); }, 30000);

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
async function dcLoginWith(name, pw, how) {
  const r = await fetch(SB_URL + '/rest/v1/rpc/fn_store_login', {
    method: 'POST', headers: { apikey: SB_KEY, 'Content-Type': 'application/json', 'x-dc-device': await devId() },
    body: JSON.stringify({ p_name: name, p_pass: pw })
  });
  let j = null; try { j = await r.json(); } catch (e) { /* 글자 응답 */ }
  if (!r.ok || !j || !j.token) throw new Error('데이터센터 로그인 실패: ' + ((j && (j.message || j.msg)) || r.status));
  await dcSave({ token: j.token, exp: j.expires_at ? new Date(j.expires_at).getTime() : Date.now() + 3600e3, me: j.me, how });
  try { await chrome.storage.local.set({ dcAutoFail: false }); } catch (e) { /* 없음 */ }
  return j;
}
// 저장된 계정으로 다시 로그인 (한 번만 · 틀리면 저장값을 지우지 않고 알린다 — 5번 틀리면 15분 잠김)
let DC_AUTO_FAIL = 0;
async function dcAutoLogin() {
  if (!CRED.dc || !CRED.dc.pw || DC_AUTO_FAIL >= 1) throw new Error('저장된 계정 없음');
  try { const j = await dcLoginWith(CRED.dc.id, CRED.dc.pw, '저장된 계정으로 자동 로그인'); return j; }
  catch (e) { DC_AUTO_FAIL++; setSt($('dcSt'), String(e.message) + ' — 저장된 비밀번호를 확인하세요(자동 로그인은 멈췄습니다).', 'bad'); throw e; }
}
$('dcLoginGo').onclick = async () => {
  const st = $('dcSt');
  const name = $('dcName').value.trim(), pw = $('dcPw').value;
  if (!name || !pw) { setSt(st, '아이디와 비밀번호를 넣으세요.', 'bad'); return; }
  try {
    const j = await dcLoginWith(name, pw, '확장에서 로그인');
    await credSet('dc', $('dcSave').checked ? { id: name, pw } : null);
    DC_AUTO_FAIL = 0;
    $('dcPw').value = '';
    $('dcLogin').classList.add('hidden');
    setSt(st, j.me + ' 프로님으로 로그인했습니다.' + ($('dcSave').checked ? ' 계정을 구글 계정(크롬 동기화)에 저장했습니다.' : ''), 'good');
    cmdLoad();
  } catch (e) { $('dcPw').value = ''; setSt(st, String(e.message || e), 'bad'); }
};
$('dcSave').onchange = async () => { if (!$('dcSave').checked && CRED.dc) { await credSet('dc', null); setSt($('dcSt'), '저장된 데이터센터 계정을 지웠습니다.', 'good'); dcShow(); } };

// ── 이카운트 로그인 확인 — 로그인 화면·추가 인증 화면이 떠 있는 탭은 로그인된 탭으로 세지 않는다 (eclogin.js) ──
async function ecTabs() { return ecLoggedTabs(); }
async function ecCheck() {
  let tabs = []; try { tabs = await ecTabs(); } catch (e) { /* 권한 */ }
  EC_OK = tabs.length > 0;
  const st = $('ecLoginSt'); st.className = 'lst ' + (EC_OK ? 'ok' : 'no');
  st.textContent = EC_OK ? '로그인됨' : '로그인 필요';
  $('ecLoginWho').textContent = EC_OK ? '로그인된 이카운트 탭 ' + tabs.length + '개 · ' + (tabs[0].title || '') : (CRED.ec ? '저장된 계정이 있습니다. [계정 · 로그인]에서 로그인하세요' : '크롬에서 이카운트에 로그인하거나 [계정 · 로그인]에서 로그인하세요');
  gate();
  return tabs;
}
$('ecCheck').onclick = ecCheck;
$('ecLoginShow').onclick = () => $('ecLogin').classList.toggle('hidden');
$('ecSave').onchange = async () => {
  if ($('ecSave').checked) return;
  const had = CRED.ec || CRED.otp;
  await credSet('ec', null);
  try { await chrome.storage.sync.remove('ecOtpUrl'); } catch (e) { /* 동기화 꺼짐 */ }
  if (had) setSt($('ecSt'), '구글 계정에 저장된 이카운트 계정·인증번호 주소를 지웠습니다.', 'good');
};

// 추가 인증 방식 (메일 | SMS) — 고른 값은 바로 기억한다 · Gmail 인증번호 주소는 [저장]을 켰을 때만 구글 계정에
function ecHowNow() { return $('ecHowSms').checked ? 'sms' : 'mail'; }
function ecHowPaint() {
  const mail = ecHowNow() === 'mail';
  $('ecOtpRow').classList.toggle('hidden', !mail); $('ecOtpHelp').classList.toggle('hidden', !mail);
  $('ecOtpSt').textContent = CRED.otp ? '주소 저장됨 — 바꿀 때만 넣으세요' : '';
}
document.querySelectorAll('input[name=ecHow]').forEach(r => r.onchange = async () => { ecHowPaint(); try { await chrome.storage.sync.set({ ecHow: ecHowNow() }); } catch (e) { /* 동기화 꺼짐 */ } });
async function ecOtpResolve(st) { // 새로 넣은 주소가 있으면 검사해 기억 · 돌려주는 값: 주소 | '' (없음) | null (잘못 넣음)
  const typed = $('ecOtpUrl').value.trim();
  if (typed) {
    if (!ecOtpUrlOk(typed)) { setSt(st, 'Gmail 인증번호 주소가 맞지 않습니다 — https://script.google.com/macros/s/…/exec?key=… 모양이어야 합니다.', 'bad'); return null; }
    CRED.otp = typed; $('ecOtpUrl').value = '';
    try { if ($('ecSave').checked) await chrome.storage.sync.set({ ecOtpUrl: typed }); else await chrome.storage.session.set({ ecOtpUrl: typed }); } catch (e) { /* 저장 못 해도 이번엔 쓴다 */ }
    ecHowPaint();
  }
  return CRED.otp || '';
}
function ecFillLogin(c) { // 이카운트 로그인 화면 안에서 돈다 — 화면이 값을 알아채도록 원래 setter 로 넣는다
  const setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set;
  const set = (id, v) => { const el = document.getElementById(id); if (!el) return false; el.focus(); setter.call(el, v); el.dispatchEvent(new Event('input', { bubbles: true })); el.dispatchEvent(new Event('change', { bubbles: true })); el.blur(); return true; };
  if (!set('com_code', c.com) || !set('id', c.id) || !set('passwd', c.pw)) return 'noform';
  const b = document.getElementById('save'); if (!b) return 'nobutton';
  b.click(); return 'clicked';
}
let EC_BUSY = false;
$('ecLoginGo').onclick = async () => {
  const st = $('ecSt');
  if (EC_BUSY) return;
  EC_BUSY = true; $('ecLoginGo').disabled = true;
  const say = (m, k) => setSt(st, m, k || '');
  const front = async id => { try { const t = await chrome.tabs.update(id, { active: true }); await chrome.windows.update(t.windowId, { focused: true }); } catch (e) { /* 닫힘 */ } };
  try {
    const tabs = await ecCheck();
    if (tabs.length) { await chrome.tabs.update(tabs[0].id, { active: true }); say('이미 로그인된 이카운트 탭이 있어 그 탭을 씁니다.', 'good'); return; }
    const url = await ecOtpResolve(st); if (url === null) return;
    const cfg = { how: ecHowNow(), url };
    // 로그인 화면이나 추가 인증 화면이 이미 떠 있는 탭이 있으면 그 탭에서 이어 간다
    let authTab = null, loginTab = null;
    for (const t of await chrome.tabs.query({ url: EC_ORIGIN })) {
      const s = await ecProbe(t.id);
      if (s.twofa) { if (!authTab) authTab = t; } else if (s.login && !loginTab) loginTab = t;
    }
    let res, tabId;
    if (authTab) {
      tabId = authTab.id;
      say('추가 인증 화면이 떠 있는 이카운트 탭에서 이어 갑니다…');
      res = await ecTwoFaRun(tabId, cfg, say, Date.now());
    } else {
      const c = { com: $('ecCom').value.trim(), id: $('ecId').value.trim(), pw: $('ecPw').value || (CRED.ec && CRED.ec.pw) || '' };
      if (!c.com || !c.id || !c.pw) { say('이카운트 회사코드·아이디·비밀번호를 넣으세요.', 'bad'); return; }
      await credSet('ec', $('ecSave').checked ? c : null);
      $('ecPw').value = '';
      let tab = loginTab;
      if (!tab) {
        tab = await chrome.tabs.create({ url: 'https://login.ecount.com/Login/', active: true });
        await new Promise(res2 => { const f = (id, info) => { if (id === tab.id && info.status === 'complete') { chrome.tabs.onUpdated.removeListener(f); res2(); } }; chrome.tabs.onUpdated.addListener(f); setTimeout(res2, 15000); });
        await ecSleep(700);
      }
      tabId = tab.id;
      let r; try { [r] = await chrome.scripting.executeScript({ target: { tabId }, func: ecFillLogin, args: [c] }); }
      catch (e) { say('이카운트 로그인 화면에 넣지 못했습니다: ' + e.message, 'bad'); return; }
      if (!(r && r.result === 'clicked')) { await front(tabId); say('이카운트 로그인 칸을 못 찾았습니다 — 그 탭에서 직접 로그인하세요.', 'bad'); return; }
      say('이카운트 로그인을 눌렀습니다 — 화면을 확인하는 중…');
      res = await ecAfterLogin(tabId, cfg, say);
    }
    say(res.msg, res.kind);
    if (res.show) await front(tabId);
  } catch (e) { say('이카운트 로그인 중 오류: ' + (e.message || e), 'bad'); }
  finally { EC_BUSY = false; $('ecLoginGo').disabled = false; ecCheck(); }
};

async function dcRpc(fn, args, again) {
  if (!dcValid() && CRED.dc) { try { await dcAutoLogin(); } catch (e) { /* 아래 */ } }
  if (!dcValid()) { await dcClear('데이터센터 로그인이 없거나 끝났습니다. 위 데이터센터 칸에서 다시 로그인하세요.'); throw new Error('데이터센터 로그인 필요'); }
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
    if (/RELOGIN|담당자 코드|잠겼/.test(msg)) {
      if (!again && CRED.dc && !/잠겼/.test(msg)) { DC = null; try { await dcAutoLogin(); return dcRpc(fn, args, true); } catch (e) { /* 아래 */ } }
      const m = msg.replace('[RELOGIN] ', '') + ' — 위 데이터센터 칸에서 다시 로그인하세요.'; await dcClear(m); throw new Error(m);
    }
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
  const tabs = await ecTabs();
  if (!tabs.length) throw new Error('로그인된 이카운트 탭이 없습니다. 위 이카운트 칸에서 로그인을 확인하세요.');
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
  const btn = $('ecRead'), st = $('readSt');
  const from = $('from').value, to = $('to').value;
  if (!from || !to || from > to) { setSt(st, '기간을 확인하세요.', 'bad'); return; }
  if (!dcValid() && !CRED.dc) { setSt(st, '먼저 데이터센터에 로그인하세요.', 'bad'); return; }
  btn.disabled = true; $('ecProg').textContent = '';
  try {
    setSt(st, '데이터센터 주문서 대기열을 받는 중…');
    const qj = await dcRpc('fn_store_ec_queue', { p_from: from, p_to: to });
    const dcRows = qj.rows || [];
    showLast(qj.last_run);
    setSt(st, '로그인된 이카운트 탭에서 목록을 읽는 중… (쪽을 넘기는 동안 이카운트 탭을 건드리지 마세요)');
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
      setSt(sv, '데이터센터에 저장했습니다 · 체크 #' + r.run + ' · ' + r.saved + '줄 · ' + r.by + " · 진행상태 '완료'로 맞은 전표는 판매 완료로 반영(재고 차감)", 'good');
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

// ── 명령 중계 (mvp_377 · ec.slip_cmd) ─────────────────────
// 데이터센터가 쌓은 확인·삭제·수정 명령을 로그인된 이카운트 탭에서 처리하고, 단계·결과를 데이터센터에 남긴다.
const KIND_NM = { check: '확인', remove: '삭제', edit: '수정', scan: '판매 확인' };
const ST_NM = { pending: '대기', running: '처리 중', done: '끝남', failed: '실패', canceled: '취소' };
let CMDS = [], CMD_BUSY = false;
const hm = t => { const d = new Date(t); return isNaN(d) ? '' : (d.getMonth() + 1) + '/' + d.getDate() + ' ' + String(d.getHours()).padStart(2, '0') + ':' + String(d.getMinutes()).padStart(2, '0'); };
async function cmdLoad() {
  if (!dcValid() && !CRED.dc) return;
  try {
    const j = await dcRpc('fn_store_ec_cmd_list', { p_open: !$('cmdAll').checked, p_limit: 50 });
    CMDS = j.rows || [];
    cmdRender();
  } catch (e) { setSt($('cmdSt'), '명령 목록을 못 받았습니다: ' + (e.message || e), 'bad'); }
}
// 데이터센터가 반영한 것 — 진행상태 '완료'(판매로 넘어감)면 그때 재고를 뺀다
function cmdApplied(c) {
  const ap = c.result && c.result.applied; if (!ap) return '';
  if (c.kind === 'scan') return ' → 판매 완료 새로 ' + (ap.sold_new || 0) + ' · 진행중 ' + (ap.open || 0) + (ap.missing ? ' · 목록에 없음 ' + ap.missing : '') + (ap.ref_diff ? ' · 주문No. 다름 ' + ap.ref_diff : '');
  return ap.sold ? (ap.new ? ' → 판매 완료 확인 · 재고 차감' : ' → 판매 완료(이미 반영)') : (ap.state ? ' → 이카운트 ' + ap.state : '');
}
function cmdRender() {
  const n = CMDS.filter(c => c.status === 'pending').length;
  $('cmdRun').textContent = CMD_BUSY ? '처리 중…' : '지금 처리' + (n ? ' (' + n + ')' : '');
  $('cmdRun').disabled = CMD_BUSY || !n;
  $('cmdBody').innerHTML = CMDS.length ? CMDS.map(c => {
    const q = c.queue || {};
    const steps = (c.log || []).filter(l => !['add', 'claim'].includes(l.step)).map(l => (l.ok === false ? '실패 ' : '') + l.step).join(' → ');
    return '<tr><td>' + c.id + '</td><td>' + esc(KIND_NM[c.kind] || c.kind) + '</td><td>' + esc(c.slip) + '</td>' +
      '<td>' + (c.queue_id ? '#' + c.queue_id + ' · ' + esc(q.channel || '') + ' · ' + esc(q.order_no || '') + ' · ' + EcCompare.fmt(q.amount || 0) + '원 · ' + esc(q.status || '') : c.kind === 'scan' ? '<span class="muted">그날 보낸 주문서 전부</span>' : '<span class="muted">없음</span>') + '</td>' +
      '<td>' + esc(c.reason || '') + '</td><td><span class="cmd-st ' + c.status + '">' + esc(ST_NM[c.status] || c.status) + '</span></td>' +
      '<td>' + esc(c.by || '') + ' · ' + hm(c.at) + '</td>' +
      '<td>' + esc(c.message || '') + esc(cmdApplied(c)) + (steps ? '<div class="cmdlog">' + esc(steps) + '</div>' : '') + '</td>' +
      '<td>' + (c.status === 'pending' ? '<button data-cancel="' + c.id + '">취소</button>' : '') + '</td></tr>';
  }).join('') : '<tr><td colspan="9" class="muted">' + ($('cmdAll').checked ? '명령이 없습니다.' : '대기 중인 명령이 없습니다.') + '</td></tr>';
  $('cmdBody').querySelectorAll('[data-cancel]').forEach(b => b.onclick = async () => {
    try { await dcRpc('fn_store_ec_cmd_cancel', { p_id: Number(b.dataset.cancel), p_reason: '확장에서 취소' }); setSt($('cmdSt'), '명령 #' + b.dataset.cancel + ' 를 취소했습니다.', 'good'); cmdLoad(); }
    catch (e) { setSt($('cmdSt'), String(e.message || e), 'bad'); }
  });
}
$('cmdRefresh').onclick = cmdLoad;
$('cmdAll').onchange = cmdLoad;
$('cmdAdd').onclick = async () => {
  const st = $('cmdSt'), kind = $('cmdKind').value, t = $('cmdTarget').value.trim(), reason = $('cmdReason').value.trim();
  const data = { kind, reason };
  if (kind === 'scan') { // 판매 확인은 날짜 하나 — 그날 보낸 주문서 전부
    const d = t.replace(/[^0-9]/g, '').slice(0, 8);
    if (!/^20\d{6}$/.test(d)) { setSt(st, '판매 확인은 날짜(2026-12-08)를 넣으세요.', 'bad'); return; }
    data.slip = d + '-0'; if (!reason) data.reason = '판매 완료 확인';
  }
  else if (/^#?\d+$/.test(t)) data.queue_id = Number(t.replace('#', ''));
  else if (/^\d{8}-\d+$/.test(t)) data.slip = t;
  else { setSt(st, '전표 번호(20261216-27) 또는 주문서 번호(#42)를 넣으세요.', 'bad'); return; }
  const cust = $('cmdCust').value.trim(); if (cust) data.payload = { expect: { cust } };
  try {
    const j = await dcRpc('fn_store_ec_cmd_add', { p_data: data });
    setSt(st, '명령 #' + j.cmd.id + ' (' + KIND_NM[kind] + ' · ' + j.cmd.slip + ') 를 넣었습니다. 1분 안에 저절로 처리합니다(바로 하려면 [지금 처리]).', 'good');
    $('cmdTarget').value = ''; $('cmdReason').value = ''; $('cmdCust').value = '';
    cmdLoad();
  } catch (e) { setSt(st, String(e.message || e), 'bad'); }
};
// [지금 처리] = 배경이 1분마다 도는 것과 같은 처리를 바로 한 번 (명령은 데이터센터가 정한 것 그대로)
$('cmdRun').onclick = async () => {
  if (CMD_BUSY) return;
  CMD_BUSY = true; cmdRender(); $('cmdProg').textContent = '처리 중… (이카운트 주문서조회 탭을 건드리지 마세요)';
  try {
    const r = await chrome.runtime.sendMessage({ t: 'relayNow' });
    if (r && r.busy) setSt($('cmdSt'), '이미 처리 중입니다 — 잠시 뒤 새로 고침 하세요.', 'bad');
    else if (r && r.last && r.lastAt && Date.now() - r.lastAt < 60000) setSt($('cmdSt'), r.last.map(x => '#' + x.id + ' ' + (x.ok ? '완료 · ' : '실패 · ') + x.message + (x.after ? ' · 데이터센터 주문서 → ' + (x.after === 'void' ? '취소(재고 되돌림)' : '다시 보낼 차례') : '')).join('\n'), r.kind === 'bad' ? 'bad' : 'good');
    else if (r) setSt($('cmdSt'), r.msg || '끝', r.kind === 'bad' ? 'bad' : 'good');
  } catch (e) { setSt($('cmdSt'), String(e.message || e), 'bad'); }
  finally { CMD_BUSY = false; $('cmdProg').textContent = ''; cmdLoad(); }
};
// 자동 처리 켜고 끄기 · 배경 상태 보이기
async function relayShow() {
  const r = await chrome.storage.local.get(['relay', 'relayAuto']);
  $('relayAuto').checked = r.relayAuto !== false;
  const x = r.relay; if (!x) { setSt($('relaySt'), $('relayAuto').checked ? '자동 처리 켜짐 — 1분 안에 첫 확인을 합니다.' : '자동 처리 꺼짐 — [지금 처리]로만 처리합니다.'); return; }
  const when = hm(x.at);
  setSt($('relaySt'), (r.relayAuto === false ? '자동 처리 꺼짐 · ' : '자동 처리 켜짐 · ') + '마지막 확인 ' + when + ' · ' + (x.msg || ''), x.kind === 'bad' ? 'bad' : (x.kind === 'ok' ? 'good' : ''));
}
$('relayAuto').onchange = async () => { await chrome.storage.local.set({ relayAuto: $('relayAuto').checked }); relayShow(); };
chrome.storage.onChanged.addListener((ch, area) => { if (area === 'local' && (ch.relay || ch.relayAuto)) { relayShow(); if (ch.relay && !CMD_BUSY && dcValid()) cmdLoad(); } });
relayShow();
setInterval(() => { if (!CMD_BUSY && dcValid()) cmdLoad(); }, 60000);

// ── 탭 (명령 처리 | 주문서 대조) — 마지막에 본 탭을 기억 ──
function paneShow(k) {
  document.querySelectorAll('.tabs [data-pane]').forEach(b => b.setAttribute('aria-selected', b.dataset.pane === k ? 'true' : 'false'));
  ['relay', 'check'].forEach(x => $('pane-' + x).classList.toggle('hidden', x !== k));
  try { localStorage.setItem('pane', k); } catch (e) { /* 저장 못 해도 됨 */ }
}
document.querySelectorAll('.tabs [data-pane]').forEach(b => b.onclick = () => paneShow(b.dataset.pane));
try { if (localStorage.getItem('pane') === 'check') paneShow('check'); } catch (e) { /* 기본 탭 */ }
