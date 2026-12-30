/**
 * 광고비 월별 보고(report_monthly) → 데이터센터  (ad_report_push.gs · 2026-12-30 · mvp_458)
 *
 * 잔디에서 /광고비 를 치면 데이터센터가 현황을 바로 답한다 (Edge Function ad-hook → core.f_ad_status).
 * 그 답의 재료가 이 스크립트가 1시간마다 보내 주는 report_monthly 줄이다.
 *
 * 넣는 곳: 시트 「홈페이지 문의_광고비」의 Apps Script 프로젝트(Naver_ad)에 **새 파일**로 붙여 넣는다.
 *   기존 파일(광고비 통합 관리 v2.gs)은 건드리지 않는다 — 이름이 겹치지 않게 전부 adPush / DC_AD_ 로 시작한다.
 *   ① DC_AD_KEY 채우기 (또는 프로젝트 설정 › 스크립트 속성 DC_AD_KEY)
 *   ② setupAdPushTrigger() 한 번 실행 → 1시간마다 pushAdReportToDc (이번 달 + 지난달)
 *   ③ pushAdReportAllToDc() 한 번 실행 → 시트에 있는 모든 달 (지난 달들은 안 바뀌므로 한 번이면 된다)
 *
 * 읽는 것: report_monthly 탭 (연월 · 순번 · 채널 · 유형 · 비용 · 클릭수 · 전환수 · 전환율 · 전환당 비용 · 전환매출액 · ROAS · 비고 · 생성시각)
 *          config 탭의 LAST_COLLECTED (네이버 자동 수집이 끝난 마지막 날) · '월별 보고' 탭 주소
 * 보내는 것: 달마다 한 번 public.fn_ad_report_ingest(p_key, p_ym, p_rows, p_meta) — 그 달 줄을 통째로 새로 받는다.
 * 쓰는 것 없음: 시트 값은 읽기만 한다. 잔디로 보내는 것도 없다.
 * 키는 core.api_key 'ad_report' 의 값 — 여기 말고 어디에도 적지 말 것 (이 파일은 공개 저장소에 있음).
 */
var DC_AD_URL      = 'https://wdahskrcpjooqhwwxjiu.supabase.co/rest/v1/rpc/';
var DC_AD_ANON     = 'sb_publishable_O74WxjCsacx4G7Dtemgvlw_M9_6VtlW';
var DC_AD_KEY      = 'PASTE_DC_KEY_HERE';       // core.api_key 'ad_report'
var DC_AD_SHEET_ID = 'PASTE_SHEET_ID_HERE';     // 시트에 붙은 스크립트면 안 채워도 된다
var DC_AD_TAB      = 'report_monthly';
var DC_AD_VIEW_TAB = '월별 보고';

function pushAdReportToDc()    { return adPushRun_(false); }   // 이번 달 + 지난달 (1시간마다)
function pushAdReportAllToDc() { return adPushRun_(true);  }   // 시트에 있는 모든 달 (한 번)

function setupAdPushTrigger() {
  ScriptApp.getProjectTriggers().forEach(function (t) {
    if (t.getHandlerFunction() === 'pushAdReportToDc') ScriptApp.deleteTrigger(t);
  });
  ScriptApp.newTrigger('pushAdReportToDc').timeBased().everyHours(1).create();
  Logger.log('1시간마다 pushAdReportToDc 를 돌립니다. 지금 한 번 보냅니다.');
  return pushAdReportToDc();
}

function adPushRun_(all) {
  var key = adPushKey_();
  var ss = adPushSs_();
  var sh = ss.getSheetByName(DC_AD_TAB);
  if (!sh) throw new Error(DC_AD_TAB + ' 탭이 없습니다');
  var v = sh.getDataRange().getDisplayValues();
  var now = new Date();
  var cur = Utilities.formatDate(now, 'Asia/Seoul', 'yyMM');
  var prev = Utilities.formatDate(new Date(now.getFullYear(), now.getMonth() - 1, 15), 'Asia/Seoul', 'yyMM');
  var by = {};
  for (var i = 1; i < v.length; i++) {
    var r = v[i], ym = String(r[0] || '').trim();
    if (!/^\d{4}$/.test(ym)) continue;
    if (!all && ym !== cur && ym !== prev) continue;
    if (!String(r[2] || '').trim()) continue;
    (by[ym] = by[ym] || []).push({
      seq: Number(String(r[1]).replace(/[^0-9]/g, '')) || (by[ym].length + 1),
      channel: String(r[2]).trim(), kind: String(r[3] || '').trim(),
      cost: String(r[4] || ''), clicks: String(r[5] || ''), conv: String(r[6] || ''), conv_amt: String(r[9] || ''),
      note: String(r[11] || '').slice(0, 300), built: String(r[12] || '')
    });
  }
  var meta = { sheet_url: adPushViewUrl_(ss) };
  var out = [];
  Object.keys(by).sort().forEach(function (ym) {
    var rows = by[ym].sort(function (a, b) { return a.seq - b.seq; });
    var m = { sheet_url: meta.sheet_url };
    if (ym === cur) m.last_collected = adPushConfig_(ss, 'LAST_COLLECTED');
    var res = adPushCall_('fn_ad_report_ingest', { p_key: key, p_ym: ym, p_rows: rows, p_meta: m });
    out.push(ym + ' ' + (res && res.ok ? rows.length + '줄' : '실패 ' + JSON.stringify(res)));
  });
  Logger.log(out.length ? '데이터센터로 보냄 — ' + out.join(' · ') : '보낼 달이 없습니다');
  return out;
}

function adPushKey_() {
  var k = DC_AD_KEY;
  if (!k || k === 'PASTE_DC_KEY_HERE') k = PropertiesService.getScriptProperties().getProperty('DC_AD_KEY') || '';
  if (!k) throw new Error('DC_AD_KEY 가 비어 있습니다 — 파일 위쪽 값 또는 스크립트 속성 DC_AD_KEY 를 채우세요');
  return k;
}

function adPushSs_() {
  var ss = SpreadsheetApp.getActiveSpreadsheet();
  if (ss) return ss;
  var id = DC_AD_SHEET_ID;
  if (!id || id === 'PASTE_SHEET_ID_HERE') id = PropertiesService.getScriptProperties().getProperty('DC_AD_SHEET_ID') || '';
  if (!id) throw new Error('시트를 찾지 못했습니다 — DC_AD_SHEET_ID 를 채우세요');
  return SpreadsheetApp.openById(id);
}

function adPushViewUrl_(ss) {
  var sh = ss.getSheetByName(DC_AD_VIEW_TAB);
  return ss.getUrl().replace(/\/edit.*$/, '') + '/edit' + (sh ? '#gid=' + sh.getSheetId() : '');
}

function adPushConfig_(ss, name) {
  var sh = ss.getSheetByName('config'); if (!sh) return '';
  var v = sh.getDataRange().getDisplayValues();
  for (var i = 0; i < v.length; i++) {
    if (String(v[i][0]).trim() !== name) continue;
    var m = String(v[i][1] || '').match(/(\d{4})\D+(\d{1,2})\D+(\d{1,2})/);     // 2026-12-29 · 2026. 12. 29 둘 다
    return m ? m[1] + '-' + ('0' + m[2]).slice(-2) + '-' + ('0' + m[3]).slice(-2) : '';
  }
  return '';
}

function adPushCall_(fn, body) {
  var res = UrlFetchApp.fetch(DC_AD_URL + fn, {
    method: 'post', contentType: 'application/json', payload: JSON.stringify(body), muteHttpExceptions: true,
    headers: { apikey: DC_AD_ANON, Authorization: 'Bearer ' + DC_AD_ANON }
  });
  var code = res.getResponseCode(), text = res.getContentText();
  if (code < 200 || code >= 300) throw new Error('데이터센터 ' + code + ' — ' + text.slice(0, 200));
  try { return JSON.parse(text); } catch (e) { return { ok: false, raw: text.slice(0, 200) }; }
}
