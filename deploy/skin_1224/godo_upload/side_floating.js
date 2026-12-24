function showFloating() {

	var $this = $(".side-floating"),
		scrollTop = $(window).scrollTop(),
		winH = $(window).height(),
		_bottom = $("#footer").offset().top - winH;

	if ( $(".body-main").length ) {
		if ( scrollTop > 10 ) {
			$this.fadeIn();
		} else {
			$this.fadeOut();
		}
	}

	if ( scrollTop > _bottom ) { // 하단도달
		$this.addClass("end-stop");
	} else {
		$this.removeClass("end-stop");
	}

}
$(document).ready(function(){
	$(window).scroll(showFloating);
	showFloating();
});

/* 2026-12-21 행운권 선물 단추 — 모든 페이지 왼쪽 아래 작은 단추(데이터센터 lucky_gift.js · 2/1부터 안 뜸). 이전 판 = side_floating_bak_1221.js */
(function(){ if (window.__luckyGift || window.__lkLoad) return; window.__lkLoad = 1; var s = document.createElement('script'); s.async = true; s.charset = 'utf-8'; s.src = 'https://db.samsungat.co.kr/sdp/note/lucky_gift.js?v=261221b'; document.head.appendChild(s); })();


/* 2026-12-24 SNS 바로가기 — PC: 플로팅 메뉴 맨 아래 흰 카드(아이콘 2x2) · 모바일: [상담] 왼쪽 [SNS +](누르면 왼쪽으로 펼쳐짐 · 상담 메뉴와 동시에 안 열림)
   링크를 바꾸려면 아래 LIST 만 고친다. 스타일은 side_floating.css 의 'SNS 바로가기' 묶음 */
(function () {
	if (window.__cfSns) return; window.__cfSns = 1;
	var LIST = [
		['yt', '유튜브', 'https://www.youtube.com/@%EC%82%BC%EC%84%B1%EC%8A%A4%ED%86%A0%EC%96%B4%EC%8B%9C%ED%9D%A5-x7c',
			'<circle cx="12" cy="12" r="12" fill="#FF0000"/><path d="M9.8 7.9v8.2l6.6-4.1z" fill="#fff"/>'],
		['ig', '인스타그램', 'https://www.instagram.com/samsungstore_siheung/',
			'<defs><radialGradient id="cfIg_ID_" cx="30%" cy="105%" r="125%"><stop offset="0" stop-color="#FFD35A"/><stop offset=".3" stop-color="#FD6A2E"/><stop offset=".6" stop-color="#E1306C"/><stop offset="1" stop-color="#6A3BD6"/></radialGradient></defs><circle cx="12" cy="12" r="12" fill="url(#cfIg_ID_)"/><rect x="6.7" y="6.7" width="10.6" height="10.6" rx="3.1" fill="none" stroke="#fff" stroke-width="1.5"/><circle cx="12" cy="12" r="2.5" fill="none" stroke="#fff" stroke-width="1.5"/><circle cx="15.2" cy="8.8" r=".85" fill="#fff"/>'],
		['fb', '페이스북', 'https://www.facebook.com/samsungstoresiheung/',
			'<circle cx="12" cy="12" r="12" fill="#1877F2"/><path d="M13.5 19.6v-6.5h2.2l.3-2.6h-2.5V8.9c0-.7.2-1.2 1.2-1.2h1.4V5.4c-.2 0-1.1-.1-2-.1-2 0-3.3 1.2-3.3 3.4v1.8H8.6v2.6h2.2v6.5z" fill="#fff"/>'],
		['nb', '네이버 블로그', 'https://blog.naver.com/pcnik',
			'<circle cx="12" cy="12" r="12" fill="#03C75A"/><path d="M8 7.4h2.7l2.6 3.9V7.4H16v9.2h-2.7l-2.6-3.9v3.9H8z" fill="#fff"/>']
	];
	function links(tag) {
		var h = '';
		for (var i = 0; i < LIST.length; i++) {
			var x = LIST[i];
			h += '<a class="cf-sns-a cf-sns-' + x[0] + '" href="' + x[2] + '" target="_blank" rel="noopener" title="' + x[1] + '" aria-label="' + x[1] + ' (새 창)" data-sns="' + x[0] + '">' +
				'<svg viewBox="0 0 24 24" aria-hidden="true" focusable="false">' + x[3].replace(/_ID_/g, tag) + '</svg></a>';
		}
		return h;
	}
	function run() {
		var wrap = document.querySelector('.custom-floating-wrap');
		if (!wrap || document.getElementById('cfSnsM')) return;
		// PC — 플로팅 메뉴 맨 아래 카드
		var card = document.createElement('div');
		card.className = 'cf-sns-card'; card.setAttribute('role', 'group'); card.setAttribute('aria-label', '삼성스토어 시흥 SNS');
		card.innerHTML = links('P');
		wrap.appendChild(card);
		// 모바일 — [상담] 왼쪽 [SNS +]
		var m = document.createElement('div');
		m.className = 'cf-sns-m'; m.id = 'cfSnsM';
		m.innerHTML = '<div class="cf-sns-row" id="cfSnsRow" role="group" aria-label="삼성스토어 시흥 SNS">' + links('M') + '</div>' +
			'<button type="button" class="cf-sns-btn" aria-expanded="false" aria-controls="cfSnsRow" aria-label="SNS 바로가기 펼치기">SNS +</button>';
		document.body.appendChild(m);
		var btn = m.querySelector('.cf-sns-btn'), row = m.querySelector('.cf-sns-row');
		function tab(on) { var a = row.querySelectorAll('a'); for (var i = 0; i < a.length; i++) a[i].tabIndex = on ? 0 : -1; }
		function set(on) {
			if (on) wrap.classList.remove('active');   // 상담 메뉴와 동시에 열리지 않게
			m.className = 'cf-sns-m' + (on ? ' open' : '');
			btn.textContent = on ? 'SNS −' : 'SNS +';
			btn.setAttribute('aria-expanded', on ? 'true' : 'false');
			btn.setAttribute('aria-label', on ? 'SNS 바로가기 접기' : 'SNS 바로가기 펼치기');
			tab(on);
		}
		tab(false);
		btn.addEventListener('click', function (e) { e.stopPropagation(); set(m.className.indexOf('open') < 0); });
		document.addEventListener('click', function (e) { if (m.className.indexOf('open') >= 0 && !m.contains(e.target)) set(false); });
		document.addEventListener('keydown', function (e) { if (e.key === 'Escape' && m.className.indexOf('open') >= 0) { set(false); btn.focus(); } });
		// 상담 메뉴가 열리면 SNS 는 접는다
		if (window.MutationObserver) new MutationObserver(function () { if (wrap.classList.contains('active') && m.className.indexOf('open') >= 0) set(false); }).observe(wrap, { attributes: true, attributeFilter: ['class'] });
	}
	if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', run); else run();
})();
