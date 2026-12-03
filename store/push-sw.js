/* 데이터센터 새 문의 알림 — 브라우저 알림 받기 (상담센터 사이드바 [새 문의 알림])
   서버(Edge Function push-notify)는 내용 없는 알림만 보낸다. 받으면 이 기기 토큰으로 fn_notify_feed 를 읽어
   가린 이름 · 문의 경로 · 관심 품목 · 담당을 띄운다. 토큰은 상담센터가 IndexedDB(dc_push · kv · token)에 넣는다.
   알림을 누르면 열려 있는 상담센터 창으로 가서 그 문의를 열고, 없으면 /store?c=번호 를 새로 연다. */
const SB = 'https://wdahskrcpjooqhwwxjiu.supabase.co';
const KEY = 'sb_publishable_O74WxjCsacx4G7Dtemgvlw_M9_6VtlW';
const ICON = '/favicon.ico';

function idb(){
  return new Promise((ok, no) => {
    const r = indexedDB.open('dc_push', 1);
    r.onupgradeneeded = () => r.result.createObjectStore('kv');
    r.onsuccess = () => ok(r.result);
    r.onerror = () => no(r.error);
  });
}
async function kvGet(k){
  const db = await idb();
  return new Promise(ok => {
    const q = db.transaction('kv').objectStore('kv').get(k);
    q.onsuccess = () => ok(q.result || null);
    q.onerror = () => ok(null);
  });
}

self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', e => e.waitUntil(self.clients.claim()));

self.addEventListener('push', e => e.waitUntil(onPush()));
async function onPush(){
  let items = [], more = 0;
  try{
    const tok = await kvGet('token');
    if(tok){
      const r = await fetch(SB + '/rest/v1/rpc/fn_notify_feed', {
        method: 'POST',
        headers: { apikey: KEY, Authorization: 'Bearer ' + KEY, 'Content-Type': 'application/json' },
        body: JSON.stringify({ p_token: tok })
      });
      const j = await r.json();
      if(j && j.ok){ items = j.items || []; more = j.more || 0; }
    }
  }catch(err){ /* 못 읽으면 아래 일반 알림 */ }
  if(!items.length){
    return self.registration.showNotification('새 문의가 들어왔습니다', { body: '상담센터에서 확인하세요', tag: 'dc-inbox', icon: ICON, data: { id: null } });
  }
  for(const it of items){
    const who = it.mine ? '내 담당' : (it.handler ? '담당 ' + it.handler : '미배정');
    await self.registration.showNotification('새 문의 · ' + (it.name ? it.name + ' 고객' : '이름 없는 고객'), {
      body: [it.src, it.item, who, it.at].filter(Boolean).join(' · '),
      tag: 'dc-' + it.id, icon: ICON, data: { id: it.id }
    });
  }
  if(more > 0){
    await self.registration.showNotification('새 문의 ' + more + '건 더', { body: '상담센터에서 확인하세요', tag: 'dc-more', icon: ICON, data: { id: null } });
  }
}

function isStore(u){
  try{ const p = new URL(u).pathname; return p === '/store' || p === '/store.html' || p === '/store/test/' || p === '/store/test/index.html'; }
  catch(err){ return false; }
}
self.addEventListener('notificationclick', e => {
  e.notification.close();
  const id = e.notification.data && e.notification.data.id;
  e.waitUntil((async () => {
    const cs = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    const c = cs.find(x => isStore(x.url));
    if(c){ try{ await c.focus(); }catch(err){} if(id) c.postMessage({ dcOpen: id }); return; }
    return self.clients.openWindow('/store' + (id ? '?c=' + id : ''));
  })());
});
