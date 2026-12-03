/**
 * ═══════════════════════════════════════════════════════════════════
 *  네이버 예약 확정 메일 (지메일) → Datacenter 방문 예약 명단   v1.2 (2026-12-03 · mvp_333 · mvp_341)
 *  ───────────────────────────────────────────────────────────────────
 *  네이버 예약이 보내는 "[네이버 예약] 삼성스토어 시흥 새로운 예약이 확정 되었습니다." 메일을
 *  받은편지함에서 찾아 Datacenter 로 보냅니다. Datacenter 가 본문을 읽어
 *  상담센터 홈 [방문 예약] · [디스플레이 관리] 명단에 올립니다.
 *     성함 · 예약상품 · 예약된 곳 · 신청일시 · 예약일시
 *  취소 메일('고객님이 예약을 취소하셨습니다')이 오면 그 예약은 명단에 '예약 취소' 로 표시되고 매장 화면에서 내려갑니다.
 *  확정·취소 때 잔디로 카드가 갑니다. 변경 메일은 아직 처리하지 않습니다(원문만 남김 — 실제 메일을 받아 본 뒤 만듭니다).
 *
 *  ▸ 예약 메일이 다른 지메일 계정으로 오면, 그 계정에서 이 계정으로 전달(자동 전달 또는 손으로 전달)해도 읽습니다.
 *  ▸ 이 스크립트는 메일 원문만 보냅니다. 본문을 푸는 일은 Datacenter 가 합니다 —
 *    네이버가 메일 모양을 바꿔도 이 파일을 다시 붙여넣을 필요가 없습니다.
 *  ▸ 메일 한 통(메시지 ID) 단위로 한 번만 반영됩니다. 다시 보내도 두 줄이 되지 않습니다.
 *  ▸ 1시간마다 최근 14일 메일을 Datacenter 와 대조해 빠진 것만 다시 보냅니다.
 *
 *  ▸ 설치 (예약 메일을 받는 지메일 계정으로 로그인한 상태에서)
 *    [방법 A — 권장] 견적문의 스크립트(gmail_inquiry)가 있는 Apps Script 프로젝트에 파일 추가
 *       1. script.google.com → 그 프로젝트 열기 → 파일 옆 [+] → 스크립트 → 이름 gmail_booking
 *       2. 이 파일 내용을 통째로 붙여넣고 저장 (키는 그 프로젝트의 DC_KEY 를 그대로 씁니다 — 넣을 것 없음)
 *       3. 함수 고르기에서 bookingRunOnce 실행 → 권한 승인 → 실행 로그에 "✅ 연결 정상"
 *       4. setupBookingTriggers 한 번 실행 (5분 수집 + 1시간 대조)
 *    [방법 B] 새 프로젝트로 따로 만들 때
 *       아래 BK_DC_KEY 에 견적문의 스크립트의 DC_KEY 값을 복사해 넣은 뒤 3 · 4 를 합니다.
 *
 *  ▸ 라벨 "DC예약" 은 표시용입니다(넘긴 메일). 라벨을 떼도 다시 들어가지 않습니다.
 *  ▸ 멈추려면 stopBookingTriggers 실행.
 * ═══════════════════════════════════════════════════════════════════ */

var BK_DC_URL   = 'https://wdahskrcpjooqhwwxjiu.supabase.co/rest/v1/rpc/';
var BK_DC_ANON  = 'sb_publishable_O74WxjCsacx4G7Dtemgvlw_M9_6VtlW';
var BK_DC_KEY   = 'PASTE_DC_KEY_HERE';     // 방법 A 면 그대로 둡니다 (같은 프로젝트의 DC_KEY 를 씀)
var BK_LABEL    = 'DC예약';
// 네이버가 직접 보낸 메일 + 다른 계정에서 전달(Fwd)한 메일(본문에 네이버 예약 주소가 남는다) 둘 다
var BK_QUERY    = 'in:anywhere -in:trash subject:"네이버 예약" {from:naverbooking_noreply@navercorp.com "naverbooking_noreply@navercorp.com"}';
var BK_MAX_THREADS = 100;
var BK_SENT_PROP = 'dc_booking_sent_ids';  // 보낸 메시지 ID (최근 400개)
var BK_SENT_KEEP = 400;
var BK_RAW_MAX   = 5000;                   // 본문 원문 최대 글자

/* ── 진입점 ─────────────────────────────────────────────── */
/* 5분 — 최근 3일 메일 중 아직 안 보낸 것 */
function collectBookings(){ bkSync_(3, false); }
/* 1시간 — 최근 14일 메일 ID 전부를 Datacenter 와 대조해 빠진 것만 다시 보냄 */
function recheckBookings(){ bkSync_(14, true); }

function bkSync_(days, askDc){
  var key = bkKey_();
  if(!key){ Logger.log('❌ 키가 없습니다 — BK_DC_KEY 에 견적문의 스크립트의 DC_KEY 값을 넣으세요'); return; }
  var threads = GmailApp.search(BK_QUERY + ' newer_than:' + days + 'd', 0, BK_MAX_THREADS);
  var msgs = [];
  threads.forEach(function(th){
    th.getMessages().forEach(function(m){ if(/네이버\s*예약/.test(String(m.getSubject() || ''))) msgs.push(m); });
  });
  var todo;
  if(askDc){
    var ids = msgs.map(function(m){ return m.getId(); });
    var chk = bkCall_('fn_booking_mail_check', { p_key: key, p_ids: ids });
    if(!chk || !chk.ok){ Logger.log('❌ 대조 실패 — 다음 시간에 다시'); return; }
    var missing = {}; (chk.missing || []).forEach(function(id){ missing[id] = true; });
    todo = msgs.filter(function(m){ return missing[m.getId()]; });
    Logger.log('🔎 최근 ' + days + '일 예약 메일 ' + ids.length + '통 대조 · Datacenter 에 없는 것 ' + todo.length + '통'
               + (todo.length ? ' → 보냅니다' : ''));
  } else {
    var sent = bkLoadSent_();
    todo = msgs.filter(function(m){ return !sent[m.getId()]; });
    if(!todo.length){ Logger.log('새 예약 메일 없음'); return; }
  }
  if(!todo.length) return;

  todo.sort(function(a, b){ return a.getDate() - b.getDate(); });   // 받은 순서대로
  var rows = todo.map(bkBuildRow_);
  var res = bkCall_('fn_booking_mail_ingest', { p_key: key, p_rows: rows });
  if(!res || !res.ok){ Logger.log('❌ Datacenter 전송 실패 — 보낸 것으로 적지 않습니다. 다음 실행에 다시 시도합니다.'); return; }

  var label = bkLabel_(BK_LABEL), sentNow = bkLoadSent_();
  todo.forEach(function(m){ sentNow[m.getId()] = 1; m.getThread().addLabel(label); });
  bkSaveSent_(sentNow);
  Logger.log('✅ 예약 메일 ' + rows.length + '통 보냄 · 명단에 새로 ' + res.inserted + ' · 손으로 넣은 줄에 붙임 ' + res.adopted
             + ' · 예약 취소 ' + (res.canceled || 0) + ' · 이미 있음 ' + res.duplicate + ' · 그 밖의 메일 ' + res.other + ' · 건너뜀 ' + res.skipped);
  (res.rows || []).forEach(function(r){
    Logger.log('   ' + bkResultKo_(r.result) + ' · ' + (r.name || '(이름 못 읽음)') + ' · ' + (r.day || '-') + ' ' + (r.time || '')
               + (r.product ? ' · ' + r.product : '') + (r.result === 'not_confirm' ? ' · ' + (r.subject || '') : ''));
  });
}

/* 처음 한 번 : 권한 승인 + 연결 확인 + 최근 14일 메일 반영 */
function bookingRunOnce(){
  var key = bkKey_();
  if(!key){ Logger.log('❌ 키가 없습니다 — BK_DC_KEY 에 견적문의 스크립트의 DC_KEY 값을 넣으세요'); return; }
  var st = bkCall_('fn_booking_mail_status', { p_key: key });
  if(st && st.ok) Logger.log('✅ 연결 정상 · 지금까지 받은 예약 메일 ' + st.mails + '통 · 명단의 네이버 예약 ' + st.bookings + '건 · 마지막 ' + (st.last || '-'));
  else { Logger.log('❌ 연결 실패 — 바로 위 로그를 보세요 (키가 맞지 않으면 401)'); return; }
  recheckBookings();
}

/* 자동 실행 — 5분(수집) + 1시간(대조). 한 번만 실행하면 됩니다. */
function setupBookingTriggers(){
  bkTrigger_('collectBookings', 5);
  bkTrigger_('recheckBookings', 60);
}
function bkTrigger_(fn, min){
  ScriptApp.getProjectTriggers().forEach(function(t){ if(t.getHandlerFunction() === fn) ScriptApp.deleteTrigger(t); });
  var tb = ScriptApp.newTrigger(fn).timeBased();
  if(min >= 60) tb.everyHours(Math.round(min / 60)); else tb.everyMinutes(min);
  tb.create();
  Logger.log('✅ ' + (min >= 60 ? Math.round(min / 60) + '시간' : min + '분') + '마다 ' + fn + ' 가 돕니다');
}
/* 자동 실행 끄기 (예약 메일 것만 — 견적문의 자동 실행은 건드리지 않습니다) */
function stopBookingTriggers(){
  var n = 0;
  ScriptApp.getProjectTriggers().forEach(function(t){
    if(t.getHandlerFunction() === 'collectBookings' || t.getHandlerFunction() === 'recheckBookings'){ ScriptApp.deleteTrigger(t); n++; }
  });
  Logger.log(n ? '멈췄습니다 (' + n + '개)' : '켜져 있던 자동 실행이 없습니다');
}

/* ── 메일 한 통 → 한 줄 (원문 그대로 · 풀기는 Datacenter) ─────────── */
function bkBuildRow_(msg){
  var plain = String(msg.getPlainBody() || '');
  if(plain.indexOf('예약번호') < 0 && plain.indexOf('예약자') < 0) plain = bkStrip_(msg.getBody() || '');
  return {
    msg_id: msg.getId(),
    received_at: msg.getDate().toISOString(),
    subject: String(msg.getSubject() || '').slice(0, 200),
    raw: plain.replace(/\r/g, '').slice(0, BK_RAW_MAX)
  };
}
/* HTML 본문 → 글자. 표 칸은 탭, 줄은 줄바꿈으로 */
function bkStrip_(s){
  return String(s || '').replace(/<(style|script)[\s\S]*?<\/\1>/gi, '')
    .replace(/<br\s*\/?>/gi, '\n').replace(/<\/t[dh]>/gi, '\t').replace(/<\/(tr|p|div|li|h\d|table)>/gi, '\n').replace(/<[^>]+>/g, '')
    .replace(/&nbsp;/g, ' ').replace(/&amp;/g, '&').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"')
    .replace(/[  ]+/g, ' ').replace(/[ \t]*\n[ \t]*/g, '\n').replace(/\n{2,}/g, '\n').trim();
}
function bkResultKo_(r){
  return ({ inserted: '명단에 올림', adopted: '손으로 넣은 줄에 붙임', duplicate_ref: '이미 있는 예약번호',
            canceled: '예약 취소로 표시', duplicate_cancel: '이미 취소로 표시된 예약', cancel_no_match: '취소 메일(명단에 없는 예약)',
            inserted_canceled: '명단에 올림(이미 취소된 예약)', not_confirm: '확정·취소가 아닌 메일(원문만 남김)',
            skipped: '건너뜀(예약 내용을 못 읽음)' })[r] || r;
}

/* ── 키 · 보낸 ID 기억 ───────────────────────────────────── */
function bkKey_(){
  if(BK_DC_KEY && BK_DC_KEY !== 'PASTE_DC_KEY_HERE') return BK_DC_KEY;
  try { if(typeof DC_KEY !== 'undefined' && DC_KEY && DC_KEY !== 'PASTE_DC_KEY_HERE') return DC_KEY; } catch(e){}
  return '';
}
function bkLoadSent_(){
  try { var s = PropertiesService.getScriptProperties().getProperty(BK_SENT_PROP); var arr = s ? JSON.parse(s) : [];
        var o = {}; arr.forEach(function(id){ o[id] = 1; }); return o; } catch(e){ return {}; }
}
function bkSaveSent_(o){
  var arr = Object.keys(o); if(arr.length > BK_SENT_KEEP) arr = arr.slice(arr.length - BK_SENT_KEEP);
  PropertiesService.getScriptProperties().setProperty(BK_SENT_PROP, JSON.stringify(arr));
}

/* ── Datacenter 호출 ───────────────────────────────────── */
function bkCall_(fn, body){
  var res;
  try {
    res = UrlFetchApp.fetch(BK_DC_URL + fn, {
      method: 'post', contentType: 'application/json',
      headers: { apikey: BK_DC_ANON, Authorization: 'Bearer ' + BK_DC_ANON },
      payload: JSON.stringify(body), muteHttpExceptions: true
    });
  } catch(e){ Logger.log('Datacenter ' + fn + ' 호출 실패: ' + e); return null; }
  var code = res.getResponseCode(), txt = res.getContentText();
  if(code !== 200){ Logger.log('Datacenter ' + fn + ' ' + code + ': ' + txt.slice(0, 300)); return null; }
  try { return JSON.parse(txt); } catch(e){ Logger.log('응답 파싱 실패'); return null; }
}
function bkLabel_(name){ return GmailApp.getUserLabelByName(name) || GmailApp.createLabel(name); }
