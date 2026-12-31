/* ===== 삼세페 상품 상세 팝업 (2026-12-31 · 시흥몰) =====
   사용자: "상세페이지에 '지금 연간 가장 큰 행사인 삼세페 행사인 걸 아시나요? 매장으로 문의주세요' 이미지 팝업 · 모바일에서도 쉽게 닫게"
   - 부르는 곳: sdp/note/goods_note.js (GOODS_NOTE_CONFIG.mall === 'sh' 일 때만) — 고도몰 스킨은 고치지 않음
   - 기간: 2027-01-01 0시 ~ 2027-02-15 24시 (KST) · 미리 보기 = 주소 끝 ?ssfpop=on · 끄기 = ?ssfpop=off
   - 한 번 닫으면 그 창(탭)을 닫을 때까지 다시 안 뜸(sessionStorage) · [오늘 하루 보지 않기] = 그 기기에서 오늘(KST)만 안 뜸(localStorage)
   - 닫기 칸은 빈 div — 글자·✕ 는 CSS 가 그림 · 위 흰 띠는 안 눌리고 ✕ 칸(40x40)만 눌림
   - 2027-01-01 사용자: "오버레이 빼고 테두리 보이게 · 화면 대비 여백을 둬서 쉽게 끌 수 있게 · 움직이는 배너였으면"
     → 뒤 화면을 어둡게 덮지 않는다(뒤 화면은 그대로 눌리고 스크롤됨) · 상자에 테두리 · 화면 가장자리에서 여백을 두고 작게 · 닫기 칸 크게(위 ✕ = 남색 동그라미 · 아래 줄 54px — 왼쪽 흰 바탕 굵은 글씨 '☐ 오늘 하루 보지 않기' · 오른쪽 남색 바탕 '닫기 ✕')
     → 움직임은 그림 위에 CSS 로만 얹는다(빛 줄기 · 단추 물결 · 떨어지는 클로버 · 뜰 때 살짝 올라옴) — 움직임 줄이기 설정이면 멈춤
   - 2027-01-01 사용자: "가전 할인 대박 찬스 / 지금 확인해보세요 라고 하고 제품 할인률들이 있는 블로그글로 옮기게"
     → 그림 2판(samsefe_pdp_pop2.jpg) · 누르면 블로그 237 '할인 폭 큰 삼성 가전 9선'(그림 속 30 · 28 · 20% 는 그 글의 값 — 글의 값이 바뀌면 그림도)
     → 단추 물결(.ssfpop-cta)의 자리는 그림 속 단추 자리(왼 29% · 위 88.96% · 폭 42% · 높이 6.4%)에 맞춘 값 — 그림을 바꾸면 같이
   - 그림 = deploy/banner/samsefe_pdp_pop2.jpg (1000x1250 · 원본 Downloads/삼세페_2주년_행운권_이미지/상세팝업_할인찬스_0101/제작소스/pop2.html · 1판 = samsefe_pdp_pop.jpg '매장으로 문의주세요') */
(function () {
  'use strict';
  var FROM = Date.parse('2027-01-01T00:00:00+09:00'), TO = Date.parse('2027-02-16T00:00:00+09:00');
  var IMG = 'https://db.samsungat.co.kr/deploy/banner/samsefe_pdp_pop2.jpg';
  var LINK = 'https://www.samsungsh.co.kr/board/view.php?bdId=blog&sno=237&utm_source=samsungsh&utm_medium=popup&utm_campaign=2701_samsefe_sh&utm_content=pdp_popup_discount';
  var q = location.search, now = Date.now(), force = /[?&]ssfpop=on(&|$)/.test(q);
  if (/[?&]ssfpop=off(&|$)/.test(q)) return;
  if (!force && (now < FROM || now >= TO)) return;
  if (document.getElementById('ssfPop')) return;
  var today = new Date(now + 9 * 3600e3).toISOString().slice(0, 10);
  function get(st, k) { try { return window[st].getItem(k); } catch (e) { return null; } }
  function set(st, k, v) { try { window[st].setItem(k, v); } catch (e) {} }
  if (!force && (get('localStorage', 'ssfpop_hide') === today || get('sessionStorage', 'ssfpop_seen') === '1')) return;

  var CLV = "url(\"data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24'%3E%3Cg fill='%2379C98A'%3E%3Ccircle cx='8' cy='8' r='5'/%3E%3Ccircle cx='16' cy='8' r='5'/%3E%3Ccircle cx='8' cy='16' r='5'/%3E%3Ccircle cx='16' cy='16' r='5'/%3E%3C/g%3E%3C/svg%3E\")";
  /* 딤(뒤 화면 어둡게) 없음 — 바깥 칸은 눌림을 그대로 통과시키고 상자만 눌린다 */
  var CSS = '.ssfpop{position:fixed;inset:0;z-index:2147483000;display:flex;align-items:center;justify-content:center;padding:20px;pointer-events:none;background:none}' +
    '.ssfpop-box{pointer-events:auto;position:relative;width:min(320px,74vw,calc((100vh - 190px)*.8));min-width:220px;border:2px solid #0B4766;border-radius:14px;overflow:hidden;background:#0B4766;box-shadow:0 0 0 3px rgba(255,255,255,.9),0 12px 36px rgba(0,0,0,.30);animation:ssfpopIn .45s cubic-bezier(.2,.8,.3,1) both}' +
    '.ssfpop-top{display:flex;justify-content:flex-end;align-items:center;height:48px;background:#fff;pointer-events:none}' +
    '.ssfpop-top .ssfpop-x2{pointer-events:auto;width:56px;height:48px;display:flex;align-items:center;justify-content:center;cursor:pointer;-webkit-tap-highlight-color:transparent}' +
    '.ssfpop-top .ssfpop-x2:before{content:"\\2715";display:flex;align-items:center;justify-content:center;width:34px;height:34px;border-radius:50%;background:#0B4766;color:#fff;font:700 17px/1 Arial,sans-serif}' +
    '.ssfpop-img{display:block;position:relative;overflow:hidden}.ssfpop-img img{display:block;width:100%;height:auto}' +
    '.ssfpop-sh{position:absolute;top:0;left:0;width:42%;height:100%;pointer-events:none;background:linear-gradient(100deg,rgba(255,255,255,0),rgba(255,255,255,.55),rgba(255,255,255,0));transform:translateX(-160%) skewX(-16deg);animation:ssfpopSh 4.2s ease-in-out 1s infinite}' +
    '.ssfpop-cta{position:absolute;left:29%;top:88.96%;width:42%;height:6.4%;border-radius:999px;pointer-events:none;animation:ssfpopCta 1.7s ease-out infinite}' +
    '.ssfpop-clv{position:absolute;top:-9%;width:7%;aspect-ratio:1;pointer-events:none;opacity:0;background:' + CLV + ' center/contain no-repeat;animation:ssfpopClv 9s linear infinite}' +
    '.ssfpop-clv.c1{left:9%;animation-delay:.3s}.ssfpop-clv.c2{left:31%;width:5%;animation-duration:11s;animation-delay:3.2s}.ssfpop-clv.c3{left:58%;width:6%;animation-duration:10s;animation-delay:1.6s}.ssfpop-clv.c4{left:82%;animation-duration:12s;animation-delay:5s}.ssfpop-clv.c5{left:46%;width:4.5%;animation-duration:13s;animation-delay:7s}' +
    '.ssfpop-bar{display:flex;height:54px;background:#fff;border-top:2px solid #0B4766}' +
    '.ssfpop-bar>div{flex:1;display:flex;align-items:center;justify-content:center;cursor:pointer;color:#0B3A54;font:800 15.5px/1 "Pretendard","Noto Sans KR",sans-serif;letter-spacing:-.2px;-webkit-tap-highlight-color:transparent}' +
    '.ssfpop-today{flex:1.25!important;background:#fff}' +
    '.ssfpop-today:after{content:"";order:-1;width:17px;height:17px;margin-right:7px;border:2px solid #0B4766;border-radius:4px;box-sizing:border-box}' +
    '.ssfpop-x{background:#0B4766;color:#fff!important;font-size:16.5px!important}' +
    '.ssfpop-today:before{content:"\\C624\\B298  \\D558\\B8E8  \\BCF4\\C9C0  \\C54A\\AE30"}' +
    '.ssfpop-x:before{content:"\\B2EB\\AE30  \\2715"}' +
    '.ssfpop-today:active{background:#E8F1F5}.ssfpop-x:active{background:#08354D}.ssfpop-top .ssfpop-x2:active:before{background:#08354D}' +
    '@keyframes ssfpopIn{from{opacity:0;transform:translateY(18px) scale(.97)}to{opacity:1;transform:none}}' +
    '@keyframes ssfpopSh{0%{transform:translateX(-160%) skewX(-16deg)}30%,100%{transform:translateX(340%) skewX(-16deg)}}' +
    '@keyframes ssfpopCta{0%{box-shadow:0 0 0 0 rgba(222,245,94,.75)}80%,100%{box-shadow:0 0 0 13px rgba(222,245,94,0)}}' +
    '@keyframes ssfpopClv{0%{opacity:0;transform:translate(0,0) rotate(0)}8%{opacity:.75}50%{transform:translate(18px,640%) rotate(160deg)}90%{opacity:.6}100%{opacity:0;transform:translate(-10px,1500%) rotate(340deg)}}' +
    '@media (prefers-reduced-motion:reduce){.ssfpop-box,.ssfpop-sh,.ssfpop-cta,.ssfpop-clv{animation:none}.ssfpop-sh,.ssfpop-clv{display:none}}';

  function show() {
    if (document.getElementById('ssfPop')) return;
    var st = document.createElement('style'); st.id = 'ssfPopCss'; st.textContent = CSS; (document.head || document.documentElement).appendChild(st);
    var w = document.createElement('div');
    w.id = 'ssfPop'; w.className = 'ssfpop'; w.setAttribute('role', 'dialog'); w.setAttribute('aria-modal', 'false'); w.setAttribute('aria-label', '삼세페 가전 할인 안내');
    w.innerHTML = '<div class="ssfpop-box">' +
      '<div class="ssfpop-top"><div class="ssfpop-x2" role="button" tabindex="0" aria-label="닫기"></div></div>' +
      '<a class="ssfpop-img" href="' + LINK + '"><img src="' + IMG + '" alt="삼세페 진행 중 · 가전 할인 대박 찬스 · 지금 확인해보세요 · 할인율 보러가기"><span class="ssfpop-sh"></span><span class="ssfpop-cta"></span><span class="ssfpop-clv c1"></span><span class="ssfpop-clv c2"></span><span class="ssfpop-clv c3"></span><span class="ssfpop-clv c4"></span><span class="ssfpop-clv c5"></span></a>' +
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
