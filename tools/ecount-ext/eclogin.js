// 이카운트 로그인 상태 · 추가 보안 인증(2단계) — 확장 창(check.js)과 배경(relay.js)이 같이 쓴다
// · 로그인 화면·추가 인증 화면이 떠 있는 탭은 '로그인된 탭'으로 세지 않는다
// · 추가 인증: 고른 방식(메일 / SMS)을 실제 이카운트 화면에서 눌러 주고,
//   메일이면 Gmail 쪽 Apps Script 웹 앱에서 6자리만 받아 넣는다 (PC 에 Gmail 비밀번호를 두지 않는다)
/* eslint-disable no-unused-vars */
'use strict';

const EC_ANY = 'https://*.ecount.com/*';
const ecSleep = ms => new Promise(r => setTimeout(r, ms));

// ── 주소·제목으로 보는 1차 판정 ──
function ecUrlLogged(t) {
  const u = (t && t.url) || '';
  if (!/^https:\/\/[a-z0-9]+\.ecount\.com\/(ec\d|ECERP|view)/i.test(u)) return false;
  if (/^https:\/\/login\.ecount\.com\//i.test(u)) return false;
  let p = ''; try { p = new URL(u).pathname; } catch (e) { return false; }
  if (/\/login([./]|$)|second_auth/i.test(p)) return false;      // /ECERP/LOGIN/… · /ec56/view/login.second_auth/…
  if (/로그인/.test((t && t.title) || '')) return false;          // 세션이 끝나 같은 주소에 로그인 화면이 뜬 탭 ('이카운트 로그인 | ECOUNT')
  return true;
}
// 탭 안에서 돈다 — 로그인 칸이나 추가 인증 화면이 떠 있나 (가볍게)
function ecIsLoginDom() {
  return !!(document.getElementById('divLoginForm') && document.getElementById('passwd')) || !!document.querySelector('.wrapper-2fa');
}
function ecFillLogin(c) { // 이카운트 로그인 화면 안에서 돈다 — 화면이 값을 알아채도록 원래 setter 로 넣는다
  const setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set;
  const set = (id, v) => { const el = document.getElementById(id); if (!el) return false; el.focus(); setter.call(el, v); el.dispatchEvent(new Event('input', { bubbles: true })); el.dispatchEvent(new Event('change', { bubbles: true })); el.blur(); return true; };
  if (!set('com_code', c.com) || !set('id', c.id) || !set('passwd', c.pw)) return 'noform';
  const b = document.getElementById('save'); if (!b) return 'nobutton';
  b.click(); return 'clicked';
}
async function ecLoggedTabs() {
  let tabs = [];
  try { tabs = (await chrome.tabs.query({ url: EC_ANY })).filter(ecUrlLogged); } catch (e) { return []; }
  const out = [];
  for (const t of tabs) {
    let isLogin = false;
    try { const [r] = await chrome.scripting.executeScript({ target: { tabId: t.id }, func: ecIsLoginDom }); isLogin = !!(r && r.result); }
    catch (e) { /* 잠든 탭 등 — 주소로만 본다 */ }
    if (!isLogin) out.push(t);
  }
  out.sort((a, b) => (b.active - a.active) || (b.lastAccessed || 0) - (a.lastAccessed || 0));
  return out;
}

// ── 이카운트 탭 안에서 도는 함수 (프레임마다) ──
// cmd.do = 'probe' 상태만 · 'pick' 인증 방식 누르기(cmd.how = mail|sms) · 'code' 번호 넣고 [인증번호확인](cmd.code)
async function ecTwoFa(cmd) {
  const vis = el => { if (!el) return false; const r = el.getBoundingClientRect(); const s = getComputedStyle(el); return r.width > 1 && r.height > 1 && s.visibility !== 'hidden' && s.display !== 'none'; };
  const one = s => String(s || '').replace(/\s+/g, ' ').trim();
  const box = document.querySelector('.wrapper-2fa');
  const scope = (box && box.closest('.wrapper-page-inform')) || box || document.body;
  if (!scope) return null;
  const text = one(scope.innerText || '');
  const form = document.getElementById('divLoginForm');
  const inLogin = el => !!(form && form.contains(el));
  const out = { login: !!(form && vis(document.getElementById('passwd'))), twofa: false, entry: false, opts: [], alert: '' };
  out.twofa = !!box || /추가 보안 인증|2단계 인증절차|인증 완료하기/.test(text);
  if (!out.twofa && !out.login) return null;                     // 이 프레임은 상관없는 화면
  const inputs = Array.from(scope.querySelectorAll('input')).filter(el => !inLogin(el) && el.type !== 'hidden' && el.type !== 'checkbox' && el.type !== 'radio' && vis(el));
  out.entry = out.twofa && /인증 완료하기|인증번호\s*확인|인증코드를 입력/.test(text) && inputs.length > 0;
  const dlg = Array.from(document.querySelectorAll('.ui-dialog .panel-body, .ui-dialog .custom-alert')).find(vis);
  if (dlg && !dlg.querySelector('.wrapper-2fa')) out.alert = one(dlg.innerText).slice(0, 140);

  // 인증 방식 버튼 — 가린 메일 주소(…@…) / 가린 휴대폰 번호·SMS·문자
  const SKIP = /전화상담|재전송|인증번호\s*확인|닫기|인증코드를 입력/;
  const MAIL = /[A-Za-z0-9*._-]+@[A-Za-z0-9*.-]+/;
  const PHONE = /(^|[^0-9*])[0-9*]{2,3}[-\s.]?[0-9*]{3,4}[-\s.]?[0-9*]{4}(?![0-9])/;   // 010-****-1234 · ***-****-1234
  const kindOf = t => MAIL.test(t) ? 'mail' : (PHONE.test(t) || /SMS|문자|휴대/i.test(t)) ? 'sms' : '';
  const found = [];
  if (out.twofa && !out.entry) {
    const pool = Array.from((box || scope).querySelectorAll('button, a, li, label, [role=button], div, span, p'))
      .filter(el => !inLogin(el) && vis(el))
      .map(el => ({ el, t: one(el.innerText) }))
      .filter(x => x.t && x.t.length <= 80 && !SKIP.test(x.t) && kindOf(x.t));
    for (const x of pool) {
      if (pool.some(y => y !== x && x.el.contains(y.el))) continue;      // 가장 안쪽 것만
      const target = x.el.closest('button, a, [role=button], li, label') || x.el;
      if (inLogin(target) || found.some(f => f.el === target)) continue;
      found.push({ el: target, kind: kindOf(x.t), label: x.t.slice(0, 48) });
    }
    out.opts = found.map(f => ({ kind: f.kind, label: f.label }));
  }

  if (cmd && cmd.do === 'pick') {
    if (out.entry) { out.already = true; return out; }
    const mine = found.filter(f => f.kind === cmd.how);
    const hit = mine.find(f => /[*@]/.test(f.label)) || mine[0];      // 가린 번호·주소가 적힌 칸을 먼저
    if (!hit) {
      // 못 찾으면 화면 뼈대만 돌려준다 (숫자는 # 로 가림) — 고칠 때 본다
      const o = (el, d) => { if (!el || d > 6) return ''; const own = Array.from(el.childNodes).filter(n => n.nodeType === 3).map(n => n.textContent.trim()).join(' ').replace(/[0-9]/g, '#').slice(0, 24); return '<' + el.tagName.toLowerCase() + (typeof el.className === 'string' && el.className ? '.' + el.className.trim().split(/\s+/).slice(0, 2).join('.') : '') + (own ? ' "' + own + '"' : '') + '>' + Array.from(el.children).slice(0, 8).map(c => o(c, d + 1)).join(''); };
      out.nopick = true; out.outline = o(box || scope, 0).slice(0, 700);
      return out;
    }
    hit.el.scrollIntoView({ block: 'center' });
    for (const tp of ['pointerdown', 'mousedown', 'pointerup', 'mouseup']) hit.el.dispatchEvent(new MouseEvent(tp, { bubbles: true, cancelable: true, view: window }));
    hit.el.click();                                              // 누르면 바로 인증번호가 나간다 — 한 번만
    out.picked = hit.label;
    return out;
  }

  if (cmd && cmd.do === 'code') {
    const code = String(cmd.code || '').replace(/\D/g, '');
    if (!out.entry || !code) { out.fill = 'noentry'; return out; }
    const setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set;
    const put = (el, v) => { el.focus(); setter.call(el, v); el.dispatchEvent(new Event('input', { bubbles: true })); el.dispatchEvent(new Event('change', { bubbles: true })); };
    const key = (el, ch) => { el.focus(); for (const tp of ['keydown', 'keypress', 'keyup']) el.dispatchEvent(new KeyboardEvent(tp, { key: ch, code: 'Digit' + ch, keyCode: 48 + Number(ch), which: 48 + Number(ch), bubbles: true, cancelable: true })); };
    const boxes = () => Array.from(scope.querySelectorAll('input')).filter(el => !inLogin(el) && el.type !== 'hidden' && el.type !== 'checkbox' && el.type !== 'radio' && vis(el));
    const read = () => boxes().map(el => el.value).join('').replace(/\D/g, '');
    const wait = ms => new Promise(r => setTimeout(r, ms));
    let bs = boxes();
    const each = bs.length >= code.length;
    if (each) { for (let i = 0; i < code.length; i++) { bs = boxes(); if (bs[i]) put(bs[i], code[i]); await wait(60); } }
    else put(bs[0], code);
    await wait(250);
    if (read() !== code) {                                       // 글쇠로만 받는 칸일 때
      bs = boxes();
      if (each) { for (let i = 0; i < code.length; i++) { bs = boxes(); if (bs[i] && bs[i].value !== code[i]) { key(bs[i], code[i]); if (bs[i].value !== code[i]) put(bs[i], code[i]); } await wait(60); } }
      await wait(250);
    }
    if (read() !== code) { out.fill = 'mismatch'; return out; }
    const btns = Array.from(scope.querySelectorAll('button, a, input[type=button], input[type=submit]')).filter(el => !inLogin(el) && vis(el));
    const ok = btns.find(el => /인증번호\s*확인/.test(one(el.innerText || el.value))) || btns.find(el => /^확인$/.test(one(el.innerText || el.value)));
    if (!ok) { out.fill = 'nobutton'; return out; }
    ok.click();
    out.fill = 'done';
    return out;
  }
  return out;
}

async function ecExecAll(tabId, func, args) {
  try { const res = await chrome.scripting.executeScript({ target: { tabId, allFrames: true }, func, args: args || [] }); return (res || []).map(x => x.result).filter(Boolean); }
  catch (e) { return []; }
}
function ecMerge(list) {
  const m = { login: false, twofa: false, entry: false, opts: [], alert: '', seen: list.length > 0 };
  for (const s of list) {
    m.login = m.login || !!s.login; m.twofa = m.twofa || !!s.twofa; m.entry = m.entry || !!s.entry;
    if (s.opts && s.opts.length) m.opts = m.opts.concat(s.opts);
    if (s.alert && !m.alert) m.alert = s.alert;
    for (const k of ['picked', 'already', 'nopick', 'outline', 'fill']) if (s[k] && (!m[k] || k === 'fill' && s[k] === 'done')) m[k] = s[k];
  }
  return m;
}
async function ecProbe(tabId) { return ecMerge(await ecExecAll(tabId, ecTwoFa, [{ do: 'probe' }])); }
async function ecTabIsLogged(tabId) {
  let t; try { t = await chrome.tabs.get(tabId); } catch (e) { return null; }      // 탭이 닫힘
  if (!ecUrlLogged(t)) return false;
  const s = await ecProbe(tabId);
  return !(s.login || s.twofa);
}

// ── Gmail 웹 앱 (이카운트_인증코드_AppsScript.gs) — 6자리만 돌려준다 ──
function ecOtpUrlOk(u) { return /^https:\/\/script\.google\.com\/macros\/s\/[A-Za-z0-9_-]+\/exec\?(.*&)?key=[^&\s]+/.test(String(u || '').trim()); }
async function ecOtpFetch(url, since) {
  const r = await fetch(String(url).trim() + '&since=' + Math.floor(since), { credentials: 'omit', redirect: 'follow', cache: 'no-store' });
  const t = await r.text();
  try { return JSON.parse(t); } catch (e) { throw new Error('웹 앱이 번호 대신 다른 화면을 돌려줬습니다 — 배포의 액세스 권한이 [모든 사용자]인지 확인하세요'); }
}

// ── 로그인 버튼을 누른 뒤: 로그인됨 / 추가 인증 / 그대로 를 가려 끝까지 진행 ──
// cfg = { how: 'mail' | 'sms', url: Gmail 웹 앱 주소(없어도 됨) } · say(글, 'good'|'bad'|'')
async function ecAfterLogin(tabId, cfg, say) {
  const t0 = Date.now();
  let s = null;
  for (let i = 0; i < 28; i++) {                                 // 40초쯤
    await ecSleep(1500);
    const lg = await ecTabIsLogged(tabId);
    if (lg === null) return { kind: 'bad', msg: '이카운트 탭이 닫혔습니다.' };
    if (lg) return { kind: 'good', msg: '이카운트에 로그인됐습니다.' };
    s = await ecProbe(tabId);
    if (s.twofa) break;
    if (s.alert && i > 1) return { kind: 'bad', msg: '이카운트 안내: ' + s.alert + '\n이카운트 탭에서 확인하세요 (자동으로 다시 시도하지 않습니다).', show: true };
  }
  if (!s || !s.twofa) return { kind: 'bad', msg: '로그인을 눌렀지만 화면이 넘어가지 않았습니다 — 이카운트 탭을 확인하세요.', show: true };
  return ecTwoFaRun(tabId, cfg, say, t0);
}

async function ecTwoFaRun(tabId, cfg, say, t0) {
  const how = cfg && cfg.how === 'sms' ? 'sms' : 'mail';
  const nm = how === 'sms' ? 'SMS(문자)' : '메일';
  let last = 0; try { last = Number((await chrome.storage.local.get('ecOtpLastAt')).ecOtpLastAt) || 0; } catch (e) { /* 없음 */ }
  const since = Math.max((t0 || Date.now()) - 120000, last + 1);   // 메일 시각과 PC 시계 차이 2분 · 이미 쓴 메일은 제외
  let s = await ecProbe(tabId);
  if (!s.entry) {
    say('이카운트 추가 보안 인증 — ' + nm + ' 방식을 누르는 중…', '');
    const r = ecMerge(await ecExecAll(tabId, ecTwoFa, [{ do: 'pick', how }]));
    if (!r.picked && !r.already) {
      const have = (r.opts || []).map(o => (o.kind === 'sms' ? 'SMS ' : '메일 ') + o.label).join(' · ');
      return { kind: 'bad', show: true, msg: '추가 인증 화면에서 ' + nm + ' 방식을 못 찾았습니다' + (have ? ' (보이는 방식: ' + have + ')' : '') + ' — 이카운트 탭에서 직접 눌러 주세요.' + (r.outline ? '\n[화면 뼈대] ' + r.outline : '') };
    }
    if (r.picked) say('추가 인증 — ' + nm + ' (' + r.picked + ') 로 인증번호를 요청했습니다.', '');
  }
  const waitLogged = async (sec) => { for (let i = 0; i < sec / 2; i++) { await ecSleep(2000); const lg = await ecTabIsLogged(tabId); if (lg === null) return null; if (lg) return true; } return false; };

  if (how === 'mail' && cfg && ecOtpUrlOk(cfg.url)) {
    let code = null, at = 0, note = '';
    for (let i = 0; i < 36 && !code; i++) {                      // 3분
      say('메일로 인증번호를 요청했습니다 — Gmail 에서 번호를 기다리는 중… (' + (i * 5) + '초)' + note, '');
      try {
        const a = await ecOtpFetch(cfg.url, since);
        if (a && a.error === 'key') return { kind: 'bad', show: true, msg: 'Gmail 인증번호 주소의 key 가 Apps Script 의 KEY 와 다릅니다 — 주소를 다시 넣어 주세요. 이번에는 이카운트 탭에 번호를 직접 넣으세요.' };
        if (a && a.code) { code = String(a.code); at = Number(a.at) || Date.now(); }
        note = '';
      } catch (e) { note = '\n(' + String(e.message || e).slice(0, 90) + ')'; }
      if (!code) await ecSleep(5000);
    }
    if (!code) return { kind: 'bad', show: true, msg: '3분 안에 Gmail 에서 이카운트 인증번호를 찾지 못했습니다 — 메일을 확인해 이카운트 탭에 직접 넣어 주세요.' };
    try { await chrome.storage.local.set({ ecOtpLastAt: at }); } catch (e) { /* 무시 */ }
    for (let i = 0; i < 10; i++) { s = await ecProbe(tabId); if (s.entry) break; await ecSleep(1500); }
    const f = ecMerge(await ecExecAll(tabId, ecTwoFa, [{ do: 'code', code }]));
    if (f.fill !== 'done') return { kind: 'bad', show: true, msg: 'Gmail 에서 인증번호 ' + code + ' 를 받았지만 이카운트 칸에 넣지 못했습니다 — 이카운트 탭에 직접 넣고 [인증번호확인]을 눌러 주세요.' };
    say('Gmail 에서 받은 인증번호를 넣고 [인증번호확인]을 눌렀습니다 — 로그인 확인 중…', '');
    const ok = await waitLogged(30);
    if (ok) return { kind: 'good', msg: '추가 인증(메일 · Gmail 자동)까지 끝났습니다 — 이카운트에 로그인됐습니다.' };
    return { kind: 'bad', show: true, msg: '인증번호를 넣었지만 로그인으로 넘어가지 않았습니다 — 이카운트 탭을 확인하세요 (다시 시도하지 않습니다).' };
  }

  // SMS · Gmail 주소가 없는 메일 — 번호는 사람이 넣는다
  try { const t = await chrome.tabs.update(tabId, { active: true }); await chrome.windows.update(t.windowId, { focused: true }); } catch (e) { /* 무시 */ }
  say((how === 'sms' ? '문자로 인증번호를 요청했습니다 — 휴대폰으로 받은 6자리를' : '메일로 인증번호를 요청했습니다 — 메일로 받은 6자리를') + ' 이카운트 탭에 넣어 주세요. 로그인되면 여기서 저절로 확인합니다.'
    + (how === 'mail' ? '\n(계정 정보에 Gmail 인증번호 주소를 넣어 두면 번호도 저절로 넣습니다)' : ''), '');
  const ok = await waitLogged(300);
  if (ok) return { kind: 'good', msg: '추가 인증이 끝났습니다 — 이카운트에 로그인됐습니다.' };
  return { kind: 'bad', msg: '5분 동안 로그인이 확인되지 않았습니다 — 이카운트 탭에서 인증을 마친 뒤 [다시 확인]을 누르세요.' };
}
