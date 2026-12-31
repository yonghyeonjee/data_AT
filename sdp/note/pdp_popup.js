/* ===== 삼세페 상품 상세 팝업 (2026-12-31 · 시흥몰) =====
   사용자: "상세페이지에 '지금 연간 가장 큰 행사인 삼세페 행사인 걸 아시나요? 매장으로 문의주세요' 이미지 팝업 · 모바일에서도 쉽게 닫게"
   - 부르는 곳: sdp/note/goods_note.js (GOODS_NOTE_CONFIG.mall === 'sh' 일 때만) — 고도몰 스킨은 고치지 않음
   - 기간: 2027-01-01 0시 ~ 2027-02-15 24시 (KST) · 미리 보기 = 주소 끝 ?ssfpop=on · 끄기 = ?ssfpop=off
   - 한 번 닫으면 그 창(탭)을 닫을 때까지 다시 안 뜸(sessionStorage) · [오늘 하루 보지 않기] = 그 기기에서 오늘(KST)만 안 뜸(localStorage)
   - 닫기 칸은 빈 div — 글자·✕ 는 CSS 가 그림 · 위 흰 띠는 안 눌리고 ✕ 칸(40x40)만 눌림
   - 그림 = deploy/banner/samsefe_pdp_pop.jpg (1000x1250 · 원본 Downloads/삼세페_2주년_행운권_이미지/상세팝업_삼세페문의_1231/제작소스/pop.html) */
(function () {
  'use strict';
  var FROM = Date.parse('2027-01-01T00:00:00+09:00'), TO = Date.parse('2027-02-16T00:00:00+09:00');
  var IMG = 'https://db.samsungat.co.kr/deploy/banner/samsefe_pdp_pop.jpg';
  var LINK = 'https://www.samsungsh.co.kr/main/html.php?htmid=service/SamSungSubscription.html&evt=samsefe&from=pdp-popup&utm_source=samsungsh&utm_medium=popup&utm_campaign=2701_samsefe_sh&utm_content=pdp_popup';
  var q = location.search, now = Date.now(), force = /[?&]ssfpop=on(&|$)/.test(q);
  if (/[?&]ssfpop=off(&|$)/.test(q)) return;
  if (!force && (now < FROM || now >= TO)) return;
  if (document.getElementById('ssfPop')) return;
  var today = new Date(now + 9 * 3600e3).toISOString().slice(0, 10);
  function get(st, k) { try { return window[st].getItem(k); } catch (e) { return null; } }
  function set(st, k, v) { try { window[st].setItem(k, v); } catch (e) {} }
  if (!force && (get('localStorage', 'ssfpop_hide') === today || get('sessionStorage', 'ssfpop_seen') === '1')) return;

  var CSS = '.ssfpop{position:fixed;inset:0;z-index:2147483000;display:flex;align-items:center;justify-content:center;background:rgba(10,30,40,.55);padding:16px}' +
    '.ssfpop-box{position:relative;width:min(340px,86vw);border-radius:14px;overflow:hidden;background:#0B4766;box-shadow:0 18px 50px rgba(0,0,0,.35)}' +
    '.ssfpop-top{display:flex;justify-content:flex-end;align-items:center;height:40px;background:#fff;pointer-events:none}' +
    '.ssfpop-top .ssfpop-x2{pointer-events:auto;width:40px;height:40px;display:flex;align-items:center;justify-content:center;cursor:pointer;-webkit-tap-highlight-color:transparent}' +
    '.ssfpop-top .ssfpop-x2:before{content:"\\2715";font:700 20px/1 Arial,sans-serif;color:#123F58}' +
    '.ssfpop-img{display:block}.ssfpop-img img{display:block;width:100%;height:auto}' +
    '.ssfpop-bar{display:flex;height:44px;background:#0B4766}' +
    '.ssfpop-bar>div{flex:1;display:flex;align-items:center;justify-content:center;cursor:pointer;color:#fff;font:600 14px/1 "Pretendard","Noto Sans KR",sans-serif;-webkit-tap-highlight-color:transparent}' +
    '.ssfpop-today{border-right:1px solid rgba(255,255,255,.2);color:rgba(255,255,255,.8)!important}' +
    '.ssfpop-today:before{content:"\\C624\\B298  \\D558\\B8E8  \\BCF4\\C9C0  \\C54A\\AE30"}' +
    '.ssfpop-x:before{content:"\\B2EB\\AE30  \\2715"}' +
    '.ssfpop-bar>div:active,.ssfpop-top .ssfpop-x2:active{background:rgba(0,0,0,.06)}';

  function show() {
    if (document.getElementById('ssfPop')) return;
    var st = document.createElement('style'); st.id = 'ssfPopCss'; st.textContent = CSS; (document.head || document.documentElement).appendChild(st);
    var w = document.createElement('div');
    w.id = 'ssfPop'; w.className = 'ssfpop'; w.setAttribute('role', 'dialog'); w.setAttribute('aria-modal', 'true'); w.setAttribute('aria-label', '삼세페 매장 문의 안내');
    w.innerHTML = '<div class="ssfpop-box">' +
      '<div class="ssfpop-top"><div class="ssfpop-x2" role="button" tabindex="0" aria-label="닫기"></div></div>' +
      '<a class="ssfpop-img" href="' + LINK + '"><img src="' + IMG + '" alt="지금 연간 가장 큰 행사, 삼세페 행사인 걸 아시나요? 매장으로 문의주세요 · 삼세페 상담 예약하기"></a>' +
      '<div class="ssfpop-bar"><div class="ssfpop-today" role="button" tabindex="0" aria-label="오늘 하루 보지 않기"></div><div class="ssfpop-x" role="button" tabindex="0" aria-label="닫기"></div></div>' +
      '</div>';
    function close(today_) {
      set('sessionStorage', 'ssfpop_seen', '1');
      if (today_) set('localStorage', 'ssfpop_hide', today);
      if (w.parentNode) w.parentNode.removeChild(w);
      document.removeEventListener('keydown', onKey);
    }
    function onKey(e) { if (e.key === 'Escape') close(false); }
    [].forEach.call(w.querySelectorAll('.ssfpop-x2,.ssfpop-x'), function (b) { b.addEventListener('click', function () { close(false); }); });
    w.querySelector('.ssfpop-today').addEventListener('click', function () { close(true); });
    [].forEach.call(w.querySelectorAll('[role=button]'), function (b) { b.addEventListener('keydown', function (e) { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); b.click(); } }); });
    w.querySelector('.ssfpop-img').addEventListener('click', function () { set('sessionStorage', 'ssfpop_seen', '1'); });
    document.addEventListener('keydown', onKey);
    document.body.appendChild(w);
  }
  /* 그림을 먼저 받아 두고 띄운다 — 빈 상자가 잠깐 보이지 않게 · 그림을 못 받으면 안 띄움 */
  var im = new Image();
  im.onload = function () { if (document.body) show(); else document.addEventListener('DOMContentLoaded', show); };
  im.src = IMG;
})();
