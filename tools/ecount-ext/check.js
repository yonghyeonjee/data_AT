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
  // 크롬 동기화 저장이 안 되는 PC 에서는 이 PC 에만 저장해 둔 것을 읽는다 (credSet 의 예비 자리)
  try { const l = await chrome.storage.local.get(['dcCred', 'ecCred', 'ecOtpUrl']); if (!CRED.dc && l.dcCred) CRED.dc = l.dcCred; if (!CRED.ec && l.ecCred) CRED.ec = l.ecCred; if (!CRED.otp && l.ecOtpUrl) CRED.otp = l.ecOtpUrl; } catch (e) { /* 없음 */ }
  $(how === 'sms' ? 'ecHowSms' : 'ecHowMail').checked = true; ecHowPaint();
  if (CRED.dc) { $('dcName').value = CRED.dc.id || ''; $('dcSave').checked = true; }
  if (CRED.ec || CRED.otp) $('ecSave').checked = true;
  if (CRED.ec) { $('ecCom').value = CRED.ec.com || ''; $('ecId').value = CRED.ec.id || ''; }
  credPaint();
}
// 무엇이 저장돼 있는지 칸 위에 적는다 — 비밀번호·주소는 값 대신 "저장됨" 만
function credPaint() {
  const e = CRED.ec, d = CRED.dc;
  const es = [e ? '회사코드 ' + e.com + ' · 아이디 ' + e.id + ' · 비밀번호 저장됨' : '', CRED.otp ? '인증 메일 주소 저장됨' : ''].filter(Boolean);
  $('ecSaved').textContent = es.length ? '저장돼 있는 값: ' + es.join(' · ') : '저장된 계정이 없습니다. 칸을 채우고 [저장]을 누르면 로그인하지 않아도 저장됩니다.';
  $('ecSaved').classList.toggle('on', es.length > 0);
  $('ecPw').placeholder = e && e.pw ? '저장됨 · 바꿀 때만 입력' : '';
  $('ecOtpUrl').placeholder = CRED.otp ? '저장됨 · 바꿀 때만 입력' : 'Apps Script 웹 앱 주소';
  $('dcSaved').textContent = d && d.pw ? '저장돼 있는 값: 아이디 ' + d.id + ' · 비밀번호 저장됨 (끊기면 이 계정으로 다시 로그인)' : '저장된 계정이 없습니다. 아이디·비밀번호를 넣고 [로그인]하면 저장됩니다.';
  $('dcSaved').classList.toggle('on', !!(d && d.pw));
  $('dcPw').placeholder = d && d.pw ? '저장됨 · 바꿀 때만 입력' : '';
}
// 저장한 뒤 다시 읽어 확인한다 · 돌려주는 값: 'sync'(크롬 계정) | 'local'(이 PC 에만) | ''(저장 못 함)
async function keep(key, v) {
  try {
    if (v) { await chrome.storage.sync.set({ [key]: v }); const b = await chrome.storage.sync.get(key); if (JSON.stringify(b[key]) !== JSON.stringify(v)) throw new Error('다시 읽은 값이 다름'); }
    else await chrome.storage.sync.remove(key);
    try { await chrome.storage.local.remove(key); } catch (e) { /* 없음 */ }
    return 'sync';
  } catch (e) {
    try { if (v) await chrome.storage.local.set({ [key]: v }); else await chrome.storage.local.remove(key); return 'local'; } catch (e2) { return ''; }
  }
}
async function credSet(k, v) { CRED[k] = v; const how = await keep(k + 'Cred', v); credPaint(); return how; }
const KEEP_NM = { sync: '크롬 계정에 저장했습니다', local: '이 PC 에 저장했습니다 (크롬 동기화는 꺼져 있음)', '': '저장하지 못했습니다' };
// 이카운트 칸에 넣은 값을 저장 — 로그인과 따로 (이미 로그인된 탭이 있어도 저장된다)
async function ecCredSave(st, keepPw) {
  const out = []; let bad = false;
  const com = $('ecCom').value.trim(), id = $('ecId').value.trim(), pw = $('ecPw').value || (CRED.ec && CRED.ec.pw) || '';
  if (com || id || $('ecPw').value) {
    if (!com || !id || !pw) { if (st) setSt(st, '회사코드·아이디·비밀번호를 모두 넣어야 저장됩니다.', 'bad'); return false; }
    const how = await credSet('ec', { com, id, pw }); if (!how) bad = true;
    out.push('계정 — ' + KEEP_NM[how]); if (!keepPw) $('ecPw').value = '';
  }
  const typed = $('ecOtpUrl').value.trim();
  if (typed) {
    if (!ecOtpUrlOk(typed)) { if (st) setSt(st, '인증 메일 읽는 주소가 맞지 않습니다 — https://script.google.com/macros/s/…/exec?key=… 모양이어야 합니다.', 'bad'); return false; }
    CRED.otp = typed; $('ecOtpUrl').value = '';
    const how = await keep('ecOtpUrl', typed); if (!how) bad = true;
    out.push('인증 메일 주소 — ' + KEEP_NM[how]);
  }
  await keep('ecHow', ecHowNow());
  credPaint(); ecHowPaint();
  if (st) setSt(st, out.length ? out.join('\n') : '새로 넣은 값이 없습니다. 추가 인증 방식만 기억했습니다.', bad ? 'bad' : 'good');
  return out.length > 0 && !bad;
}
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
  const name = $('dcName').value.trim(), pw = $('dcPw').value || (CRED.dc && CRED.dc.id === name && CRED.dc.pw) || '';
  if (!name || !pw) { setSt(st, '아이디와 비밀번호를 넣으세요.', 'bad'); return; }
  try {
    const j = await dcLoginWith(name, pw, '확장에서 로그인');
    const how = await credSet('dc', $('dcSave').checked ? { id: name, pw } : null);
    DC_AUTO_FAIL = 0;
    $('dcPw').value = '';
    $('dcLogin').classList.add('hidden');
    setSt(st, j.me + ' 프로님으로 로그인했습니다.' + ($('dcSave').checked ? ' 계정 — ' + KEEP_NM[how] + '.' : ''), 'good');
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
  CRED.otp = ''; await keep('ecOtpUrl', null); try { await chrome.storage.session.remove('ecOtpUrl'); } catch (e) { /* 없음 */ }
  credPaint(); ecHowPaint();
  if (had) setSt($('ecSt'), '저장된 이카운트 계정·인증 메일 주소를 지웠습니다.', 'good');
};
$('ecSaveGo').onclick = async () => { $('ecSave').checked = true; await ecCredSave($('ecSt')); };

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
    try { if ($('ecSave').checked) await keep('ecOtpUrl', typed); else await chrome.storage.session.set({ ecOtpUrl: typed }); } catch (e) { /* 저장 못 해도 이번엔 쓴다 */ }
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
    let kept = false; if ($('ecSave').checked) kept = await ecCredSave(null, true); // 이미 로그인돼 있어도 넣은 값은 저장
    if (tabs.length) { $('ecPw').value = ''; await chrome.tabs.update(tabs[0].id, { active: true }); say('이미 로그인된 이카운트 탭이 있어 그 탭을 씁니다.' + (kept ? ' 넣은 계정은 저장했습니다.' : ''), 'good'); return; }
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

// ── 주문서 현황 (mvp_377 · ec.slip_cmd · 0.7.0 화면) ─────────────────────
// 위: 요청(확인·수정·삭제)이 몇 건 들어와 몇 건 끝났고 몇 건이 오류인지 — 아래: 보낸 주문서마다 이카운트 상태.
// 요청은 데이터센터가 쌓고, 로그인된 이카운트 탭에서 처리한 단계·결과를 데이터센터에 남긴다.
const KIND_NM = { check: '확인', remove: '삭제', edit: '수정', scan: '판매 확인' };
const KIND_LONG = { check: '이카운트에 있는지 확인', remove: '이카운트 전표 삭제', edit: '수정 (지우고 다시 보내기)', scan: '그날 판매 완료 확인' };
const ST_NM = { pending: '대기', running: '처리 중', done: '완료', failed: '오류', canceled: '취소' };
const STEP_NM = { add: '요청', claim: '받음', date: '날짜 맞춤', find: '전표 찾기', tick: '전표 선택', click_remove: '삭제 누름', verify: '지워졌는지 확인', read: '목록 읽기', wait_ec: '이카운트 로그인 기다림', finish: '끝' };
const QST_NM = { ready: '보내기 전', sent: '보냄', failed: '전송 실패', void: '취소됨' };
let CMDS = [], ORDS = [], CMD_BUSY = false, CMD_F = 'all', CMD_SPAN = 'today', ORD_F = 'all', ORD_ACT = null;
const hm = t => { const d = new Date(t); return isNaN(d) ? '' : (d.getMonth() + 1) + '/' + d.getDate() + ' ' + String(d.getHours()).padStart(2, '0') + ':' + String(d.getMinutes()).padStart(2, '0'); };
const slipNm = s => { const m = /^(\d{4})(\d{2})(\d{2})-(\d+)$/.exec(s || ''); return m ? m[1] + '/' + m[2] + '/' + m[3] + ' -' + m[4] : (s || ''); }; // 이카운트 화면에 보이는 모양
const won = n => EcCompare.fmt(n || 0) + '원';
async function cmdLoad() {
  if (!dcValid() && !CRED.dc) return;
  try {
    const j = await dcRpc('fn_store_ec_cmd_list', { p_open: false, p_limit: 200 });
    CMDS = j.rows || [];
    cmdRender();
  } catch (e) { setSt($('cmdSt'), '요청 목록을 못 받았습니다: ' + (e.message || e), 'bad'); return; }
  try {
    const o = await dcRpc('fn_store_orders', { p_limit: 80 });
    ORDS = o.rows || []; $('ordSt').classList.add('hidden');
    ordRender();
  } catch (e) { setSt($('ordSt'), '주문서 목록을 못 받았습니다: ' + (e.message || e), 'bad'); }
}
// 데이터센터가 반영한 것 — 진행상태 '완료'(판매로 넘어감)면 그때 재고를 뺀다
function cmdApplied(c) {
  const ap = c.result && c.result.applied; if (!ap) return '';
  if (c.kind === 'scan') return ' → 판매 완료 새로 ' + (ap.sold_new || 0) + ' · 진행중 ' + (ap.open || 0) + (ap.missing ? ' · 목록에 없음 ' + ap.missing : '') + (ap.ref_diff ? ' · 주문No. 다름 ' + ap.ref_diff : '');
  return ap.sold ? (ap.new ? ' → 판매 완료 확인 · 재고 차감' : ' → 판매 완료(이미 반영)') : (ap.state ? ' → 이카운트 ' + ap.state : '');
}
const isOpen = c => c.status === 'pending' || c.status === 'running';
function cmdInSpan(c) { // 대기·처리 중은 기간과 무관하게 늘 보인다
  if (isOpen(c) || CMD_SPAN === 'all') return true;
  const d = new Date(c.at); if (isNaN(d)) return true;
  if (CMD_SPAN === 'today') return ymd(d) === ymd(new Date());
  return Date.now() - d.getTime() < 7 * 864e5;
}
function cmdRender() {
  const scans = CMDS.filter(c => c.kind === 'scan'), showScan = $('cmdScan').checked;
  const base = CMDS.filter(c => (showScan || c.kind !== 'scan') && cmdInSpan(c));
  const cnt = { all: base.length, done: base.filter(c => c.status === 'done').length, failed: base.filter(c => c.status === 'failed').length, open: base.filter(isOpen).length };
  $('tAll').textContent = cnt.all; $('tDone').textContent = cnt.done; $('tFail').textContent = cnt.failed; $('tOpen').textContent = cnt.open;
  document.querySelectorAll('#cmdTiles .tile').forEach(b => { const n = cnt[b.dataset.f]; b.classList.toggle('on', b.dataset.f === CMD_F); b.classList.toggle('zero', !n); b.classList.toggle('has', !!n); });
  const canceled = base.filter(c => c.status === 'canceled').length, ls = scans.find(c => c.status === 'done');
  $('cmdNote').textContent = [canceled ? '취소 ' + canceled + '건' : '', ls ? '자동 판매 확인: ' + hm(ls.finished_at || ls.at) + ' · ' + (ls.message || '') + cmdApplied(ls) : ''].filter(Boolean).join(' · ');
  const n = CMDS.filter(c => c.status === 'pending').length;
  $('cmdRun').textContent = CMD_BUSY ? '처리 중…' : '지금 처리' + (n ? ' (' + n + ')' : '');
  $('cmdRun').disabled = CMD_BUSY || !n;
  const list = base.filter(c => CMD_F === 'all' || (CMD_F === 'open' ? isOpen(c) : c.status === CMD_F));
  const spanNm = CMD_SPAN === 'today' ? '오늘' : CMD_SPAN === '7' ? '최근 7일' : '전체 기간';
  $('cmdBody').innerHTML = list.length ? list.map(c => {
    const q = c.queue || {};
    const steps = (c.log || []).filter(l => !['add', 'claim', 'finish'].includes(l.step)).map(l => (l.ok === false ? '✕ ' : '') + (STEP_NM[l.step] || l.step)).join(' → ');
    const after = c.queue_id && c.status === 'done' && c.kind !== 'check' && q.status ? '데이터센터 주문서: ' + (c.kind === 'edit' && q.status === 'ready' ? '다시 보낼 차례' : c.kind === 'edit' && q.status === 'sent' ? '다시 보냄 (' + slipNm(q.slip) + ')' : (QST_NM[q.status] || q.status)) : '';
    return '<tr><td><span class="sv s-' + c.status + '">' + esc(ST_NM[c.status] || c.status) + '</span></td>' +
      '<td><span class="k">' + esc(KIND_NM[c.kind] || c.kind) + '</span><span class="sub2">' + esc(c.reason || KIND_LONG[c.kind] || '') + '</span></td>' +
      '<td>' + (c.kind === 'scan' ? esc(String(c.io_date || '').slice(0, 10)) + '<span class="sub2">그날 보낸 주문서 전부</span>'
        : '전표 ' + esc(slipNm(c.slip)) + '<span class="sub2">' + (c.queue_id ? '#' + c.queue_id + ' · ' + esc(q.channel || '') + ' ' + esc(q.order_no || '') + ' · ' + won(q.amount) : '데이터센터 주문서에 없는 전표') + '</span>') + '</td>' +
      '<td>' + (isOpen(c) ? '<span class="muted">' + (c.status === 'running' ? '이카운트 화면에서 처리하고 있습니다' : '1분 안에 처리합니다') + '</span>' : esc(c.message || '') + esc(cmdApplied(c))) +
        (after ? '<span class="sub2">' + esc(after) + '</span>' : '') + (c.status === 'failed' && steps ? '<span class="sub2">진행: ' + esc(steps) + '</span>' : '') + '</td>' +
      '<td>' + esc(c.by || '') + '<span class="sub2">' + hm(c.at) + '</span></td>' +
      '<td>' + (c.status === 'pending' ? '<button data-cancel="' + c.id + '">취소</button>' : c.status === 'failed' && c.kind !== 'scan' ? '<button data-retry="' + c.id + '">다시 요청</button>' : '') + '</td></tr>';
  }).join('') : '<tr><td colspan="6" class="muted">' + (CMD_F === 'all' ? spanNm + ' 들어온 요청이 없습니다.' : spanNm + ' ' + (CMD_F === 'open' ? '대기 · 처리 중인' : ST_NM[CMD_F]) + ' 요청이 없습니다.') + '</td></tr>';
  $('cmdBody').querySelectorAll('[data-cancel]').forEach(b => b.onclick = async () => {
    try { await dcRpc('fn_store_ec_cmd_cancel', { p_id: Number(b.dataset.cancel), p_reason: '확장에서 취소' }); setSt($('cmdSt'), '요청을 취소했습니다.', 'good'); cmdLoad(); }
    catch (e) { setSt($('cmdSt'), String(e.message || e), 'bad'); }
  });
  $('cmdBody').querySelectorAll('[data-retry]').forEach(b => b.onclick = () => {
    const c = CMDS.find(x => x.id === Number(b.dataset.retry)); if (!c) return;
    const data = { kind: c.kind, reason: c.reason || '' };
    if (c.queue_id) data.queue_id = c.queue_id; else { data.slip = c.slip; if (c.payload && c.payload.expect) data.payload = { expect: c.payload.expect }; }
    cmdReq(data, $('cmdSt'));
  });
}
async function cmdReq(data, st) { // 요청 하나 넣기 — 처리는 배경이 1분 안에
  try {
    const j = await dcRpc('fn_store_ec_cmd_add', { p_data: data });
    setSt(st, KIND_NM[data.kind] + ' 요청을 넣었습니다 (' + (data.kind === 'scan' ? String(j.cmd.io_date || '').slice(0, 10) : '전표 ' + slipNm(j.cmd.slip)) + '). 1분 안에 저절로 처리합니다 — 바로 하려면 [지금 처리].', 'good');
    CMD_F = 'all'; await cmdLoad(); return true;
  } catch (e) { setSt(st, String(e.message || e), 'bad'); return false; }
}
// 보낸 주문서 한 장의 이카운트 상태 — 마지막 요청 결과 · 판매 확인 결과로 정한다
function ordState(o) {
  const c = o.cmd;
  if (c && (c.status === 'pending' || c.status === 'running')) return { k: 'wait', g: 'wait', t: (KIND_NM[c.kind] || '') + ' 요청 처리 중' };
  if (o.status === 'void') return { k: 'off', g: 'off', t: '취소됨' };
  if (o.status === 'ready') return { k: 'todo', g: 'todo', t: c && c.kind === 'edit' && c.status === 'done' ? '다시 보낼 차례' : '보내기 전', d: '상담센터 주문서 화면에서 전송' };
  if (o.status === 'failed') return { k: 'bad', g: 'bad', t: '전송 실패', d: o.msg || '' };
  if (o.status === 'sent') {
    if (o.sold_at) return { k: 'ok', g: 'sold', t: '판매 완료', d: o.sold_at + ' 확인 · 재고 차감' };
    if (c && c.kind === 'check' && c.status === 'done' && /이 없습니다/.test(c.message || '')) return { k: 'bad', g: 'bad', t: '이카운트에 없음', d: c.at + ' 확인' };
    if (c && c.kind === 'check' && c.status === 'done' && /내용 다름/.test(c.message || '')) return { k: 'bad', g: 'bad', t: '내용 다름', d: c.message };
    if (c && c.status === 'failed') return { k: 'warn', g: 'bad', t: (KIND_NM[c.kind] || '') + ' 요청 오류', d: c.message || '' };
    if (o.ec_state) return { k: 'in', g: 'in', t: '이카운트에 있음', d: o.ec_state + (o.ec_state_at ? ' · ' + o.ec_state_at + ' 확인' : '') };
    return { k: 'unk', g: 'unk', t: '확인 전', d: '보냈지만 아직 이카운트에서 확인하지 않음' };
  }
  return { k: 'unk', g: 'unk', t: o.status || '' };
}
const ORD_G = [['all', '전체'], ['bad', '문제 있음'], ['unk', '확인 전'], ['in', '이카운트에 있음'], ['sold', '판매 완료'], ['wait', '요청 처리 중'], ['todo', '보내기 전'], ['off', '취소됨']];
function ordRender() {
  const rows = ORDS.map(o => ({ o, s: ordState(o) }));
  const cnt = {}; rows.forEach(r => { cnt[r.s.g] = (cnt[r.s.g] || 0) + 1; }); cnt.all = rows.length;
  if (ORD_F !== 'all' && !cnt[ORD_F]) ORD_F = 'all';
  const sent = rows.filter(r => r.o.status === 'sent').length;
  $('ordSum').textContent = rows.length ? '최근 ' + rows.length + '장 · 이카운트로 보낸 것 ' + sent + '장' : '';
  $('ordChips').innerHTML = ORD_G.filter(g => g[0] === 'all' || cnt[g[0]]).map(g => '<button class="chip s-' + (g[0] === 'bad' ? 'missing' : g[0] === 'sold' ? 'ok' : g[0] === 'unk' || g[0] === 'wait' ? 'diff' : 'x') + (ORD_F === g[0] ? ' on' : '') + '" data-g="' + g[0] + '">' + g[1] + '<b>' + (cnt[g[0]] || 0) + '</b></button>').join('');
  $('ordChips').querySelectorAll('[data-g]').forEach(b => b.onclick = () => { ORD_F = b.dataset.g; ORD_ACT = null; ordRender(); });
  const list = rows.filter(r => ORD_F === 'all' || r.s.g === ORD_F);
  $('ordBody').innerHTML = list.length ? list.map(({ o, s }) => {
    const can = o.status === 'sent' && o.slip && s.g !== 'wait';
    let h = '<tr><td><span class="sv s-' + s.k + '">' + esc(s.t) + '</span>' + (s.d ? '<span class="sub2">' + esc(s.d) + '</span>' : '') + '</td>' +
      '<td>' + esc(String(o.io_date || '').slice(0, 10)) + '</td><td>' + (o.slip ? esc(slipNm(o.slip)) : '<span class="muted">없음</span>') + '<span class="sub2">#' + o.id + '</span></td>' +
      '<td>' + esc(o.channel || '') + '<span class="sub2">' + esc(o.order_no || '') + '</span></td><td class="n">' + won(o.amount) + '</td>' +
      '<td>' + (can ? '<button data-oa="check" data-id="' + o.id + '">확인</button><button data-oa="edit" data-id="' + o.id + '">수정</button><button class="dng" data-oa="remove" data-id="' + o.id + '">삭제</button>' : '') + '</td></tr>';
    if (ORD_ACT && ORD_ACT.id === o.id) h += '<tr class="act"><td colspan="6"><p>' + (ORD_ACT.kind === 'remove'
      ? '이카운트에서 전표 <b>' + esc(slipNm(o.slip)) + '</b> 를 지우고, 데이터센터 주문서 #' + o.id + ' 도 취소합니다.'
      : '이카운트에서 전표 <b>' + esc(slipNm(o.slip)) + '</b> 를 지우고, 데이터센터 주문서 #' + o.id + ' 를 다시 보낼 차례로 돌립니다. 고친 뒤 상담센터에서 다시 전송하세요.') +
      '</p><div class="row"><input type="text" id="oaReason" placeholder="사유 (꼭 적어 주세요)" maxlength="200"><button class="go" id="oaGo">' + KIND_NM[ORD_ACT.kind] + ' 요청</button><button id="oaNo">그만</button></div></td></tr>';
    return h;
  }).join('') : '<tr><td colspan="6" class="muted">주문서가 없습니다.</td></tr>';
  $('ordBody').querySelectorAll('[data-oa]').forEach(b => b.onclick = () => {
    const id = Number(b.dataset.id), kind = b.dataset.oa;
    if (kind === 'check') { ORD_ACT = null; cmdReq({ kind, queue_id: id, reason: '확장에서 확인' }, $('ordSt')); return; }
    ORD_ACT = { id, kind }; ordRender(); const i = $('oaReason'); if (i) i.focus();
  });
  if ($('oaNo')) $('oaNo').onclick = () => { ORD_ACT = null; ordRender(); };
  if ($('oaGo')) {
    const go = async () => {
      const reason = $('oaReason').value.trim();
      if (!reason) { setSt($('ordSt'), '사유를 적어 주세요.', 'bad'); $('oaReason').focus(); return; }
      const a = ORD_ACT; $('oaGo').disabled = true;
      if (await cmdReq({ kind: a.kind, queue_id: a.id, reason }, $('ordSt'))) ORD_ACT = null;
      ordRender();
    };
    $('oaGo').onclick = go; $('oaReason').onkeydown = e => { if (e.key === 'Enter') go(); };
  }
}
$('cmdRefresh').onclick = cmdLoad;
$('cmdScan').onchange = cmdRender;
document.querySelectorAll('#cmdTiles .tile').forEach(b => b.onclick = () => { CMD_F = b.dataset.f; cmdRender(); });
document.querySelectorAll('#cmdSpan [data-span]').forEach(b => b.onclick = () => {
  CMD_SPAN = b.dataset.span; document.querySelectorAll('#cmdSpan [data-span]').forEach(x => x.setAttribute('aria-checked', x === b ? 'true' : 'false')); cmdRender();
});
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
  if (await cmdReq(data, st)) { $('cmdTarget').value = ''; $('cmdReason').value = ''; $('cmdCust').value = ''; }
};
// [지금 처리] = 배경이 1분마다 도는 것과 같은 처리를 바로 한 번 (요청은 데이터센터가 정한 것 그대로)
$('cmdRun').onclick = async () => {
  if (CMD_BUSY) return;
  CMD_BUSY = true; cmdRender(); $('cmdProg').textContent = '처리 중… (이카운트 주문서조회 탭을 건드리지 마세요)';
  try {
    const r = await chrome.runtime.sendMessage({ t: 'relayNow' });
    if (r && r.busy) setSt($('cmdSt'), '이미 처리 중입니다 — 잠시 뒤 새로 고침 하세요.', 'bad');
    else if (r && r.last && r.lastAt && Date.now() - r.lastAt < 60000) {
      const bad = r.last.filter(x => !x.ok).length;
      setSt($('cmdSt'), r.last.length + '건 처리 · 완료 ' + (r.last.length - bad) + '건' + (bad ? ' · 오류 ' + bad + '건' : '') + '\n' + r.last.map(x => (x.ok ? '완료 · ' : '오류 · ') + (KIND_NM[x.kind] || '') + ' ' + slipNm(x.slip) + ' · ' + x.message).join('\n'), bad ? 'bad' : 'good');
    }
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
  if (x.kind === 'bad' || r.relayAuto === false) setSt($('relaySt'), (r.relayAuto === false ? '자동 처리 꺼짐 · ' : '') + '마지막 확인 ' + when + ' · ' + (x.msg || ''), x.kind === 'bad' ? 'bad' : '');
  else { $('relaySt').classList.add('hidden'); $('cmdProg').textContent = CMD_BUSY ? $('cmdProg').textContent : '자동 처리 켜짐 · 마지막 확인 ' + when; }
}
$('relayAuto').onchange = async () => { await chrome.storage.local.set({ relayAuto: $('relayAuto').checked }); relayShow(); };
chrome.storage.onChanged.addListener((ch, area) => { if (area === 'local' && (ch.relay || ch.relayAuto)) { relayShow(); if (ch.relay && !CMD_BUSY && dcValid()) cmdLoad(); } });
relayShow();
setInterval(() => { if (!CMD_BUSY && dcValid()) cmdLoad(); }, 60000);

// ── 탭 (주문서 현황 | 기간 전체 대조) — 마지막에 본 탭을 기억 ──
function paneShow(k) {
  document.querySelectorAll('.tabs [data-pane]').forEach(b => b.setAttribute('aria-selected', b.dataset.pane === k ? 'true' : 'false'));
  ['relay', 'check'].forEach(x => $('pane-' + x).classList.toggle('hidden', x !== k));
  try { localStorage.setItem('pane', k); } catch (e) { /* 저장 못 해도 됨 */ }
}
document.querySelectorAll('.tabs [data-pane]').forEach(b => b.onclick = () => paneShow(b.dataset.pane));
try { if (localStorage.getItem('pane') === 'check') paneShow('check'); } catch (e) { /* 기본 탭 */ }
