// 이카운트 주문서조회 줄 ↔ 데이터센터 주문서 대기열(ec.order_queue) 대조
// 브라우저(check.js)와 node 테스트(test_compare.mjs)가 같이 쓴다. DOM·통신 없음.
(function (root) {
  'use strict';

  // '2026/12/11 -24' → { key:'20261211-24', date:'2026-12-11' }
  function parseSlip(s) {
    const m = String(s || '').replace(/\s+/g, '').match(/^(\d{4})[\/.\-](\d{1,2})[\/.\-](\d{1,2})-(\d+)$/);
    if (!m) return null;
    const mm = m[2].padStart(2, '0'), dd = m[3].padStart(2, '0');
    return { key: m[1] + mm + dd + '-' + Number(m[4]), date: m[1] + '-' + mm + '-' + dd };
  }
  // 데이터센터 slip '20260911-37' 도 같은 꼴로
  function normKey(s) {
    const m = String(s || '').replace(/\s+/g, '').match(/^(\d{8})-0*(\d+)$/);
    return m ? m[1] + '-' + Number(m[2]) : null;
  }
  function num(v) {
    if (v == null) return null;
    const t = String(v).replace(/[,\s원]/g, '');
    if (t === '' || isNaN(Number(t))) return null;
    return Number(t);
  }
  function normNo(s) { return String(s || '').trim(); }

  // 금액: 데이터센터 amount 는 부가세 포함(qty × 단가). 이카운트 주문금액이
  // 부가세 포함이든 공급가든 맞으면 같은 것으로 본다(±2원).
  function amountOk(ec, dc) {
    if (ec == null || dc == null) return true; // 한쪽 값이 없으면 판정 안 함
    if (Math.abs(ec - dc) <= 2) return true;
    if (Math.abs(ec - Math.round(dc / 1.1)) <= 2) return true;
    return false;
  }

  // 이카운트 화면 한 줄(머리글 → 값) → 대조용 줄
  function ecRow(obj) {
    const sl = parseSlip(obj['일자-No.']);
    return {
      key: sl ? sl.key : null,
      date: sl ? sl.date : null,
      slip: obj['일자-No.'] || '',
      orderNo: normNo(obj['주문No.']),
      amount: num(obj['주문금액']),
      qty: num(obj['주문수량합계']),
      kind: obj['거래유형'] || '',
      state: obj['진행상태'] || '',
      cust: obj['거래처명'] || '',
      item: obj['품목명(요약)'] || '',
      emp: obj['영업담당'] || ''
    };
  }

  const LABEL = {
    ok: '맞음',
    missing: '이카운트에 없음',
    gone: '삭제됨',
    diff: '내용 다름',
    dup: '주문No. 중복',
    dup_risk: '중복 위험',
    void_left: '취소했는데 남아 있음',
    no_record: '데이터센터에 기록 없음',
    manual: '직접 입력(주문No. 없음)'
  };
  const ORDER = ['missing', 'dup_risk', 'dup', 'void_left', 'diff', 'no_record', 'gone', 'ok', 'manual'];

  // ecRows: ecRow() 결과 배열 · dcRows: fn_order_queue rows · range {from,to} 'YYYY-MM-DD'
  function compare(ecRows, dcRows, range) {
    const from = range && range.from, to = range && range.to;
    const inRange = d => d && (!from || d >= from) && (!to || d <= to);
    const ec = ecRows.filter(r => r.key && inRange(r.date));
    const byKey = new Map(), byNo = new Map();
    ec.forEach(r => {
      byKey.set(r.key, r);
      if (r.orderNo) { if (!byNo.has(r.orderNo)) byNo.set(r.orderNo, []); byNo.get(r.orderNo).push(r); }
    });
    const used = new Set();
    // 이카운트에서 읽은 날짜 범위 — 이 안에 있어야 할 전표가 안 보이면 '삭제됨'으로 본다 (0.7.2)
    const ecDates = ec.map(r => r.date).sort();
    const seen = d => ecDates.length && d >= ecDates[0] && d <= ecDates[ecDates.length - 1];
    const items = [];
    const push = (state, o) => items.push(Object.assign({ state, label: LABEL[state] }, o));

    const dc = (dcRows || []).filter(q => inRange(String(q.io_date || '').slice(0, 10)));
    dc.forEach(q => {
      const key = normKey(q.slip);
      const no = normNo(q.order_no);
      const base = { dc: q, dcKey: key, orderNo: no };
      if (q.status === 'sent') {
        let e = key ? byKey.get(key) : null;
        if (!e) {
          // 전표번호로 못 찾으면 주문No. 로 한 번 더
          const cand = no ? (byNo.get(no) || []).filter(r => !used.has(r)) : [];
          if (cand.length) {
            e = cand[0]; used.add(e);
            push('diff', Object.assign(base, { ec: e, why: ['전표번호 다름 (데이터센터 ' + (q.slip || '없음') + ' · 이카운트 ' + e.key + ')'] }));
            return;
          }
          // 전표번호는 이카운트가 받아서 준 번호 — 그 날짜를 읽었는데 없으면 이카운트에서 지운 것
          const kd = key ? key.slice(0, 4) + '-' + key.slice(4, 6) + '-' + key.slice(6, 8) : null;
          if (key && seen(kd)) {
            push('gone', Object.assign(base, { why: ['이카운트에서 삭제됨 — 이카운트가 받은 전표 ' + q.slip + ' 가 지금 목록에 없음 (데이터센터 삭제 요청 없이 이카운트에서 직접 지움 · 데이터센터 주문서는 아직 보냄 상태)'] }));
            return;
          }
          push('missing', Object.assign(base, { why: ['데이터센터는 보냈다고 기록(' + (q.slip || '전표번호 없음') + ')했는데 이카운트 목록에 없음' + (key ? ' — 이카운트에서 그 날짜를 못 읽음 (조회 기간을 넓히세요)' : '')] }));
          return;
        }
        used.add(e);
        const why = [];
        if (no && e.orderNo && e.orderNo !== no) why.push('주문No. 다름 (이카운트 ' + (e.orderNo || '비어 있음') + ')');
        if (!amountOk(e.amount, Number(q.amount))) why.push('금액 다름 (데이터센터 ' + fmt(q.amount) + ' · 이카운트 ' + fmt(e.amount) + ')');
        if (e.qty != null && q.qty != null && Math.abs(e.qty - Number(q.qty)) > 0.001) why.push('수량 다름 (데이터센터 ' + q.qty + ' · 이카운트 ' + e.qty + ')');
        push(why.length ? 'diff' : 'ok', Object.assign(base, { ec: e, why }));
      } else if (q.status === 'void') {
        const e = key ? byKey.get(key) : null;
        if (e) { used.add(e); push('void_left', Object.assign(base, { ec: e, why: ['데이터센터에서 취소한 주문서가 이카운트에 남아 있음'] })); }
        else if (key) push('gone', Object.assign(base, { why: ['삭제함 — 데이터센터에서 취소·삭제 요청한 전표 ' + q.slip + ' 가 이카운트에도 없음'] }));
      } else {
        // ready · failed · sending 등 — 이카운트에 같은 주문No. 가 있으면 다시 보내면 두 장이 된다
        const cand = no ? (byNo.get(no) || []) : [];
        if (cand.length) {
          cand.forEach(r => used.add(r));
          push('dup_risk', Object.assign(base, { ec: cand[0], why: ['데이터센터 상태 ' + q.status + ' 인데 이카운트에 이미 있음 (' + cand.map(r => r.key).join(', ') + ') — 다시 보내지 말 것'] }));
        }
      }
    });

    // 같은 주문No. 가 이카운트에 두 장 이상
    byNo.forEach((rows, no) => {
      if (rows.length > 1) rows.forEach(r => used.add(r));
      if (rows.length > 1) push('dup', { orderNo: no, ec: rows[0], ecAll: rows, why: ['이카운트에 같은 주문No. ' + rows.length + '장: ' + rows.map(r => r.key).join(', ')] });
    });

    // 데이터센터와 안 맞춰진 이카운트 줄
    ec.forEach(r => {
      if (used.has(r)) return;
      if (r.orderNo) push('no_record', { ec: r, orderNo: r.orderNo, why: ['주문No. 는 있는데 데이터센터 대기열에 기록 없음'] });
      else push('manual', { ec: r, why: [] });
    });

    const counts = {};
    ORDER.forEach(s => counts[s] = 0);
    items.forEach(i => counts[i.state]++);
    items.sort((a, b) => ORDER.indexOf(a.state) - ORDER.indexOf(b.state) ||
      String((a.ec && a.ec.key) || a.dcKey || '').localeCompare(String((b.ec && b.ec.key) || b.dcKey || '')));

    // 이카운트에서 읽은 날짜 범위가 기간을 덮는지
    const dates = ecRows.map(r => r.date).filter(Boolean).sort();
    const span = dates.length ? { min: dates[0], max: dates[dates.length - 1] } : null;
    const warn = [];
    if (!span) warn.push('이카운트에서 읽은 줄이 없습니다.');
    else {
      if (from && span.min > from) warn.push('이카운트 목록이 ' + span.min + ' 부터라 ' + from + ' ~ ' + span.min + ' 사이는 못 봤을 수 있습니다 (이카운트 조회 기간을 넓히세요).');
      if (to && span.max < to) warn.push('이카운트 목록이 ' + span.max + ' 까지라 그 뒤 ~ ' + to + ' 는 못 봤을 수 있습니다.');
    }
    return { items, counts, span, warn, ecTotal: ec.length, dcTotal: dc.length };
  }

  function fmt(n) { return n == null || n === '' || isNaN(Number(n)) ? '-' : Number(n).toLocaleString('ko-KR'); }

  function toCsv(res) {
    const head = ['판정', '이카운트 일자-No.', '데이터센터 전표번호', '주문No.', '데이터센터 상태', '데이터센터 금액', '이카운트 금액', '데이터센터 수량', '이카운트 수량', '이카운트 진행상태', '거래유형', '내용'];
    const esc = v => { const s = v == null ? '' : String(v); return /[",\n]/.test(s) ? '"' + s.replace(/"/g, '""') + '"' : s; };
    const lines = [head.join(',')];
    res.items.forEach(i => {
      const e = i.ec || {}, q = i.dc || {};
      lines.push([i.label, e.key || '', i.dcKey || '', i.orderNo || '', q.status || '', q.amount == null ? '' : q.amount, e.amount == null ? '' : e.amount,
        q.qty == null ? '' : q.qty, e.qty == null ? '' : e.qty, e.state || '', e.kind || '', (i.why || []).join(' / ')].map(esc).join(','));
    });
    return '﻿' + lines.join('\r\n');
  }

  const api = { parseSlip, normKey, num, ecRow, compare, toCsv, LABEL, ORDER, fmt };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  else root.EcCompare = api;
})(typeof self !== 'undefined' ? self : this);
