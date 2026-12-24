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
