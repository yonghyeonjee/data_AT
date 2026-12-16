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
