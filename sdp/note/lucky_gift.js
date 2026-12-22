/* ===== 행운권 선물 단추 (2026-12-21) — 모든 페이지 오른쪽 플로팅 메뉴 맨 위 작은 🎁 단추 =====
   흔들리는 선물 단추 → 누르면 작은 안내 카드(행운권 받기 · 내 행운권 확인).
   쓰는 곳: 시흥몰 상품 상세(goods_note.js 가 부름) · 구독센터(sub_shop.js 가 부름) · 시흥몰 나머지 페이지(스킨 side_floating.js 가 부름)
   - 2027-02-01 부터 표시 안 함 · 12/31 까지는 사전예약 혜택 링크 한 줄 같이
   - D-day(2026-12-22): 12/31 까지는 12월 추가 행운권 마감(12월 31일) · 1/1 부터 추첨일(1월 31일) — 행운권 화면 /lucky/ 와 같은 기준
     (카드의 '상담 완료 2장 + 구매 예약 2장' 은 행사 부여 규칙 ev.event.rules 와 같은 숫자 — 규칙을 바꾸면 여기도)
   - 주문·결제 화면(/order/)과 행운권 화면에서는 안 뜬다 · 주소에 lkgift=off 면 안 뜬다
   - 설정(선택): window.LUCKY_GIFT = { slug: '단축 링크' }
   - 위치: 오른쪽 플로팅 메뉴(시흥몰 .custom-floating-wrap · .floating-help-btn / 구독센터 #ssFloat · #ssChatFab) 중 가장 위에 있는 것 바로 위. 메뉴가 없으면 오른쪽 아래 */
(function () {
  'use strict';
  if (window.__luckyGift || document.getElementById('lkGift')) return;
  window.__luckyGift = 1;
  var C = window.LUCKY_GIFT || {}, L = location;
  if (/[?&]lkgift=off(&|$)/.test(L.search) || /\/order\/|\/lucky\/|\/data\/r\.html/.test(L.pathname)) return;
  var now = Date.now();
  if (now >= Date.parse('2027-02-01T00:00:00+09:00')) return;
  var pre = now < Date.parse('2027-01-01T00:00:00+09:00');
  var kst = new Date(now + 9 * 3600000).toISOString().slice(0, 10);
  var left = Math.ceil((Date.parse((pre ? '2026-12-31' : '2027-01-31') + 'T00:00:00+09:00') - Date.parse(kst + 'T00:00:00+09:00')) / 86400000);
  var dd = left > 0 ? 'D-' + left : 'D-DAY';
  var gudok = /\/gudok\//.test(L.pathname);
  var slug = C.slug || (gudok ? 'gdgift' : /goods_view/.test(L.pathname) ? 'shpdp' : 'shgift');
  var LUCKY = 'https://www.samsungsh.co.kr/data/r.html?' + slug;
  var PRE = 'https://www.samsungsh.co.kr/board/view.php?bdId=blog&sno=213&utm_source=samsungsh&utm_medium=banner&utm_campaign=2612_yearend&utm_content=lucky_gift';

  function run() {
    if (document.getElementById('lkGift')) return;
    var st = document.createElement('style');
    st.textContent =
      '#lkGift{position:fixed;right:22px;bottom:24px;z-index:99998;font-family:inherit;text-align:left;word-break:keep-all;line-height:1.4}' +
      '#lkGift .g{position:relative;width:52px;height:52px;border-radius:50%;border:1px solid #e6e9f0;background:#fff;box-shadow:0 4px 14px rgba(11,27,58,.2);cursor:pointer;padding:0;font-size:26px;line-height:52px;text-align:center;display:block}' +
      '#lkGift .g span{display:inline-block;transform-origin:50% 80%;animation:lkGiftWig 3.2s ease-in-out infinite}' +
      '#lkGift .g i{position:absolute;right:-6px;top:-6px;background:#e5484d;color:#fff;font-style:normal;font-size:10px;font-weight:800;border-radius:9px;padding:1px 5px;line-height:1.4}' +
      '@keyframes lkGiftWig{0%,62%,100%{transform:rotate(0)}66%{transform:rotate(-16deg) scale(1.1)}72%{transform:rotate(14deg) scale(1.1)}78%{transform:rotate(-10deg)}84%{transform:rotate(8deg)}90%{transform:rotate(-4deg)}}' +
      '@media (prefers-reduced-motion:reduce){#lkGift .g span{animation:none}}' +
      '#lkGift .c{display:none;position:absolute;right:62px;bottom:0;width:256px;background:#0b1b3a;color:#fff;border-radius:14px;box-shadow:0 8px 24px rgba(0,0,0,.25);padding:14px 16px;box-sizing:border-box}' +
      '#lkGift.open .c{display:block}' +
      '#lkGift .x{position:absolute;right:2px;top:0;width:32px;height:32px;border:0;background:none;color:#9fb0d0;font-size:18px;line-height:32px;cursor:pointer;padding:0}' +
      '#lkGift .k{font-size:11px;color:#f3cf7a;font-weight:700;padding-right:22px}' +
      '#lkGift .t{font-size:14px;font-weight:800;line-height:1.45;margin:5px 0 6px;color:#fff}' +
      '#lkGift .d{font-size:12px;color:#c9d4ea}' +
      '#lkGift .d b{color:#f3cf7a;font-weight:800}' +
      '#lkGift .b{display:flex;gap:6px;margin-top:10px}' +
      '#lkGift .b a{flex:1;text-align:center;font-size:12px;font-weight:700;padding:7px 0;border-radius:8px;text-decoration:none!important;line-height:1.4}' +
      '#lkGift .b1{background:#f3cf7a;color:#0b1b3a!important}#lkGift .b2{background:rgba(255,255,255,.12);color:#fff!important}' +
      '#lkGift .p{display:block;margin-top:9px;font-size:11px;color:#c9d4ea!important;text-decoration:none!important}' +
      '@media (max-width:767px){#lkGift .c{width:236px;right:60px}}';
    document.head.appendChild(st);
    var el = document.createElement('div'); el.id = 'lkGift';
    el.innerHTML =
      '<div class="c" role="dialog" aria-label="행운권 이벤트 안내"><button type="button" class="x" aria-label="닫기">×</button>' +
      '<div class="k">' + (pre ? '12월 추가 행운권 마감' : '삼성스토어 시흥 새해 이벤트') + ' · ' + dd + '</div>' +
      '<div class="t">삼성스토어 시흥이 제공하는 무료 행운권을 받고 최고급 청소기를 받아보세요</div>' +
      (pre ? '<div class="d"><b>12. 31까지</b> 상담 완료 2장 + 구매 예약 2장</div>' : '') +
      '<div class="d">1등 삼성 무선청소기 · 1. 31 추첨</div>' +
      '<div class="b"><a class="b1" href="' + LUCKY + '" target="_blank" rel="noopener">행운권 받기</a><a class="b2" href="' + LUCKY + '" target="_blank" rel="noopener">내 행운권 확인</a></div>' +
      (pre ? '<a class="p" href="' + PRE + '">혼수·입주·이사 사전예약 혜택 최대 3배 ›</a>' : '') +
      '</div>' +
      '<button type="button" class="g" aria-label="행운권 이벤트 안내 열기" aria-expanded="false"><span>🎁</span><i>' + dd + '</i></button>';
    document.body.appendChild(el);
    var g = el.querySelector('.g');
    function set(o) { el.className = o ? 'open' : ''; g.setAttribute('aria-expanded', o ? 'true' : 'false'); }
    g.addEventListener('click', function () { set(el.className !== 'open'); });
    el.querySelector('.x').addEventListener('click', function () { set(false); });
    document.addEventListener('click', function (e) { if (el.className === 'open' && !el.contains(e.target)) set(false); });
    // 오른쪽 플로팅 메뉴 중 가장 위에 있는 것 바로 위로 — 메뉴가 접히고 펴지거나 화면 폭이 바뀌면 다시 잰다
    var ANCH = ['.custom-floating-wrap', '.floating-help-btn', '#floatTopBtn', '#ssFloat', '#ssChatFab'];   // #floatTopBtn = 시흥몰 맨 위로 단추(내리면 상담 단추 위에 생긴다)
    function fit() {
      var top = null, right = null, vw = document.documentElement.clientWidth, vh = window.innerHeight;
      // 모바일에서 [상담] 메뉴를 펼친 동안은 숨긴다 — 펼친 메뉴 · 맨 위로 단추와 한 줄로 길게 쌓여 어수선해서 (닫으면 다시 나온다)
      var hb = document.querySelector('.floating-help-btn'), ow = document.querySelector('.custom-floating-wrap.active');
      if (hb && ow && hb.getBoundingClientRect().width > 0) { if (el.className === 'open') set(false); el.style.display = 'none'; return; }
      el.style.display = '';
      for (var i = 0; i < ANCH.length; i++) {
        var a = document.querySelector(ANCH[i]); if (!a) continue;
        var r = a.getBoundingClientRect(), cs = window.getComputedStyle(a);
        if (r.width < 1 || r.height < 1 || cs.visibility === 'hidden' || +cs.opacity === 0 || r.top >= vh || r.bottom <= 0) continue;
        if (top === null || r.top < top) { top = r.top; right = r.width <= 80 ? vw - (r.left + r.width / 2) - 26 : vw - r.right; }   // 둥근 단추면 가운데를 맞춘다
      }
      if (top === null || top < 140) { el.style.right = ''; el.style.bottom = ''; return; }   // 메뉴가 없거나 위에 자리가 없으면 오른쪽 아래 기본 자리
      el.style.right = Math.max(8, Math.round(right)) + 'px';
      el.style.bottom = Math.round(vh - top + 12) + 'px';
    }
    fit(); window.addEventListener('resize', fit); window.addEventListener('scroll', fit, { passive: true });
    document.addEventListener('click', function () { setTimeout(fit, 350); }); setInterval(fit, 1200);
    // 메뉴 단추가 나타나거나 자리를 옮기면 바로 다시 잰다 (맨 위로 단추 · 구독센터 문의 바에 밀리는 단추)
    document.addEventListener('transitionend', function (e) { if (!el.contains(e.target)) fit(); }, true);
    if (window.MutationObserver) {
      var mo = new MutationObserver(function () { fit(); setTimeout(fit, 400); });
      for (var k = 0; k < ANCH.length; k++) { var n = document.querySelector(ANCH[k]); if (n) mo.observe(n, { attributes: true, attributeFilter: ['class', 'style'] }); }
      var bb = document.getElementById('ssBubble'); if (bb) mo.observe(bb, { attributes: true, attributeFilter: ['class', 'style'] });
    }
  }
  if (document.body) run(); else document.addEventListener('DOMContentLoaded', run);
})();
