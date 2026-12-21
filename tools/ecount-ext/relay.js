// 자동 중계 (background service worker 안에서 돈다)
// 데이터센터 store 화면에서 넣은 명령(확인·삭제·수정·판매 확인)을 1분마다 받아, 로그인된 이카운트 주문서조회 탭에서 처리하고
// 단계·결과를 데이터센터에 남긴다. 확장은 전달만 한다 — 무엇을 할지는 데이터센터 명령이 정한다.
// 확장 창이 닫혀 있어도 크롬만 켜져 있으면 돈다. 손으로 [지금 처리]도 같은 함수를 부른다.
/* global ecRunCmd, ecSetDate, ecReadOrderList, ecLoggedTabs, ecProbe, ecTwoFaRun, ecAfterLogin, ecTabIsLogged, ecOtpUrlOk, ecFillLogin, ecSleep, EC_ANY */
const RL_SB_URL = 'https://wdahskrcpjooqhwwxjiu.supabase.co';
const RL_SB_KEY = 'sb_publishable_O74WxjCsacx4G7Dtemgvlw_M9_6VtlW'; // 공개 키 (check.js 와 같음)
const RL_ORDER_HASH = 'menuType=MENUTREE_000004&menuSeq=MENUTREE_000489&groupSeq=MENUTREE_000030&prgId=E040204&depth=4'; // 주문서조회
const RL = { busy: false };
const rlClient = () => 'ecount-ext ' + chrome.runtime.getManifest().version + ' 자동';

async function rlState(patch) { // 화면·아이콘 배지에 보일 상태
  const cur = (await chrome.storage.local.get('relay')).relay || {};
  const st = Object.assign({}, cur, patch, { at: Date.now() });
  await chrome.storage.local.set({ relay: st });
  const n = st.pending || 0;
  try {
    await chrome.action.setBadgeText({ text: st.kind === 'bad' ? '!' : (n ? String(n) : '') });
    await chrome.action.setBadgeBackgroundColor({ color: st.kind === 'bad' ? '#C62828' : '#1428A0' });
  } catch (e) { /* 배지는 없어도 됨 */ }
  return st;
}
async function rlAuto() { const r = await chrome.storage.local.get('relayAuto'); return r.relayAuto !== false; }

// ── 데이터센터 로그인 — 확장 창이 저장한 세션을 같이 쓴다 · 없으면 구글 계정에 저장한 계정으로 한 번만 ──
async function rlDevId() {
  const r = await chrome.storage.local.get('dev');
  if (r.dev) return r.dev;
  const v = 'ext-' + crypto.randomUUID().slice(0, 12);
  await chrome.storage.local.set({ dev: v }); return v;
}
async function rlSession(force) {
  const s = (await chrome.storage.session.get('dc')).dc;
  if (!force && s && ((s.token && (!s.exp || s.exp > Date.now() + 60000)) || (!s.token && s.code))) return s;
  const fail = (await chrome.storage.local.get('dcAutoFail')).dcAutoFail;
  const cred = (await chrome.storage.sync.get('dcCred')).dcCred;
  if (!cred || !cred.pw) throw new Error('데이터센터 로그인 필요 — 확장 창 데이터센터 칸에서 로그인하거나 계정을 저장하세요');
  if (fail) throw new Error('저장된 데이터센터 비밀번호로 로그인하지 못해 자동 로그인을 멈췄습니다 — 확장 창 데이터센터 칸에서 다시 로그인하세요');
  const r = await fetch(RL_SB_URL + '/rest/v1/rpc/fn_store_login', {
    method: 'POST', headers: { apikey: RL_SB_KEY, 'Content-Type': 'application/json', 'x-dc-device': await rlDevId() },
    body: JSON.stringify({ p_name: cred.id, p_pass: cred.pw })
  });
  let j = null; try { j = await r.json(); } catch (e) { /* 글자 응답 */ }
  if (!r.ok || !j || !j.token) { // 틀린 비밀번호를 되풀이하면 잠기므로 한 번 실패하면 멈춘다
    await chrome.storage.local.set({ dcAutoFail: true });
    throw new Error('데이터센터 자동 로그인 실패: ' + ((j && (j.message || j.msg)) || r.status));
  }
  const ns = { token: j.token, exp: j.expires_at ? new Date(j.expires_at).getTime() : Date.now() + 3600e3, me: j.me, how: '저장된 계정으로 자동 로그인(백그라운드)' };
  await chrome.storage.session.set({ dc: ns });
  return ns;
}
async function rlRpc(fn, args, again) {
  const s = await rlSession(false);
  const h = { apikey: RL_SB_KEY, 'Content-Type': 'application/json', 'x-dc-device': await rlDevId() };
  if (s.token) h['x-dc-session'] = s.token;
  const r = await fetch(RL_SB_URL + '/rest/v1/rpc/' + fn, { method: 'POST', headers: h, body: JSON.stringify(Object.assign({ p_code: s.token ? null : s.code }, args || {})) });
  const txt = await r.text(); let j = null; try { j = JSON.parse(txt); } catch (e) { /* 글자 */ }
  if (!r.ok) {
    const msg = (j && (j.message || j.msg)) || txt || ('HTTP ' + r.status);
    if (/RELOGIN/.test(msg) && !again) { await chrome.storage.session.remove('dc'); await rlSession(true); return rlRpc(fn, args, true); }
    throw new Error(msg.replace('[RELOGIN] ', ''));
  }
  return j;
}

// ── 이카운트 탭 — 로그인된 탭만 쓴다 (로그인 창을 새로 띄우지 않음) ──
// 로그인 화면·추가 인증 화면이 떠 있는 탭은 뺀다 (eclogin.js 의 ecLoggedTabs)
async function rlExec(tabId, func, args) { // 프레임마다 돌려 주문서조회 목록이 있는 프레임의 결과를 쓴다
  let res; try { res = await chrome.scripting.executeScript({ target: { tabId, allFrames: true }, func, args: args || [] }); }
  catch (e) { return { ok: false, message: '이카운트 탭에서 실행하지 못했습니다: ' + (e.message || e), steps: [] }; }
  const hit = (res || []).map(x => x.result).filter(Boolean);
  return hit.find(x => !x.noTable) || hit[0] || { ok: false, noTable: true, message: '주문서조회 목록을 찾지 못했습니다', steps: [] };
}
function rlHasList() {
  return Array.from(document.querySelectorAll('table.table-list')).some(t => Array.from(t.querySelectorAll('thead th')).some(th => (th.textContent || '').replace(/\s+/g, '') === '일자-No.'));
}
// ── 0.8.0 사람 없이 이카운트 로그인 — PC 의 이카운트 자동 수집기와 같은 방식 ──
// 확장 창 [계정 · 로그인]에 저장해 둔 계정으로 로그인하고, 추가 인증은 메일 방식 + Gmail 웹 앱에서 6자리를 받아 넣는다.
// 이카운트 탭이 닫혔거나 세션이 끝나 로그인 화면이 떠도 저절로 다시 들어간다. 계정이 잠기지 않게
// 20분에 한 번까지만 시도하고, 두 번 연달아 실패하면 6시간 쉰다(사람이 확장 창에서 로그인하면 바로 풀림).
async function rlCred() {
  let c = null, url = '', how = 'mail';
  try { const s = await chrome.storage.sync.get(['ecCred', 'ecOtpUrl', 'ecHow']); c = s.ecCred || null; url = s.ecOtpUrl || ''; if (s.ecHow === 'sms') how = 'sms'; } catch (e) { /* 없음 */ }
  try { const l = await chrome.storage.local.get(['ecCred', 'ecOtpUrl']); if (!c && l.ecCred) c = l.ecCred; if (!url && l.ecOtpUrl) url = l.ecOtpUrl; } catch (e) { /* 없음 */ }
  return { c, url, how };
}
async function rlAutoLogin() {
  const now = Date.now();
  let st = {}; try { st = (await chrome.storage.local.get('rlLogin')).rlLogin || {}; } catch (e) { /* 없음 */ }
  const hm = t => new Date(t).toTimeString().slice(0, 5);
  if ((st.fail || 0) >= 2 && now - (st.at || 0) < 6 * 3600e3) return { err: '이카운트 자동 로그인이 두 번 실패해 쉬는 중입니다 (마지막 ' + hm(st.at) + ' · ' + (st.msg || '') + ') — 확장 창에서 한 번 로그인하면 다시 저절로 합니다' };
  if (st.at && now - st.at < 20 * 60e3) return { err: '이카운트 로그인이 풀려 ' + hm(st.at) + ' 에 자동 로그인했지만 아직 안 됐습니다 — 20분 뒤 다시 시도합니다' + (st.msg ? ' (' + st.msg + ')' : '') };
  const { c, url, how } = await rlCred();
  if (!c || !c.com || !c.id || !c.pw) return { err: '이카운트 로그인 필요 — 확장 창 [계정 · 로그인]에 이카운트 계정과 Gmail 인증번호 주소를 저장해 두면 사람이 없어도 저절로 로그인합니다' };
  await chrome.storage.local.set({ rlLogin: { at: now, fail: st.fail || 0, msg: '시도 중' } });
  const cfg = { how, url };
  let tab = null, twofa = false, res;
  try {
    for (const t of await chrome.tabs.query({ url: EC_ANY })) { // 로그인 · 추가 인증 화면이 떠 있는 탭이 있으면 그 탭에서 이어 간다
      const s = await ecProbe(t.id);
      if (s.twofa) { tab = t; twofa = true; break; }
      if (s.login && !tab) tab = t;
    }
    if (!tab) { // 보던 탭은 그대로 두고 뒤에서 연다 · 크롬 창이 하나도 없으면 작은 창으로
      const wins = await chrome.windows.getAll({ windowTypes: ['normal'] });
      if (wins.length) tab = await chrome.tabs.create({ url: 'https://login.ecount.com/Login/', active: false, windowId: wins[0].id });
      else { const w = await chrome.windows.create({ url: 'https://login.ecount.com/Login/', state: 'minimized' }); tab = w.tabs[0]; }
      await new Promise(ok => { const f = (id, info) => { if (id === tab.id && info.status === 'complete') { chrome.tabs.onUpdated.removeListener(f); ok(); } }; chrome.tabs.onUpdated.addListener(f); setTimeout(ok, 20000); });
      await ecSleep(800);
      try { await chrome.storage.local.set({ rlOwnTab: tab.id }); } catch (e) { /* 없음 */ } // 로그인 뒤 이 탭을 주문서조회로 쓴다
    }
    if (twofa) res = await ecTwoFaRun(tab.id, cfg, () => {}, now);
    else {
      let r = null; try { [r] = await chrome.scripting.executeScript({ target: { tabId: tab.id }, func: ecFillLogin, args: [c] }); } catch (e) { /* 아래 */ }
      if (r && r.result === 'clicked') res = await ecAfterLogin(tab.id, cfg, () => {});
      else if (await ecTabIsLogged(tab.id)) res = { kind: 'good', msg: '이미 로그인돼 있었습니다' }; // 기억된 로그인으로 바로 ERP 가 열린 경우
      else res = { kind: 'bad', msg: '로그인 칸을 못 찾았습니다' };
    }
  } catch (e) { res = { kind: 'bad', msg: String(e.message || e) }; }
  const msg = String((res && res.msg) || '').split('\n')[0].slice(0, 120);
  if (res && res.kind === 'good') { await chrome.storage.local.set({ rlLogin: { at: now, fail: 0, ok: Date.now(), msg: '자동 로그인 성공' } }); return { ok: true }; }
  await chrome.storage.local.set({ rlLogin: { at: now, fail: (st.fail || 0) + 1, msg } });
  return { err: '이카운트 자동 로그인 실패: ' + msg + (how !== 'mail' || !ecOtpUrlOk(url) ? ' (추가 인증을 저절로 넘기려면 확장 창에서 인증 방식 [메일]과 Gmail 인증번호 주소를 저장하세요)' : '') };
}

async function rlOrderTab() {
  let tabs = await ecLoggedTabs();
  if (!tabs.length) { // 0.8.0 — 이카운트가 닫혔거나 로그인이 풀렸으면 저절로 로그인
    const a = await rlAutoLogin();
    if (a.err) return { err: a.err };
    tabs = await ecLoggedTabs();
    if (!tabs.length) return { err: '이카운트 자동 로그인 뒤에도 로그인된 탭을 찾지 못했습니다' };
  }
  const order = tabs.filter(t => /prgId=E040204/.test(t.url || ''));
  for (const t of order) { const r = await rlExec(t.id, rlHasList); if (r === true) return { tab: t }; }
  // 0.7.9 — 이카운트 탭이 늘어나지 않게: 예전에는 목록이 안 보이면(크롬이 재운 탭 · 화면이 덜 뜬 탭) 그 탭은 두고 새 탭을 또 열어
  //   2시간마다 탭이 하나씩 쌓였다. 이제는 ① 확장이 전에 연 탭 ② 이미 열린 주문서조회 탭을 새로 고쳐 다시 쓰고,
  //   그런 탭이 없을 때만 하나 연다. 확장이 연 탭이 끝내 목록을 못 띄우면 그 탭은 닫는다 (사람이 연 탭은 닫지 않음)
  let own = null; try { own = (await chrome.storage.local.get('rlOwnTab')).rlOwnTab || null; } catch (e) { /* 없음 */ }
  const wait = async id => { for (let i = 0; i < 25; i++) { await new Promise(r => setTimeout(r, 2000)); const r = await rlExec(id, rlHasList); if (r === true) return true; } return false; };
  const reuse = order.find(t => t.id === own) || tabs.find(t => t.id === own) || order[0] || null;
  if (reuse) {
    try {
      if (/prgId=E040204/.test(reuse.url || '')) await chrome.tabs.reload(reuse.id);
      else { const u0 = new URL(reuse.url); u0.hash = RL_ORDER_HASH; await chrome.tabs.update(reuse.id, { url: u0.toString() }); }
      if (await wait(reuse.id)) return { tab: reuse, reloaded: true };
    } catch (e) { /* 탭이 닫혔으면 아래에서 새로 */ }
    if (reuse.id === own) { try { await chrome.tabs.remove(own); } catch (e) { /* 이미 닫힘 */ } try { await chrome.storage.local.remove('rlOwnTab'); } catch (e) { /* 없음 */ } }
    return { err: '이카운트 주문서조회 탭을 새로 고쳤지만 목록이 뜨지 않았습니다 — 이카운트 로그인이 풀렸는지 확인하세요' };
  }
  const base = tabs.find(t => /\/view\/erp/i.test(t.url || ''));
  if (!base) return { err: '이카운트 주문서조회 화면을 한 번 열어 두세요 (주소를 만들 수 있는 이카운트 탭이 없습니다)' };
  const u = new URL(base.url); u.hash = RL_ORDER_HASH;
  const nt = await chrome.tabs.create({ url: u.toString(), active: false, windowId: base.windowId, index: base.index + 1 });
  try { await chrome.storage.local.set({ rlOwnTab: nt.id }); } catch (e) { /* 없음 */ }
  if (await wait(nt.id)) return { tab: nt, opened: true };
  try { await chrome.tabs.remove(nt.id); await chrome.storage.local.remove('rlOwnTab'); } catch (e) { /* 이미 닫힘 */ }
  return { err: '주문서조회 탭을 열었지만 목록이 뜨지 않았습니다 — 이카운트 로그인이 끝났는지 확인하세요 (연 탭은 닫았습니다)' };
}

// ── 판매 완료 확인(scan): 그날 목록을 통째로 읽어 전표번호 · 진행상태 · 주문No. · 금액 · 수량만 보낸다 (이름·연락처는 안 보냄) ──
// 데이터센터는 진행상태가 '완료'(= 판매로 넘어감)인 전표의 재고를 그때 뺀다. 이카운트 화면은 읽기만 한다.
async function rlScanDay(tabId, day) {
  let res;
  try { res = await chrome.scripting.executeScript({ target: { tabId, allFrames: true }, func: ecReadOrderList, args: [{ maxPages: 60 }] }); }
  catch (e) { return { ok: false, message: '이카운트 탭에서 목록을 읽지 못했습니다: ' + (e.message || e), steps: [] }; }
  const hit = (res || []).map(x => x.result).find(x => x && x.found);
  if (!hit) return { ok: false, message: '주문서조회 목록을 찾지 못했습니다', steps: [] };
  const miss = ['일자-No.', '진행상태'].filter(h => hit.headers.indexOf(h) < 0);
  if (miss.length) return { ok: false, message: '이카운트 목록에 ' + miss.join(', ') + ' 칸이 없습니다 — 주문서조회 화면의 칸 설정을 확인하세요', steps: [] };
  if ((hit.warn || []).length) return { ok: false, message: '목록을 끝까지 읽지 못했습니다: ' + hit.warn.join(' '), steps: [{ step: 'read', ok: false, detail: { pages: hit.pages, rows: hit.rows.length, warn: hit.warn } }] };
  const want = day.replace(/-/g, ''), rows = [], days = {};
  for (const o of hit.rows) {
    const m = /^(\d{4})\/(\d{2})\/(\d{2})\s*-\s*(\d+)$/.exec(String(o['일자-No.'] || '').trim());
    if (m) { // 0.7.6 — 날짜마다 전표 수 · 오픈마켓 전표 수 · 금액 (합계만 · 이름은 안 보냄): 사람이 직접 올린 날을 데이터센터가 알게
      const k = m[1] + m[2] + m[3], d = days[k] || (days[k] = { n: 0, om: 0, amt: 0 });
      d.n++;
      // 온라인 몰 전표: 데이터센터가 올린 것은 거래유형 오픈마켓 · 사람이 올린 것은 영업담당 오픈마켓 + 거래유형이 몰 이름(11번가 · 에스몰 …)
      if (/오픈마켓/.test(String(o['거래유형'] || '')) || /오픈마켓/.test(String(o['영업담당'] || '')) || /오픈마켓/.test(String(o['거래처명'] || '')) || /11번가|에스몰|S몰|P몰|피몰|지마켓|G마켓|옥션|쿠팡|스마트스토어|네이버|롯데|SSG|신세계|AT몰|시흥몰|카카오|톡스토어|위메프|티몬|인터파크|오늘의집|샵링커/i.test(String(o['거래유형'] || ''))) { d.om++; d.amt += Number(String(o['주문금액'] || '').replace(/[^0-9.-]/g, '')) || 0; }
    }
    if (!m || m[1] + m[2] + m[3] !== want) continue;
    rows.push({ slip: want + '-' + Number(m[4]), state: o['진행상태'] || '', ref: o['주문No.'] || '', amount: o['주문금액'] || '', qty: o['주문수량합계'] || '' });
  }
  const done = rows.filter(x => x.state === '완료').length;
  return { ok: true, scan: true, rows, days, message: day + ' 이카운트 주문서 ' + rows.length + '장 읽음 · 완료 ' + done + '장',
    steps: [{ step: 'read', ok: true, detail: { pages: hit.pages, rows: rows.length, done } }] };
}

// ── 명령 하나: 잡기 → 날짜 맞추기 → 처리 → 단계 기록 → 끝 ──
async function rlRunOne(c, tab) {
  const client = rlClient();
  const cmd = (await rlRpc('fn_store_ec_cmd_claim', { p_id: c.id, p_client: client })).cmd;
  const log = (step, ok, detail) => rlRpc('fn_store_ec_cmd_log', { p_id: c.id, p_step: step, p_ok: ok, p_detail: detail }).catch(() => null);
  const m = /^(\d{4})(\d{2})(\d{2})-\d+$/.exec(cmd.slip || '');
  let r, back = null;
  if (!m) r = { ok: false, message: '전표 번호 모양이 아닙니다: ' + cmd.slip, steps: [] };
  else {
    const day = m[1] + '-' + m[2] + '-' + m[3];
    const from = cmd.kind === 'scan' && cmd.payload && /^\d{4}-\d{2}-\d{2}$/.test(cmd.payload.from || '') && cmd.payload.from < day ? cmd.payload.from : null; // 0.7.7 대조는 여러 날을 한 번에
    const d = await rlExec(tab.id, ecSetDate, from ? [day, from] : [day]);
    await log('date', !!d.ok, { range: d.range || null, message: d.ok ? null : d.message, tab: tab.id, research: d.same ? (d.redraw ? 'redraw' : 'waited') : null });
    if (!d.ok) r = { ok: false, message: '이카운트 주문서조회 기준일자를 ' + day + ' 로 맞추지 못했습니다: ' + (d.message || ''), steps: [] };
    else {
      if (cmd.kind === 'scan') r = await rlScanDay(tab.id, day); // 판매 완료 확인 — 그날 목록을 한 번에 (0.6.0)
      else {
        // 0.7.1 — 삭제 확인창은 이카운트 탭이 화면에 보일 때만 그려진다 → 삭제·수정 명령 동안만 그 탭을 앞으로 내고, 끝나면 보던 탭으로 돌아간다
        if (cmd.kind === 'remove' || cmd.kind === 'edit') {
          try {
            const [cur] = await chrome.tabs.query({ active: true, windowId: tab.windowId });
            if (cur && cur.id !== tab.id) { back = cur.id; await chrome.tabs.update(tab.id, { active: true }); await new Promise(res => setTimeout(res, 600)); await log('front', true, { tab: tab.id, back }); }
          } catch (e) { await log('front', false, { message: String(e && e.message || e) }); }
        }
        const lite = { kind: cmd.kind, slip: cmd.slip, queue: cmd.queue ? { cust: cmd.queue.cust, amount: cmd.queue.amount, channel: cmd.queue.channel, qty: cmd.queue.qty } : null, payload: cmd.payload || {} };
        try { r = await rlExec(tab.id, ecRunCmd, [lite]); }
        finally { if (back != null) { try { await chrome.tabs.update(back, { active: true }); } catch (e) { /* 보던 탭이 닫혔으면 그대로 */ } } }
      }
    }
  }
  for (const s of r.steps || []) await log(s.step, s.ok, s.detail);
  const row = r.row ? { cust: r.row['거래처명'], amount: r.row['주문금액'], qty: r.row['주문수량합계'], item: r.row['품목명(요약)'], state: r.row['진행상태'] } : null;
  const result = r.scan ? { scan: true, rows: r.rows, days: r.days || null, client } : { found: r.found, removed: r.removed, mismatch: r.mismatch || null, row, client, researched: r.researched, in_range: r.in_range };
  const f = await rlRpc('fn_store_ec_cmd_finish', { p_id: c.id, p_ok: !!r.ok, p_result: result, p_message: r.message || '' });
  const ap = f.cmd && f.cmd.result && f.cmd.result.applied; // 데이터센터가 반영한 것 (판매 완료 → 재고 차감)
  const apMsg = !ap ? '' : r.scan ? ' → 데이터센터 주문서 ' + ((ap.matched || 0) + (ap.missing || 0) + (ap.ref_diff || 0)) + '장 중 판매 완료 새로 ' + (ap.sold_new || 0) + ' · 진행중 ' + (ap.open || 0) + ((ap.missing || 0) ? ' · 목록에 없음 ' + ap.missing : '') + ((ap.ref_diff || 0) ? ' · 주문No. 다름 ' + ap.ref_diff : '')
    : ap.sold ? (ap.new ? ' → 판매 완료 확인 · 재고 차감' : ' → 판매 완료(이미 반영)') : '';
  return { id: c.id, kind: c.kind, slip: c.slip, ok: !!r.ok, message: (r.message || '') + apMsg, after: f.queue_after || null };
}

async function relayTick(opt) {
  const manual = !!(opt && opt.manual);
  if (RL.busy) return { busy: true };
  if (!manual && !(await rlAuto())) return { off: true };
  const lock = (await chrome.storage.session.get('relayLock')).relayLock;
  if (lock && Date.now() - lock < 8 * 60e3) return { busy: true };
  RL.busy = true; await chrome.storage.session.set({ relayLock: Date.now() });
  try {
    // 보낸 뒤 아직 판매 확인이 안 된 날이 있으면 데이터센터가 scan 명령을 만든다 (간격은 데이터센터 설정 · 이카운트에 로그인돼 있을 때만)
    // 0.8.0 — 로그인이 풀려 있어도 대조 요청은 만든다 (처리할 때 저절로 로그인)
    try { await rlRpc('fn_store_ec_scan_due', { p_client: rlClient() }); } catch (e) { /* 다음 번에 */ }
    let list;
    try { list = await rlRpc('fn_store_ec_cmd_list', { p_open: true, p_limit: 50 }); }
    catch (e) { return await rlState({ kind: 'bad', msg: String(e.message || e), pending: 0 }); }
    const todo = (list.rows || []).filter(c => c.status === 'pending').sort((a, b) => a.id - b.id);
    if (!todo.length) return await rlState({ kind: 'ok', msg: '대기 중인 요청 없음', pending: 0, me: list.me });
    const ot = await rlOrderTab();
    if (ot.err) { // 데이터센터에서도 보이게 명령마다 한 번만 남긴다
      for (const c of todo) if (!(c.log || []).some(l => l.step === 'wait_ec')) await rlRpc('fn_store_ec_cmd_log', { p_id: c.id, p_step: 'wait_ec', p_ok: false, p_detail: { message: ot.err } }).catch(() => null);
      return await rlState({ kind: 'bad', msg: ot.err + ' (대기 ' + todo.length + '건)', pending: todo.length, me: list.me });
    }
    await rlState({ kind: 'run', msg: todo.length + '건 처리 중…', pending: todo.length, me: list.me });
    const out = [];
    for (const c of todo) {
      await chrome.storage.session.set({ relayLock: Date.now() });
      try { out.push(await rlRunOne(c, ot.tab)); }
      catch (e) { out.push({ id: c.id, kind: c.kind, slip: c.slip, ok: false, message: String(e.message || e) }); }
    }
    const bad = out.filter(x => !x.ok).length;
    return await rlState({ kind: bad ? 'bad' : 'ok', msg: out.length + '건 처리 · 완료 ' + (out.length - bad) + '건' + (bad ? ' · 오류 ' + bad + '건' : '') + (manual ? ' (손으로 실행)' : ''), pending: 0, me: list.me, last: out, lastAt: Date.now() });
  } finally { RL.busy = false; await chrome.storage.session.remove('relayLock'); }
}
