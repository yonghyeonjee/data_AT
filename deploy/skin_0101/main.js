/* 메인 애니메이션 */
function animateM($item){
	var scrollTop = $(window).scrollTop() + $(window).height()/7*6;
	if ($item.length){
		if (scrollTop > $item.offset().top) {
			$item.addClass('motion');
		}
	}
}
function showDiv(){
	var mainDivEl = $('.main-wrap > div');
	for (var i = 0; i < mainDivEl.length; i++) {
		animateM( mainDivEl.eq(i) );
	}
}
function mainSizeListener() {
	if ( $(window).outerWidth() <= 768) {
		prdRank();

	} else {
		prdRankUnset();
	}
}

/* 랭킹 토글 */
function prdRank() {
	$('.main-prd1 .goods_list_cont > div > div').each(function() {
		var $item = $(this).find('> ul > li');
		$item.eq(0).addClass('active').siblings().removeClass('active').parent('ul').siblings().find('li').removeClass('active');

		$(this).find('> ul > li').on('click',function() {
			$(this).addClass('active').siblings().removeClass('active').parent('ul').siblings().find('li').removeClass('active');
		});
	});
}
function prdRankUnset() {
	$('.main-prd1 .goods_list_cont > div > div > ul > li').removeClass('active');
}

$(window).resize(function(){
	mainSizeListener();
});
$(window).scroll(function () {
	showDiv(); 
});

$(document).ready(function(){
	showDiv(); 
	mainSizeListener();
	
	/* 메인 비주얼 */
	$(".main-visual").each(function() {
		$(this).css("opacity",1);

		$(".main-visual .swiper-wrapper .swiper-slide").each(function(i) {
			var title = $(".main-visual .slider-nav > li");
			var idx = $(this).data('swiper-slide-index');
			$(this).find('a').append(title.eq(idx).html());
		});
	});

	/* 인기상품 탭진열 - 좌우버튼 */
	$('.main-prd-tab1').each(function() {	
		var _this =  $('.main-prd-tab1 .goods_tab_tit > ul');
		$(this).find('.tab-next').click(function() {
			if ( _this.find('> li.on').next().val() == null ) {
				_this.find('> li').removeClass('on');
				_this.find('> li').eq(0).addClass('on').find('a').trigger('click');
			} else {
				_this.find('> li.on').next('li').find('a').trigger('click');	
			}
		});
		$(this).find('.tab-prev').click(function() {
			if ( _this.find('> li.on').prev().val() == null ) {
				_this.find('> li').removeClass('on');
				_this.find('> li').last().addClass('on').find('a').trigger('click');
			} else {
				_this.find('> li.on').prev('li').find('a').trigger('click');	
			}
		});
		$(this).find('.goods_tab_cont').addClass('_transXL ani7');
	});
	$('.goods_tab_tit > ul > li').click(function(e) {
        e.preventDefault();
        $(this).addClass('on').siblings().removeClass('on');
		$(this).parents('.main-inner').find('.goods_tab_cont > .goods_tab_box').eq($(this).index()).fadeIn().addClass('on').siblings().hide().removeClass('on');
	});

	/* 인기상품 */
	$('.main-prd-tab1 .goods_tab_cont .goods_tab_box').each(function() {
		var swiper = new Swiper(this, {
		  spaceBetween: 0,
		  slidesPerView: 4,
		  loop: false,
		  grabCursor: false,
		  allowTouchMove: false,
		  slidesOffsetAfter: 0,
		  observer: true,
		  observeParents: true,	
		  breakpoints: {
			1240: {			
			  spaceBetween: 30,		
			  slidesPerView: 4,	
			  slidesOffsetAfter: 0,
			  allowTouchMove: false,
			},
			768: {			
			  spaceBetween: 20,		
			  slidesPerView: 1.8,	
			  slidesOffsetAfter: 40,
			  allowTouchMove: true,
			},
		  },	
		});
	});

	/* MD 추천 */
	$('.main-prd-tab2 .goods_tab_cont .goods_tab_box').each(function() {
		var swiper = new Swiper(this, {
		  spaceBetween: 40,
		  slidesPerView: 5,
		  loop: false,
		  grabCursor: false,
		  allowTouchMove: false,
		  slidesOffsetAfter: 0,
		  observer: true,
		  observeParents: true,	
		  breakpoints: {
			1240: {			
			  spaceBetween: 30,		
			  slidesPerView: 4,	
			  slidesOffsetAfter: 0,
			  allowTouchMove: false,
			},
			768: {			
			  spaceBetween: 20,		
			  slidesPerView: 1.8,	
			  slidesOffsetAfter: 40,
			  allowTouchMove: true,
			},
		  },	
		});
	});

	/* 컬래버레이션 */
	$('.main-bn-rolling .mo-view .swiper-container .swiper-slide').each(function(i) {
		var title = $('.rolling-nav > li');
		//var idx = $(this).data('swiper-slide-index');
		$(this).find('a').append('<div class="tit">'+title.eq(i).html()+'</div>');
	});

	/* 신상품 */
	$('.main-prd-slide1').each(function() {
		var slideWrap = $(this).find('.item_basket_type > ul');
		var slideEl = slideWrap.children('li');
		if ( slideEl.length > 4 ) {
			$(this).find('.slide-control').show();
			var swiper = new Swiper($(this).find('.item_basket_type'), {
			  spaceBetween: 40,
			  slidesPerView: 'auto',
			  slidesOffsetAfter: 0,
			  loop: false,
			  navigation: {	
				nextEl: $(this).find('.swiper-button-next'),
				prevEl: $(this).find('.swiper-button-prev'),
			  },
			  breakpoints: {
				1240: {			
				  spaceBetween: 30,		
				  slidesPerView: 4,	
				  slidesOffsetAfter: 0,
				},
				1024: {			
				  spaceBetween: 20,		
				  slidesPerView: 3,	
				  slidesOffsetAfter: 0,
				},
				768: {			
				  spaceBetween: 20,		
				  slidesPerView: 1.8,	
				  slidesOffsetAfter: 20,
				},
			  },		
			});
		}
		$(this).find('.goods_list_cont > div > ul > li').each(function(i){
			
			//애니메이션 딜레이
			var num = 2;
			for (j=0;j<=i;j++) {
				num += 3;
			}
			$('.main-prd-slide1 .goods_list_cont > div > ul > li').eq(i).addClass('_transY ani'+num);
		});
	});
});

var tag = document.createElement('script');
tag.src = "https://www.youtube.com/iframe_api";
var firstScriptTag = document.getElementsByTagName('script')[0];
firstScriptTag.parentNode.insertBefore(tag, firstScriptTag);

$(function () {
	const serviceWrap = document.querySelector('.service-wrap');
	const serviceItem = gsap.utils.toArray('.service-items');
	let maxWidth = 0;
	const getMaxWidth = () => {
		maxWidth = 0;
		serviceItem.forEach((items) => {
			maxWidth += items.offsetWidth;
		});
		var num = '';
		var winW = $(window).width();
		if( winW <= 1380 && winW > 1240 ){
			num = 1.8;
		}else if( winW <= 1240 && winW > 968 ){
			num = 1.2;
		}else if( winW <= 968 ){
			num = 0.9;
		}else{
			num = 2.2;
		}
		maxWidth += ($(".service-conts-wrap").outerWidth(true) / num);
		/* 2027-01-01 기획전 배너가 4장 이상이면 마지막 장이 다 보일 때까지 민다 (마지막 장 오른쪽 끝 = 줄 오른쪽 끝 · 원래 계산은 3장 기준이라 4번째 장이 화면 밖에서 잘렸다 · 3장 이하는 원래대로) */
		var sl = $(".service-items .swiper-slide");
		if( sl.length > 3 ){
			var slW = sl.first().outerWidth() || 540;
			var slGap = parseFloat(sl.first().css("margin-right")) || 40;
			var slBox = sl.first().closest(".swiper-container").width() || 0;
			var slNeed = sl.length * slW + (sl.length - 1) * slGap - slBox + window.innerWidth;
			if( slBox ) maxWidth = Math.max(slNeed, window.innerWidth);
		}
	};

	getMaxWidth();
	ScrollTrigger.addEventListener("refreshInit", getMaxWidth);

	ScrollTrigger.matchMedia({
		"(min-width : 768px)" : function(){
			gsap.to(serviceItem, {
				x : () => `-${maxWidth - window.innerWidth}`,
				ease : "none",
				scrollTrigger : {
					trigger : ".main-box2",
					pin : true,
					scrub : 1,
					invalidateOnRefresh : true,
					/*end : () => `+=${maxWidth / 3}`*/
				}
			});
		}
	});	
	window.addEventListener("resize", ScrollTrigger.update);

	const serviceConts = gsap.utils.toArray('.service-items .slick-slide');

	serviceConts.forEach(function(elem){
		ScrollTrigger.create({
			trigger : elem,
			start : "bottom 100%",
			onEnter : function(){
				$(elem).addClass("active");
			}
		});
	});

	gsap.set(".main-prd1", {scale : 0.8});

	let motion2 = gsap.timeline({
		scrollTrigger : {
			trigger : ".main-box2",
			pin : false,
			start : "bottom 40%",
			scrub : 2
		}
	});

	motion2.to(".main-prd1", {
		scale : 1,
		ease : "power2.out"
	});

	let inquiryItem = document.querySelector('.main-bn-rolling');
	ScrollTrigger.create({
		trigger : inquiryItem,
		start : "top +60%",
		onEnter : function(){
			$(inquiryItem).addClass("active");
		}
	});
});