// 상담센터(store) 화면에 "이 PC 에 확장이 있다 · 몇 판이다 · 마지막으로 언제 확인했다" 를 알린다 (0.7.4)
// 화면은 <html data-dc-ext="0.7.4" data-dc-ext-relay='{"at":…}'> 를 읽는다. 계정·토큰 같은 값은 넣지 않는다.
(function () {
  const put = (st, auto) => {
    try {
      const d = document.documentElement;
      d.dataset.dcExt = chrome.runtime.getManifest().version;
      if (st || auto !== undefined) {
        const cur = (() => { try { return JSON.parse(d.dataset.dcExtRelay || '{}'); } catch (e) { return {}; } })();
        if (st) Object.assign(cur, { at: st.at || 0, kind: String(st.kind || ''), msg: String(st.msg || st.text || '').slice(0, 120), pending: st.pending || 0 });
        if (auto !== undefined) cur.auto = auto !== false;
        d.dataset.dcExtRelay = JSON.stringify(cur);
      }
      document.dispatchEvent(new CustomEvent('dc-ext'));
    } catch (e) { /* 확장을 새로고침하면 이 스크립트는 끊긴다 — 화면을 새로 고치면 다시 붙는다 */ }
  };
  put(null);
  try {
    chrome.storage.local.get(['relay', 'relayAuto']).then(r => put(r.relay || null, r.relayAuto));
    chrome.storage.onChanged.addListener((ch, area) => {
      if (area !== 'local') return;
      if (ch.relay) put(ch.relay.newValue || null);
      if (ch.relayAuto) put(null, ch.relayAuto.newValue);
    });
  } catch (e) { /* 저장소를 못 읽어도 버전은 알렸다 */ }
})();
