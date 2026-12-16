// 이카운트 탭(주문서조회 화면) 안에 넣어 돌리는 함수들.
// chrome.scripting.executeScript({func}) 로 넘기므로 바깥 변수를 쓰면 안 된다 — 함수 하나로 완결.
// 화면을 읽고 쪽 번호만 누른다. 저장·삭제 버튼은 건드리지 않는다.

/* eslint-disable no-unused-vars */
async function ecReadOrderList(opt) {
  const maxPages = (opt && opt.maxPages) || 80;
  const sleep = ms => new Promise(r => setTimeout(r, ms));
  const clean = s => String(s || '').replace(/\s+/g, ' ').trim();
  const visible = el => !!(el && el.getClientRects().length);
  const findTable = () => Array.from(document.querySelectorAll('table.table-list'))
    .filter(visible)
    .find(t => Array.from(t.querySelectorAll('thead th')).some(th => clean(th.textContent) === '일자-No.'));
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
