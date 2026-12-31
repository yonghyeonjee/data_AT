/* 구독센터 GA — 사이트 GTM(GTM-T497X5ZW) 을 구독센터 페이지(samsungsh.co.kr/data/gudok/)에서만 한 번 불러온다.
   구독센터 html 에는 GTM 이 없어 GA 에 방문이 남지 않았다 (2026-11-17). 이미 GTM 이 있는 페이지면 건너뛴다.
   'gtm'+'.js' 로 쪼갠 것은 고도몰 템플릿이 따옴표 안 x.js 문자열을 스킨 경로로 바꾸는 것을 피하려는 것 */
(function (w, d, id) { try {
  if (!/(^|\.)samsungsh\.co\.kr$/.test(location.hostname) || !/\/data\/gudok\//.test(location.pathname)) return;
  if ((w.google_tag_manager && w.google_tag_manager[id]) || d.querySelector('script[src*="' + id + '"]')) return;
  /* 2026-11-26 버벅임: GTM 이 페이스북·구글 광고·네이버 태그를 화면 그리는 도중에 줄줄이 실행해 첫 화면이 1~2초 멈췄다.
     화면이 다 뜬 뒤(load + 2초) 또는 첫 스크롤·클릭·키 입력 때 — 둘 중 먼저 — 한 번만 불러온다 (방문 집계는 그대로) */
  var done = false, ev = ['scroll', 'pointerdown', 'keydown', 'touchstart'];
  function go() {
    if (done) return; done = true;
    ev.forEach(function (n) { w.removeEventListener(n, go, true); });
    w.dataLayer = w.dataLayer || [];
    w.dataLayer.push({ 'gtm.start': new Date().getTime(), event: 'gtm' + '.js' });
    var s = d.createElement('script'); s.async = true; s.src = 'https://www.googletagmanager.com/gtm' + '.js?id=' + id;
    (d.head || d.documentElement).appendChild(s);
  }
  ev.forEach(function (n) { w.addEventListener(n, go, { capture: true, passive: true }); });
  var later = function () { setTimeout(go, 2000); };
  if (d.readyState === 'complete') later(); else w.addEventListener('load', later);
} catch (e) {} })(window, document, 'GTM-T497X5ZW');
/* ===== 구독센터 공용 화면 | subscribe/sub_home.html · sub_c_<품목>.html · sub_card.html · sub_guide.html =====
   고도몰에는 얇은 html(검색용 제목·소개·FAQ 글 + SUB_SHOP_CONFIG)만 두고, 목록·가격·메뉴는 이 파일이 그린다.
   html 안의 자리 표시를 채운다 (없는 자리는 건너뛴다)
     data-ss="nav"      구독센터 메뉴 (홈 · 품목 · 카드 혜택 · 구독 안내 · 상품 찾기 · 상담 신청)
     data-ss="search"   검색창 → 구독상품 찾기(sub_find)
     data-ss="cats"     품목 바둑판 (품목별 최저 월 구독료 · 모델 수)
     data-ss="pick"     품목 하나의 대표 모델 몇 개   data-key="aicombo" data-n="4"
     data-ss="popular"  품목마다 대표 모델 하나씩
     data-ss="cards"    제휴카드 혜택 요약           data-ss="cardtable"  제휴카드 실적 구간표
     data-ss="list"     품목 페이지 전체 목록 (세부유형·금액대·정렬)  — CFG.key 품목
     data-ss="related"  다른 품목 바로가기
     data-ss="cta"      상담 띠 (전화 · 구독 문의)
     data-ss="persona"  생활 유형별 추천 묶음 (신혼·입주·이사…) → 다품목 계산기 프리셋 (2026-10-30)
   공용: window.SUB_CART (다품목 계산기 담기 · localStorage) · window.SUB_FAMILY (색상만 다른 모델 묶기)
   검색엔진용: 품목 목록(ItemList) · 경로(BreadcrumbList) · FAQ(FAQPage, html 의 .ss-faq 글에서) 구조화 데이터를 넣는다.
   ※ 요금 = sub_index.js / sub_plans_<품목>.js (상품상세 구독탭·구독상품 찾기와 같은 파일)
   ※ 상품명·이미지 = 데이터센터 fn_sub_catalog (고도몰 상품명 → 상품 마스터 이름 → 없으면 "삼성 품목 세부유형")
===== */
window.SUB_SHOP_READY = true;
(function () {
  'use strict';
  var CFG = window.SUB_SHOP_CONFIG || {};
  // 이 파일을 받은 곳(데이터센터 또는 예비 사본) — 상담 도우미(sub_chat.js)도 같은 곳에서 받는다 (상품 찾기·상품 페이지는 CFG.dataBase 가 예비 사본이라서)
  var SELF_SRC = (document.currentScript && document.currentScript.src) || '';
  var IDX = window.SUB_INDEX;
  var root = document.getElementById('subShopRoot');
  // 메뉴만: 구독 상품 페이지(sub_view)·구독상품 찾기(sub_find)가 #subShopNav 를 만들고 이 파일을 불러온다
  var navOnly = !root && document.getElementById('subShopNav');
  if (navOnly) root = navOnly;
  if (!root) return;

  /* ---------- 품목 페이지 정의 — 메뉴·목록·주소가 모두 이 표를 따른다 ----------
     cats: 요금 데이터의 품목 키 / seg: 그 안의 세부유형만 (없으면 전체) / file: subscribe/sub_c_<key>.html */
  var PAGES = [
    { key: 'ref', name: '냉장고', icon: '🧊', cats: ['ref'] },
    { key: 'kimchi', name: '김치냉장고', icon: '🥬', cats: ['kimchi'] },
    { key: 'aicombo', name: 'AI 콤보', icon: '🌀', cats: ['laundry'], seg: /콤보/, hot: true },
    { key: 'washer', name: '세탁기', icon: '👕', cats: ['laundry'], seg: /^(드럼|전자동|세탁기\+건조기)/ },
    { key: 'dryer', name: '건조기', icon: '♨️', cats: ['laundry'], seg: /^건조기/ },
    { key: 'airdresser', name: '에어드레서', icon: '🧥', cats: ['laundry'], seg: /벌식/ },
    { key: 'aircon', name: '에어컨', icon: '❄️', cats: ['aircon'] },
    { key: 'sysaircon', name: '시스템에어컨', icon: '🌬️', cats: ['sysaircon'] },
    { key: 'tv', name: 'TV', icon: '📺', cats: ['tv'] },
    { key: 'water', name: '정수기', icon: '💧', cats: ['water'] },
    { key: 'airpurifier', name: '공기청정기', icon: '🍃', cats: ['airpurifier'] },
    { key: 'cleaner', name: '청소기', icon: '🧹', cats: ['cleaner'] },
    { key: 'dishwasher', name: '식기세척기', icon: '🍽️', cats: ['cooking'], seg: /인용|카운터탑/ },
    { key: 'induction', name: '인덕션·후드', icon: '🍳', cats: ['cooking'], seg: /전기레인지|인덕션|후드/ },
    { key: 'monitor', name: '모니터', icon: '🖥️', cats: ['monitor'] },
    { key: 'galaxy', name: '갤럭시 탭·북', icon: '💻', cats: ['tab', 'book'] },
    { key: 'audio', name: '사운드바·오디오', icon: '🔊', cats: ['audio'] },
    { key: 'dehumid', name: '제습기', icon: '💨', cats: ['dehumid'] }
  ];
  var PAGE_BY = {};
  PAGES.forEach(function (p) { PAGE_BY[p.key] = p; });

  // 구독센터 페이지 폴더: 지금 페이지 주소(htmid=<폴더>/sub_…)를 따른다 — 웹FTP subscribe/ · 예전 service/ 모두 동작
  var PAGE_DIR = CFG.pageDir || (/[?&]htmid=([\w-]+\/)sub_/.exec(location.search) || [])[1] || 'subscribe/';
  // 2026-11-13: 고도몰 디자인 페이지(htmid=subscribe/…)가 '요청하신 작업을 처리할 수 없습니다' 로 막혀 — 설정이 없으면 웹FTP 구독센터(/data/gudok/)로 보낸다
  var GD = CFG.gudokDir || '/data/gudok/';
  var LINK = {
    home: CFG.homeUrl || GD + 'index.html',
    cat: CFG.catUrl || GD,
    card: CFG.cardUrl || GD + 'card.html',
    guide: CFG.guideUrl || GD + 'guide.html',
    find: CFG.findUrl || GD + 'find.html',
    view: CFG.viewUrl || GD + 'view.html?model=',
    bundle: CFG.bundleUrl || GD + 'bundle.html',
    // 이벤트(2026-11-11): 예전에 올린 정적 페이지 설정엔 eventUrl 이 없다 → 카드 혜택 주소 옆 event.html
    event: CFG.eventUrl || (/card\.html$/.test(CFG.cardUrl || '') ? CFG.cardUrl.replace(/card\.html$/, 'event.html') : GD + 'event.html'),
    rental: CFG.rentalUrl || (/card\.html$/.test(CFG.cardUrl || '') ? CFG.cardUrl.replace(/card\.html$/, 'rental.html') : GD + 'rental.html'),   // B2B 렌탈 (2026-12-04 · 사업자몰 렌탈 상품)
    b2b: CFG.b2bUrl || 'https://www.samsungsh.co.kr/board/view.php?&bdId=blog&sno=121',   // 사업자 구독 (시흥몰 B2B 구독 페스티벌 글 · 2026-11-04)
    consult: CFG.consultUrl || '/main/html.php?htmid=service/SamSungSubscription.html'
  };
  var SITE = CFG.site || location.protocol + '//' + location.host;

  /* ---------- 공용: 다품목 계산기 담기 (localStorage) — 구독센터 모든 화면이 같은 바구니를 쓴다 (2026-10-30) ---------- */
  var CART_KEY = 'ss_bundle_v1', CART_MAX = 10;
  window.SUB_CART = window.SUB_CART || {
    get: function () { try { var v = JSON.parse(localStorage.getItem(CART_KEY) || '[]'); return v instanceof Array ? v : []; } catch (e) { return []; } },
    set: function (items) { try { localStorage.setItem(CART_KEY, JSON.stringify(items.slice(0, CART_MAX))); } catch (e) {} this.changed(); },
    has: function (model) { return this.get().some(function (it) { return it.m === model; }); },
    add: function (model, opt) {
      var items = this.get(), i = -1;
      items.forEach(function (it, k) { if (it.m === model) i = k; });
      var it = { m: model };
      if (opt) for (var k in opt) if (opt[k] !== undefined && opt[k] !== '') it[k] = opt[k];
      if (i >= 0) items[i] = it; else { if (items.length >= CART_MAX) return false; items.push(it); }
      this.set(items); return true;
    },
    remove: function (model) { this.set(this.get().filter(function (it) { return it.m !== model; })); },
    clear: function () { this.set([]); },
    count: function () { return this.get().length; },
    changed: function () { try { document.dispatchEvent(new CustomEvent('ss-cart')); } catch (e) {} }
  };
  /* ---------- 공용: 색상만 다른 모델 묶기 ----------
     삼성 모델명은 마지막 숫자 뒤 글자가 색상이다 (RM80F91H1X · RM80F91H1W · RM70F64Q1XJ · RM70F90M1DD / 콤보 WD90H25AHY → AH 모델 + Y 색상, 수납장 세트 N1 은 유지).
     규칙: 마지막 숫자 뒤 영문이 1~2자면 전부 색상, 3자 이상이면 마지막 1자만 색상. 같은 품목·세부유형 안에서만 묶는다 */
  window.SUB_FAMILY = window.SUB_FAMILY || function (model) {
    var m = /^(.*\d)([A-Z]+?)(N\d)?$/.exec(String(model || '').toUpperCase());
    if (!m) return model;
    var letters = m[2], keep = letters.length >= 3 ? letters.slice(0, -1) : '';
    return m[1] + keep + (m[3] || '');
  };
  function toast(msg, href, label) {
    var t = document.getElementById('ssToast');
    if (!t) { t = document.createElement('div'); t.id = 'ssToast'; t.className = 'ss-toast'; document.body.appendChild(t); }
    t.innerHTML = '<span>' + esc(msg) + '</span>' + (href ? '<a href="' + esc(href) + '">' + esc(label || '보기') + '</a>' : '');
    t.classList.add('is-on');
    clearTimeout(toast.t); toast.t = setTimeout(function () { t.classList.remove('is-on'); }, 3500);
  }
  function addToCart(model) {
    if (!window.SUB_CART.add(model)) { toast('묶음 계산기에는 최대 ' + CART_MAX + '개까지 담을 수 있습니다', LINK.bundle, '계산기 보기'); return; }
    toast('묶음 계산기에 담았습니다 · ' + window.SUB_CART.count() + '개', LINK.bundle, '계산하기');
    track('ss_cart_add', { ss_model: model });
  }
  var UTM = 'sub_' + (CFG.page || 'home') + (CFG.key ? '_' + CFG.key : '');

  function fmt(n) { return String(Math.round(n)).replace(/\B(?=(\d{3})+(?!\d))/g, ','); }
  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); }
  function $all(sel) { return Array.prototype.slice.call(root.querySelectorAll(sel)); }
  function track(name, extra) {
    var ev = { event: name, ss_page: CFG.page || '', ss_key: CFG.key || '' };
    for (var k in extra) ev[k] = extra[k];
    if (window.dataLayer) window.dataLayer.push(ev);
  }
  function loadScript(src, ok, fail) {
    var s = document.createElement('script');
    s.src = src; s.onload = ok; s.onerror = fail || ok;
    document.head.appendChild(s);
  }
  // 주소에 ? 가 없으면 ? 로, 있으면 & 로 잇는다 (고도몰 html.php?htmid=… · /data/gudok/find.html 모두)
  function withQ(u, q) { return q ? u + (u.indexOf('?') < 0 ? '?' : '&') + q : u; }
  // 모델별 정적 페이지(m/<모델>.html · 2026-11-04 · 검색엔진용) — 있으면 그 주소, 없으면 view.html?model= (목록 = sdp/sub/sub_static.js)
  function staticView(m) {
    var S = window.SUB_STATIC, b = CFG.viewStatic;
    if (!S || !b) return '';
    if (!S.set) { S.set = {}; String(S.m || '').split(' ').forEach(function (x) { if (x) S.set[x] = 1; }); }
    return S.set[m] ? b + String(m).replace(/\//g, '_') + '.html' : '';
  }
  function modelHref(base, m, q) { var s = staticView(m); return s ? s + (q ? '?' + q : '') : base + encodeURIComponent(m) + (q ? '&' + q : ''); }
  function catHref(key) { return LINK.cat + key + '.html'; }
  function viewHref(model, medium) {
    return modelHref(LINK.view, model, 'utm_source=' + UTM + '&utm_medium=' + (medium || 'list'));
  }
  // SamSungSubscription.html 자동채움 파라미터 (sub_find.js 와 같은 형식)
  function consultHref(r, where) {
    var page = PAGE_BY[CFG.key];
    var memo = '[구독센터' + (page ? ' ' + page.name : '') + '] ' + (r ? r.model + (r.seg ? ' (' + r.seg + ')' : '') + ' · 월 ' + fmt(r.min) + '원~' : '구독 문의');
    var product = r ? IDX.cats[r.cat] : page ? IDX.cats[page.cats[0]] : '';
    var q = 'from=subcenter' + (product ? '&product=' + encodeURIComponent(product) : '') +
      '&purpose=' + encodeURIComponent('신규구독') + (r ? '&model=' + encodeURIComponent(r.model) : '') +
      '&memo=' + encodeURIComponent(memo) + '&src=' + encodeURIComponent('구독센터') +
      '&utm_source=' + UTM + '&utm_medium=' + (where || 'consult');
    return LINK.consult + (LINK.consult.indexOf('?') >= 0 ? '&' : '?') + q;
  }

  /* ---------- 세부유형 화면 이름 — sub_find.js · sub_view.js · sub_tab.js 의 SEG_LABEL_RULES 와 같은 규칙 ---------- */
  var SEG_LABEL_RULES = [
    [/^Entry_-(\d+)_더무빙$/, '$1형 이하 · 더 무빙스타일'], [/ \+ 4K_-(\d+)$/, ' + 보조 TV $1형 이하'], [/\(2인\)/, '(2인 설치)'],
    [/^Premium_4K_/, '프리미엄 4K '], [/^Premium_/, '프리미엄 '], [/^Entry_/, ''], [/^일반모니터 /, '일반 '],
    [/(\d+)이하/, '$1형 이하'], [/(\d+)이상 \((\d+)-(\d+)\)/, '$2~$3형'],
    [/(^|[ (])(\d{2,3})-(\d{2,3})(?=$|[ )(])/, '$1$2~$3형'], [/(^|[ _])-(\d{2,3})$/, '$1$2형 이하'],
    [/_M1\/M7$/, ' · 스마트 M1/M7'], [/_OLED$/, ' · OLED'], [/^SD Sound Device /, '사운드바 '],
    [/^AI로봇청소기_26신제품/, 'AI 로봇청소기 2026'], [/_/g, ' ']
  ];
  function segLabel(seg) {
    var s = String(seg || '');
    for (var i = 0; i < SEG_LABEL_RULES.length; i++) s = s.replace(SEG_LABEL_RULES[i][0], SEG_LABEL_RULES[i][1]);
    return s.replace(/\s+/g, ' ').replace(/^\s|\s$/g, '');
  }
  // 세부유형 이름이 "~ 공통" 이면 화면에서 뺀다 (건조기 공통 → 건조기)
  function segShort(seg) { return segLabel(seg).replace(/\s*공통$/, ''); }

  /* ---------- 데이터 ---------- */
  var rows = [], byModel = {}, CAT = { m: {}, img: '' };
  var CARDS = window.SUB_CARDS || null, POL = window.SUB_POLICY || null;
  var planState = {}, planWait = {};

  function cleanName(s) {
    return String(s || '').replace(/\s*\*+\s*$/, '').replace(/\s*(삼성본사직배송|본사직배송)\s*/g, ' ').replace(/\s{2,}/g, ' ').replace(/^\s|\s$/g, '');
  }
  function pageOf(r) {
    for (var i = 0; i < PAGES.length; i++) {
      var p = PAGES[i];
      if (p.cats.indexOf(r.cat) < 0) continue;
      if (!p.seg) return p;
      if (r.seg && p.seg.test(r.seg)) return p;
    }
    return null;
  }
  // 이름 없는 TV·모니터는 모델명에서 크기·라인업을 읽는다 (KQ65QNH80… → Neo QLED 65형)
  function modelHint(r) {
    var m;
    if (r.cat === 'tv' && (m = r.model.match(/^(KMR|KQ|KU)(\d{2,3})([A-Z]+)/))) {
      var line = m[1] === 'KMR' ? 'Micro RGB' : m[1] === 'KU' ? (/^MH/.test(m[3]) ? 'Mini LED' : /^LS/.test(m[3]) ? '더 무빙스타일' : 'UHD') : /^QN/.test(m[3]) ? 'Neo QLED' : /^S/.test(m[3]) ? 'OLED' : 'QLED';
      return '삼성 ' + line + ' ' + m[2] + '형 TV' + (/보조|\+/.test(r.seg) ? ' 세트' : '');
    }
    if (r.cat === 'monitor' && (m = r.model.match(/^L[SC](\d{2})/))) return '삼성 ' + m[1] + '형 모니터';
    return '';
  }
  function displayName(r) {
    if (r.name) return r.name;
    if (r.sname) return /^삼성/.test(r.sname) ? r.sname : '삼성 ' + r.sname;   // 시흥몰 상품명이 없으면 삼성닷컴 제품명 (용량·화면·세트 구성이 이름에 들어 있다)
    var hint = modelHint(r);
    if (hint) return hint;
    var p = r.seg ? pageOf(r) : null;
    var kind = p && p.key !== 'galaxy' ? p.name : IDX.cats[r.cat];
    var s = r.seg ? segShort(r.seg) : '';
    if (s && s.indexOf(kind) >= 0) kind = '';
    return ('삼성 ' + kind + (s ? ' ' + s : '')).replace(/\s+/g, ' ');
  }
  function buildRows() {
    for (var m in IDX.m) {
      if (!IDX.m.hasOwnProperty(m)) continue;
      var e = IDX.m[m];
      if (!e || !(e[1] > 0) || !IDX.cats[e[0]]) continue;
      var c = CAT.m[m];
      var r = { model: m, cat: e[0], min: e[1], seg: '', name: c ? cleanName(c[1]).replace(/^(.+) \1$/, c[7] ? '' : '$1') : '', goodsNo: c && c[0] ? String(c[0]) : '',
        img: c && c[2] ? (/^https?:/.test(c[2]) ? c[2] : CAT.img + c[2]) : '', lump: c ? c[3] || 0 : 0,
        imgRep: !!(c && /^[sgc]$/.test(c[4] || '')),
        sname: c && c[7] ? String(c[7]).replace(/<[^>]*>/g, ' ').replace(/\s{2,}/g, ' ').replace(/\s+,/g, ',').replace(/^\s+|\s+$/g, '') : '', opt: c && c[8] ? String(c[8]).replace(/^\s+|\s+$/g, '') : '' };   // 삼성닷컴 제품명·옵션(색상 등) — 목록에서 제품 차이·색상 표기 (2026-12-16)   // s·g·c = 같은 세부유형·품목의 다른 모델 사진
      rows.push(r); byModel[m] = r;
    }
  }
  function loadPlans(cat, cb) {
    if (planState[cat] === 'done') return cb();
    (planWait[cat] = planWait[cat] || []).push(cb);
    if (planState[cat] === 'loading') return;
    planState[cat] = 'loading';
    loadScript((CFG.dataBase || '/data/js/sub/') + 'sub_plans_' + cat + '.js' + (CFG.noVer ? '' : '?v=' + encodeURIComponent(CFG.ver || IDX.ver)), function () {
      var P = (window.SUB_PLANS || {})[cat] || {};
      rows.forEach(function (r) { if (r.cat === cat && P[r.model]) { r.seg = P[r.model].s || ''; r.plans = P[r.model].p || []; } });
      planState[cat] = 'done';
      var q = planWait[cat]; planWait[cat] = [];
      q.forEach(function (f) { f(); });
    });
  }
  function loadCats(cats, cb) {
    var left = cats.length;
    if (!left) return cb();
    cats.forEach(function (c) { loadPlans(c, function () { if (--left === 0) cb(); }); });
  }
  function rowsOf(p) {
    return rows.filter(function (r) { return p.cats.indexOf(r.cat) >= 0 && (!p.seg || (r.seg && p.seg.test(r.seg))); });
  }

  // 제휴카드 할인 — 기본 카드·실적 구간은 데이터센터 정책 SUB_POLICY.defaults (구독탭·상세와 같은 기준 · mvp_253). CFG.defaultCard 가 있으면 그게 먼저, 정책에 없는 구간이면 가장 낮은 구간
  function cardInfo() {
    if (!CARDS) return null;
    var df = (POL && POL.defaults) || {}, want = CFG.defaultCard || df.card || '';
    var name = want && CARDS[want] ? want : Object.keys(CARDS)[0];
    var cd = CARDS[name]; if (!cd || !cd.t) return null;
    var tiers = Object.keys(cd.t), tier = df.tier && tiers.indexOf(df.tier) >= 0 ? df.tier : tiers[0];
    return { name: name, tier: tier, off: cd.t[tier] || 0, base: cd.base ? cd.base[tier] || cd.t[tier] : cd.t[tier],
      minMonthly: cd.minMonthly ? cd.minMonthly[tier] || 0 : 0 };
  }
  var CARD1 = null;
  function cardNet(r) {
    if (!CARD1) return 0;
    var off = CARD1.minMonthly && r.min < CARD1.minMonthly ? CARD1.base : CARD1.off;
    return Math.max(0, r.min - off);
  }
  function maxCardOff() {
    if (!CARDS) return 0;
    var mx = 0;
    for (var k in CARDS) { var t = CARDS[k].t || {}; for (var j in t) if (t[j] > mx) mx = t[j]; }
    return mx;
  }

  /* ---------- 카드 혜택 배지 (2026-11-04 · 경쟁사처럼 최대혜택가·포인트·구독료 지원을 카드에서 바로) ----------
     포인트 = 데이터센터 정책 SUB_POLICY.points[모델] (삼성닷컴 적립 예정 멤버십 포인트 · 구독탭과 같은 원본)
       2026-11-27: 삼성닷컴 totalPoint(pt.total)가 있으면 그대로 · 없으면(형제 모델 추정 est) 색인 4번째 값(제품구독료) × 정률% + × 기본% (따로 버림) + 추가
       (11-06 의 총구독료 기준은 삼성닷컴보다 크게 나왔음 — 예: WD90H25AHW 331,420P vs 삼성닷컴 314,510P)
     구독료 지원 = SUB_POLICY.promos 중 기간 안 · 이 모델이 대상인 "N개월 구독료 상당" 행사 */
  function pointOf(m) {
    var pt = POL && POL.points && POL.points[m]; if (!pt) return 0;
    if (pt.est) return 0;   // 2026-11-27 사용자 결정: 삼성닷컴에 값이 없는 모델(형제 모델 추정 est)은 포인트를 보이지 않는다(문의 후 확인)
    if (pt.total > 0) return +pt.total;   // 2026-11-27: 삼성닷컴이 준 값 그대로(최장 약정 최저 제품구독료 기준 · 상품 페이지 처음 화면과 같음)
    var e = IDX.m[m], base = e && e[3] > 0 ? e[3] : 0;   // 색인 4번째 = 월 구독료가 가장 낮은 요금제의 제품구독료 (build_sub.mjs · 예전 판은 총구독료)
    var v = Math.floor(base * (+pt.rate || 0) / 100) + Math.floor(base * (+pt.base || 0) / 100) + (+pt.add || 0);
    return v > 0 ? v : 0;
  }
  var TODAY = (function () { var d = new Date(); return d.getFullYear() + '-' + ('0' + (d.getMonth() + 1)).slice(-2) + '-' + ('0' + d.getDate()).slice(-2); })();
  /* 2026-11-30 사용자 결정: 12월은 N개월 구독료 지원 미운영 — 이 날짜 전에 끝나는 행사는 카드·이벤트 화면에 표시하지 않는다(상품 화면 계산기는 행사 마지막 날까지 그대로) */
  var PROMO_SHOW_FROM = '2026-12-01';
  function livePromos() {
    return ((POL && POL.promos) || []).filter(function (p) {
      return p && p.months > 0 && !p.hidden && !(p.from && p.from > TODAY) && !(p.to && (p.to < TODAY || p.to < PROMO_SHOW_FROM)) && p.models && p.models.length;   // 품목 전체 행사는 상세에서 (카드에선 모델 지정 행사만)
    });
  }
  // 이 모델의 구독료 지원 — 개월 수가 가장 많은 행사 { months, term: '6년'·'최장' … , p }
  function promoOf(m) {
    var best = null;
    livePromos().forEach(function (p) {
      if (p.models.indexOf(m) < 0) return;
      if (!best || p.months > best.months) best = { months: p.months, term: (/(\d+년|최장) 약정/.exec(p.text || '') || [])[1] || '', lions: /라이온즈/.test(p.text || ''), p: p };   // lions: 라이온즈 우승 기념 추가 6개월 (2026-11-13 ~ 24)
    });
    return best;
  }
  function promoMonths(m) { var o = promoOf(m); return o ? o.months : 0; }
  // 삼성닷컴 후기 별점 — sub_reviews.js 를 HTML 이 안 실어도 받아 와서 이미 그린 카드에 배지를 붙인다 (2026-11-04)
  function loadReviews() {
    if (window.SUB_REVIEWS || loadReviews.on || !CFG.dataBase && !document.querySelector('.ss-card')) return;
    loadReviews.on = 1;
    var s = document.createElement('script'); s.charset = 'utf-8';
    s.src = (CFG.dataBase || '/data/js/sub/') + 'sub_reviews.js';
    s.onload = function () {
      var M = window.SUB_REVIEWS && window.SUB_REVIEWS.m; if (!M) return;
      $all('.ss-card-link[data-model]').forEach(function (a) {
        var rv = M[a.getAttribute('data-model')]; if (!rv || rv[1] < 3 || a.querySelector('.is-rv')) return;
        var ps = a.querySelector('.ss-perks');
        if (!ps) { ps = document.createElement('span'); ps.className = 'ss-perks'; var at = a.querySelector('.ss-net') || a.querySelector('.ss-price'); if (!at) return; at.parentNode.insertBefore(ps, at.nextSibling); }
        ps.insertAdjacentHTML('afterbegin', '<span class="ss-perk is-rv">★ ' + (+rv[0]).toFixed(1) + ' <small>후기 ' + fmt(rv[1]) + '</small></span>');
      });
    };
    document.head.appendChild(s);
  }
  function perksHtml(r, net) {
    setTimeout(loadReviews, 0);
    var out = [], pts = pointOf(r.model), pm = promoMonths(r.model), rv = window.SUB_REVIEWS && window.SUB_REVIEWS.m && window.SUB_REVIEWS.m[r.model];
    if (CARD1 && net === 0) out.push('<span class="ss-perk is-zero">최대혜택 월 0원</span>');

    if (rv && rv[1] >= 3) out.push('<span class="ss-perk is-rv">★ ' + (+rv[0]).toFixed(1) + ' <small>후기 ' + fmt(rv[1]) + '</small></span>');
    if (pts >= 1000) out.push('<span class="ss-perk">멤버십 ' + (pts >= 10000 ? fmt(Math.floor(pts / 1000) * 1000) : fmt(pts)) + 'P 적립</span>');
    return out.length ? '<span class="ss-perks">' + out.join('') + '</span>' : '';
  }

  /* 일시불보다 얼마나 저렴한지 (2026-11-10) — SUB_INDEX.save[모델] = 시흥몰 일시불가 − 구독 실제 부담 최솟값 (구독탭 절감액과 같은 식 · build_sub.mjs bestNet)
     구독이 더 저렴한 모델만 값이 있다. 색상이 여럿이면 값이 있는 색상 중 가장 작은 금액 */
  function saveOf(r) {
    var S = IDX.save || {}, list = r.variants || [r], v = 0;
    list.forEach(function (x) { var a = S[x.model]; if (a > 0 && (!v || a < v)) v = a; });
    return v;
  }
  function saveShort(v) { return v >= 10000 ? fmt(Math.floor(v / 10000)) + '만원' : fmt(v) + '원'; }   // 좁은 화면용 (내림)
  function saveNote(list) {
    return list.some(saveOf) ? '<p class="ss-save-note">일시불 비교는 시흥몰 판매가 기준이며, ' + (window.SUB_POLICY && window.SUB_POLICY.autopay && window.SUB_POLICY.autopay.rate > 0 ? '자동납부·' : '') + '제휴카드 청구할인(전월 실적 충족 시)·적립 포인트를 반영한 선납 없음 기준 최대 금액입니다.</p>' : '';
  }
  /* 구독료 최대 n원 지원 (2026-11-17) — 본사 구독료 지원 리스트(sub_promo_amt.js · tools/sub/promo_list_from_xlsx.py) 월구독료 × 지원 개월 의 최댓값
     판촉 기간(라이온즈 11/13~24) 안이면 판촉 개월 값, 아니면 평소 값 · 색상이 여럿이면 가장 큰 값 */
  function supAmtOf(r) {
    var A = window.SUB_PROMO_AMT; if (!A || !A.m) return 0;
    var on = function (w) { return w && !(w.from && w.from > TODAY) && !(w.to && (w.to < TODAY || w.to < PROMO_SHOW_FROM)); }, inWin = on(A.win), inBase = !A.base || on(A.base), v = 0;
    (r.variants || [r]).forEach(function (x) { var a = A.m[x.model]; if (!a) return; var n = inWin && a[1] > 0 ? a[1] : inBase ? a[0] : 0; if (n > v) v = n; });
    return v;
  }
  /* 카드 머리 띠 높이를 화면의 한 줄(행)마다 맞춘다 (2026-11-17) — 같은 행에서 띠 줄 수가 가장 많은 카드에 맞추고, 행에 띠가 하나도 없으면 띠 자리를 없앤다 */
  /* 2027-01-01 첫 로딩 줄이기 — 아직 화면 가까이 오지 않아 브라우저가 그리기를 미룬 구역(sub_shop.css content-visibility:auto)은 건너뛴다.
     그 안을 재면 미룬 계산을 억지로 다 하게 된다. 구역이 그려지기 시작할 때(아래 contentvisibilityautostatechange) · 스크롤이 멈출 때 다시 맞춘다 */
  function cvSkipped(el) { try { return !!el.checkVisibility && el.checkVisibility() && !el.checkVisibility({ contentVisibilityAuto: true }); } catch (e) { return false; } }
  function fitBands() {
    Array.prototype.slice.call(document.querySelectorAll('.ss-grid')).forEach(function (g) {
      if (cvSkipped(g)) return;
      var rows = {};
      Array.prototype.slice.call(g.querySelectorAll('.ss-bands')).forEach(function (b) { var c = b.closest('.ss-card') || b, k = Math.round(c.offsetTop); (rows[k] = rows[k] || []).push(b); });
      Object.keys(rows).forEach(function (k) {
        var n = 0; rows[k].forEach(function (b) { if (b.children.length > n) n = b.children.length; });
        rows[k].forEach(function (b) { if (b.getAttribute('data-rows') !== String(n)) b.setAttribute('data-rows', n); });
      });
    });
  }
  (function () {
    var t = 0, go = function () { clearTimeout(t); t = setTimeout(fitBands, 30); };
    window.addEventListener('resize', go);
    document.addEventListener('contentvisibilityautostatechange', function (e) { if (!e.skipped) go(); }, true);
    var st = 0; window.addEventListener('scroll', function () { clearTimeout(st); st = setTimeout(fitBands, 200); }, { passive: true });
    if (window.MutationObserver) new MutationObserver(function (ms) {
      for (var i = 0; i < ms.length; i++) if (ms[i].type === 'childList' && ms[i].addedNodes.length) return go();
    }).observe(document.documentElement, { childList: true, subtree: true });
  })();
  function supAmtHtml(r) {
    var v = supAmtOf(r);
    return v ? '<span class="ss-supamt">+구독료 <b class="ss-save-f">' + fmt(v) + '원</b><b class="ss-save-s">' + saveShort(v) + '</b> 지원</span>' : '';
  }
  function supHtml(r, medium) {
    var o = promoOf(r.model); if (!o) return '';
    return '<span class="ss-sup' + (medium === 'event' ? ' is-ev' : '') + (o.lions ? ' is-lions' : '') + '">' + (o.lions ? '<em>🏆 라이온즈 우승 기념 +6개월</em>' : '') + '구독료 지원 <b>' + o.months + '개월</b><small>' + (medium === 'event' && o.term ? esc(o.term) + ' 약정 시 포인트' : '상당 멤버십 포인트') + '</small></span>';
  }
  /* ---------- 조각 ---------- */
  function priceHtml(r) {
    var net = cardNet(r);
    return '<span class="ss-price"><small>월</small> ' + fmt(r.min) + '<small>원~</small></span>' +
      (CARD1 && net < r.min ? '<span class="ss-net">' + esc(CARD1.name) + ' 할인 시 <b>월 ' + fmt(net) + '원~</b></span>' : '') + perksHtml(r, net);
  }
  /* 매장 진열 (2026-11-18 시안) — sub_store.js 의 모델 목록 · 색상 묶음은 하나라도 있으면 */
  function storeSet() {
    var S = window.SUB_STORE; if (!S || !S.m) return null;
    if (!S.set) { S.set = {}; S.m.forEach(function (x) { S.set[x] = 1; }); }
    return S.set;
  }
  function inStore(r) { var set = storeSet(); return !!set && (r.variants || [r]).some(function (v) { return set[v.model]; }); }
  /* 키워드 찾기 (2026-11-18 시안) — 띄어쓰기로 나눈 낱말이 상품명·모델명·세부유형에 모두 들어 있으면 · 대소문자·띄어쓰기 무시 */
  function normQ(x) { return String(x || '').toLowerCase().replace(/\s+/g, ''); }
  function hayOf(r) {
    if (r.hay == null) r.hay = normQ([displayName(r), r.name, r.seg, segShort(r.seg)].concat((r.variants || [r]).map(function (v) { return v.model + ' ' + (v.name || ''); })).join(' '));
    return r.hay;
  }
  function matchQ(r, q) {
    var ws = String(q || '').toLowerCase().split(/\s+/).filter(Boolean); if (!ws.length) return true;
    var h = hayOf(r); return ws.every(function (w) { return h.indexOf(w) >= 0; });
  }
  /* 목록에서 색상·제품 차이 표기 (2026-12-16) — 삼성닷컴 제품명에서 규격(용량·크기·괄호 안 특징·세트 구성)을 뽑아 칩으로, 옵션(색상)은 색 점으로.
     색 점을 누르면 그 카드만 그 색상 모델의 사진·모델명·가격·링크로 바뀐다 */
  var SW_HEX = [['화이트', '#f6f5f1'], ['바닐라', '#f3ead2'], ['크림', '#f2ead8'], ['샴페인', '#e6d5b8'], ['베이지', '#dccdb6'], ['그레이지', '#c2b8aa'], ['피치', '#f6c7a8'], ['핑크골드', '#e8b9a6'], ['핑크', '#f3c1cf'],
    ['라일락', '#cdbfe6'], ['바이올렛', '#8f7fc2'], ['플럼', '#6f4a63'], ['블루베리', '#4b4f8a'], ['네이비', '#1f2a4d'], ['아이스블루', '#cfe3f2'], ['스카이 블루', '#a9cdec'], ['라이트 블루', '#b9d6ee'], ['블루 그레이', '#8a9bb0'], ['블루 블랙', '#1c2536'], ['블루', '#3f6fb5'],
    ['세이지', '#a9b8a0'], ['민트', '#bfe3d6'], ['그린', '#6f9b7c'], ['옐로우', '#f0d46a'], ['골드', '#cdb27a'], ['이녹스', '#b9bcc0'], ['스테인리스', '#b4b7ba'], ['메탈', '#8d9096'], ['실버', '#c9ccd1'], ['다크스틸', '#4a4d52'], ['스틸', '#9a9da2'],
    ['그라파이트', '#3c3d40'], ['차콜', '#3a3b3f'], ['캐비어', '#18181a'], ['블랙', '#141416'], ['다크 그레이', '#55575c'], ['그레이', '#9c9ea3']];
  function swHexOne(name) { for (var i = 0; i < SW_HEX.length; i++) if (name.indexOf(SW_HEX[i][0]) >= 0) return SW_HEX[i][1]; return ''; }
  // 색상 이름이면 점 색(두 색 조합은 반반), 색상이 아닌 옵션(크기·설치 방식 등)이면 ''
  function swBg(opt) {
    if (!opt) return '';
    var ps = opt.split(/\s*[+\/]\s*/).map(swHexOne);
    if (!ps[0] || ps.some(function (x) { return !x; })) return '';
    return ps.length > 1 ? 'linear-gradient(90deg,' + ps[0] + ' 50%,' + ps[1] + ' 50%)' : ps[0];
  }
  function specTags(r) {
    var n = r.sname || r.name || '', out = [], seen = {}, m;
    function add(t) { t = String(t || '').replace(/^\s+|\s+$/g, ''); if (t && t.length <= 16 && !seen[t] && out.length < 4) { seen[t] = 1; out.push(t); } }
    if ((m = n.match(/\d+(?:\.\d+)?(?:\/\d+(?:\.\d+)?)*\s?(?:kg|L|㎡|인용|형)(?![가-힣A-Za-z])/))) add(m[0]);
    n.replace(/\(([^)]*)\)/g, function (x, inner) { inner.split(/\s*,\s*/).forEach(add); return x; });
    n.replace(/\)?\s*\+\s*([가-힣A-Za-z ]{2,10})$/, function (x, tail) { add(tail); return x; });
    return out;
  }
  function specHtml(r) {
    var t = specTags(r);
    return t.length ? '<span class="ss-spec">' + t.map(function (x) { return '<i>' + esc(x) + '</i>'; }).join('') + '</span>' : '';
  }
  var FAMS = {};
  function swHtml(r, fam, medium) {
    var list = fam || [r], cur = r.model;
    if (!fam && (!r.opt || specTags(r).indexOf(r.opt) >= 0)) return '';   // 옵션이 규격 칩과 같은 말이면(TV 163cm) 또 적지 않는다
    if (fam) fam.forEach(function (v) { FAMS[v.model] = fam; });
    var colorN = list.filter(function (v) { return swBg(v.opt); }).length;
    return '<span class="ss-sws" data-medium="' + esc(medium || '') + '">' + (fam ? '<em>' + (colorN ? '색상' : '옵션') + ' ' + fam.length + '종</em>' : '') +
      list.map(function (v) {
        var bg = swBg(v.opt), label = v.opt || v.model;
        return '<span class="ss-sw' + (v.model === cur ? ' is-on' : '') + (bg ? '' : ' is-txt') + '"' + (fam ? ' role="button" tabindex="0" data-sw="' + esc(v.model) + '"' : '') + ' title="' + esc(label + (v.opt ? ' · ' + v.model : '')) + '">' +
          (bg ? '<i style="background:' + bg + '"></i>' : '') + '<b>' + esc(label) + '</b></span>';
      }).join('') + '</span>';
  }
  // 색 점을 눌렀을 때: 그 카드만 고른 색상 모델로 다시 그린다 (묶음은 그대로 두고 대표만 바꿈)
  function swapColor(sw) {
    var li = sw.closest ? sw.closest('.ss-card') : null, m = sw.getAttribute('data-sw'), fam = FAMS[m], v = byModel[m];
    if (!li || !fam || !v) return;
    var box = sw.closest('.ss-sws'), o = {}; for (var k in v) o[k] = v[k];
    o.variants = [v]; o.fam = fam; o.hay = null;
    var tmp = document.createElement('ul'); tmp.innerHTML = card(o, box ? box.getAttribute('data-medium') : '');
    var fresh = tmp.firstChild; if (!fresh) return;
    li.parentNode.replaceChild(fresh, li);
    track('ss_color', { ss_model: m });
  }
  document.addEventListener('click', function (ev) {
    var sw = ev.target.closest ? ev.target.closest('[data-sw]') : null;
    if (!sw) return;
    ev.preventDefault(); ev.stopPropagation();
    if (!sw.classList.contains('is-on')) swapColor(sw);
  }, true);
  document.addEventListener('keydown', function (ev) {
    if (ev.key !== 'Enter' && ev.key !== ' ') return;
    var sw = ev.target.closest ? ev.target.closest('[data-sw]') : null;
    if (sw) { ev.preventDefault(); if (!sw.classList.contains('is-on')) swapColor(sw); }
  });
  function card(r, medium) {
    var p = pageOf(r), fam = r.fam || (r.variants && r.variants.length > 1 ? r.variants : null);
    var acts = medium === 'event';   // 이벤트 화면: 카드 아래 [담기] [상담 신청 →] (2026-11-11)
    return '<li class="ss-card' + (acts ? ' has-acts' : '') + (window.SUB_CART.has(r.model) ? ' in-cart' : '') + '"><a class="ss-card-link" href="' + esc(viewHref(r.model, medium)) + '" data-cta="view" data-model="' + esc(r.model) + '">' +
      /* 카드 머리 띠 (2026-11-17): 초록(일시불보다 저렴)·파랑(+구독료 지원)을 위에서부터 채운다 — 없는 줄은 빈칸 대신 같은 줄 카드들과 높이만 맞춘 연회색 머리 */
      /* 2026-11-18: 띠는 사진 칸 아래쪽에 얹는다 — 카드 위 빈칸·줄 맞춤 없이 (사용자: 빈칸 없애) */
      '<span class="ss-img">' + (inStore(r) ? '<span class="ss-store" title="삼성스토어 시흥 매장에서 직접 보실 수 있습니다"><i aria-hidden="true"></i>매장 진열</span>' : '') + supHtml(r, medium) +
      '<span class="ss-bands">' + (saveOf(r) ? '<span class="ss-save">일시불보다 <b class="ss-save-f">' + fmt(saveOf(r)) + '원</b><b class="ss-save-s">' + saveShort(saveOf(r)) + '</b> <i>더 </i>저렴</span>' : '') +
      supAmtHtml(r) + '</span>' + (r.img ? '<img src="' + esc(r.img) + '" alt="' + esc(displayName(r)) + '" loading="lazy">' +
        (r.imgRep ? '<span class="ss-imgnote">대표 이미지</span>' : '') : '<span class="ss-icon" aria-hidden="true">' + (p ? p.icon : '📦') + '</span>') + '</span>' +
      '<span class="ss-meta">' + esc(p ? p.name : IDX.cats[r.cat]) + (r.seg ? ' · ' + esc(segShort(r.seg)) : '') + '</span>' +
      '<strong class="ss-name">' + esc(displayName(r)) + '</strong>' +
      '<span class="ss-model">' + esc(r.model) + '</span>' +
      specHtml(r) + swHtml(r, fam, medium) +
      priceHtml(r) +
      '</a>' + (acts ? '<div class="ss-card-acts">' : '') +
      '<button type="button" class="ss-add" data-add="' + esc(r.model) + '" aria-label="묶음 계산기에 담기">' + (window.SUB_CART.has(r.model) ? '담김 ✓' : '+ 담기') + '</button>' +
      (acts ? '<a class="ss-card-cta" href="' + esc(consultHref(r, 'event_card')) + '" data-cta="consult">상담 신청 →</a></div>' : '') + '</li>';
  }
  // 색상만 다른 모델을 하나로 — 대표는 가장 저렴한 모델(사진 있는 것 우선), variants 에 전부 (월 구독료 낮은순)
  function groupColors(list) {
    var fam = {}, order = [];
    list.forEach(function (r) {
      var k = r.cat + '|' + r.seg + '|' + window.SUB_FAMILY(r.model);
      if (!fam[k]) { fam[k] = []; order.push(k); }
      fam[k].push(r);
    });
    return order.map(function (k) {
      var vs = fam[k].slice().sort(function (a, b) { return a.min - b.min || score(b) - score(a); });
      var rep = vs.filter(function (v) { return v.img && !v.imgRep; })[0] || vs[0];
      var o = {}; for (var key in rep) o[key] = rep[key];
      o.variants = vs; o.min = vs[0].min;
      return o;
    });
  }
  function minOf(list) { var m = 0; list.forEach(function (r) { if (!m || r.min < m) m = r.min; }); return m; }

  /* 홈 — 월 구독료 가격대별 보기 (구독 전용몰 목록 sub_list.js · 상품 찾기 sub_find.js 와 같은 구간 · 2026-11-03)
     최저 월 구독료(SUB_INDEX) 기준 · 색상만 다른 모델은 하나로
     2026-11-09: 가격대 × 품목으로 거르고 인기순(최근 12개월 구독 계약 순위 SUB_INDEX 5번째 · mvp_279)·낮은 가격순·높은 가격순으로 정렬 · 더 보기로 이어서 */
  var HBANDS = [['u10', '월 1만원 미만', 0, 9999], ['u20', '월 1만 ~ 2만원', 10000, 19999], ['u40', '월 2만 ~ 4만원', 20000, 39999],
    ['u60', '월 4만 ~ 6만원', 40000, 59999], ['u100', '월 6만 ~ 10만원', 60000, 99999], ['over', '월 10만원 이상', 100000, 1e12]];
  var HB_ALL = ['', '전체 가격', 0, 1e12];
  // 최신순(2026-11-11 · 사용자: 최신 제품들로 보여주면 좋겠어) — 제품 이름의 연식(2026·2025 …)이 높은 것부터, 같으면 인기순
  var HSORTS = [['new', '최신순'], ['pop', '인기순'], ['low', '낮은 가격순'], ['high', '높은 가격순']];
  var HB = { k: 'u40', c: '', s: 'new', more: 0 };
  // 연식: 이름의 '2026'·'2025' … (색상만 다른 모델은 그중 가장 최신) · 없으면 0
  function yearOf(r) {
    var y = 0;
    (r.variants || [r]).forEach(function (v) { var m = /20(1\d|2\d)/.exec(v.name || ''); if (m && +m[0] > y) y = +m[0]; });
    return y;
  }
  function hbKey(r) { var p = pageOf(r); return p ? p.key : ''; }
  // 색상만 다른 모델은 그중 가장 높은 순위로 (계약 이력이 없으면 맨 뒤)
  function popRank(r) {
    var best = 0;
    (r.variants || [r]).forEach(function (v) { var e = IDX.m[v.model], x = e && e[4] || 0; if (x && (!best || x < best)) best = x; });
    return best || 1e9;
  }
  function drawBands(el) {
    var all = groupColors(rows), bands = [HB_ALL].concat(HBANDS);
    function inB(r, b) { return r.min >= b[2] && r.min <= b[3]; }
    function bandOf(k) { return bands.filter(function (b) { return b[0] === k; })[0]; }
    if (!all.length) { el.innerHTML = ''; return; }
    if (HB.c && !all.some(function (r) { return hbKey(r) === HB.c; })) HB.c = '';
    if (!all.some(function (r) { return inB(r, bandOf(HB.k)) && (!HB.c || hbKey(r) === HB.c); })) { HB.k = ''; HB.more = 0; }
    var band = bandOf(HB.k), catN = {}, bandTotal = 0, hasRank = all.some(function (r) { return popRank(r) < 1e9; });   // 순위를 못 받은 판이면 '인기순'이라 부르지 않는다
    all.forEach(function (r) { if (inB(r, band)) { var k = hbKey(r); catN[k] = (catN[k] || 0) + 1; bandTotal++; } });
    var list = all.filter(function (r) { return inB(r, band) && (!HB.c || hbKey(r) === HB.c); }).sort(function (a, b) {
      if (HB.s === 'new') return yearOf(b) - yearOf(a) || popRank(a) - popRank(b) || score(b) - score(a) || a.min - b.min;
      if (HB.s === 'low') return a.min - b.min || score(b) - score(a);
      if (HB.s === 'high') return b.min - a.min || score(b) - score(a);
      return popRank(a) - popRank(b) || score(b) - score(a) || a.min - b.min;
    });
    var n = (+el.getAttribute('data-n') || 8) + HB.more, show = list.slice(0, n), cat = PAGE_BY[HB.c];
    var old = el.querySelector('.ss-hb-cats'), scroll = old ? old.scrollLeft : 0;
    // 칩 줄마다 소제목 (2026-11-11 · 사용자: "삼성 구독 가격대 선택 / 삼성 구독 품목 선택")
    el.innerHTML = '<div class="ss-hb-panel"><div class="ss-hb-row"><p class="ss-hb-label" id="ssHbL1">삼성 구독 가격대 선택</p>' +
      '<div class="ss-filter ss-hb-chips" role="group" aria-labelledby="ssHbL1">' + bands.map(function (b) {
        var c = all.filter(function (r) { return inB(r, b) && (!HB.c || hbKey(r) === HB.c); }).length;
        return '<button type="button" data-hband="' + b[0] + '" aria-pressed="' + (b[0] === HB.k) + '"' + (c ? '' : ' disabled') + '>' + b[1] + ' <small>' + fmt(c) + '</small></button>';
      }).join('') + '</div></div>' +
      '<div class="ss-hb-row"><p class="ss-hb-label" id="ssHbL2">삼성 구독 품목 선택</p>' +
      '<div class="ss-filter ss-hb-cats" role="group" aria-labelledby="ssHbL2"><button type="button" data-hcat="" aria-pressed="' + !HB.c + '">전체 품목 <small>' + fmt(bandTotal) + '</small></button>' +
      PAGES.map(function (p) {
        return catN[p.key] ? '<button type="button" data-hcat="' + p.key + '" aria-pressed="' + (HB.c === p.key) + '">' + esc(p.name) + ' <small>' + fmt(catN[p.key]) + '</small></button>' : '';
      }).join('') + '</div></div></div>' +
      '<div class="ss-hb-bar"><p class="ss-summary ss-hb-sum"><b>' + band[1] + (cat ? ' · ' + esc(cat.name) : '') + '</b> 구독 모델 <b>' + fmt(list.length) + '</b>개 <small>(색상만 다른 모델은 하나로' + (HB.s === 'pop' && hasRank ? ' · 인기순은 최근 1년 구독 계약이 많은 순' : '') + ')</small></p>' +
      '<div class="ss-filter ss-hb-sort" role="group" aria-label="정렬">' + HSORTS.map(function (s) {
        return '<button type="button" data-hsort="' + s[0] + '" aria-pressed="' + (HB.s === s[0]) + '">' + (s[0] === 'pop' && !hasRank ? '추천순' : s[1]) + '</button>';
      }).join('') + '</div></div>' +
      '<ul class="ss-grid">' + show.map(function (r) { return card(r, 'band'); }).join('') + '</ul>' + saveNote(show) +
      (list.length > show.length ? '<p class="ss-more ss-more-c"><button type="button" class="ss-hb-more" data-hmore>더 보기 (' + fmt(show.length) + ' / ' + fmt(list.length) + ')</button></p>' : '');
    if (scroll) { var now = el.querySelector('.ss-hb-cats'); if (now) now.scrollLeft = scroll; }
  }

  /* ---------- 이벤트: 구독료 지원 행사 모델 (2026-11-11) ----------
     data-ss="event" — SUB_POLICY.promos 중 지금 기간 안 · 모델 지정 행사(N개월 구독료 상당 포인트)의 모델을
     지원 개월 수 탭(6개월 · 3개월 …) × 품목 칩 × 정렬(인기순·낮은 가격순·높은 가격순)으로. 색상만 다른 모델은 하나로 */
  var EV = { k: '', c: '', s: 'pop', more: 0, cheap: /[?&]cheap=1(&|$)/.test(location.search) ? 1 : 0 };   // 주소 ?cheap=1 — 메뉴·문의 바의 「일시불보다 저렴한 구독」에서 올 때 (2026-12-17)
  function cheapHref(from) { return LINK.event + (LINK.event.indexOf('?') < 0 ? '?' : '&') + 'cheap=1' + (from ? '&utm_source=gudok&utm_medium=' + from + '&utm_content=cheap' : ''); }   // cheap: 일시불보다 저렴한 것만 (2026-11-12)
  function evDate(d) { var m = /^(\d{4})-(\d\d)-(\d\d)$/.exec(d || ''); return m ? (+m[2]) + '월 ' + (+m[3]) + '일' : ''; }
  // 다품목 구독 할인 (sub.policy multi · mvp_273) — 기간 안이면 이벤트 탭 하나
  function liveMulti() {
    var m = POL && POL.multi;
    if (!m || !m.rates || m.hidden || (m.from && m.from > TODAY) || (m.to && m.to < TODAY)) return null;
    return m;
  }
  function multiRatesText(m) {
    return Object.keys(m.rates).sort(function (a, b) { return a - b; }).map(function (y) { return y + '년 ' + Math.round(m.rates[y] * 1000) / 10 + '%'; }).join(' · ');
  }
  function drawEvent(el) {
    var ps = livePromos(), mu = liveMulti();
    var promoRows = groupColors(rows.filter(function (r) { return !!promoOf(r.model); }));
    promoRows.forEach(function (r) { var b = 0; (r.variants || [r]).forEach(function (v) { b = Math.max(b, promoMonths(v.model)); }); r.evM = b; });
    var ms = []; promoRows.forEach(function (r) { if (ms.indexOf(r.evM) < 0) ms.push(r.evM); }); ms.sort(function (a, b) { return b - a; });
    // 탭: 구독료 지원 개월 수(행사에 있는 것만) + 다품목 할인(정책에 있으면) — 근거 없는 탭은 만들지 않는다
    var tabs = ms.map(function (k) { return { k: String(k), name: k + '개월 구독료 지원' }; });
    var multiRows = null;
    if (mu) {
      var ex = mu.exclude || [];
      multiRows = groupColors(rows.filter(function (r) { return ex.indexOf(IDX.cats[r.cat]) < 0; }));
      tabs.push({ k: 'multi', name: '다품목 할인' });
    }
    if (!tabs.length) {
      el.innerHTML = '<p class="ss-empty">지금 진행 중인 구독 혜택 행사가 없습니다. <a href="' + esc(LINK.home) + '">구독센터 홈에서 다른 혜택 보기</a></p>';
      return;
    }
    if (!tabs.some(function (t) { return t.k === EV.k; })) EV.k = tabs[0].k;
    var isMulti = EV.k === 'multi';
    var all = isMulti ? multiRows : promoRows.filter(function (r) { return r.evM === +EV.k; });
    var cheapN = all.filter(saveOf).length;
    if (EV.cheap) all = all.filter(saveOf);
    if (EV.c && !all.some(function (r) { return hbKey(r) === EV.c; })) EV.c = '';
    var catN = {}, hasRank = all.some(function (r) { return popRank(r) < 1e9; });
    all.forEach(function (r) { var k = hbKey(r); catN[k] = (catN[k] || 0) + 1; });
    var list = all.filter(function (r) { return !EV.c || hbKey(r) === EV.c; }).sort(function (a, b) {
      if (EV.s === 'new') return yearOf(b) - yearOf(a) || popRank(a) - popRank(b) || score(b) - score(a) || a.min - b.min;
      if (EV.s === 'low') return a.min - b.min || score(b) - score(a);
      if (EV.s === 'high') return b.min - a.min || score(b) - score(a);
      return popRank(a) - popRank(b) || score(b) - score(a) || a.min - b.min;
    });
    var n = (+el.getAttribute('data-n') || 12) + EV.more, show = list.slice(0, n), cur = tabs.filter(function (t) { return t.k === EV.k; })[0];
    // 탭 설명 — 구독료 지원: 그 개월 수가 걸린 약정 조건 · 다품목 할인: 정책의 할인율
    var from = '', to = '', terms = [], notes = [], desc = '';
    if (isMulti) {
      from = mu.from || ''; to = mu.to || '';
      desc = '2품목 이상 동시 신규 구독 시 약정 기간별 월 구독료 추가 할인 <b>' + esc(multiRatesText(mu)) + '</b>' + (mu.exclude && mu.exclude.length ? ' <small>(' + esc(mu.exclude.join('·')) + ' 제외 · 상담 때 별도 안내)</small>' : '') +
        /* 2026-11-30: 12월 본사 품목별 정책(냉김정·조리기기 엑셀)의 동시 구독 행사 — 12월 정책 기간일 때만 */
        (mu.from >= '2026-12-01' && mu.from <= '2026-12-31' ? '<br><small>12월 함께 구독하기 좋은 제품 — 냉장고 + 김치냉장고 구독 패키지 · 1도어 냉장·냉동·김치 동시 구독 최대 20만 포인트</small><br><small>12월 1일부터 구독 선납금 카드사별 무이자할부 (12개월 이상 장기 무이자 미적용)</small>' : '');
    } else {
      ps.forEach(function (p) {
        if (p.months !== +EV.k) return;
        if (p.from && (!from || p.from < from)) from = p.from;
        if (p.to && (!to || p.to > to)) to = p.to;
        var t = String(p.text || ''), term = (/(\d+년|최장) 약정/.exec(t) || [])[1] || '';
        if (term && terms.indexOf(term) < 0) terms.push(term);
        (/\(([^)]*)\)\s*$/.exec(t) || ['', ''])[1].split('·').forEach(function (x) {
          x = x.replace(/^\s+|\s+$/g, ''); if (x && !/약정|^~/.test(x) && notes.indexOf(x) < 0) notes.push(x);
        });
      });
      terms.sort(function (a, b) { return (parseInt(b, 10) || 0) - (parseInt(a, 10) || 0); });
      desc = '<b>' + esc(terms.join(' · ')) + ' 약정</b> 선택 시, ' + EV.k + '개월 구독료 상당 삼성전자 멤버십 포인트 적립';
    }
    function lionsK(k) { return ps.some(function (p) { return p.months === +k && /라이온즈/.test(p.text || ''); }); }   // 라이온즈 우승 기념 탭 (2026-11-13)
    var old = el.querySelector('.ss-hb-cats'), scroll = old ? old.scrollLeft : 0;
    el.innerHTML = '<div class="ss-ev-tabbar" role="tablist" aria-label="구독 혜택">' + tabs.map(function (t) {
        return '<button type="button" role="tab" data-evm="' + t.k + '" aria-selected="' + (t.k === EV.k) + '">' + (lionsK(t.k) ? '<em class="ss-ev-lions">🏆 우승 기념</em>' : '') + esc(t.name) + '</button>';
      }).join('') + '</div>' +
      '<div class="ss-ev-head"><div><h3>' + esc(cur.name) + '</h3>' +
        (lionsK(EV.k) ? '<p class="ss-ev-lionsbox"><b>🏆 라이온즈 우승 기념</b><span>기존 ' + (EV.k - 6) + '개월 + <em>추가 6개월</em> = <strong>' + EV.k + '개월</strong> 구독료 상당 멤버십 포인트</span><small>11월 13일(금) ~ 24일(화) · 12일간만</small><a class="ss-ev-lionsmore" href="https://www.samsungsh.co.kr/board/view.php?&amp;bdId=blog&amp;sno=193" data-cta="lions_more">라이온즈 우승 기념 행사 자세히 보기 →</a></p>' : '') +
        '<p>' + desc + '</p>' +
        '<p class="ss-ev-period">' + (from || to ? '행사 기간 ' + (from ? evDate(from) : '') + ' ~ ' + (to ? evDate(to) : '') : '') + (notes.length ? ' · ' + esc(notes.join(' · ')) : '') +
        (isMulti ? ' · <a href="' + esc(LINK.bundle) + '">다품목 계산기로 할인 계산하기 →</a>' : '') + '</p></div>' +
        '<span class="ss-ev-count">' + fmt(list.length) + '개 상품</span></div>' +
      '<div class="ss-hb-panel"><div class="ss-hb-row"><p class="ss-hb-label" id="ssEvL1">삼성 구독 품목 선택</p>' +
      '<div class="ss-filter ss-hb-cats" role="group" aria-labelledby="ssEvL1"><button type="button" data-evc="" aria-pressed="' + !EV.c + '">전체 품목 <small>' + fmt(all.length) + '</small></button>' +
      PAGES.map(function (p) {
        return catN[p.key] ? '<button type="button" data-evc="' + p.key + '" aria-pressed="' + (EV.c === p.key) + '">' + esc(p.name) + ' <small>' + fmt(catN[p.key]) + '</small></button>' : '';
      }).join('') + '</div></div>' +
      '<div class="ss-hb-row"><p class="ss-hb-label" id="ssEvL2">일시불 대비</p><div class="ss-filter ss-hb-cats" role="group" aria-labelledby="ssEvL2">' +
        '<button type="button" data-evcheap="0" aria-pressed="' + !EV.cheap + '">전체 보기</button>' +
        '<button type="button" data-evcheap="1" aria-pressed="' + !!EV.cheap + '">일시불보다 저렴한 것만 <small>' + fmt(cheapN) + '</small></button></div></div></div>' +
      '<div class="ss-hb-bar"><p class="ss-summary ss-hb-sum"><small>색상만 다른 모델은 하나로' + (EV.cheap ? ' · 일시불(시흥몰 판매가)보다 구독 실제 부담이 적은 상품만' : '') + (EV.s === 'pop' && hasRank ? ' · 인기순은 최근 1년 구독 계약 기준' : '') + '</small></p>' +
      '<div class="ss-filter ss-hb-sort" role="group" aria-label="정렬">' + HSORTS.map(function (s) {
        return '<button type="button" data-evs="' + s[0] + '" aria-pressed="' + (EV.s === s[0]) + '">' + (s[0] === 'pop' && !hasRank ? '추천순' : s[1]) + '</button>';
      }).join('') + '</div></div>' +
      '<ul class="ss-grid">' + show.map(function (r) { return card(r, 'event'); }).join('') + '</ul>' + saveNote(show) +
      '<p class="ss-ev-note">' + (isMulti ? '다품목 할인은 2품목 이상을 같은 때 신규로 구독할 때 대마다 적용됩니다. 묶음 금액은 [담기] 후 다품목 계산기에서 확인할 수 있습니다.'
        : '카드 사진 위 배지의 약정 기간으로 계약해야 구독료 지원 포인트가 적립됩니다. 모델별 금액은 상품 화면 구독 계산기에서 확인할 수 있습니다.') + '</p>' +
      (list.length > show.length ? '<p class="ss-more ss-more-c"><button type="button" class="ss-hb-more" data-evmore>더 보기 (' + fmt(show.length) + ' / ' + fmt(list.length) + ')</button></p>' : '');
    if (scroll) { var now = el.querySelector('.ss-hb-cats'); if (now) now.scrollLeft = scroll; }
  }

  /* ---------- 자리별 그리기 ---------- */
  // 메뉴가 위에 붙었는지 (그림자 · 휴대폰에선 품목 줄 접기) — 2026-11-04
  var navStuckOn = false;
  function watchNavStuck(el) {
    if (navStuckOn || !el) return; navStuckOn = true;
    var tick = false;
    function check() { tick = false; var y = window.pageYOffset || document.documentElement.scrollTop || 0; el.classList.toggle('is-stuck', y > 0 && el.getBoundingClientRect().top <= 1); }
    window.addEventListener('scroll', function () { if (!tick) { tick = true; (window.requestAnimationFrame || setTimeout)(check); } }, { passive: true });
    check();
  }
  /* 메뉴 (2026-11-18 고급 디자인) — PC: 구독 홈 | 구독 상품 ▾(품목 바둑판) | 이벤트 | 다품목 계산기 | 혜택·안내 ▾ | 상품 찾기
     휴대폰: 드롭다운 대신 예전처럼 메뉴를 가로로 밀기 (.ss-m-only) + 아래 품목 줄 */
  /* 메뉴 검색 (2026-11-18 시안) — 칠 때마다 바로 보기 6개 (요금 자료를 받은 페이지만) · Enter·돋보기 = 상품 찾기 페이지로 */
  function navSearch(f) {
    if (!f) return;
    var inp = f.q, sug = f.querySelector('.ss-nav-sug'), t = 0;
    function narrow() { return (window.innerWidth || 1024) <= 760; }
    function close() { f.classList.remove('has-sug'); sug.innerHTML = ''; }
    function go(q) { track('ss_search', { ss_q: q, ss_by: 'nav' }); location.href = withQ(LINK.find, q ? 'q=' + encodeURIComponent(q) : ''); }
    f.addEventListener('submit', function (ev) {
      ev.preventDefault();
      var q = inp.value.replace(/^\s+|\s+$/g, '');
      if (!q && narrow() && !f.classList.contains('is-open')) { f.classList.add('is-open'); inp.focus(); return; }   // 휴대폰: 돋보기 먼저 누르면 칸 열기
      if (!q) { inp.focus(); return; }
      go(q);
    });
    inp.addEventListener('input', function () {
      clearTimeout(t); t = setTimeout(function () {
        var q = inp.value.replace(/^\s+|\s+$/g, '');
        if (!q || !rows || !rows.length) return close();
        var hit = groupColors(rows.filter(function (r) { return matchQ(r, q); }));
        var nq = normQ(q), near = function (r) { return normQ(displayName(r)).indexOf(nq) >= 0 || r.model.toLowerCase().indexOf(nq) === 0 ? 0 : 1; };   // 붙여 쓴 그대로 이름에 있거나 모델명이 그 글자로 시작하면 먼저
        hit.sort(function (a, b) { return near(a) - near(b) || popRank(a) - popRank(b) || score(b) - score(a) || a.min - b.min; });
        sug.innerHTML = (hit.length ? hit.slice(0, 6).map(function (r) {
          var p = pageOf(r);
          return '<a role="option" href="' + esc(viewHref(r.model, 'nav_q')) + '" data-cta="nav_sug" data-model="' + esc(r.model) + '">' +
            (r.img ? '<img src="' + esc(r.img) + '" alt="" loading="lazy">' : '<span class="ss-nav-sug-ic">' + (p ? p.icon : '📦') + '</span>') +
            '<span><b>' + esc(displayName(r)) + '</b><small>' + esc(r.model) + (inStore(r) ? ' · 매장 진열' : '') + '</small></span><em>월 ' + fmt(r.min) + '원~</em></a>';
        }).join('') : '<p class="ss-nav-sug-none">바로 보기에 맞는 모델이 없습니다</p>') +
          '<button type="submit" class="ss-nav-sug-all">「' + esc(q) + '」 전체 결과 보기' + (hit.length ? ' <small>' + fmt(hit.length) + '개</small>' : '') + ' →</button>';
        f.classList.add('has-sug');
      }, 120);
    });
    inp.addEventListener('keydown', function (e) { if (e.key === 'Escape') { close(); inp.blur(); f.classList.remove('is-open'); } });
    document.addEventListener('click', function (e) { if (!f.contains(e.target)) { close(); if (!inp.value) f.classList.remove('is-open'); } });
  }
  function drawNav(el) {
    var cur = CFG.page === 'cat' || CFG.page === 'view' ? CFG.key : CFG.page;
    if (cur === 'event' && /[?&]cheap=1(&|$)/.test(location.search)) cur = 'cheap';
    var hasTip = cur !== 'event' && cur !== 'cheap' && (livePromos().length || liveMulti());
    function link(t, cls) {
      var n = t[3] ? window.SUB_CART.count() : 0;
      var tip = t[0] === 'event' && hasTip;   // 혜택이 있을 때만 말풍선 (2026-11-11)
      var c = [cls, tip ? 'ss-nav-ev' : ''].filter(Boolean).join(' ');
      return '<a href="' + esc(t[2]) + '"' + (cur === t[0] ? ' aria-current="page"' : '') + (t[3] ? ' data-nav="bundle"' : '') + (c ? ' class="' + c + '"' : '') + '>' + t[1] + (n ? ' <b class="ss-nav-n">' + n + '</b>' : '') +
        (tip ? '<span class="ss-nav-tip" aria-hidden="true">지원되는 혜택을 확인해보세요</span>' : '') + '</a>';
    }
    var info = [['card', '카드 혜택', LINK.card, 0, '💳', '제휴카드 청구할인 한눈에'], ['guide', '구독 안내', LINK.guide, 0, '📘', '약정·케어·선납 알아보기'], ['b2b', '사업자 구독', LINK.b2b, 0, '🏢', '사무실·매장·숙박시설']];
    var isCat = PAGES.some(function (p) { return p.key === cur; }), isInfo = info.some(function (t) { return t[0] === cur; });
    var mega = '<div class="ss-dd ss-dd-cats"><button type="button" class="ss-dd-btn" aria-expanded="false" aria-haspopup="true"' + (isCat ? ' aria-current="page"' : '') + '>구독 상품<i class="ss-dd-car" aria-hidden="true"></i></button>' +
      '<div class="ss-dd-panel ss-dd-mega" role="menu"><div class="ss-dd-grid">' + PAGES.map(function (p) {
        return '<a role="menuitem" href="' + esc(catHref(p.key)) + '"' + (cur === p.key ? ' aria-current="page"' : '') + '><span class="ss-dd-ic" aria-hidden="true">' + p.icon + '</span><span>' + esc(p.name) + (p.hot ? ' <em class="ss-dd-hot">HOT</em>' : '') + '</span></a>';
      }).join('') + '</div><div class="ss-dd-foot"><a href="' + esc(LINK.find) + '">전체 상품 찾기 →</a><a href="' + esc(LINK.home) + '#price">월 구독료 가격대별 보기 →</a></div></div></div>';
    var drop = '<div class="ss-dd ss-dd-info"><button type="button" class="ss-dd-btn" aria-expanded="false" aria-haspopup="true"' + (isInfo ? ' aria-current="page"' : '') + '>혜택·안내<i class="ss-dd-car" aria-hidden="true"></i></button>' +
      '<div class="ss-dd-panel" role="menu">' + info.map(function (t) {
        return '<a role="menuitem" href="' + esc(t[2]) + '"' + (cur === t[0] ? ' aria-current="page"' : '') + '><span class="ss-dd-ic" aria-hidden="true">' + t[4] + '</span><span>' + t[1] + '<small>' + t[5] + '</small></span></a>';
      }).join('') + '</div></div>';
    var h = '<nav class="ss-nav' + (hasTip ? ' has-tip' : '') + '" aria-label="구독센터 메뉴"><div class="ss-nav-top">' +
      '<a class="ss-brand" href="' + esc(LINK.home) + '"><span class="ss-brand-mk" aria-hidden="true"></span><span class="ss-brand-t"><span>삼성 <b>구독센터</b></span><small>삼성스토어 시흥</small></span></a>' +
      '<div class="ss-nav-links">' + link(['home', '구독 홈', LINK.home]) + mega + link(['event', '이벤트', LINK.event]) + link(['bundle', '다품목 계산기', LINK.bundle, true]) + drop +
      info.map(function (t) { return link(t, 'ss-m-only'); }).join('') + link(['find', '상품 찾기', LINK.find]) + link(['rental', 'B2B 렌탈', LINK.rental], 'ss-nav-rt') + '</div>' +   /* B2B 렌탈 (2026-12-04) — 구독과 다른 상품이라 구분선 뒤 맨 오른쪽 */
      '<form class="ss-nav-q" role="search" action="#"><input type="search" name="q" placeholder="모델명·제품 검색" aria-label="구독 상품 검색" autocomplete="off">' +
      '<button type="submit" aria-label="검색"><svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="11" cy="11" r="7"/><path d="M20 20l-4-4"/></svg></button><div class="ss-nav-sug" role="listbox"></div></form>' +
      '<a class="ss-nav-cta" href="' + esc(consultHref(null, 'nav')) + '" data-cta="consult">구독 상담 신청</a></div>' +
      /* 품목 줄 (2026-11-19) — A: 아이콘 + 두 줄 · B: 한 줄 + 좌우 화살표 + [전체 ▾] 펼치기 — 기본 B (A 비교: 주소 ?cats=a) */
      (function () {
        var mode = /[?&]cats=a(&|$)/.test(location.search) ? 'a' : 'b';
        var chips = '<a class="ss-nc-cheap" href="' + esc(cheapHref('nav')) + '"' + (cur === 'cheap' ? ' aria-current="page"' : '') + '><span class="ss-nc-ic" aria-hidden="true">💰</span>일시불보다 저렴한 구독</a>' + PAGES.map(function (p) {
          return '<a href="' + esc(catHref(p.key)) + '"' + (cur === p.key ? ' aria-current="page"' : '') + (p.hot ? ' class="is-hot"' : '') + '><span class="ss-nc-ic" aria-hidden="true">' + p.icon + '</span>' + esc(p.name) + '</a>';
        }).join('');
        return mode === 'b'
          ? '<div class="ss-nav-cats-wrap is-b"><button type="button" class="ss-nc-arr is-l" aria-label="품목 왼쪽으로">‹</button><div class="ss-nav-cats">' + chips + '</div><button type="button" class="ss-nc-arr is-r" aria-label="품목 오른쪽으로">›</button><button type="button" class="ss-nc-all" aria-expanded="false">전체<i aria-hidden="true"></i></button></div>'
          : '<div class="ss-nav-cats-wrap is-a"><div class="ss-nav-cats">' + chips + '</div></div>';
      })() + '</nav>';
    el.innerHTML = h;
    watchNavStuck(el);
    navSearch(el.querySelector('.ss-nav-q'));
    // 드롭다운 — 마우스는 올리면 열림(CSS :hover) · 누르거나 키보드면 열고 닫기 · 밖을 누르거나 Esc 면 닫기
    [].forEach.call(el.querySelectorAll('.ss-dd'), function (dd) {
      var btn = dd.querySelector('.ss-dd-btn');
      function set(on) { dd.classList.toggle('is-open', on); btn.setAttribute('aria-expanded', on ? 'true' : 'false'); }
      btn.addEventListener('click', function (e) { e.stopPropagation(); var on = !dd.classList.contains('is-open'); [].forEach.call(el.querySelectorAll('.ss-dd.is-open'), function (o) { if (o !== dd) { o.classList.remove('is-open'); o.querySelector('.ss-dd-btn').setAttribute('aria-expanded', 'false'); } }); set(on); });
      dd.addEventListener('mouseleave', function () { set(false); });
      dd.addEventListener('keydown', function (e) { if (e.key === 'Escape') { set(false); btn.focus(); } });
    });
    if (!drawNav.doc) { drawNav.doc = 1; document.addEventListener('click', function () { [].forEach.call(document.querySelectorAll('.ss-dd.is-open'), function (o) { o.classList.remove('is-open'); var b = o.querySelector('.ss-dd-btn'); if (b) b.setAttribute('aria-expanded', 'false'); }); }); }
    var on = el.querySelector('.ss-nav-cats [aria-current]');
    if (on && on.scrollIntoView && on.parentNode.scrollWidth > on.parentNode.clientWidth) on.parentNode.scrollLeft = on.offsetLeft - 16;
    // B 시안: 좌우 화살표 · 끝에 닿으면 숨김 · [전체] 누르면 여러 줄로 펼침
    var wb = el.querySelector('.ss-nav-cats-wrap.is-b');
    if (wb) {
      var row = wb.querySelector('.ss-nav-cats'), all = wb.querySelector('.ss-nc-all');
      var edge = function () { wb.classList.toggle('at-l', row.scrollLeft < 4); wb.classList.toggle('at-r', row.scrollLeft + row.clientWidth > row.scrollWidth - 4); };
      wb.querySelector('.is-l').addEventListener('click', function () { row.scrollBy({ left: -row.clientWidth * 0.7, behavior: 'smooth' }); });
      wb.querySelector('.is-r').addEventListener('click', function () { row.scrollBy({ left: row.clientWidth * 0.7, behavior: 'smooth' }); });
      all.addEventListener('click', function () { var o = !wb.classList.contains('is-open'); wb.classList.toggle('is-open', o); all.setAttribute('aria-expanded', o ? 'true' : 'false'); edge(); });
      row.addEventListener('scroll', edge, { passive: true }); window.addEventListener('resize', edge); edge();
    }
  }
  function drawSearch(el) {
    el.innerHTML = '<form class="ss-search" role="search" action="#">' +
      '<input type="search" name="q" placeholder="모델명이나 제품으로 검색 (예: AI 콤보, 65인치 TV, RM80F91H1X)" aria-label="구독 상품 검색">' +
      '<button type="submit">검색</button></form>';
    el.querySelector('form').addEventListener('submit', function (ev) {
      ev.preventDefault();
      var q = this.q.value.replace(/^\s+|\s+$/g, '');
      track('ss_search', { ss_q: q });
      location.href = withQ(LINK.find, q ? 'q=' + encodeURIComponent(q) : '');
    });
  }
  function drawCats(el) {
    // 새 홈(2026-11-11 · data-style="tile"): 삼성 AI 구독처럼 품목 대표 제품 사진 타일
    if (el.getAttribute('data-style') === 'tile') {
      el.innerHTML = '<ul class="ss-tiles">' + PAGES.map(function (p) {
        var list = rowsOf(p), mn = minOf(list), rep = list.filter(function (r) { return r.img && !r.imgRep; }).sort(function (a, b) { return yearOf(b) - yearOf(a) || popRank(a) - popRank(b) || score(b) - score(a); })[0];
        if (!list.length) return '';
        return '<li><a href="' + esc(catHref(p.key)) + '" data-cta="cat_tile" data-model="' + esc(p.key) + '">' +
          '<strong>' + esc(p.name) + '</strong>' +
          '<span class="ss-tile-img">' + (rep ? '<img src="' + esc(rep.img) + '" alt="' + esc(p.name) + ' 구독" loading="lazy">' : '<span aria-hidden="true">' + p.icon + '</span>') + '</span>' +
          '<span class="ss-tile-price">월 <b>' + fmt(mn) + '</b>원~</span><span class="ss-tile-n">' + fmt(list.length) + '개 모델</span></a></li>';
      }).join('') + '</ul>';
      return;
    }
    el.innerHTML = '<ul class="ss-cats">' + PAGES.map(function (p) {
      var list = rowsOf(p), mn = minOf(list);
      if (!list.length) return '';
      return '<li><a href="' + esc(catHref(p.key)) + '"' + (p.hot ? ' class="is-hot"' : '') + '>' +
        '<span class="ss-cat-icon" aria-hidden="true">' + p.icon + '</span><strong>' + esc(p.name) + ' 구독</strong>' +
        '<span class="ss-cat-price">월 ' + fmt(mn) + '원~</span><span class="ss-cat-n">' + fmt(list.length) + '개 모델</span></a></li>';
    }).join('') + '</ul>';
  }
  // 대표 모델: 이름 있는(고도몰·상품 마스터) 모델을 먼저, 그다음 낮은 월 구독료
  function score(r) { return (r.img ? (r.imgRep ? 1 : 3) : 0) + (r.name ? 1 : 0); }
  function picks(list, n) {
    return list.slice().sort(function (a, b) { return score(b) - score(a) || a.min - b.min; }).slice(0, n);
  }
  function drawPick(el) {
    var p = PAGE_BY[el.getAttribute('data-key')]; if (!p) return;
    var n = +el.getAttribute('data-n') || 4, list = picks(rowsOf(p), n);
    el.innerHTML = list.length ? '<ul class="ss-grid">' + list.map(function (r) { return card(r, 'pick'); }).join('') + '</ul>' + saveNote(list) +
      '<p class="ss-more"><a href="' + esc(catHref(p.key)) + '">' + esc(p.name) + ' 구독 ' + fmt(rowsOf(p).length) + '개 모델 전체 보기 →</a></p>' : '';
  }
  function drawPopular(el) {
    var out = [];
    PAGES.forEach(function (p) { var r = picks(rowsOf(p), 1)[0]; if (r && r.name) out.push(r); });
    el.innerHTML = '<ul class="ss-grid">' + out.slice(0, +el.getAttribute('data-n') || 12).map(function (r) { return card(r, 'popular'); }).join('') + '</ul>' + saveNote(out.slice(0, +el.getAttribute('data-n') || 12));
  }
  // 카드 할인 기간 — 기본 할인은 계약 기간 내내, 프로모션(t − base)만 카드사 제공 기간(m) (2026-11-16 본사 제휴카드 자료)
  function cardSpan(cd) {
    var ex = false; if (cd.base) for (var j in cd.t) if (cd.base[j] && cd.base[j] !== cd.t[j]) ex = true;
    return ex && cd.m ? '기본 할인 계약 기간 내내 · 프로모션 ' + cd.m + '개월' : '계약 기간 동안 매달';
  }
  function drawCards(el) {
    if (!CARDS) { el.innerHTML = ''; return; }
    var names = Object.keys(CARDS);
    el.innerHTML = '<ul class="ss-cardsum">' + names.map(function (k) {
      var t = CARDS[k].t || {}, mx = 0; for (var j in t) if (t[j] > mx) mx = t[j];
      return '<li><strong>' + esc(k) + '</strong><span>최대 월 <b>' + fmt(mx) + '원</b> 할인</span><small>' + cardSpan(CARDS[k]) + '</small></li>';
    }).join('') + '</ul><p class="ss-more"><a href="' + esc(LINK.card) + '">제휴카드별 실적 구간 자세히 보기 →</a></p>';
  }
  function drawCardTable(el) {
    if (!CARDS) { el.innerHTML = '<p class="ss-empty">카드 혜택 정보를 불러오지 못했습니다. 상담으로 안내해 드립니다.</p>'; return; }
    var pc = (POL && POL.cards) || {};
    el.innerHTML = Object.keys(CARDS).map(function (k) {
      var cd = CARDS[k], t = cd.t || {}, notes = (pc[k] && pc[k].notes) || [];
      return '<section class="ss-cardbox"><h3>' + esc(k) + ' <small>' + cardSpan(cd) + '</small></h3>' +
        '<table class="ss-table"><thead><tr><th scope="col">전월 이용실적</th><th scope="col">월 할인</th></tr></thead><tbody>' +
        Object.keys(t).map(function (tier) {
          var base = cd.base && cd.base[tier] && cd.base[tier] !== t[tier] ? ' <small>(기본 ' + fmt(cd.base[tier]) + '원 + 프로모션 ' + fmt(t[tier] - cd.base[tier]) + '원' + (cd.m ? ' · ' + cd.m + '개월간' : '') + ')</small>' : '';
          return '<tr><td>' + esc(tier.replace('↑', ' 이상')) + '</td><td><b>월 ' + fmt(t[tier]) + '원</b>' + base + '</td></tr>';
        }).join('') + '</tbody></table>' +
        (notes.length ? '<ul class="ss-notes">' + notes.map(function (n) { return '<li>' + esc(n) + '</li>'; }).join('') + '</ul>' : '') +
        '</section>';
    }).join('') +
      (POL && POL.cardNotes ? '<ul class="ss-notes">' + POL.cardNotes.map(function (n) { return '<li>' + esc(n) + '</li>'; }).join('') + '</ul>' : '');
  }
  // 다른 품목 요금표는 받지 않으므로 모델 수로 거르지 않는다
  function drawRelated(el) {
    var cur = CFG.key;
    el.innerHTML = '<ul class="ss-chips">' + PAGES.filter(function (p) { return p.key !== cur; }).map(function (p) {
      return '<li><a href="' + esc(catHref(p.key)) + '">' + esc(p.name) + ' 구독 가격</a></li>';
    }).join('') + '</ul>';
  }
  // 생활 유형별 추천 묶음 — 누르면 다품목 계산기가 각 품목의 대표 모델로 채운다 (sub_bundle.js 의 preset)
  var PERSONAS = [
    { key: 'newlywed', name: '신혼집', icon: '💑', desc: '냉장고 · AI 콤보 · TV · 청소기', keys: ['ref', 'aicombo', 'tv', 'cleaner'] },
    { key: 'movein', name: '새 아파트 입주', icon: '🏢', desc: '냉장고 · 김치냉장고 · 에어컨 · 세탁기 · 건조기', keys: ['ref', 'kimchi', 'aircon', 'washer', 'dryer'] },
    { key: 'moving', name: '이사 · 교체', icon: '🚚', desc: '냉장고 · 세탁기 · TV', keys: ['ref', 'washer', 'tv'] },
    { key: 'dualincome', name: '맞벌이 · 1인 가구', icon: '⏱️', desc: 'AI 콤보 · 식기세척기 · 로봇청소기 · 에어드레서', keys: ['aicombo', 'dishwasher', 'cleaner', 'airdresser'] },
    { key: 'family', name: '3~4인 가족', icon: '👨‍👩‍👧', desc: '대용량 냉장고 · 김치냉장고 · 식기세척기 · 인덕션', keys: ['ref', 'kimchi', 'dishwasher', 'induction'] },
    { key: 'kitchen', name: '주방 리모델링', icon: '🍳', desc: '키친핏 냉장고 · 식기세척기 · 인덕션 · 정수기', keys: ['ref', 'dishwasher', 'induction', 'water'] }
  ];
  function drawPersona(el) {
    el.innerHTML = '<ul class="ss-persona">' + PERSONAS.map(function (p) {
      return '<li><a href="' + esc(withQ(LINK.bundle, 'preset=' + p.key)) + '" data-cta="persona" data-model="' + p.key + '">' +
        '<span class="ss-persona-icon" aria-hidden="true">' + p.icon + '</span><strong>' + esc(p.name) + '</strong><span>' + esc(p.desc) + '</span>' +
        '<em>묶음 월 구독료 계산 →</em></a></li>';
    }).join('') + '</ul>';
  }
  window.SUB_PERSONAS = PERSONAS;

  /* ---------- 자주 찾는 인기 제품 (2026-11-04 · 매장 선정 · sub_find.js HOT 와 같게) ----------
     m: 모델(앞부분만 같아도 — 색상 코드가 붙은 구독 모델 중 가장 저렴한 것) · lump: 시흥몰 일시불 · 구독 요금이 없는 모델은 일시불 + 상담 */
  var HOT = [
    { m: 'VR80F01ADG', name: '비스포크 AI 스팀 플러스', why: '월 판매 2만 대', lump: 1480000, icon: '🧹' },
    { m: 'WD90H25AHS', name: 'AI 콤보 세탁건조기', why: '세탁건조기 판매 17% 증가', lump: 4050000, icon: '🌀' },
    { m: 'KU75MH80AFXKR', name: 'Mini LED MH80 75인치(189cm)', why: 'KCSI 29년 연속 1위', lump: 1800000, icon: '📺' },
    { m: 'RP13C1022Z1', name: '김치플러스 뚜껑형 126L', why: '미니 김치냉장고 검색 139% 증가', lump: 626000, icon: '🥬' },
    { m: 'RS84DB5602CW', name: '비스포크 양문형 846L', why: '구독 판매 비중 약 30%', lump: 1960000, icon: '🧊' },
    { m: 'SM-X940NZAAKOO', name: '갤럭시 탭 S12 울트라', why: '새로 나온 신제품', lump: 1899700, icon: '📱' },
    { m: 'NT940XJG-KC51G', name: '갤럭시 북6 프로', why: '행사 대상 모델', lump: 2825000, icon: '💻' }
  ];
  function hotRow(h) {
    if (byModel[h.m]) return byModel[h.m];
    var best = null;
    rows.forEach(function (r) { if (r.model.indexOf(h.m) === 0 && (!best || r.min < best.min)) best = r; });
    return best;
  }
  function drawHot(el) {
    el.innerHTML = '<ol class="ss-hot">' + HOT.map(function (h, i) {
      var r = hotRow(h), net = r ? cardNet(r) : 0;
      var href = r ? viewHref(r.model, 'hot') : consultHref({ model: h.m, min: 0 }, 'hot');
      var img = r && r.img && !r.imgRep ? r.img : '';
      return '<li class="ss-hot-item"><a href="' + esc(href) + '" data-cta="hot" data-model="' + esc(h.m) + '">' +
        '<span class="ss-hot-rank">' + (i + 1) + '</span>' +
        '<span class="ss-hot-img">' + (img ? '<img src="' + esc(img) + '" alt="' + esc(h.name) + '" loading="lazy">' : '<span aria-hidden="true">' + h.icon + '</span>') + '</span>' +
        '<span class="ss-hot-txt"><span class="ss-hot-why">🔥 ' + esc(h.why) + '</span>' +
        '<strong>' + esc(h.name) + '</strong><span class="ss-hot-model">' + esc(r ? r.model : h.m) + '</span>' +
        (r ? '<span class="ss-hot-price">월 <b>' + fmt(r.min) + '</b>원~' + (CARD1 && net < r.min ? ' <em>카드 할인 시 월 ' + fmt(net) + '원~</em>' : '') + '</span>'
           : '<span class="ss-hot-price is-consult">구독 조건은 상담으로 안내</span>') +
        '<span class="ss-hot-lump">시흥몰 일시불 ' + fmt(h.lump) + '원</span></span></a></li>';
    }).join('') + '</ol>';
  }

  /* ---------- 나에게 맞는 구독 찾기 (2026-11-04) — 품목 · 월 예산 · 고르는 기준을 누르면 바로 추천 모델이 바뀐다 ---------- */
  var QZ = { p: '', b: '', s: 'low' };
  function drawQuiz(el) {
    var chip = function (attr, v, label, on) { return '<button type="button" class="ss-qz-chip' + (on ? ' is-on' : '') + '" ' + attr + '="' + esc(v) + '" aria-pressed="' + on + '">' + label + '</button>'; };
    var h = '<div class="ss-qz"><div class="ss-qz-q"><b>1</b><span>어떤 제품을 찾으세요?</span></div><div class="ss-qz-chips">' +
      PAGES.map(function (p) { return chip('data-qz-p', p.key, p.icon + ' ' + esc(p.name), QZ.p === p.key); }).join('') + '</div>' +
      '<div class="ss-qz-q"><b>2</b><span>월 예산은 얼마쯤 생각하세요?</span></div><div class="ss-qz-chips">' + chip('data-qz-b', '', '상관없음', !QZ.b) +
      HBANDS.map(function (b) { return chip('data-qz-b', b[0], b[1], QZ.b === b[0]); }).join('') + '</div>' +
      '<div class="ss-qz-q"><b>3</b><span>무엇이 더 중요하세요?</span></div><div class="ss-qz-chips">' +
      chip('data-qz-s', 'low', '💰 가장 낮은 월 구독료', QZ.s === 'low') + chip('data-qz-s', 'high', '✨ 프리미엄 · 큰 용량', QZ.s === 'high') + '</div>';
    var p = PAGE_BY[QZ.p];
    if (!p) h += '<p class="ss-qz-wait">① 제품을 고르면 맞는 구독 모델을 바로 보여 드립니다.</p>';
    else {
      var band = HBANDS.filter(function (b) { return b[0] === QZ.b; })[0];
      var list = groupColors(rowsOf(p).filter(function (r) { return !band || (r.min >= band[2] && r.min <= band[3]); }))
        .sort(function (a, b) { return (QZ.s === 'high' ? b.min - a.min : a.min - b.min) || score(b) - score(a); });
      h += '<p class="ss-qz-res"><b>' + esc(p.name) + '</b>' + (band ? ' · ' + esc(band[1]) : '') + ' 구독 모델 <b>' + fmt(list.length) + '</b>개' + (list.length ? ' 중 추천' : '') + '</p>';
      h += list.length ? '<ul class="ss-grid">' + list.slice(0, 4).map(function (r) { return card(r, 'quiz'); }).join('') + '</ul>' + saveNote(list.slice(0, 4))
        : '<p class="ss-qz-wait">이 예산에 맞는 ' + esc(p.name) + ' 구독 모델이 없습니다. 예산을 바꿔 보시거나 상담으로 문의해 주세요.</p>';
      h += '<p class="ss-qz-go"><a class="ss-btn" href="' + esc(consultHref(list[0] || null, 'quiz')) + '" data-cta="consult">이 조건으로 상담 받기</a>' +
        '<a class="ss-btn-line" href="' + esc(withQ(LINK.find, 'cat=' + p.cats[0] + (QZ.b ? '&max=' + QZ.b : '') + '&sort=' + QZ.s)) + '" data-cta="quiz-find">조건 그대로 전체 보기 →</a></p>';
    }
    el.innerHTML = h + '</div>';
  }

  /* ---------- 삼성전자 B2B AI 구독 파트너 (구독 인증점 · 2026-11-04) — 위촉장 사진은 데이터센터 sdp/sub/img ---------- */
  var CERT_IMG = CFG.certImg || 'https://db.samsungat.co.kr/sdp/sub/img/partner_cert_2026.jpg';
  function drawTrust(el) {
    el.innerHTML = '<div class="ss-trust"><button type="button" class="ss-trust-img" data-cert aria-label="위촉장 크게 보기"><img src="' + esc(CERT_IMG) + '" alt="삼성전자 B2B AI 구독 파트너 위촉장 (2026년 9월 18일 삼성전자 한국총괄)" loading="lazy"></button>' +
      '<div class="ss-trust-txt"><span class="ss-trust-badge">✔ 삼성전자 위촉</span><strong>삼성전자 B2B AI 구독 파트너 · 구독 인증점</strong>' +
      '<p>삼성스토어 시흥(삼성앤텍)은 2026년 삼성전자 한국총괄로부터 <b>B2B AI 구독 파트너</b>로 위촉된 매장입니다. 가정 구독은 물론 사업자 구독도 같은 자리에서 상담해 드립니다.</p>' +
      '<button type="button" class="ss-trust-more" data-cert>위촉장 보기</button></div></div>';
  }
  function openCert() {
    var m = document.createElement('div'); m.className = 'ss-cert-modal'; m.setAttribute('role', 'dialog'); m.setAttribute('aria-label', '위촉장');
    m.innerHTML = '<img src="' + esc(CERT_IMG) + '" alt="삼성전자 B2B AI 구독 파트너 위촉장"><button type="button" aria-label="닫기">×</button>';
    m.addEventListener('click', function () { m.parentNode.removeChild(m); });
    document.body.appendChild(m); track('ss_cert');
  }
  // 인증점 띠 (2026-11-04) — 모든 구독센터 화면 맨 위(상단 바 아래)에 얇게 한 줄 · 누르면 위촉장 · CFG.trustBar === false 면 안 띄움
  function drawTrustBar() {
    // 원본 HTML 에 빈 띠 자리가 있으면 그걸 채운다 (2026-11-07 · 나중에 끼우면 화면이 한 칸 밀려 깜빡인다)
    var bar = document.getElementById('ssTrustBar');
    if (CFG.trustBar === false) { if (bar && bar.parentNode) bar.parentNode.removeChild(bar); return; }
    if (bar && bar.firstChild) return;
    var fresh = !bar;
    if (fresh) { bar = document.createElement('div'); bar.id = 'ssTrustBar'; bar.className = 'ss-trustbar'; }
    bar.innerHTML = '<button type="button" data-cert aria-label="삼성 AI 구독 파트너 인증점 위촉장 보기">' +
      '<img src="' + esc(CERT_IMG) + '" alt="" aria-hidden="true">' +
      '<span class="ss-trustbar-badge">✔ 삼성전자 위촉</span>' +
      '<span class="ss-trustbar-txt"><b>삼성 AI 구독 파트너</b><em> · 삼성 구독센터 · 삼성스토어 시흥</em></span>' +
      '<span class="ss-trustbar-more">위촉장 보기 ›</span></button>';
    bar.addEventListener('click', function () { openCert(); });
    if (!fresh) return;
    var top = document.querySelector('.gd-top');
    if (top && top.parentNode) top.parentNode.insertBefore(bar, top.nextSibling);
    else if (root && root.parentNode) root.parentNode.insertBefore(bar, root);
  }
  // 홈 html 에 자리가 없으면(고도몰에 올린 html 이 예전 판) 만들어 넣는다: 가격대별 보기 앞 → 인기 제품, 뒤 → 맞춤 찾기 (인증점은 맨 위 띠로 · 2026-11-04)
  /* 홈 — 일시불보다 저렴한 구독 (2026-12-16) — 시흥몰 일시불 판매가보다 구독 실제 부담이 적은 모델만(SUB_INDEX.save) 절감액 큰 순으로 · 색상만 다른 모델은 하나로
     홈 html 에 자리가 없으면 인기 제품 앞에 만들어 넣는다 · 주소 끝 #cheap 로 바로 올 수 있다 */
  var CH = { more: 0 };
  function cheapList() {
    var S = IDX.save || {};
    return groupColors(rows.filter(function (r) { return S[r.model] > 0; })).sort(function (a, b) { return saveOf(b) - saveOf(a) || a.min - b.min; });
  }
  function drawCheap(el) {
    var list = cheapList(), sec = el.closest ? el.closest('section') : null;
    if (!list.length) { if (sec) sec.style.display = 'none'; el.innerHTML = ''; return; }
    if (sec) sec.style.display = '';
    var show = CH.more ? list : list.slice(0, 8);
    el.innerHTML = '<p class="ss-summary">일시불보다 저렴한 구독 모델 <b>' + fmt(list.length) + '</b>개 <small>(색상만 다른 모델은 하나로 · 절감액 큰 순)</small></p>' +
      '<ul class="ss-grid">' + show.map(function (r) { return card(r, 'cheap'); }).join('') + '</ul>' +
      (list.length > 8 ? '<p class="ss-more-wrap"><button type="button" class="ss-btn-line ss-cheap-more" data-cheapmore>' + (CH.more ? '접기' : '전체 ' + fmt(list.length) + '개 보기') + '</button></p>' : '') + saveNote(list);
  }
  function ensureCheapSec() {
    if (CFG.page !== 'home' || document.querySelector('[data-ss="cheap"]')) return;
    var at = document.querySelector('[data-ss="hot"]') || document.querySelector('[data-ss="bands"]');
    at = at && at.closest ? at.closest('section') : null;
    if (!at) return;
    var sec = document.createElement('section'); sec.className = 'ss-sec'; sec.id = 'cheap';
    sec.innerHTML = '<h2>일시불보다 저렴한 구독</h2><p class="ss-sub">시흥몰 일시불 판매가보다 구독 실제 부담이 적은 상품 모음</p><div data-ss="cheap"></div>';
    at.parentNode.insertBefore(sec, at);
    if (location.hash === '#cheap') setTimeout(function () { try { sec.scrollIntoView(); } catch (e) {} }, 300);
  }
  function ensureHomeSecs() {
    if (CFG.page !== 'home' || document.querySelector('[data-ss="hot"]')) return;
    var bandsEl = document.querySelector('[data-ss="bands"]'), bandsSec = bandsEl && bandsEl.closest ? bandsEl.closest('section') : null;
    if (!bandsSec) return;
    function sec(kind, title, sub) {
      var s = document.createElement('section'); s.className = 'ss-sec';
      s.innerHTML = (title ? '<h2>' + title + '</h2>' : '') + (sub ? '<p class="ss-sub">' + sub + '</p>' : '') + '<div data-ss="' + kind + '"></div>';
      return s;
    }
    var par = bandsSec.parentNode;
    par.insertBefore(sec('hot', '지금 많이 찾는 인기 제품', '요즘 매장에서 가장 많이 문의하시는 제품입니다. 누르면 약정·케어·선납·카드별 월 납부액을 바로 계산해 볼 수 있습니다.'), bandsSec);
    par.insertBefore(sec('quiz', '나에게 맞는 구독 찾기', '세 가지만 고르면 맞는 구독 모델을 골라 드립니다.'), bandsSec.nextSibling);
  }
  /* ---------- 문의 유도 말풍선 (모든 구독센터 화면 · 2026-10-30) ----------
     문구는 데이터센터 정책 SUB_POLICY.texts.bubble / bubbleGift 가 있으면 그것을, 없으면 기본 문구. 닫으면 이 브라우저 세션 동안 안 뜬다 */
  function bubbleTexts() {
    var t = (POL && POL.texts) || {};
    /* 2026-12-31 삼세페 기간(1/1~2/15 KST)엔 앞에 '🍀 삼세페 진행 중' — 정책 문구(texts.bubble)가 있으면 그대로 */
    var ssf = /[?&]asof=2027-0[12]/.test(location.search) || (function(){ var n=Date.now(); return n>=Date.parse('2027-01-01T00:00:00+09:00') && n<Date.parse('2027-02-16T00:00:00+09:00'); })();
    return { main: t.bubble || (ssf ? '🍀 삼세페 진행 중 · 지금 삼성스토어 시흥에 문의를 남겨보세요.' : '지금 삼성스토어 시흥에 문의를 남겨보세요.'), gift: t.bubbleGift || '상담완료 시, 네이버 페이 1만원 증정 · 매장 방문 구매 완료 시 와인 증정' };
  }
  /* 상담 도우미 (2026-11-26 · 정해진 답변형) — 처음 누를 때 sub_chat.js 를 받아 연다. 화면이 쓸 값은 SUB_SHOP_API 로 넘긴다 */
  function chatApi() {
    window.SUB_SHOP_API = {
      rows: rows, byModel: byModel, pages: PAGES, idx: IDX, cards: CARDS, pol: POL, card1: CARD1, link: LINK,
      tel: CFG.tel || (POL && POL.defaults && POL.defaults.tel) || '',
      fmt: fmt, esc: esc, track: track, displayName: displayName, cardNet: cardNet, pointOf: pointOf, inStore: inStore,
      viewHref: function (m) { return viewHref(m, 'chat'); }, catHref: catHref,
      consultHref: function (r) { return consultHref(r || null, 'chat'); }, bubbleTexts: bubbleTexts
    };
  }
  function openChat() {
    chatApi();
    if (window.SUB_CHAT) return window.SUB_CHAT.open();
    if (openChat.busy) return; openChat.busy = true;
    var src = /sub_shop\.js/.test(SELF_SRC) ? SELF_SRC.replace(/sub_shop\.js/, 'sub_chat.js') : (CFG.dataBase || '/data/js/sub/') + 'sub_chat.js' + (CFG.noVer ? '' : '?v=' + encodeURIComponent(CFG.ver || ''));
    loadScript(src, function () {
      openChat.busy = false; if (window.SUB_CHAT) window.SUB_CHAT.open(); else location.href = consultHref(null, 'chat_fail');   // 못 받으면 구독 문의로
    });
  }
  window.SUB_CHAT_OPEN = openChat;
  // 오른쪽 아래에 따로 떠 있는 둥근 상담 도우미 단추 (2026-11-26 · 삼성닷컴 상담 단추 모양 · 문의 바가 보이면 그 위에)
  function chatFab() {
    if (CFG.chat === false || document.getElementById('ssChatFab')) return;
    var f = document.createElement('button'); f.type = 'button'; f.id = 'ssChatFab'; f.className = 'ss-chat-fab'; f.setAttribute('aria-label', '구독 상담 도우미 열기');
    f.title = '구독 상담 도우미';
    f.innerHTML = '<svg viewBox="0 0 32 32" aria-hidden="true"><defs><linearGradient id="ssFabG" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#1f6bff"/><stop offset="1" stop-color="#2fc4e8"/></linearGradient></defs>' +
      '<path fill="url(#ssFabG)" d="M13 5c.6 4.6 2.9 6.9 7.5 7.5-4.6.6-6.9 2.9-7.5 7.5-.6-4.6-2.9-6.9-7.5-7.5C10.1 11.9 12.4 9.6 13 5z"/><path fill="url(#ssFabG)" d="M22.5 17c.35 2.6 1.65 3.9 4.25 4.25-2.6.35-3.9 1.65-4.25 4.25-.35-2.6-1.65-3.9-4.25-4.25 2.6-.35 3.9-1.65 4.25-4.25z"/><circle cx="24" cy="8" r="1.6" fill="#2fc4e8"/></svg>';
    f.addEventListener('click', function () { track('ss_chat_fab'); openChat(); });
    document.body.appendChild(f);
  }
  /* 사이드 플로팅 (2026-12-09) — 쇼핑몰(시흥몰)에 떠 있는 것과 같은 구성을 구독센터 모든 화면에도: 1:1상담·전화문의·토너/잉크 검색·온라인 문의.
     구독 상담 도우미는 바로 아래 둥근 단추가 맡는다. PC 는 올리면 글자가 펴지고, 모바일은 [문의] 단추를 눌러 편다. CFG.sideFloat === false 면 안 띄움 */
  function sideFloat() {
    if (CFG.sideFloat === false || document.getElementById('ssFloat')) return;
    var tel = CFG.tel || (POL && POL.defaults && POL.defaults.tel) || '1588-4861', q = 'utm_source=gudok&utm_medium=floating';
    var items = [
      ['kakao', '1:1상담', 'https://pf.kakao.com/_NcxjaC/chat', '<img src="https://cdn.imweb.me/upload/S20250707ae7fbe71fb855/18d501a1f9513.png" alt="">', 1],
      ['tel', '전화문의', 'tel:' + tel.replace(/[^0-9]/g, ''), '<img src="https://cdn.imweb.me/upload/S20250707ae7fbe71fb855/6130b2259e2a1.png" alt="">', 0],
      ['toner', '토너/잉크 검색', 'https://www.samsungsh.co.kr/data/toner/index.html?' + q + '&utm_content=toner', '🖨️', 0],
      ['inquiry', '온라인 문의', 'https://www.samsungsh.co.kr/main/html.php?htmid=service/inquiry_portal.html&' + q + '&utm_content=inquiry', '📝', 0]
    ];
    var w = document.createElement('div'); w.id = 'ssFloat'; w.className = 'ss-float'; w.setAttribute('role', 'complementary'); w.setAttribute('aria-label', '문의 바로가기');
    w.innerHTML = '<div class="ss-float-list">' + items.map(function (it) {
      return '<a class="ss-float-item" href="' + esc(it[2]) + '" data-float="' + it[0] + '"' + (it[4] ? ' target="_blank" rel="noopener"' : '') + '><span class="ss-float-ic">' + it[3] + '</span><span class="ss-float-tx">' + it[1] + '</span></a>';
    }).join('') + '</div><button type="button" class="ss-float-tg" aria-expanded="false" aria-label="문의 바로가기 펴기"><span aria-hidden="true">＋</span><em>문의</em></button>';
    w.addEventListener('click', function (ev) {
      var a = ev.target.closest ? ev.target.closest('[data-float], .ss-float-tg') : null;
      if (!a) return;
      if (a.classList.contains('ss-float-tg')) { var on = !w.classList.contains('is-open'); w.classList.toggle('is-open', on); a.setAttribute('aria-expanded', on ? 'true' : 'false'); return; }
      track('ss_float_click', { ss_float: a.getAttribute('data-float') });
    });
    document.body.appendChild(w);
  }
  /* 상단 띠 (2026-12-09 송년 기획전 → 2026-12-21 행운권 이벤트) — 모든 구독센터 화면 인증점 띠 아래 얇은 한 줄 · 따라다니지 않고 × 로 닫으면 이 브라우저 세션 동안 안 뜬다 · 1/31 지나면 안 그린다
     링크는 단축 링크 gdtop(행운권 안내 글 · 클릭이 발송 링크 관리에 쌓인다). 이름(ssYearBar · ss-yearbar · CFG.yearBar)은 그대로 둔다 */
  var YEAREND = { until: '2027-01-31', href: 'https://www.samsungsh.co.kr/data/r.html?gdtop' };
  /* 삼세페 사전예약 곁단추 (2026-12-28 · 사용자 지시 "다른 행운권 자리에도 사전예약") — 상단 띠·내려오는 알림 안의 role=link 조각만 삼세페 사전예약 폼으로 보낸다.
     띠·알림 전체 링크(행운권 안내)는 그대로 · 12/31 까지 '사전예약', 1/1 부터 '삼세페 상담'(같은 폼이 저절로 바뀜) · CSS 는 여기서 넣는다(css 파일 캐시와 어긋나지 않게) */
  var SSF_FORM = 'https://www.samsungsh.co.kr/main/html.php?htmid=service/SamSungSubscription.html&evt=samsefe&from=gudok&utm_source=gudok&utm_medium=banner&utm_campaign=2701_samsefe_sh&utm_content=';
  function ssfGo(el, content, cta) {
    if (!el) return;
    var go = function (e) { e.preventDefault(); e.stopPropagation(); track('ss_click', { ss_cta: cta }); location.href = SSF_FORM + content; };
    el.addEventListener('click', go);
    el.addEventListener('keydown', function (e) { if (e.key === 'Enter') go(e); });
  }
  function ssfCss() {
    if (document.getElementById('ssSsf3Css')) return;
    var st = document.createElement('style'); st.id = 'ssSsf3Css';
    st.textContent = '.ss-yearbar-pre{flex:0 0 auto;padding:1px 9px;border-radius:10px;background:#ffd405;color:#1c1c28;font-size:12px;font-weight:800;white-space:nowrap;cursor:pointer}' +
      '.ss-lucky-gos{flex:0 0 auto;display:flex;flex-direction:column;gap:6px;text-align:center}.ss-lucky-gos .ss-lucky-go{padding:8px 16px;font-size:13.5px;cursor:pointer}.ss-lucky-m{display:none}' +
      '@media (max-width:560px){.ss-lucky-gos{display:none}.ss-lucky-m{display:inline-block;margin-top:5px;padding:3px 11px;border-radius:2em;background:#ffd405;color:#1c1c28;font-size:12px;font-weight:800;cursor:pointer}}';
    document.head.appendChild(st);
  }
  function drawYearBar() {
    if (CFG.yearBar === false || document.getElementById('ssYearBar')) return;
    var d = new Date(), today = d.getFullYear() + '-' + ('0' + (d.getMonth() + 1)).slice(-2) + '-' + ('0' + d.getDate()).slice(-2);
    if (today > YEAREND.until) return;
    try { if (sessionStorage.getItem('ss_luckybar_off')) return; } catch (e) {}
    var bar = document.createElement('div'); bar.id = 'ssYearBar'; bar.className = 'ss-yearbar';
    var pre = today <= '2026-12-31'; ssfCss();
    bar.innerHTML = '<a href="' + esc(YEAREND.href) + '" data-cta="lucky_bar"><span class="ss-yearbar-badge">🎁 삼세페</span>' +
      '<span class="ss-yearbar-txt"><b>' + (pre ? '사전예약하고 행운권 받으세요' : '상담 받고 행운권 받으세요') + '</b><em> · ' + (pre ? '사전예약 12. 31 마감' : '삼세페 2. 15까지') + ' · 1등 삼성 무선청소기</em></span>' +
      '<span class="ss-yearbar-pre" data-ssf-go="pre" role="link" tabindex="0">' + (pre ? '사전예약' : '삼세페 상담') + ' ›</span><span class="ss-yearbar-more">행운권 ›</span></a>' +
      '<button type="button" aria-label="삼세페 · 행운권 안내 닫기">×</button>';
    bar.querySelector('a').addEventListener('click', function () { track('ss_luckybar_click'); });
    ssfGo(bar.querySelector('[data-ssf-go]'), 'top_bar_prereg', 'lucky_bar_pre');
    bar.querySelector('button').addEventListener('click', function () { try { sessionStorage.setItem('ss_luckybar_off', '1'); } catch (e) {} if (bar.parentNode) bar.parentNode.removeChild(bar); });
    var tb = document.getElementById('ssTrustBar'), top = document.querySelector('.gd-top'), at = tb || top;
    if (at && at.parentNode) at.parentNode.insertBefore(bar, at.nextSibling);
    else if (root && root.parentNode) root.parentNode.insertBefore(bar, root);
  }
  /* 행운권 알림 (2026-12-18) — 구독센터 어느 화면이든 위에서 슬며시 내려왔다가 12초 뒤 다시 올라간다(마우스·손가락이 닿아 있으면 그대로) · 한 번 본 뒤에는 이 브라우저 세션 동안, × 는 오늘 하루 안 뜬다 · 1월 1일 0시 새해 문구, 1월 31일까지 */
  var LUCKY = { until: '2027-01-31', href: 'https://www.samsungsh.co.kr/data/r.html?gudok3', img: 'https://db.samsungat.co.kr/deploy/banner/lucky_drop_vac.png' };
  function drawLuckyDrop() {
    if (CFG.luckyDrop === false || document.getElementById('ssLuckyDrop')) return;
    var d = new Date(), today = d.getFullYear() + '-' + ('0' + (d.getMonth() + 1)).slice(-2) + '-' + ('0' + d.getDate()).slice(-2);
    if (today > LUCKY.until) return;
    try { if (sessionStorage.getItem('ss_lucky_seen') || localStorage.getItem('ss_lucky_off') === today) return; } catch (e) {}
    var pre = today <= '2026-12-31', lab = pre ? '삼세페 사전예약' : '삼세페 상담'; ssfCss();
    var w = document.createElement('div'); w.id = 'ssLuckyDrop'; w.className = 'ss-lucky'; w.setAttribute('role', 'complementary'); w.setAttribute('aria-label', '삼세페 사전예약 · 행운권 이벤트 안내');
    w.innerHTML = '<a href="' + esc(LUCKY.href) + '" data-cta="lucky_drop"><span class="ss-lucky-pic"><img src="' + esc(LUCKY.img) + '" alt="" width="138" height="240"></span>' +
      '<span class="ss-lucky-tx"><small>' + (pre ? '삼세페 사전예약 · 12. 31 마감' : '삼세페 진행 중 · 2. 15까지') + '</small><b>' + (pre ? '사전예약하고 행운권까지!' : '상담 받고 행운권까지!') + '</b><em>참여만 해도 혜택이! · <i>1등 삼성 무선청소기</i></em>' +
      '<span class="ss-lucky-m" data-ssf-go="pre" role="link" tabindex="0">' + lab + ' ›</span></span>' +
      '<span class="ss-lucky-gos"><span class="ss-lucky-go">행운권 받기</span><span class="ss-lucky-go" data-ssf-go="pre" role="link" tabindex="0" style="background:#ffd405;color:#1c1c28">' + lab + '</span></span></a>' +
      '<button type="button" aria-label="삼세페 · 행운권 안내 오늘 하루 닫기">×</button>';
    document.body.appendChild(w);
    Array.prototype.slice.call(w.querySelectorAll('[data-ssf-go]')).forEach(function (el) { ssfGo(el, 'lucky_drop_prereg', 'lucky_drop_pre'); });
    var t = 0, hide = function () { w.classList.remove('is-on'); setTimeout(function () { if (w.parentNode) w.parentNode.removeChild(w); }, 900); };
    var arm = function (ms) { clearTimeout(t); t = setTimeout(hide, ms); };
    w.querySelector('a').addEventListener('click', function () { track('ss_lucky_click'); });
    w.querySelector('button').addEventListener('click', function () { try { localStorage.setItem('ss_lucky_off', today); } catch (e) {} clearTimeout(t); track('ss_lucky_close'); hide(); });
    w.addEventListener('pointerenter', function () { clearTimeout(t); }); w.addEventListener('pointerleave', function () { arm(4000); });
    w.addEventListener('focusin', function () { clearTimeout(t); }); w.addEventListener('focusout', function () { arm(4000); });
    setTimeout(function () { w.classList.add('is-on'); try { sessionStorage.setItem('ss_lucky_seen', '1'); } catch (e) {} arm(12000); }, 1500);
  }
  function drawBubble() {
    if (CFG.bubble === false || document.getElementById('ssBubble')) return;
    chatFab();
    sideFloat();
    try { if (sessionStorage.getItem('ss_bubble_off')) return; } catch (e) {}
    var t = bubbleTexts(), tel = CFG.tel || (POL && POL.defaults && POL.defaults.tel) || '';
    var b = document.createElement('div'); b.id = 'ssBubble'; b.className = 'ss-bubble'; b.setAttribute('role', 'complementary');
    b.innerHTML = '<button type="button" class="ss-bubble-fold" aria-expanded="true" aria-label="문의 바 내리기"><span aria-hidden="true">▼</span><em>내리기</em></button>' +
      '<button type="button" class="ss-bubble-x" aria-label="닫기">×</button>' +
      '<p class="ss-bubble-main">💬 ' + esc(t.main) + '</p><p class="ss-bubble-gift">🎁 ' + esc(t.gift) + '</p>' +
      (IDX.save && CFG.page !== 'event' ? '<a class="ss-bubble-cheap" href="' + esc(cheapHref('bubble')) + '" data-cta="cheap_bubble">일시불보다 저렴한 구독 제품 보기 ›</a>' : '') +
      '<div class="ss-bubble-btns"><a class="ss-btn" href="' + esc(consultHref(null, 'bubble')) + '" data-cta="consult">💬 온라인 문의</a>' +
      (tel ? '<a class="ss-btn-line" href="tel:' + esc(tel.replace(/[^0-9]/g, '')) + '" data-cta="tel" aria-label="전화 ' + esc(tel) + '">📞<span class="ss-tel-num"> ' + esc(tel) + '</span></a>' : '') + '</div>';
    // 말풍선이 목록 끝을 가리지 않게 (2026-11-03): 페이지 끝에 말풍선 높이만큼 빈 자리를 둔다
    var space = document.createElement('div'); space.id = 'ssBubbleSpace'; space.setAttribute('aria-hidden', 'true');
    document.body.appendChild(space);
    document.body.appendChild(b);
    // 스크롤해도 크기 그대로 (2026-11-05) · ▼ 버튼으로 아래로 내리고 ▲ 로 다시 올린다 (이 브라우저 세션 동안 기억)
    function fit() {
      space.style.height = b.classList.contains('is-on') && !b.classList.contains('is-fold') ? (b.offsetHeight + 24) + 'px' : '0';
      // [구독 바로 답변] 단추가 문의 바(접었을 때는 ▲ 단추)에 가리지 않게 그 높이만큼 올린다
      var h = 0;
      if (b.classList.contains('is-on')) { var top = Math.min(b.getBoundingClientRect().top, fb.getBoundingClientRect().top); h = Math.max(0, Math.round(window.innerHeight - top)); }
      document.documentElement.style.setProperty('--ss-bar-h', h + 'px');
    }
    var fb = b.querySelector('.ss-bubble-fold');
    function setFold(on) {
      b.classList.toggle('is-fold', on);
      fb.setAttribute('aria-expanded', on ? 'false' : 'true');
      fb.setAttribute('aria-label', on ? '문의 바 올리기' : '문의 바 내리기');
      fb.innerHTML = on ? '<span aria-hidden="true">▲</span><em>문의</em>' : '<span aria-hidden="true">▼</span><em>내리기</em>';
      try { sessionStorage.setItem('ss_bubble_fold', on ? '1' : ''); } catch (e) {}
      fit();
    }
    try { if (sessionStorage.getItem('ss_bubble_fold')) setFold(true); } catch (e) {}
    window.addEventListener('resize', fit);
    if (window.ResizeObserver) new ResizeObserver(fit).observe(b);   // 접기·작게 보기(is-mini)로 높이가 바뀔 때
    b.addEventListener('transitionend', fit);
    setTimeout(function () { b.classList.add('is-on'); fit(); track('ss_bubble_view'); }, 1500);
    b.addEventListener('click', function (ev) {
      var x = ev.target.closest ? ev.target.closest('.ss-bubble-x, .ss-bubble-fold, a[data-cta]') : null;
      if (x && x.classList.contains('ss-bubble-fold')) { var f = !b.classList.contains('is-fold'); setFold(f); track(f ? 'ss_bubble_fold' : 'ss_bubble_unfold'); return; }
      if (!x) {
        if (b.classList.contains('is-fold')) { setFold(false); track('ss_bubble_unfold'); }
        return;
      }
      if (x.classList.contains('ss-bubble-x')) { b.classList.remove('is-on'); fit(); try { sessionStorage.setItem('ss_bubble_off', '1'); } catch (e) {} track('ss_bubble_close'); }
      else track('ss_bubble_click', { ss_cta: x.getAttribute('data-cta') });
    });
  }
  function drawCta(el) {
    var tel = CFG.tel || '', t = bubbleTexts();
    el.innerHTML = '<div class="ss-cta"><div><strong>내 조건에 맞는 구독료가 궁금하신가요?</strong>' +
      '<p>약정 기간·케어 주기·선납·제휴카드까지 맞춰 실제 월 납부액을 계산해 드립니다.</p>' +
      '<p class="ss-cta-nudge">💬 ' + esc(t.main) + '<br>🎁 ' + esc(t.gift) + '</p></div>' +
      '<div class="ss-cta-btns">' + (tel ? '<a class="ss-btn-line" href="tel:' + esc(tel.replace(/[^0-9]/g, '')) + '" data-cta="tel">' + esc(tel) + '</a>' : '') +
      '<a class="ss-btn" href="' + esc(consultHref(null, 'cta')) + '" data-cta="consult">구독 문의하기</a></div></div>';
  }

  /* 품목 페이지 목록 — 세부유형 · 금액대 · 정렬 */
  var BANDS = [['', '전체'], ['30000', '월 3만원 이하', 0, 30000], ['50000', '월 5만원 이하', 0, 50000], ['100000', '월 10만원 이하', 0, 100000], ['over', '월 10만원 초과', 100001, 1e12]];
  var LIST = { seg: '', band: '', sort: 'rec', group: true, q: '', store: false, cheap: false };   // group: 색상만 다른 모델은 하나로 (2026-10-30) · q 키워드 · store 매장 진열만 (2026-11-18 시안)
  function drawList(el, onlyRes) {
    var p = PAGE_BY[CFG.key];
    if (!p) { el.innerHTML = '<p class="ss-empty">품목 설정(CFG.key)이 없습니다.</p>'; return; }
    var all = rowsOf(p);
    if (!all.length) { el.innerHTML = '<p class="ss-empty">지금 안내 가능한 ' + esc(p.name) + ' 구독 모델이 없습니다. <a href="' + esc(consultHref(null, 'empty')) + '">상담으로 문의</a>해 주세요.</p>'; return; }
    var segs = {};
    all.forEach(function (r) { var s = segShort(r.seg); if (s) segs[s] = (segs[s] || 0) + 1; });
    var segKeys = Object.keys(segs).sort();
    var grouped = LIST.group ? groupColors(all) : all, storeN = grouped.filter(inStore).length, cheapN = grouped.filter(saveOf).length;
    var list = grouped.filter(function (r) {
      if (LIST.seg && segShort(r.seg) !== LIST.seg) return false;
      if (LIST.store && !inStore(r)) return false;
      if (LIST.cheap && !saveOf(r)) return false;
      if (LIST.q && !matchQ(r, LIST.q)) return false;
      var b = BANDS.filter(function (x) { return x[0] === LIST.band; })[0];
      return !b || !b[0] || (r.min >= b[2] && r.min <= b[3]);
    }).sort(function (a, b) {
      if (LIST.sort === 'rec') return score(b) - score(a) || a.min - b.min;
      return LIST.sort === 'high' ? b.min - a.min : LIST.sort === 'model' ? (a.model < b.model ? -1 : 1) : a.min - b.min;
    });
    var res = (LIST.q || LIST.store || LIST.cheap ? '<p class="ss-lq-sum">' + (LIST.q ? '「<b>' + esc(LIST.q) + '</b>」 ' : '') + (LIST.store ? '매장 진열 ' : '') + (LIST.cheap ? '일시불보다 저렴한 구독 ' : '') + '<b>' + fmt(list.length) + '</b>개' +
        ' <button type="button" class="ss-lq-reset" data-lqreset>조건 지우기</button></p>' : '') +
      (list.length ? '<ul class="ss-grid">' + list.map(function (r) { return card(r, 'list'); }).join('') + '</ul>' + saveNote(list)
        : '<p class="ss-empty">' + (LIST.q ? '「' + esc(LIST.q) + '」에 맞는 모델이 없습니다. 다른 낱말로 찾아보시거나 <a href="' + esc(withQ(LINK.find, 'q=' + encodeURIComponent(LIST.q))) + '">전체 품목에서 찾기</a>' : '조건에 맞는 모델이 없습니다.') + '</p>');
    var box = onlyRes && el.querySelector('.ss-lres');
    if (box) { box.innerHTML = res; return; }
    var kw = ['비스포크', 'AI', '4도어', '키친핏', '양문형', '1도어', '정수기'].filter(function (w) { return all.some(function (r) { return matchQ(r, w); }); }).slice(0, 5);
    el.innerHTML = '<div class="ss-lq">' +
      '<label class="ss-lq-box"><svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="11" cy="11" r="7"/><path d="M20 20l-4-4"/></svg>' +
      '<input type="search" data-lq value="' + esc(LIST.q) + '" placeholder="' + esc(p.name) + ' 안에서 찾기 (예: ' + esc(kw.slice(0, 3).join(', ') || '모델명') + ')" aria-label="' + esc(p.name) + ' 키워드 검색" autocomplete="off"></label>' +
      (kw.length ? '<span class="ss-lq-kw">' + kw.map(function (w) { return '<button type="button" data-lqkw="' + esc(w) + '"' + (LIST.q === w ? ' aria-pressed="true"' : '') + '>#' + esc(w) + '</button>'; }).join('') + '</span>' : '') +
      (storeN ? '<label class="ss-lq-store"><input type="checkbox" data-store' + (LIST.store ? ' checked' : '') + '><i aria-hidden="true"></i>매장 진열만 <small>' + storeN + '</small></label>' : '') +
      (cheapN ? '<label class="ss-lq-store ss-lq-cheap' + (storeN ? ' is-2nd' : '') + '"><input type="checkbox" data-cheap' + (LIST.cheap ? ' checked' : '') + '><i aria-hidden="true"></i>일시불보다 저렴한 것만 <small>' + cheapN + '</small></label>' : '') +
      '</div>' +
      '<p class="ss-summary"><b>' + esc(p.name) + '</b> 구독 모델 <b>' + fmt(all.length) + '</b>개 · 월 <b>' + fmt(minOf(all)) + '원</b>부터' +
      (CARD1 ? ' · ' + esc(CARD1.name) + ' 할인 시 월 <b>' + fmt(Math.min.apply(null, all.map(cardNet))) + '원</b>부터' : '') + '</p>' +
      (segKeys.length > 1 ? '<div class="ss-filter" role="group" aria-label="세부유형"><button type="button" data-seg=""' + (LIST.seg ? '' : ' aria-pressed="true"') + '>전체 <small>' + all.length + '</small></button>' +
        segKeys.map(function (s) { return '<button type="button" data-seg="' + esc(s) + '"' + (LIST.seg === s ? ' aria-pressed="true"' : '') + '>' + esc(s) + ' <small>' + segs[s] + '</small></button>'; }).join('') + '</div>' : '') +
      '<div class="ss-filter ss-filter-sub" role="group" aria-label="금액대">' + BANDS.map(function (b) {
        return '<button type="button" data-band="' + b[0] + '"' + (LIST.band === b[0] ? ' aria-pressed="true"' : '') + '>' + b[1] + '</button>';
      }).join('') +
      '<label class="ss-group"><input type="checkbox" data-group' + (LIST.group ? ' checked' : '') + '> 색상만 다른 모델은 하나로</label>' +
      '<select data-sort aria-label="정렬"><option value="rec"' + (LIST.sort === 'rec' ? ' selected' : '') + '>추천순</option><option value="low"' + (LIST.sort === 'low' ? ' selected' : '') + '>월 구독료 낮은순</option><option value="high"' + (LIST.sort === 'high' ? ' selected' : '') + '>월 구독료 높은순</option><option value="model"' + (LIST.sort === 'model' ? ' selected' : '') + '>모델명순</option></select></div>' +
      '<div class="ss-lres">' + res + '</div>';
  }

  /* ---------- 검색엔진용 구조화 데이터 ---------- */
  function ld(obj) {
    // 원본 HTML 에 같은 종류가 이미 있으면(구독센터 생성기 data-ss-static · 2026-11-04) 또 넣지 않는다
    var st = document.querySelectorAll('script[data-ss-static]');
    for (var i = 0; i < st.length; i++) if ((' ' + st[i].getAttribute('data-ss-static') + ' ').indexOf(' ' + obj['@type'] + ' ') >= 0) return;
    var s = document.createElement('script');
    s.type = 'application/ld+json';
    s.text = JSON.stringify(obj);
    document.head.appendChild(s);
  }
  function abs(u) { return /^https?:/.test(u) ? u : SITE + u; }
  function addLd() {
    var crumbs = [{ name: '구독센터', url: LINK.home }];
    var p = PAGE_BY[CFG.key];
    if (CFG.page === 'cat' && p) crumbs.push({ name: p.name + ' 구독', url: catHref(p.key) });
    if (CFG.page === 'card') crumbs.push({ name: '제휴카드 혜택', url: LINK.card });
    if (CFG.page === 'guide') crumbs.push({ name: '구독 안내', url: LINK.guide });
    if (CFG.page === 'event') crumbs.push({ name: '구독 이벤트', url: LINK.event });
    if (CFG.page === 'rental') crumbs.push({ name: 'B2B 렌탈', url: LINK.rental });
    ld({ '@context': 'https://schema.org', '@type': 'BreadcrumbList', itemListElement: crumbs.map(function (c, i) {
      return { '@type': 'ListItem', position: i + 1, name: c.name, item: abs(c.url) };
    }) });
    if (CFG.page === 'cat' && p) {
      var list = rowsOf(p).sort(function (a, b) { return a.min - b.min; }).slice(0, 100);
      ld({ '@context': 'https://schema.org', '@type': 'ItemList', name: '삼성 ' + p.name + ' 구독 가격', numberOfItems: list.length,
        itemListElement: list.map(function (r, i) {
          return { '@type': 'ListItem', position: i + 1, url: abs(modelHref(LINK.view, r.model)), name: displayName(r) + ' ' + r.model };
        }) });
    }
    if (CFG.page === 'home') {
      ld({ '@context': 'https://schema.org', '@type': 'ItemList', name: '삼성 가전 구독 품목',
        itemListElement: PAGES.map(function (q, i) { return { '@type': 'ListItem', position: i + 1, url: abs(catHref(q.key)), name: '삼성 ' + q.name + ' 구독' }; }) });
    }
    var faq = $all('.ss-faq dt').map(function (dt) {
      var dd = dt.nextElementSibling;
      return dd && dd.tagName === 'DD' ? { '@type': 'Question', name: dt.textContent.replace(/^\s*Q\.?\s*/, ''), acceptedAnswer: { '@type': 'Answer', text: dd.textContent.replace(/^\s+|\s+$/g, '') } } : null;
    }).filter(Boolean);
    if (faq.length) ld({ '@context': 'https://schema.org', '@type': 'FAQPage', mainEntity: faq });
  }
  // 고도몰 관리자 SEO 제목이 비어 있어도 품목 페이지 제목·설명은 가격이 들어간 문장으로 (구글은 바뀐 제목을 읽는다)
  function setMeta() {
    var p = PAGE_BY[CFG.key];
    if (CFG.page !== 'cat' || !p || CFG.keepTitle) return;
    var all = rowsOf(p); if (!all.length) return;
    document.title = '삼성 ' + p.name + ' 구독 가격 월 ' + fmt(minOf(all)) + '원~ | ' + fmt(all.length) + '개 모델 비교 · 삼성스토어 구독센터';
    var d = document.querySelector('meta[name="description"]');
    if (d) d.setAttribute('content', '삼성 ' + p.name + ' 구독 ' + fmt(all.length) + '개 모델의 월 구독료를 한 번에 비교하세요. 월 ' + fmt(minOf(all)) + '원부터, 제휴카드 할인·선납 할인·방문케어 주기별 요금까지. 삼성스토어 시흥 구독 상담.');
  }

  /* ---------- 시작 ---------- */
  var DRAW = { nav: drawNav, search: drawSearch, cats: drawCats, pick: drawPick, popular: drawPopular, cards: drawCards, persona: drawPersona,
    cardtable: drawCardTable, list: drawList, related: drawRelated, cta: drawCta, bands: drawBands, hot: drawHot, quiz: drawQuiz, trust: drawTrust, event: drawEvent, cheap: drawCheap };
  function draw(kinds) {
    $all('[data-ss]').forEach(function (el) {
      var k = el.getAttribute('data-ss');
      if (DRAW[k] && (!kinds || kinds.indexOf(k) >= 0)) { DRAW[k](el); el.classList.add('is-ready'); }
    });
  }
  function onClick(ev) {
    var t = ev.target.closest ? ev.target.closest('button, a') : null;
    if (!t || !root.contains(t)) return;
    if (t.hasAttribute('data-add')) { ev.preventDefault(); var m = t.getAttribute('data-add'); if (window.SUB_CART.has(m)) { window.SUB_CART.remove(m); toast('묶음 계산기에서 뺐습니다'); } else addToCart(m); }
    else if (t.hasAttribute('data-seg')) { LIST.seg = t.getAttribute('data-seg'); draw(['list']); track('ss_seg', { ss_seg: LIST.seg }); }
    else if (t.hasAttribute('data-band')) { LIST.band = t.getAttribute('data-band'); draw(['list']); }
    else if (t.hasAttribute('data-lqkw')) { var w = t.getAttribute('data-lqkw'); LIST.q = LIST.q === w ? '' : w; draw(['list']); track('ss_lq', { ss_q: LIST.q, ss_by: 'kw' }); }
    else if (t.hasAttribute('data-lqreset')) { LIST.q = ''; LIST.store = false; LIST.cheap = false; draw(['list']); }
    else if (t.hasAttribute('data-cheapmore')) { CH.more = CH.more ? 0 : 1; draw(['cheap']); track('ss_cheap_more', { ss_on: CH.more }); }
    else if (t.hasAttribute('data-qz-p')) { QZ.p = QZ.p === t.getAttribute('data-qz-p') ? '' : t.getAttribute('data-qz-p'); draw(['quiz']); track('ss_quiz', { ss_step: 'p', ss_v: QZ.p }); }
    else if (t.hasAttribute('data-qz-b')) { QZ.b = t.getAttribute('data-qz-b'); draw(['quiz']); track('ss_quiz', { ss_step: 'b', ss_v: QZ.b }); }
    else if (t.hasAttribute('data-qz-s')) { QZ.s = t.getAttribute('data-qz-s'); draw(['quiz']); track('ss_quiz', { ss_step: 's', ss_v: QZ.s }); }
    else if (t.hasAttribute('data-cert')) openCert();
    else if (t.hasAttribute('data-hband')) { HB.k = t.getAttribute('data-hband'); HB.more = 0; draw(['bands']); track('ss_hband', { ss_band: HB.k }); }
    else if (t.hasAttribute('data-hcat')) { HB.c = t.getAttribute('data-hcat'); HB.more = 0; draw(['bands']); track('ss_hband', { ss_cat: HB.c }); }
    else if (t.hasAttribute('data-hsort')) { HB.s = t.getAttribute('data-hsort'); HB.more = 0; draw(['bands']); track('ss_hband', { ss_sort: HB.s }); }
    else if (t.hasAttribute('data-hmore')) { HB.more += 8; draw(['bands']); }
    else if (t.hasAttribute('data-evm')) { EV.k = t.getAttribute('data-evm'); EV.more = 0; draw(['event']); track('ss_event', { ss_months: EV.k }); }
    else if (t.hasAttribute('data-evc')) { EV.c = t.getAttribute('data-evc'); EV.more = 0; draw(['event']); track('ss_event', { ss_cat: EV.c }); }
    else if (t.hasAttribute('data-evs')) { EV.s = t.getAttribute('data-evs'); EV.more = 0; draw(['event']); track('ss_event', { ss_sort: EV.s }); }
    else if (t.hasAttribute('data-evcheap')) { EV.cheap = +t.getAttribute('data-evcheap'); EV.more = 0; draw(['event']); track('ss_event', { ss_cheap: EV.cheap }); }
    else if (t.hasAttribute('data-evmore')) { EV.more += 12; draw(['event']); }
    else if (t.hasAttribute('data-cta')) track('ss_click', { ss_cta: t.getAttribute('data-cta'), ss_model: t.getAttribute('data-model') || '' });
  }
  function reveal() {
    if (!('IntersectionObserver' in window) || (window.matchMedia && matchMedia('(prefers-reduced-motion: reduce)').matches)) return;
    var els = [].slice.call(document.querySelectorAll('.ss-h2>section.ss-sec, .ss-lx-pillars>li, .ss-benefits>li, .ss-steps>li'));
    if (!els.length) return;
    var io = new IntersectionObserver(function (es) { es.forEach(function (e) { if (e.isIntersecting) { e.target.classList.add('is-in'); io.unobserve(e.target); } }); }, { rootMargin: '0px 0px -8% 0px', threshold: 0.06 });
    var vh = window.innerHeight || 800;
    /* 2027-01-01 첫 로딩 줄이기 — 자리를 먼저 다 재고 나서 한꺼번에 바꾼다 (전엔 하나 재고 하나 바꾸기를 되풀이해 그때마다 화면 전체를 다시 계산했다).
       구역이 첫 화면 아래면 그 안의 항목은 재지 않는다 (아직 그리지 않은 구역 안을 재면 그 구역을 억지로 계산하게 된다 · sub_shop.css content-visibility) */
    var secs = [], secTops = [];
    var tops = els.map(function (el) {
      var sec = el.tagName === 'LI' && el.closest ? el.closest('.ss-h2>section.ss-sec') : null;
      if (sec) { var i = secs.indexOf(sec); if (i < 0) { i = secs.push(sec) - 1; secTops.push(sec.getBoundingClientRect().top); } if (secTops[i] >= vh) return secTops[i]; }
      return el.getBoundingClientRect().top;
    });
    els.forEach(function (el, k) {
      if (tops[k] < vh) return;   // 처음 화면에 보이는 것은 그대로
      el.classList.add('lx-rv'); if (el.tagName === 'LI') el.style.transitionDelay = (Array.prototype.indexOf.call(el.parentNode.children, el) % 4) * 70 + 'ms';
      io.observe(el);
    });
  }
  /* 운영사 표시 (2026-12-24) — 모든 구독센터 화면 맨 위 이름·하단 첫 줄에 '삼성스토어 시흥점 · (주)삼성앤텍'
     구글 판매자 센터 권고: 어느 화면에서나 실제 운영사가 보이게. 고도몰에 올린 html(예전 판)도 여기서 바꾼다 — 새로 만드는 html 은 build_gudok.py 에 이미 들어 있다 */
  function drawOwner() {
    var h = document.querySelector('.gd-top .home');
    if (h && h.textContent.indexOf('삼성앤텍') < 0) h.innerHTML = '삼성스토어 시흥점<i class="gd-own-bar"> | </i><span class="gd-own">(주)삼성앤텍</span>';
    var f = document.querySelector('.gd-foot .in'), t = f && f.firstChild;
    if (t && t.nodeType === 3 && t.nodeValue.indexOf('삼성앤텍') < 0) t.nodeValue = t.nodeValue.replace(/삼성스토어 시흥(?!점)/, '삼성스토어 시흥점 · (주)삼성앤텍');
  }
  function start() {
    drawOwner();
    drawTrustBar();
    drawYearBar();
    // 행운권 선물 단추 (2026-12-21) — 모든 구독센터 화면 오른쪽 플로팅 메뉴 맨 위 작은 🎁 단추 (lucky_gift.js · 2/1 부터 안 뜸)
    if (CFG.luckyGift !== false && !window.__luckyGift) {
      window.LUCKY_GIFT = window.LUCKY_GIFT || { slug: 'gdgift' };
      var lg = document.createElement('script'); lg.async = true; lg.charset = 'utf-8';
      lg.src = 'https://db.samsungat.co.kr/sdp/note/lucky_gift.js?v=261221c';
      document.head.appendChild(lg);
    }
    drawLuckyDrop();
    try { document.documentElement.classList.add('ss-lux'); } catch (e) {}
    if (navOnly) {
      drawNav(root);
      ensureCards(function () { whenExtras(function () {
        drawBubble();
        /* 상품 찾기(sub_find.js) 검색 목록도 홈·품목과 같은 카드로 (2026-11-17) — 일시불보다 저렴·+구독료 지원 띠, 삼성카드 할인가, 후기·포인트, 라이온즈 배지 */
        CARDS = CARDS || window.SUB_CARDS || null; POL = POL || window.SUB_POLICY || null; CARD1 = CARD1 || cardInfo();
        window.SUB_SHOP_CARD = function (r, medium) { return card(r, medium || 'find'); };
        try { document.dispatchEvent(new Event('sub-shop-card')); } catch (e) {}
      }); });
      return;
    }
    // 기간 지난 행사 배너(html 고정 · data-until=YYYY-MM-DD)는 지운다
    var td = new Date(), today = td.getFullYear() + '-' + ('0' + (td.getMonth() + 1)).slice(-2) + '-' + ('0' + td.getDate()).slice(-2);
    /* 라이온즈 우승 기념 삼성전자 대축제 (2026-11-13 ~ 11-24) — 기간 안에만 홈 배너 맨 앞 · 이벤트 화면 맨 위에 넣는다.
       고도몰에 올린 html 을 안 바꿔도 나오고, 11/25 부터는 저절로 안 나온다 (지원 개월 수는 SUB_POLICY.promos 의 라이온즈 행사가 같은 기간) */
    var LIONS_END = Date.now() >= Date.parse('2026-11-24T18:00:00+09:00');   // 라이온즈 행사는 11/24 오후 6시에 끝 (2026-11-24)
    if (!LIONS_END && today >= '2026-11-13' && today <= '2026-11-24' && !document.querySelector('[data-cta="promo_lions"]')) {
      var lions = '<a class="ss-promo has-cap" data-until="2026-11-24" href="https://www.samsungsh.co.kr/board/view.php?&amp;bdId=blog&amp;sno=193" data-cta="promo_lions">' +
        '<div class="ss-promo-frame is-dark"><img class="ss-promo-pc ss-promo-all" src="https://cdn-saas-web-116-108.cdn-nhncommerce.com/samsungsh70_godomall_com/data/skin/front/designbook_air_RES/img/banner/slider_511517418/e4561fc75e49ddc7c24e4fe4be90eeb2_60085.png" alt="라이온즈 우승 기념 삼성전자 대축제 · 삼성 AI 구독 최대 12개월 상당 구독 혜택 · 2026.11.13~11.24" width="1918" height="820" style="object-fit:cover">' +
        '<div class="ss-promo-txt is-white"><span>라이온즈 우승 기념 삼성전자 대축제</span><b>함께 이룬 V9,<br>함께 누릴 12일</b><p>삼성 AI 구독 <em>최대 12개월</em> 상당 구독 혜택</p><i>2026. 11. 13(금) ~ 11. 24(화) | 12일간</i></div></div>' +
        '<div class="ss-promo-cap"><b>라이온즈 우승 기념 · 최대 12개월 상당 구독 혜택</b><p>기존 AI 구독 페스티벌 최대 6개월 혜택에 더해 <em>구독료 6개월 상당 삼성전자 멤버십 포인트 추가 증정</em> · 11월 13일(금) ~ 24일(화) 12일간</p>' +
        '<strong>자세히 보기</strong>' + '</div></a>';
      var lsl = document.querySelector('.ss-promos[data-ss-slider]'), lev = document.querySelector('[data-ss="event"]');
      if (lsl) lsl.insertAdjacentHTML('afterbegin', lions);
      // 홈·이벤트 화면 모두 시흥몰 메인 라이온즈 배너 배경 + 글자 · 누르면 라이온즈 상세 글(블로그 193)로 (2026-11-16 · 블로그 189 글이 지워져 그림도 사라짐)
      else if (lev) lev.insertAdjacentHTML('beforebegin', lions);
    }
    /* OPEN 2주년 + 삼세페 배너 = QR 2개 판 (2026-12-28) — 그림은 deploy/banner/samsefe_gudok.jpg 를 같은 이름으로 바꿨고(사전예약 QR · 행운권 QR), 글·단추는 여기서 바꾼다.
       고도몰에 올린 html 을 안 바꿔도 나온다 · 배너를 누르면 삼세페 사전예약 폼, [행운권 받기] 는 행운권 등록 화면
       2026-12-30 : 12/31 까지는 '사전예약', 1/1 부터는 '삼세페 진행 중 · 삼세페 상담'(상단 띠와 같은 기준 today · 같은 폼이 저절로 바뀜 · 그림 alt 는 1/1 부터 html 것 그대로) */
    (function () {
      var a = document.getElementById('ssSamsefe'); if (!a || a.getAttribute('data-ssf2')) return;
      a.setAttribute('data-ssf2', '1');
      var isPre = today <= '2026-12-31';
      var pre = 'https://www.samsungsh.co.kr/main/html.php?htmid=service/SamSungSubscription.html&evt=samsefe&from=gudok&utm_source=gudok&utm_medium=banner&utm_campaign=2701_samsefe_sh&utm_content=home_banner_' + (isPre ? 'prereg' : 'consult');
      var lk = 'https://db.samsungat.co.kr/lucky/?utm_source=gudok&utm_medium=banner&utm_campaign=2701_samsefe_sh&utm_content=home_banner_qr2';
      a.setAttribute('href', pre); a.setAttribute('data-cta', isPre ? 'promo_samsefe_pre' : 'promo_samsefe_consult');
      var im = a.querySelector('img'); if (im && isPre) im.setAttribute('alt', '삼성스토어 시흥 OPEN 2주년 + 삼성전자 세일 페스타 삼세페 - 사전예약 QR · 행운권 등록 QR · 1등 무선청소기 · 행운권 추첨 1월 31일');
      var cap = a.querySelector('.ss-promo-cap'); if (!cap) return;
      cap.innerHTML = (isPre ? '<b>OPEN 2주년 + 1월 삼세페 · 사전예약 받는 중</b><p>지금 <em>사전예약</em>하고 <em>행운권</em>까지 한 번에 · 1등 무선청소기 · 행운권 추첨 1월 31일</p>'
        : '<b>OPEN 2주년 + 삼세페 진행 중</b><p>지금 <em>상담</em> 받고 <em>행운권</em>까지 한 번에 · 1등 무선청소기 · 행운권 추첨 1월 31일</p>') +
        '<strong style="background:#ffd405;color:#1c1c28">' + (isPre ? '사전예약 하기' : '삼세페 상담') + '</strong><strong data-ssf-go="lucky" role="link" tabindex="0">🎁 행운권 받기</strong>';
      if (!document.getElementById('ssSsf2Css')) { var st = document.createElement('style'); st.id = 'ssSsf2Css'; st.textContent = '@media (max-width:760px){#ssSamsefe .ss-promo-cap strong{width:auto;flex:1 1 0}}'; document.head.appendChild(st); }
      var s = cap.querySelector('[data-ssf-go]');
      var go = function (e) { e.preventDefault(); e.stopPropagation(); track('ss_click', { ss_cta: 'promo_samsefe_lucky' }); location.href = lk; };
      s.addEventListener('click', go);
      s.addEventListener('keydown', function (e) { if (e.key === 'Enter') go(e); });
    })();
    /* 행운권 전용 배너(#ssLucky · 옛 그림)는 위 삼세페 QR 배너 한 장으로 합친다 (2026-12-28 · 사용자 지시 "행운권 내용을 삼세페 · 사전예약과 함께") — 삼세페 배너가 있을 때만 뺀다 · 고도몰 html 그대로 · 되돌리려면 이 한 줄 삭제 */
    (function () { var l = document.getElementById('ssLucky'); if (l && document.getElementById('ssSamsefe') && l.parentNode) l.parentNode.removeChild(l); })();
    $all('.ss-promo[data-until], .ss-month li[data-until]').forEach(function (a) { if (a.getAttribute('data-until') < today || (LIONS_END && a.getAttribute('data-until') <= '2026-11-24' && /라이온즈/.test(a.textContent || ''))) a.parentNode.removeChild(a); });
    /* 2027-01-01 이달의 구독 혜택 1월판 (사용자 지시 "2027이 아닌것 수정 · 상시 노출되는 곳들") — 고도몰에 올린 html 을 안 바꿔도 나온다(홈 · 이벤트 화면).
       옛 글: 2026.12.01 ~ 12.31 · '12월 1일부터 구독 선납금 카드사별 무이자할부' · 혼수 최대 1605만원(12월 값) · 삼세페(~2/15)가 끝나면 삼세페 글만 빠진다 */
    if (today >= '2027-01-01') $all('.ss-month').forEach(function (sec) {
      var ssf = today <= '2027-02-15', sm = sec.querySelector('h2 small'), sub = sec.querySelector('.ss-sub');
      if (sm && /2026/.test(sm.textContent)) sm.textContent = ssf ? '2027 삼세페' : '';
      if (sub && /12월/.test(sub.textContent)) sub.textContent = '상담완료 시 네이버 페이 1만원 · 매장 방문 구매 완료 시 와인을 드립니다.' + (ssf ? ' 삼성전자 세일 페스타(삼세페) 기간 다품목 구독 할인 최대 7%.' : '');
      Array.prototype.forEach.call(sec.querySelectorAll('li b'), function (b) { if (/1605만원/.test(b.textContent)) b.innerHTML = '혼수 · 입주 · 이사<br>최대 혜택'; });
    });
    // 배너 그림 칸을 모두 같은 비율로 (2026-11-16 · 그림 크기가 제각각이라 높이가 들쭉날쭉하던 것) — 그림은 잘리지 않게 다 보이고, 남는 곳은 같은 그림을 흐리게 깐다
    $all('.ss-promo > img').forEach(function (img) {
      var fr = document.createElement('div'); fr.className = 'ss-promo-frame';
      img.parentNode.insertBefore(fr, img); fr.appendChild(img);
    });
    $all('.ss-promo-frame').forEach(function (fr) {
      var img = fr.querySelector('img'); if (!img || !img.getAttribute('src')) return;
      /* 그림 비율이 칸(5:2)과 거의 같으면 흐린 배경이 안 보이므로 그리지 않는다 — 큰 그림을 한 번 더 흐리게 그리는 비용 (2026-11-26 버벅임) */
      var bg = function () { fr.style.setProperty('--ss-bg', 'url("' + img.getAttribute('src') + '")'); };
      var fitR = function (w, h) { return w && h && Math.abs(w / h - 2.5) < 0.08; };
      var wa = +img.getAttribute('width'), ha = +img.getAttribute('height');
      if (wa && ha) { if (fitR(wa, ha)) fr.classList.add('is-fit'); else bg(); }
      else if (img.complete && img.naturalWidth) { if (fitR(img.naturalWidth, img.naturalHeight)) fr.classList.add('is-fit'); else bg(); }
      else img.addEventListener('load', function () { if (fitR(img.naturalWidth, img.naturalHeight)) fr.classList.add('is-fit'); else bg(); });
    });
    // 배너 여러 장이면 5초마다 넘긴다 · 손가락·마우스로 끌어 넘기기 · 좌우 화살표 · 점 눌러 이동 · 키보드 ←→ (2026-11-16 다시 만듦)
    $all('[data-ss-slider]').forEach(function (sl) {
      var vis = function () { return [].filter.call(sl.children, function (c) { return c.offsetWidth > 0; }); };
      if (vis().length < 2) return;
      sl.classList.add('is-multi');
      var wrap = document.createElement('div'); wrap.className = 'ss-promo-slider';
      sl.parentNode.insertBefore(wrap, sl); wrap.appendChild(sl);
      var btn = function (cls, label, txt) { var b = document.createElement('button'); b.type = 'button'; b.className = 'ss-promo-nav ' + cls; b.setAttribute('aria-label', label); b.innerHTML = txt; wrap.appendChild(b); return b; };
      var prev = btn('is-prev', '이전 배너', '&#8249;'), next = btn('is-next', '다음 배너', '&#8250;');
      var dots = document.createElement('div'); dots.className = 'ss-promo-dots'; wrap.appendChild(dots);
      sl.setAttribute('tabindex', '0'); sl.setAttribute('aria-roledescription', 'carousel');
      var cur = 0, hold = false, last = Date.now();
      var w = function () { return sl.clientWidth || 1; };
      function paint() {
        var v = vis();
        dots.innerHTML = v.map(function (_, i) { return '<button type="button" aria-label="' + (i + 1) + '번째 배너"' + (i === cur ? ' class="on" aria-current="true"' : '') + ' data-i="' + i + '"></button>'; }).join('');
      }
      // 넘기는 동안은 붙음(snap)을 끄고 직접 움직인다 — 브라우저마다 smooth + snap 이 서로 막는 일이 있어서. 화면이 가려져 그림이 멈춰도 끝 위치는 맞춘다
      var anim = 0;
      function go(i, instant) {
        var v = vis(); if (!v.length) return; cur = (i + v.length) % v.length; last = Date.now(); paint();
        var to = cur * w(), from = sl.scrollLeft, t0 = 0, id = ++anim;
        if (instant || Math.abs(to - from) < 2) { sl.scrollLeft = to; return; }
        sl.classList.add('is-anim');
        var end = function () { if (id !== anim) return; sl.scrollLeft = to; sl.classList.remove('is-anim'); };
        setTimeout(end, 700);
        (function step(ts) { if (id !== anim) return; if (!t0) t0 = ts; var k = Math.min(1, (ts - t0) / 420), e = 1 - Math.pow(1 - k, 3); sl.scrollLeft = from + (to - from) * e; if (k < 1) requestAnimationFrame(step); else end(); })(performance.now());
      }
      prev.addEventListener('click', function () { go(cur - 1); });
      next.addEventListener('click', function () { go(cur + 1); });
      dots.addEventListener('click', function (e) { var b = e.target.closest('button'); if (b) go(+b.getAttribute('data-i')); });
      sl.addEventListener('keydown', function (e) { if (e.key === 'ArrowLeft') { e.preventDefault(); go(cur - 1); } else if (e.key === 'ArrowRight') { e.preventDefault(); go(cur + 1); } });
      var st = 0;
      sl.addEventListener('scroll', function () { if (sl.classList.contains('is-anim') || drag) return; clearTimeout(st); st = setTimeout(function () { var i = Math.round(sl.scrollLeft / w()); if (i !== cur) { cur = i; last = Date.now(); paint(); } }, 80); }, { passive: true });
      // 마우스로 끌어 넘기기 (손가락은 브라우저 가로 스크롤 그대로) — 끌었으면 링크 클릭은 막는다
      var drag = null, moved = false;
      sl.addEventListener('pointerdown', function (e) { if (e.pointerType !== 'mouse' || e.button !== 0) return; drag = { x: e.clientX, left: sl.scrollLeft }; moved = false; });   // is-drag 는 실제로 끌 때만 — 누르자마자 붙이면 링크가 안 눌림 (2026-11-18)
      window.addEventListener('pointermove', function (e) { if (!drag) return; var dx = e.clientX - drag.x; if (Math.abs(dx) > 5 && !moved) { moved = true; sl.classList.add('is-drag'); } if (!moved) return; sl.scrollLeft = drag.left - dx; });
      window.addEventListener('pointerup', function (e) {
        if (!drag) return; var dx = e.clientX - drag.x; drag = null; sl.classList.remove('is-drag');
        if (moved) go(Math.abs(dx) > w() * 0.12 ? cur + (dx < 0 ? 1 : -1) : cur);
      });
      sl.addEventListener('click', function (e) { if (moved) { e.preventDefault(); e.stopPropagation(); moved = false; } }, true);
      sl.addEventListener('dragstart', function (e) { e.preventDefault(); });
      [sl, prev, next, dots].forEach(function (el) {
        el.addEventListener('pointerenter', function () { hold = true; }); el.addEventListener('pointerleave', function () { hold = false; });
        el.addEventListener('focusin', function () { hold = true; }); el.addEventListener('focusout', function () { hold = false; });
      });
      sl.addEventListener('touchstart', function () { last = Date.now() + 4000; }, { passive: true });
      window.addEventListener('resize', function () { go(cur, true); });
      paint(); setInterval(function () { if (!hold && !drag && !document.hidden && Date.now() - last > 4800) go(cur + 1); }, 500);
    });
    setTimeout(reveal, 60);   // 고급 디자인 스크롤 등장 (2026-11-18)
    // 홈은 가격대별 보기를 품목별 가격보다 먼저 (2026-11-03 · 고도몰에 올린 html 이 예전 순서여도 맞춘다)
    var secB = document.querySelector('[data-ss="bands"]'), secC = document.querySelector('[data-ss="cats"]');
    secB = secB && secB.closest ? secB.closest('section') : null; secC = secC && secC.closest ? secC.closest('section') : null;
    if (secB && secC && secB !== secC && (secC.compareDocumentPosition(secB) & 4)) secC.parentNode.insertBefore(secB, secC);
    ensureHomeSecs();
    if (IDX && IDX.m) ensureCheapSec();
    if (!IDX || !IDX.m) {
      $all('[data-ss="list"],[data-ss="cats"]').forEach(function (el) { el.innerHTML = '<p class="ss-empty">구독 요금 정보를 불러오지 못했습니다. 잠시 후 다시 시도하시거나 상담으로 문의해 주세요.</p>'; });
      draw(['nav', 'cta']);
      return;
    }
    CARD1 = cardInfo();
    buildRows();
    draw(['nav', 'search', 'cta', 'cards', 'cardtable', 'persona', 'bands', 'hot', 'cheap', 'quiz', 'trust', 'event']);   // 요금표 없이 그릴 수 있는 것 먼저
    drawBubble();
    // 세부유형 이름은 요금표(sub_plans_<품목>.js)에 있다 — 품목 페이지는 그 품목만,
    // 홈은 세부유형으로 나뉘는 품목(의류케어·조리기기)만 받는다 (전부 받으면 400KB)
    var p = PAGE_BY[CFG.key], cats = [];
    if (CFG.page === 'cat' && p) cats = p.cats;
    else if (CFG.page === 'home' || CFG.page === 'event') PAGES.forEach(function (q) { if (q.seg) q.cats.forEach(function (c) { if (cats.indexOf(c) < 0) cats.push(c); }); });
    var extrasLate = extraLeft > 0;   // 곁 파일(구독료 지원 띠 · 매장 진열)이 아직 안 왔으면 위에서 그린 상품 카드에 그 표시가 없다 → 오면 같이 다시 그린다
    loadCats(cats, function () { whenExtras(function () {
      draw(['cats', 'pick', 'popular', 'list', 'related', 'bands', 'hot', 'quiz', 'event'].concat(extrasLate ? ['cheap'] : []));   // bands: 세부유형 이름이 생겨 다시
      setMeta();
      addLd();
      track('ss_view');
    }); });
    root.addEventListener('click', onClick);
    root.addEventListener('change', function (ev) {
      if (ev.target.hasAttribute && ev.target.hasAttribute('data-sort')) { LIST.sort = ev.target.value; draw(['list']); }
      else if (ev.target.hasAttribute && ev.target.hasAttribute('data-group')) { LIST.group = ev.target.checked; draw(['list']); track('ss_group', { ss_on: LIST.group }); }
      else if (ev.target.hasAttribute && ev.target.hasAttribute('data-store')) { LIST.store = ev.target.checked; draw(['list']); track('ss_store', { ss_on: LIST.store }); }
      else if (ev.target.hasAttribute && ev.target.hasAttribute('data-cheap')) { LIST.cheap = ev.target.checked; draw(['list']); track('ss_cheap', { ss_on: LIST.cheap }); }
    });
    // 키워드 — 글자를 칠 때마다 결과만 다시 (입력 칸은 다시 그리지 않음) · 추천 낱말 눌림 표시도 맞춤
    var lqT = 0;
    root.addEventListener('input', function (ev) {
      var t = ev.target; if (!t.hasAttribute || !t.hasAttribute('data-lq')) return;
      clearTimeout(lqT); lqT = setTimeout(function () {
        LIST.q = t.value.replace(/^\s+|\s+$/g, '');
        $all('[data-ss="list"]').forEach(function (el) {
          drawList(el, true);
          [].forEach.call(el.querySelectorAll('[data-lqkw]'), function (b) { b.setAttribute('aria-pressed', b.getAttribute('data-lqkw') === LIST.q ? 'true' : 'false'); });
        });
        if (LIST.q) track('ss_lq', { ss_q: LIST.q, ss_by: 'type' });
      }, 150);
    });
    document.addEventListener('ss-cart', function () {   // 담기 상태가 바뀌면 버튼 글자·메뉴 숫자만 갱신
      $all('.ss-add').forEach(function (b) { var on = window.SUB_CART.has(b.getAttribute('data-add')); b.textContent = on ? '담김 ✓' : '+ 담기'; var li = b.closest ? b.closest('.ss-card') : b.parentNode; (li || b.parentNode).classList.toggle('in-cart', on); });
      var nav = root.querySelector('[data-nav="bundle"]'); if (nav) { var n = window.SUB_CART.count(); nav.innerHTML = '다품목 계산기' + (n ? ' <b class="ss-nav-n">' + n + '</b>' : ''); }
    });
  }

  /* 상품명·이미지 — 데이터센터 fn_sub_catalog (느리면 이름 없이 먼저 그린다) */
  function fromApi(done) {
    var api = CFG.catalogApi;
    if (window.SUB_CATALOG && window.SUB_CATALOG.m) { CAT = { m: window.SUB_CATALOG.m, img: window.SUB_CATALOG.img || '' }; return done(); }   // 배포본(sub_catalog.js) 이 있으면 바로 (2026-10-30)
    if (!api || !api.url || !window.fetch) return done();
    var settled = false;
    var timer = setTimeout(function () { if (!settled) { settled = true; done(); } }, api.timeout || 3000);
    fetch(api.url, { method: 'POST', headers: { apikey: api.key, 'Content-Type': 'application/json' }, body: '{}' })
      .then(function (r) { if (!r.ok) throw new Error('HTTP ' + r.status); return r.json(); })
      .then(function (G) { if (settled) return; settled = true; clearTimeout(timer); CAT = { m: (G && G.m) || {}, img: (G && G.img) || '' }; done(); })
      .catch(function (e) { if (settled) return; settled = true; clearTimeout(timer); if (window.console) console.warn('[구독센터] 상품명 표 실패 → 이름 없이 표시', e); done(); });
  }
  // 카드표·정책이 없으면 받아 온다 (sub_tab.js 를 쓰지 않는 페이지)
  /* 2027-01-01 첫 로딩 줄이기 ("첫 로딩에 구성들이 늦게 떠") — 구독료 지원 띠(sub_promo_amt.js) · 매장 진열(sub_store.js)은 없어도 그릴 수 있는 곁 파일이라
     이 둘은 기다리지 않고 화면을 먼저 그린다 (전엔 화면 파일이 온 뒤 이 둘을 새로 요청해 다 올 때까지 메뉴·검색·혜택이 통째로 비어 있었다 = 데이터센터 왕복 한 번 더).
     상품 카드를 그리는 두 번째 그리기(start 의 loadCats 뒤) · 상품 찾기 카드만 whenExtras 로 이 둘을 기다린다. sub_static.js 가 이 둘을 첫 묶음과 같이 받기 시작해 둔다 */
  var extraLeft = 0, extraCbs = [];
  function whenExtras(cb) { if (!extraLeft) cb(); else extraCbs.push(cb); }
  function ensureCards(done) {
    var need = [], extra = [];
    if (!window.SUB_CARDS) need.push('sub_cards.js');
    if (!window.SUB_POLICY) need.push('sub_policy.js');
    if (!window.SUB_PROMO_AMT) extra.push('sub_promo_amt.js');   // 구독료 최대 n원 지원 (없으면 띠만 안 나온다)
    if (!window.SUB_STORE) extra.push('sub_store.js');   // 매장 진열 목록 (2026-11-18 시안 · 없으면 「매장 진열」 표시만 안 나온다)
    var url = function (f) { return (CFG.dataBase || '/data/js/sub/') + f + (CFG.noVer ? '' : '?v=' + encodeURIComponent(CFG.ver || '')); };
    extraLeft = extra.length;
    extra.forEach(function (f) { loadScript(url(f), function () { if (--extraLeft === 0) { var q = extraCbs; extraCbs = []; q.forEach(function (g) { g(); }); } }); });
    var left = need.length;
    if (!left) return done();
    need.forEach(function (f) {
      loadScript(url(f), function () {
        if (--left === 0) { CARDS = window.SUB_CARDS || null; POL = window.SUB_POLICY || null; done(); }
      });
    });
  }
  if (navOnly) { start(); return; }
  var waits = 2;
  function ready() { if (--waits === 0) start(); }
  fromApi(ready);
  ensureCards(ready);
})();
