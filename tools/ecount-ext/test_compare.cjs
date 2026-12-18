// node test_compare.cjs — 가짜 자료로 대조 규칙 확인
const C = require('./compare.js');
const assert = require('assert');
const ec = [
  { '일자-No.': '2026/12/11 -24', '주문No.': 'A100', '주문금액': '110,000', '주문수량합계': '1' }, // ok (VAT 포함 일치)
  { '일자-No.': '2026/12/11 -25', '주문No.': 'A101', '주문금액': '100,000', '주문수량합계': '2' }, // 공급가로 일치, 수량 다름
  { '일자-No.': '2026/12/12 -3',  '주문No.': 'A102', '주문금액': '5,000', '주문수량합계': '1' },   // dup_risk (DC ready)
  { '일자-No.': '2026/12/12 -4',  '주문No.': 'A103', '주문금액': '1,000', '주문수량합계': '1' },   // dup
  { '일자-No.': '2026/12/12 -5',  '주문No.': 'A103', '주문금액': '1,000', '주문수량합계': '1' },   // dup
  { '일자-No.': '2026/12/13 -1',  '주문No.': '',     '주문금액': '9,999', '주문수량합계': '1' },   // manual
  { '일자-No.': '2026/12/13 -2',  '주문No.': 'Z9',   '주문금액': '9,999', '주문수량합계': '1' },   // no_record
  { '일자-No.': '2026/12/13 -7',  '주문No.': 'A105', '주문금액': '3,300', '주문수량합계': '1' },   // void_left
  { '일자-No.': '2026/11/30 -1',  '주문No.': 'OLD',  '주문금액': '1', '주문수량합계': '1' },       // 기간 밖
].map(C.ecRow);
const dc = [
  { id: 1, io_date: '2026-12-11', order_no: 'A100', slip: '20261211-24', status: 'sent', amount: 110000, qty: 1 },
  { id: 2, io_date: '2026-12-11', order_no: 'A101', slip: '20261211-25', status: 'sent', amount: 110000, qty: 1 },
  { id: 3, io_date: '2026-12-12', order_no: 'A102', slip: null, status: 'ready', amount: 5000, qty: 1 },
  { id: 4, io_date: '2026-12-12', order_no: 'A104', slip: '20261212-9', status: 'sent', amount: 1000, qty: 1 }, // gone (읽은 날짜 안인데 없음 = 이카운트에서 지움)
  { id: 7, io_date: '2026-12-15', order_no: 'A106', slip: '20261215-1', status: 'sent', amount: 1000, qty: 1 }, // missing (12-15 는 못 읽음)
  { id: 8, io_date: '2026-12-12', order_no: 'A107', slip: '20261212-11', status: 'void', amount: 1000, qty: 1 }, // gone (DC 삭제 요청 · 이카운트에도 없음)
  { id: 5, io_date: '2026-12-13', order_no: 'A105', slip: '20261213-07', status: 'void', amount: 3300, qty: 1 },
  { id: 6, io_date: '2026-09-11', order_no: 'X', slip: '20260911-37', status: 'sent', amount: 1, qty: 1 },   // 기간 밖
];
const r = C.compare(ec, dc, { from: '2026-12-11', to: '2026-12-16' });
const st = s => r.items.filter(i => i.state === s);
assert.equal(C.parseSlip('2026/12/11 -24').key, '20261211-24');
assert.equal(C.normKey('20261213-07'), '20261213-7');
assert.equal(st('ok').length, 1);
assert.equal(st('diff').length, 1); assert.match(st('diff')[0].why.join(), /수량/);
assert.equal(st('dup_risk').length, 1);
assert.equal(st('dup').length, 1);
assert.equal(st('missing').length, 1); assert.equal(st('missing')[0].dc.id, 7);
assert.equal(st('gone').length, 2); assert.deepEqual(st('gone').map(i => i.dc.id).sort(), [4, 8]);
assert.match(st('gone').find(i => i.dc.id === 4).why.join(), /이카운트에서 삭제됨/);
assert.equal(st('void_left').length, 1);
assert.equal(st('no_record').length, 1, 'Z9 만 (중복 줄은 dup 으로만)');
assert.equal(st('manual').length, 1);
assert.equal(r.ecTotal, 8); assert.equal(r.dcTotal, 7);
assert.ok(r.warn.some(w => w.includes('2026-12-13 까지')));
const csv = C.toCsv(r); assert.ok(csv.split('\r\n').length === r.items.length + 1);
console.log('OK', JSON.stringify(r.counts));
