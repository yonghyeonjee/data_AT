/**
 * 예전 구글 시트 수집(Apps Script 프로젝트 shoplinker_api_input)에 넣은 고정 IP 중계 부분 — 사본 (2026-12-29)
 *
 * 이 파일은 기록용입니다. 실제 코드는 Apps Script 편집기에 있고, 전체 코드는 고객사 코드가 들어 있어 저장소에 두지 않습니다.
 * 키는 여기에도 편집기 코드에도 없습니다 — [프로젝트 설정] > [스크립트 속성] SL_RELAY_URL 에만 둡니다
 * (값 = https://<호스팅>/sl_relay.php?k=<키> · GitHub Secrets 의 SL_RELAY_URL 과 같은 값).
 *
 * 같이 바꾼 것 (이 파일 밖):
 *   SL.TRIGGER_HOURS: [13, 23] → [0]            (매일 00시 한 번 · 바꾸면 slInstallTriggers 다시 실행)
 *   slSyncAll 의 DONE 줄 비고: '중계 ' + SL_VIA.relay + '회 · 직접 ' + SL_VIA.direct + '회'
 */

function fetchRaw_(params, mode) {
  let f = null, itemUrl;
  if (mode === 'drive') { f = slMakeReqFile_(params); itemUrl = f.url; }
  else itemUrl = reqXmlUrl_(params);
  try {
    const relay = slRelay_();
    if (relay) {
      const viaRelay = slRelayFetch_(relay, itemUrl);
      if (viaRelay) { SL_VIA.relay++; return viaRelay; }
    }
    SL_VIA.direct++;
    return UrlFetchApp.fetch(SL.BASE + '?iteminfo_url=' + encodeURIComponent(itemUrl),
                             { method: 'get', muteHttpExceptions: true, followRedirects: true });
  } finally { if (f) { try { f.file.setTrashed(true); } catch (ignore) {} } }
}

const SL_RELAY_PROBE = 'https://samsungat.gabia.io/sl_relay.php';
const SL_VIA = { relay: 0, direct: 0, warned: false };

function slRelay_() {
  const raw = String(PropertiesService.getScriptProperties().getProperty('SL_RELAY_URL') || '').trim();
  if (!raw) return null;
  const m = raw.match(/^(https:\/\/[^?#\s]+)\?(?:[^#\s]*&)?k=([^&#\s]+)/);
  if (!m) throw new Error('스크립트 속성 SL_RELAY_URL 모양이 잘못됐습니다 (주소?k=키)');
  return { url: m[1], key: decodeURIComponent(m[2]) };
}

function slRelayPost_(url, key, form) {
  const payload = {}, headers = {};
  Object.keys(form).forEach(function (k) { payload[k] = form[k]; });
  if (key) { payload.k = key; headers['X-SL-Key'] = key; }
  return UrlFetchApp.fetch(url, { method: 'post', payload: payload, headers: headers,
                                  muteHttpExceptions: true, followRedirects: false });
}

function slRelayMark_(res) {
  const h = res.getHeaders() || {};
  return Object.keys(h).some(function (k) { return String(k).toLowerCase() === 'x-sl-relay'; });
}

/** 중계로 한 번 부른다. 중계가 답하면 그 응답(샵링커 응답 그대로), 중계가 죽었으면 null (직접 호출로 대신). 키 틀림은 오류. */
function slRelayFetch_(relay, itemUrl) {
  let res = null, why = '';
  try {
    const u = Utilities.base64EncodeWebSafe(itemUrl, Utilities.Charset.UTF_8).replace(/=+$/, '');
    res = slRelayPost_(relay.url, relay.key, { mode: 'fetch', u: u });
  } catch (e) { why = e.message; }
  if (res) {
    if (slRelayMark_(res)) return res;
    const code = res.getResponseCode();
    if (code === 403) throw new Error('중계 키가 맞지 않습니다 — 스크립트 속성 SL_RELAY_URL 의 k 값을 확인하세요');
    why = 'HTTP ' + code + (code >= 300 && code < 400 ? ' (호스팅 방화벽이 요청을 다른 주소로 넘김)' : '');
  }
  if (!SL_VIA.warned) {
    SL_VIA.warned = true;
    log_('RELAY', '', '', 0, 0, 0, '중계 실패 → 직접 호출로 대신: ' + String(why).substring(0, 120));
  }
  return null;
}

/** 중계 점검 — 편집기에서 직접 실행한다. 고객 정보·키는 찍지 않는다. */
function slRelayCheck() {
  const relay = slRelay_();
  if (!relay) {
    const res = slRelayPost_(SL_RELAY_PROBE, '', { mode: 'ip' });
    const code = res.getResponseCode();
    Logger.log('스크립트 속성 SL_RELAY_URL 없음 — 지금은 샵링커를 직접 부릅니다.');
    Logger.log('호스팅 도달 시험(키 없이): HTTP ' + code + ' · ' + res.getContentText().substring(0, 60).replace(/\s+/g, ' '));
    Logger.log(code === 403 ? '→ 구글에서 보낸 요청이 호스팅까지 닿습니다 (키만 넣으면 됩니다).'
                            : '→ 403 forbidden 이 아니면 호스팅 방화벽이 막은 것일 수 있습니다.');
    return;
  }
  const ip = slRelayPost_(relay.url, relay.key, { mode: 'ip' });
  Logger.log('① 나가는 IP: HTTP ' + ip.getResponseCode() + ' · ' + ip.getContentText().substring(0, 60));
  const ping = slRelayPost_(relay.url, relay.key, { mode: 'ping' });
  Logger.log('② 중계 → 샵링커: HTTP ' + ping.getResponseCode() + ' · ' + ping.getContentText().substring(0, 100));
  SL_VIA.relay = 0; SL_VIA.direct = 0;
  const mode = PropertiesService.getScriptProperties().getProperty('SL_MODE') || 'url';
  const res = fetchRaw_(sampleParams_(), mode);
  const text = res.getContentText('EUC-KR');
  Logger.log('③ 주문 조회 한 번: HTTP ' + res.getResponseCode()
             + ' · 샵링커 XML ' + (text.indexOf('<Shoplinker') !== -1 ? '맞음' : '아님')
             + ' · 주문 ' + (text.split('<order>').length - 1) + '건'
             + ' · 중계 ' + SL_VIA.relay + '회 · 직접 ' + SL_VIA.direct + '회');
}
