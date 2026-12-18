// 이카운트 탭(주문서조회 화면) 안에 넣어 돌리는 함수들.
// chrome.scripting.executeScript({func}) 로 넘기므로 바깥 변수를 쓰면 안 된다 — 함수 하나로 완결.
// 화면을 읽고 쪽 번호만 누른다. 저장·삭제 버튼은 건드리지 않는다.

/* eslint-disable no-unused-vars */
async function ecReadOrderList(opt) {
  const maxPages = (opt && opt.maxPages) || 80;
  // 탭이 뒤에 있어도 느려지지 않게 — 타이머 사슬을 끊고 잰다 (숨은 탭의 '연속 타이머 1분 묶기' 피함)
  const sleep = ms => new Promise(r => { const c = new MessageChannel(); c.port1.onmessage = () => setTimeout(r, ms); c.port2.postMessage(0); });
  const clean = s => String(s || '').replace(/\s+/g, ' ').trim();
  const visible = el => !!(el && el.getClientRects().length);
  // 내려 보면 머리줄만 든 떠 있는 표(같은 머리)가 하나 더 생긴다 — 본문 줄이 가장 많은 표를 고른다
  const findTable = () => Array.from(document.querySelectorAll('table.table-list')).filter(visible)
    .filter(t => Array.from(t.querySelectorAll('thead th')).some(th => clean(th.textContent) === '일자-No.'))
    .sort((x, y) => ((y.tBodies[0] && y.tBodies[0].rows.length) || 0) - ((x.tBodies[0] && x.tBodies[0].rows.length) || 0))[0];
  const say = msg => { try { chrome.runtime.sendMessage(Object.assign({ t: 'ecprog' }, msg)); } catch (e) { /* 진행 표시는 없어도 됨 */ } };

  let table = findTable();
  if (!table) return { found: false, where: location.pathname };
  const headers = Array.from(table.querySelectorAll('thead th')).map(th => clean(th.textContent));

  const readPage = () => {
    const t = findTable();
    if (!t || !t.tBodies[0]) return null;
    const out = [];
    for (const tr of Array.from(t.tBodies[0].rows)) {
      const cells = Array.from(tr.cells);
      if (cells.length < headers.length - 2) continue; // 합계 줄 등
      const o = {};
      headers.forEach((h, i) => { if (h) o[h] = clean(cells[i] ? cells[i].innerText : ''); });
      if (o['일자-No.']) out.push(o);
    }
    return out;
  };
  const pager = () => Array.from(document.querySelectorAll('.wrapper-pagination ul.pagination')).filter(visible)[0] || null;
  const curPage = () => {
    const p = pager(); if (!p) return 1;
    const li = p.querySelector('li.active');
    if (!li) return 1;
    const a = li.querySelector('a');
    const v = Number((a && a.getAttribute('data-role')) || clean(li.textContent));
    return isNaN(v) ? 1 : v;
  };
  const firstKey = () => { const r = readPage(); return r && r.length ? r[0]['일자-No.'] : ''; };
  const waitChange = async (beforeKey, beforePage) => {
    for (let i = 0; i < 100; i++) { // 최대 25초
      await sleep(250);
      const t = findTable(); if (!t) continue; // 다시 그리는 중
      const k = firstKey(), p = curPage();
      if (p !== beforePage && k && k !== beforeKey) { await sleep(150); return true; }
    }
    return false;
  };
  const clickRole = async role => {
    const p = pager(); if (!p) return false;
    const a = p.querySelector('a[data-role="' + role + '"]');
    if (!a) return false;
    const li = a.closest('li');
    if (li && /disabled/.test(li.className)) return false;
    const k = firstKey(), pg = curPage();
    a.click();
    return waitChange(k, pg);
  };

  const warn = [];
  // 1쪽부터
  if (curPage() !== 1) {
    const ok = (await clickRole('1')) || (await clickRole('first'));
    if (!ok) warn.push('1쪽으로 돌아가지 못해 ' + curPage() + '쪽부터 읽었습니다.');
  }
  const seen = new Set();
  const rows = [];
  let pages = 0;
  for (;;) {
    const r = readPage() || [];
    r.forEach(o => { const k = o['일자-No.']; if (!seen.has(k)) { seen.add(k); rows.push(o); } });
    pages++;
    say({ page: curPage(), pages, rows: rows.length });
    if (pages >= maxPages) { warn.push(maxPages + '쪽에서 멈췄습니다 (조회 기간을 줄이세요).'); break; }
    const next = curPage() + 1;
    let moved = await clickRole(String(next));
    if (!moved) {
      const p = pager();
      const hasNum = p && p.querySelector('a[data-role="' + next + '"]');
      if (hasNum) { warn.push(next + '쪽이 열리지 않아 거기서 멈췄습니다.'); break; }
      moved = await clickRole('next'); // 쪽 묶음 넘기기
      if (!moved) break; // 마지막 쪽
    }
  }
  // 보던 쪽으로 돌려 두지는 않는다(1쪽은 다시 누르면 됨)
  return { found: true, headers, rows, pages, warn, where: location.pathname };
}

// 데이터센터 탭(db.samsungat.co.kr — store·admin 아무 화면)에서 store 로그인 세션을 빌린다.
// store 는 이름+비밀번호로 로그인하면 dc_session 을 localStorage 에 두고 요청마다 x-dc-session 으로 보낸다.
function dcReadStore() {
  try {
    const tok = localStorage.getItem('dc_session') || '';
    const exp = Number(localStorage.getItem('dc_session_exp') || 0);
    const sc = localStorage.getItem('staff_code') || '';
    // 코드 로그인이면 staff_code = 숫자 코드, 세션 로그인이면 staff_code = 이름 (세션일 땐 코드로 쓰지 않는다)
    const code = !tok && /^\d{3,8}$/.test(sc) ? sc : '';
    return { token: tok, exp: exp, code: code, me: /^\d+$/.test(sc) ? '' : sc, path: location.pathname };
  } catch (e) { return { token: '', exp: 0, code: '', me: '', path: location.pathname }; }
}

// ── 명령 실행 (mvp_377 ec.slip_cmd) ── 이카운트 탭 안에서 돈다. 함수 하나로 완결.
// cmd = {kind:'check'|'remove'|'edit', slip:'20261216-27', queue:{cust, amount, remark}, payload:{force}}
// 돌려주는 것: {ok, steps:[{step, ok, detail}], row, message}
// 삭제는 '그 줄 하나만 체크 → [선택삭제] → 이카운트 확인창 [확인] → 목록에서 사라졌는지 다시 읽기'. 다른 줄은 건드리지 않는다.
async function ecRunCmd(cmd) {
  const steps = [];
  const log = (step, ok, detail) => steps.push({ step, ok, detail: detail || null });
  // 탭이 뒤에 있어도 느려지지 않게 — 타이머 사슬을 끊고 잰다 (숨은 탭의 '연속 타이머 1분 묶기' 피함)
  const sleep = ms => new Promise(r => { const c = new MessageChannel(); c.port1.onmessage = () => setTimeout(r, ms); c.port2.postMessage(0); });
  const clean = s => String(s || '').replace(/\s+/g, ' ').trim();
  const visible = el => !!(el && el.getClientRects().length);
  const num = s => { const t = String(s || '').replace(/[^0-9.-]/g, ''); if (!t) return null; const v = Number(t); return isNaN(v) ? null : v; }; // 빈 칸 = 모름(0 아님)
  // 내려 보면 머리줄만 든 떠 있는 표(같은 머리)가 하나 더 생긴다 — 본문 줄이 가장 많은 표를 고른다
  const findTable = () => Array.from(document.querySelectorAll('table.table-list')).filter(visible)
    .filter(t => Array.from(t.querySelectorAll('thead th')).some(th => clean(th.textContent) === '일자-No.'))
    .sort((x, y) => ((y.tBodies[0] && y.tBodies[0].rows.length) || 0) - ((x.tBodies[0] && x.tBodies[0].rows.length) || 0))[0];
  const fire = el => { // 이카운트 체크박스는 click() 만으로는 안 먹는다 — 마우스 이벤트를 차례로
    const r = el.getBoundingClientRect();
    const o = { bubbles: true, cancelable: true, view: window, clientX: r.x + r.width / 2, clientY: r.y + r.height / 2, button: 0 };
    el.dispatchEvent(new PointerEvent('pointerdown', o)); el.dispatchEvent(new MouseEvent('mousedown', o));
    el.dispatchEvent(new PointerEvent('pointerup', o)); el.dispatchEvent(new MouseEvent('mouseup', o));
    el.dispatchEvent(new MouseEvent('click', o));
  };
  const done = (ok, message, extra) => Object.assign({ ok, message, steps }, extra || {});
  const m = /^(\d{4})(\d{2})(\d{2})-(\d+)$/.exec(String(cmd && cmd.slip || ''));
  if (!m) return done(false, '전표 번호 모양이 아닙니다: ' + (cmd && cmd.slip));
  const key = m[1] + '/' + m[2] + '/' + m[3] + ' -' + Number(m[4]);

  // 0.7.1 — 앞 명령이 남긴 삭제 확인창(늦게 뜬 것)이 있으면 [취소]로 닫고 시작한다 (그대로 두면 사람이 [확인]을 눌러 지울 수 있다)
  const delDlg = () => Array.from(document.querySelectorAll('.modal, .ui-dialog, [role=dialog], .layer-pop, .alert-wrap')).filter(visible).find(e => /선택한 전표를 삭제/.test(e.innerText));
  const delCancel = async () => { const d = delDlg(); if (!d) return false; const no = Array.from(d.querySelectorAll('button')).filter(visible).find(b => clean(b.innerText) === '취소'); if (no) { fire(no); await sleep(800); } return true; };
  if (await delCancel()) log('stale_dialog', !delDlg(), { closed: !delDlg() });

  let table = findTable();
  if (!table) return done(false, '주문서조회 목록이 이 탭에 없습니다. 주문서조회를 열고 기준일자에 ' + key.slice(0, 10) + ' 이 들어가게 [검색]한 뒤 다시 실행하세요.', { noTable: true });
  const headers = Array.from(table.querySelectorAll('thead th')).map(th => clean(th.textContent));
  const ki = headers.indexOf('일자-No.');
  const rowsNow = () => { const t = findTable(); return t && t.tBodies[0] ? Array.from(t.tBodies[0].rows).filter(r => r.cells.length >= headers.length - 2) : []; };
  const keyOf = r => clean(r.cells[ki] && r.cells[ki].innerText);
  const objOf = r => { const o = {}; headers.forEach((h, i) => { if (h) o[h] = clean(r.cells[i] ? r.cells[i].innerText : ''); }); return o; };
  const pager = () => Array.from(document.querySelectorAll('.wrapper-pagination ul.pagination')).filter(visible)[0] || null;
  const curPage = () => { const p = pager(); const a = p && p.querySelector('li.active a'); const v = Number(a && a.getAttribute('data-role')); return v || 1; };
  const goPage = async role => {
    const p = pager(); const a = p && p.querySelector('a[data-role="' + role + '"]'); if (!a) return false;
    const li = a.closest('li'); if (li && /disabled/.test(li.className)) return false;
    const before = (rowsNow()[0] && keyOf(rowsNow()[0])) || '', pg = curPage(); a.click();
    for (let i = 0; i < 100; i++) { await sleep(250); const r = rowsNow(); if (curPage() !== pg && r.length && keyOf(r[0]) !== before) { await sleep(150); return true; } }
    return false;
  };
  const findRow = async () => { // 1쪽부터 그 줄이 있는 쪽까지
    if (curPage() !== 1) await goPage('1');
    for (let n = 0; n < 80; n++) {
      const hit = rowsNow().find(r => keyOf(r) === key); if (hit) return hit;
      if (!(await goPage(String(curPage() + 1))) && !(await goPage('next'))) return null;
    }
    return null;
  };

  // 0.7.3 — 목록이 예전에 읽은 것일 수 있다 → 못 찾으면 [검색(F8)]을 눌러 새로 읽고 한 번 더 찾는다
  const label = () => (Array.from(document.querySelectorAll('span,div,em,strong,p,li'))
    .filter(e => e.children.length === 0 && visible(e) && /^\d{4}\/\d{2}\/\d{2}\s*~\s*\d{4}\/\d{2}\/\d{2}$/.test(clean(e.innerText)))
    .map(e => clean(e.innerText).replace(/\s/g, ''))[0]) || '';
  const inRange = () => { const p = label().split('~'), d = key.slice(0, 10); return p.length === 2 && p[0] <= d && d <= p[1]; };
  const goBtn = () => Array.from(document.querySelectorAll('button')).filter(visible).find(e => /^검색\(F8\)$/.test(clean(e.innerText)));
  const research = async () => {
    let go = goBtn();
    if (!go) { const sb = document.querySelector('#search'); if (!sb) return false; fire(sb); for (let i = 0; i < 25 && !go; i++) { await sleep(200); go = goBtn(); } }
    if (!go) return false;
    const old = rowsNow(); old.forEach(r => { r.__dcOld = true; });
    fire(go);
    for (let i = 0; i < 60; i++) { // 새로 그려질 때까지 (최대 15초) — 빈 목록이었으면 2초는 기다린다
      await sleep(250);
      if (i >= (old.length ? 3 : 7) && findTable() && !rowsNow().some(r => r.__dcOld)) { await sleep(400); return true; }
    }
    return true;
  };
  let tr = await findRow(), re = null;
  if (!tr) { re = await research(); log('research', !!re, { range: label(), why: 'not_found' }); if (re) tr = await findRow(); }
  if (!tr) {
    log('find', false, { key, range: label() });
    if (cmd.kind === 'check') return done(true, '이카운트 목록에 ' + key + ' 이 없습니다' + (re && inRange() ? ' (새로 검색해도 없음)' : ''), { found: false, researched: !!re, in_range: inRange() }); // 0.7.5 — 데이터센터가 이 둘을 보고 '이카운트에서 지운 전표'로 취소한다
    // 새로 검색했고 기준일자 안인데도 없으면 이미 지워진 전표다 — 지운 것으로 끝낸다 (전엔 실패로 남아 데이터센터가 '전송됨' 그대로였다)
    if (re && inRange()) return done(true, '이카운트 목록에 ' + key + ' 이 없습니다 — 새로 검색해도 없어 이미 지워진 전표로 처리했습니다', { found: false, removed: true });
    return done(false, '이카운트 목록에 ' + key + ' 이 없습니다 (목록을 새로 읽지 못했거나 기준일자 밖 — 주문서조회에서 ' + key.slice(0, 10) + ' 로 [검색]한 뒤 다시 눌러 주세요)', { found: false });
  }
  const row = objOf(tr);
  // 데이터센터 기록과 같은 전표인지 (거래처 · 금액) — 다르면 지우지 않는다
  const q = cmd.queue || (cmd.payload && cmd.payload.expect) || {}; // 대기열에 없는 전표는 명령에 적은 거래처명과 비교
  const why = [];
  // 몰 주문은 이카운트 거래처가 몰(SSG · 11번가(주))이고 데이터센터 cust 는 구매자다 — 구매자 · 채널 · 거래유형 중 하나만 맞으면 같은 거래처로 본다 (0.5.2)
  const same = (a, b) => { a = clean(a); b = clean(b); return !!a && !!b && (a.startsWith(b) || b.startsWith(a)); };
  const ecCust = row['거래처명'];
  if (q.cust && ecCust && !same(ecCust, q.cust) && !same(ecCust, q.channel) && !(q.channel && same(row['거래유형'], q.channel)))
    why.push('거래처 ' + ecCust + ' ≠ ' + (q.channel ? q.channel + ' 주문' : q.cust));
  const eq = num(row['주문수량합계']);
  if (q.qty != null && eq != null && eq !== Number(q.qty)) why.push('수량 ' + row['주문수량합계'] + ' ≠ ' + Number(q.qty));
  const ea = num(row['주문금액']);
  if (q.amount != null && ea != null && ea !== Number(q.amount) && Math.abs(ea - Math.round(Number(q.amount) / 1.1)) > 1) why.push('금액 ' + row['주문금액'] + ' ≠ ' + q.amount);
  log('find', why.length === 0, { key, cust: row['거래처명'], amount: row['주문금액'], qty: row['주문수량합계'], item: row['품목명(요약)'], memo: row['특이사항'], state: row['진행상태'], mismatch: why });
  if (cmd.kind === 'check') return done(true, why.length ? '내용 다름: ' + why.join(' / ') : '이카운트에 있고 내용이 같습니다', { found: true, row, mismatch: why });
  if (why.length && !(cmd.payload && cmd.payload.force)) return done(false, '데이터센터 기록과 달라 지우지 않았습니다: ' + why.join(' / '), { found: true, row });

  // 그 줄 하나만 체크
  const checked = () => rowsNow().filter(r => { const c = r.querySelector('input[name=chkItem]'); return c && c.checked; });
  for (const r of checked()) fire(r.querySelector('input[name=chkItem]'));
  await sleep(200);
  fire(tr.querySelector('input[name=chkItem]'));
  await sleep(300);
  const ck = checked().map(keyOf);
  log('tick', ck.length === 1 && ck[0] === key, { checked: ck });
  if (!(ck.length === 1 && ck[0] === key)) { for (const r of checked()) fire(r.querySelector('input[name=chkItem]')); return done(false, '체크가 ' + key + ' 하나만 되지 않아 멈췄습니다 (' + ck.join(', ') + ')'); }

  const btn = Array.from(document.querySelectorAll('button')).filter(visible).find(b => clean(b.innerText) === '선택삭제');
  if (!btn) { fire(tr.querySelector('input[name=chkItem]')); return done(false, '[선택삭제] 버튼을 못 찾았습니다'); }
  btn.click();
  let dlg = null;
  for (let i = 0; i < 60 && !dlg; i++) { await sleep(250); dlg = delDlg(); }
  if (!dlg) { // 이카운트 탭이 화면에 안 보이면(다른 탭 뒤 · 창 최소화) 확인창이 그려지지 않는다 (12-18 확인)
    log('click_remove', false, { dialog: null, visible: document.visibilityState });
    await delCancel(); for (const r of checked()) fire(r.querySelector('input[name=chkItem]'));
    return done(false, '삭제 확인창이 뜨지 않았습니다 — 이카운트 창이 최소화돼 있거나 다른 창에 가려져 있으면 뜨지 않습니다. 이카운트 창을 화면에 띄워 두고 다시 [삭제]를 눌러 주세요');
  }
  // 확인창 안에는 안 보이는 [확인]이 하나 더 있다 — 보이는 것만 고르고 마우스 이벤트로 누른다 (click() 만으로는 안 먹었다 · 12-16)
  const okb = Array.from(dlg.querySelectorAll('button')).filter(visible).find(b => clean(b.innerText) === '확인');
  log('click_remove', !!okb, { button: '선택삭제', dialog: clean(dlg.innerText).slice(0, 80), answer: '확인' });
  if (!okb) return done(false, '확인창에 [확인] 버튼이 없습니다');
  fire(okb);
  // 목록이 다시 그려지고 그 줄이 사라질 때까지 (최대 20초)
  let gone = false, msg = '';
  for (let i = 0; i < 80; i++) {
    await sleep(250);
    const err = Array.from(document.querySelectorAll('.modal, .ui-dialog, [role=dialog], .layer-pop, .alert-wrap')).filter(visible).map(e => clean(e.innerText)).find(Boolean);
    if (err && i > 4) { msg = err.slice(0, 200); }
    const r = rowsNow();
    if (i > 4 && r.length && !r.some(x => keyOf(x) === key)) { gone = true; break; }
  }
  if (gone) { // 다른 쪽에 남아 있지 않은지 1쪽부터 한 번 더
    const again = await findRow();
    gone = !again;
  } else { // 0.7.3 — 20초 안에 목록이 안 바뀌었으면(느린 응답 · 숨은 탭) 새로 검색해서 정말 남아 있는지 본다
    const re2 = await research(); log('research', !!re2, { range: label(), why: 'verify' });
    if (re2 && inRange()) gone = !(await findRow());
  }
  log('verify', gone, { gone: gone ? key : null, rows: rowsNow().length, popup: msg || null });
  const okMsg = cmd.kind === 'edit' ? '이카운트 주문서 ' + key + ' 를 지웠습니다 — 데이터센터 주문서가 전송 대기로 돌아갑니다 (고친 뒤 다시 전송)' : '이카운트 주문서 ' + key + ' 삭제 확인';
  return done(gone, gone ? okMsg : '삭제 뒤에도 목록에 ' + key + ' 이 보입니다' + (msg ? ' · ' + msg : ''), { found: true, row, removed: gone });
}

// 주문서조회의 기준일자를 그날 하루로 맞추고 [검색(F8)] — 전표 번호의 날짜를 찾을 때 (확장이 저절로 부른다)
// 이카운트 날짜 칸은 React 칸이라 값만 넣으면 안 먹는다 → 원래 setter 로 넣고 추적값을 흔든 뒤 input 이벤트
async function ecSetDate(ymd, ymdFrom) { // 0.7.7 — ymdFrom 을 주면 그날부터 ymd 까지 (이카운트에 이미 있는 날 대조용)
  const clean = s => String(s || '').replace(/\s+/g, ' ').trim();
  const visible = el => !!(el && el.getClientRects().length);
  const sleep = ms => new Promise(r => { const c = new MessageChannel(); c.port1.onmessage = () => setTimeout(r, ms); c.port2.postMessage(0); });
  const fire = el => {
    const r = el.getBoundingClientRect();
    const o = { bubbles: true, cancelable: true, view: window, clientX: r.x + r.width / 2, clientY: r.y + r.height / 2, button: 0 };
    el.dispatchEvent(new PointerEvent('pointerdown', o)); el.dispatchEvent(new MouseEvent('mousedown', o));
    el.dispatchEvent(new PointerEvent('pointerup', o)); el.dispatchEvent(new MouseEvent('mouseup', o));
    el.dispatchEvent(new MouseEvent('click', o));
  };
  const hasList = () => Array.from(document.querySelectorAll('table.table-list')).filter(visible)
    .some(t => Array.from(t.querySelectorAll('thead th')).some(th => clean(th.textContent) === '일자-No.'));
  const sbtn = document.querySelector('#search');
  if (!hasList() || !sbtn) return { ok: false, noTable: true, message: '이 화면은 주문서조회가 아닙니다' };
  const setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set;
  const typeVal = (inp, v) => {
    inp.focus(); if (inp._valueTracker) inp._valueTracker.setValue('__'); setter.call(inp, v);
    inp.dispatchEvent(new Event('input', { bubbles: true })); inp.dispatchEvent(new Event('change', { bubbles: true }));
    inp.blur(); inp.dispatchEvent(new FocusEvent('focusout', { bubbles: true }));
  };
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(String(ymd || ''));
  if (!m) return { ok: false, message: '날짜 모양이 아닙니다: ' + ymd };
  const want = m[1] + '/' + m[2] + '/' + m[3];
  const mf = /^(\d{4})-(\d{2})-(\d{2})$/.exec(String(ymdFrom || '')) || m;
  const wantFrom = mf[1] + '/' + mf[2] + '/' + mf[3];
  const P = [[Number(mf[1]), Number(mf[2]), Number(mf[3])], [Number(m[1]), Number(m[2]), Number(m[3])]];
  const label = () => (Array.from(document.querySelectorAll('span,div,em,strong,p,li'))
    .filter(e => e.children.length === 0 && visible(e) && /^\d{4}\/\d{2}\/\d{2}\s*~\s*\d{4}\/\d{2}\/\d{2}$/.test(clean(e.innerText)))
    .map(e => clean(e.innerText).replace(/\s/g, ''))[0]) || '';
  // 0.7.1 — 날짜가 이미 그날이어도 목록은 예전에 읽은 것일 수 있다(방금 올린 전표가 안 보여 '목록에 없습니다' 로 나옴) → 그대로 두지 않고 다시 검색한다
  const same = label() === wantFrom + '~' + want;
  const listRows = () => Array.from(document.querySelectorAll('table.table-list')).filter(visible).flatMap(t => Array.from(t.querySelectorAll('tbody tr')));
  const days = () => Array.from(document.querySelectorAll('input#day')).filter(visible);
  if (days().length < 2) { fire(sbtn); for (let i = 0; i < 25 && days().length < 2; i++) await sleep(200); }
  if (days().length < 2) return { ok: false, message: '검색 칸이 열리지 않았습니다' };
  let g = days()[0]; while (g && g.querySelectorAll('input#day').length < 2) g = g.parentElement;
  const yb = Array.from(g.querySelectorAll('button[data-cid=year]')).filter(visible);
  const mb = Array.from(g.querySelectorAll('button[data-cid=month]')).filter(visible);
  const di = days();
  if (yb.length < 2 || mb.length < 2) return { ok: false, message: '기준일자 칸 모양이 예전과 다릅니다' };
  const pick = async (btn, txt) => {
    if (clean(btn.innerText) === txt) return true;
    fire(btn); let a = null;
    for (let i = 0; i < 15 && !a; i++) { await sleep(150); a = Array.from(document.querySelectorAll('a')).filter(visible).filter(e => clean(e.innerText) === txt).pop(); }
    if (!a) return false;
    fire(a); await sleep(250); return clean(btn.innerText) === txt;
  };
  for (let k = 0; k < 2 && !same; k++) {
    if (!(await pick(yb[k], String(P[k][0]))) || !(await pick(mb[k], P[k][1] + '월'))) return { ok: false, message: '기준일자의 연·월을 고르지 못했습니다' };
    typeVal(di[k], String(P[k][2]).padStart(2, '0')); await sleep(120);
  }
  // 0.7.8 — 검색하면 상태 탭이 [진행중]으로 돌아온다 → 완료·확인 전표가 목록에 없어 '목록에 없음'·판매 완료 미반영이 됐다. 읽기 전에 [전체] 탭으로 바꾼다
  const allTab = async () => {
    const find = () => Array.from(document.querySelectorAll('ul.nav.nav-tabs > li')).filter(visible).find(e => clean(e.innerText) === '전체');
    let li = find(); if (!li) return 'none';
    if (/(^|\s)active(\s|$)/.test(li.className)) return 'was';
    listRows().forEach(tr => { tr.__dcTab = true; });
    fire(li.querySelector('a') || li);
    for (let i = 0; i < 40; i++) {
      await sleep(200); li = find();
      if (li && /(^|\s)active(\s|$)/.test(li.className) && ((hasList() && !listRows().some(tr => tr.__dcTab)) || i >= 10)) { await sleep(400); return 'on'; }
    }
    return 'fail';
  };
  const go = Array.from(document.querySelectorAll('button')).filter(visible).find(e => /^검색\(F8\)$/.test(clean(e.innerText)));
  if (!go) return { ok: false, message: '[검색(F8)] 버튼을 못 찾았습니다' };
  if (same) listRows().forEach(tr => { tr.__dcOld = true; }); // 예전 줄 표시 — 새로 그려지면 사라진다
  fire(go);
  for (let i = 0; i < 80; i++) {
    await sleep(250);
    if (label() !== wantFrom + '~' + want) continue;
    if (!same) { await sleep(500); const tb = await allTab(); return { ok: true, range: wantFrom + ' ~ ' + want, tab: tb }; }
    // 같은 날 다시 검색: 목록이 새로 그려졌거나(예전 줄 없음 · 1초 뒤부터) 4초가 지나면 읽는다
    const fresh = hasList() && !listRows().some(tr => tr.__dcOld);
    if ((fresh && i >= 3) || i >= 15) { await sleep(500); const tb = await allTab(); return { ok: true, range: wantFrom + ' ~ ' + want, same: true, redraw: fresh, tab: tb }; }
  }
  return { ok: false, message: '기준일자가 ' + wantFrom + ' ~ ' + want + ' 로 바뀌지 않았습니다 (지금 ' + label() + ')' };
}

