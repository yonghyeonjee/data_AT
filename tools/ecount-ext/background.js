// 확장 배경 — 아이콘을 누르면 체크 화면을 열고, 1분마다 데이터센터 명령을 받아 저절로 처리한다
importScripts('reader.js', 'eclogin.js', 'relay.js');

// 아이콘을 누르면 체크 화면을 연다 (이미 열려 있으면 그 탭으로)
chrome.action.onClicked.addListener(async () => {
  const url = chrome.runtime.getURL('check.html');
  const [tab] = await chrome.tabs.query({ url });
  if (tab) {
    await chrome.tabs.update(tab.id, { active: true });
    await chrome.windows.update(tab.windowId, { focused: true });
  } else {
    await chrome.tabs.create({ url });
  }
});

// 1분마다 (크롬이 켜져 있으면 확장 창이 닫혀 있어도)
const ensureAlarm = async () => { if (!(await chrome.alarms.get('relay'))) chrome.alarms.create('relay', { periodInMinutes: 1, delayInMinutes: 0.2 }); };
chrome.runtime.onInstalled.addListener(ensureAlarm);
chrome.runtime.onStartup.addListener(ensureAlarm);
ensureAlarm();
chrome.alarms.onAlarm.addListener(a => { if (a.name === 'relay') relayTick({ manual: false }).catch(() => null); });

// 확장 창의 [지금 처리] · 상태 묻기
chrome.runtime.onMessage.addListener((m, sender, reply) => {
  if (!m || sender.id !== chrome.runtime.id) return false;
  if (m.t === 'relayNow') { relayTick({ manual: true }).then(r => reply(r), e => reply({ kind: 'bad', msg: String(e.message || e) })); return true; }
  return false;
});
