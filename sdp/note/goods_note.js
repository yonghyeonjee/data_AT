/* ===== 상품 안내 문구 (mvp_266 · 2026-11-03) — 특정 상품에만 자유 문구 + 작은 버튼 =====
   고도몰 goods_view.html 에 아래 두 줄을 넣으면 데이터센터(fn_goods_note)에서 이 상품 문구를 받아 정한 위치에 끼워 넣는다.
     <script>var GOODS_NOTE_CONFIG = { mall: 'pm', goodsNo: '{=goodsView['goodsNo']}' };</script>
     <script src="https://db.samsungat.co.kr/sdp/note/goods_note.js" charset="utf-8"></script>
   - 대상: 상품번호(그 몰 번호) 또는 모델번호(상품명·CFG.models 에서 찾음). 문구가 없는 상품은 아무것도 안 한다.
   - 상태 test 인 문구는 주소에 gnote=on 이 붙은 사람만 본다 (예: …goods_view.php?goodsNo=123&gnote=on)
   - 위치 pos → 스킨 요소 (공통: 가격 아래 .price-box · 네이버페이 위 .pay_box — 두 몰 스킨에 다 있다 / 디자인북 스킨 기준 · CFG.anchors 로 바꿀 수 있다 · 요소가 없으면 가격 아래 → 상품명 영역 끝)
   - 매장 화면 미리보기도 이 파일의 GoodsNote.html / GoodsNote.place 를 그대로 쓴다 (CFG.auto === false 면 데이터를 부르지 않음)
   ※ 문구는 글자로만 넣는다(HTML 무시). 줄바꿈 그대로 · **굵게** 는 강조색 굵은 글씨
   - 강조 상자 (2026-12-31): 제목을 ★ 로 시작하면(★ 는 화면에 안 나옴) 굵은 테두리 · 큰 글씨 · 형광펜 강조 · 넓은 버튼으로 그린다
   - 한 줄 안내 (2027-01-01 "너무 길어 1줄로 · 색상도 혼자 영역차지가 너무 커"): 제목이 ★ 로 시작하고 본문이 비어 있으면 상자 대신 얇은 한 줄(제목 + 작은 단추 · 줄 전체가 링크)로 그린다 · 제목 안 !!글자!! 는 빨간 굵은 글씨 · 긴 제목은 말줄임
   - 더보기 (2027-01-01 "아니면 더보기로 늘릴 수 있게 하자"): ★ 제목 + 본문이 있으면 한 줄(제목 + [더보기 ▾])로 접어 두고, 누르면 본문 · 단추가 펼쳐진다([접기 ▴])
     · ★ 문구가 여러 개여도 하나로 묶지 않는다(2027-01-01 "두개 하나로 묶지마") — 문구마다 한 줄 · 각자 더보기 · 예전 큰 강조 상자는 제목을 ★★ 로 시작
   - 버튼 주소에 {goodsNo} · {name} · {model} 을 적으면 보고 있는 상품의 번호 · 상품명 · 모델번호로 바뀐다 (문의 폼에 상품 정보를 넘길 때) */
(function () {
  'use strict';
  var C = window.GOODS_NOTE_CONFIG || {};
  var API = C.api || 'https://wdahskrcpjooqhwwxjiu.supabase.co/rest/v1/rpc/fn_goods_note';
  var KEY = C.key || 'sb_publishable_O74WxjCsacx4G7Dtemgvlw_M9_6VtlW';   // 공개(publishable) 키 — 공개 함수만 부른다
  // 위치 → [선택자, 넣는 법] 후보를 앞에서부터 찾는다 (몰·스킨마다 이름이 달라서)
  //   디자인북 PC/반응형(프라자몰 designbookR · 시흥몰/AT몰 designbook_air_RES): .price-box · .pay_box · .btn_choice_box · .detail_explain_box
  //   S몰 PC(no99): 가격이 .item_detail_list 의 dl.item_price · S몰 모바일(no99): .detail_info_top .price_box · 네이버페이·구매 버튼은 구매 창 안이라 상품정보 표(.detail_sub_info) 아래로 · .cont_detail
  var POS = {
    price_below:   [['.price-box', 'after'], ['.item_detail_list .item_price', 'after'], ['.detail_info_top .price_box', 'after']],
    pay_above:     [['.pay_box', 'before'], ['.btn_choice_box', 'after'], ['.detail_sub_info', 'after']],   // 네이버페이가 없는 몰(AT몰)은 구매 버튼 바로 아래
    title_below:   [['.item_detail_tit h3', 'after'], ['.detail_info_top h3', 'after'], ['.detail_info_top .goods_name', 'after']],
    benefit_above: [['.custom-benefit-notice', 'before']],
    benefit_below: [['.custom-benefit-notice', 'after']],
    buy_above:     [['.btn_choice_box', 'before'], ['.detail_sub_info', 'after']],
    pay_below:     [['.pay_box', 'after'], ['.btn_choice_box', 'after'], ['.detail_sub_info', 'after']],
    detail_top:    [['.detail_explain_box', 'prepend'], ['.cont_detail', 'prepend']]
  };
  var LAST = [['.item_detail_tit', 'append'], ['.item_info_box', 'append'], ['.detail_info_top', 'append']];
  var POS_LABEL = {
    price_below: '가격 아래', pay_above: '네이버페이 위',
    title_below: '상품명 아래',   // benefit_above/below 는 예전 고정 혜택 상자 기준 — 그 상자를 문구로 옮겨 목록에서 뺐다 (있던 문구는 가격 아래로 대신 들어감)
    buy_above: '구매 버튼 위', pay_below: '네이버페이 아래', detail_top: '상세정보 맨 위'
  };
  var TONES = {
    blue:   { bg: '#f7faff', line: '#d9e3f0', em: '#1757a6' },
    red:    { bg: '#fff6f6', line: '#f2d0d0', em: '#d43f3f' },
    gray:   { bg: '#f7f7f7', line: '#e3e3e3', em: '#333333' },
    yellow: { bg: '#fffbe8', line: '#f0e2a0', em: '#8a5a00' },
    plain:  { bg: 'transparent', line: 'transparent', em: '#1757a6' }   // 상자 없이 (이미지 배너 등)
  };
  var CSS = '.gnote{margin:14px 0;padding:16px 18px;border:1px solid;border-radius:6px;color:#333;font-size:14px;line-height:1.7;box-sizing:border-box;text-align:left;word-break:keep-all;position:relative}' +
    '.gnote-title{display:block;margin-bottom:4px;font-size:16px;font-weight:700;color:#222}' +
    '.gnote.plain{padding:0;border:0;text-align:center}' +
    '.gnote-img{display:inline-block;width:602px;max-width:100%;height:auto;vertical-align:top}' +
    '.gnote-small{color:#666;font-size:13px}' +
    '.gnote-line{min-height:1em}' +
    '.gnote-body strong{font-weight:700}' +
    '.gnote-btn{display:inline-block;margin-top:10px;padding:8px 16px;border-radius:4px;font-size:14px;font-weight:700;line-height:1.4;text-decoration:none!important;box-sizing:border-box}' +
    '.gnote-btn.kakao{background:#FEE500;color:#191919!important}' +
    '.gnote-btn.blue{background:#1757a6;color:#fff!important}' +
    '.gnote-btn.line{background:#fff;color:#1757a6!important;border:1px solid #1757a6}' +
    '.gnote.point{border-width:2px;border-color:#f5a300!important;background:#fff6d6!important;padding:12px 15px;font-size:14px;line-height:1.55;box-shadow:0 2px 8px rgba(245,163,0,.16)}' +   // 2026-12-31 "영역이 너무 커" → 여백·글씨·단추 줄임
    '.gnote.point .gnote-title{font-size:16px;color:#111;margin-bottom:2px}' +
    '.gnote.point .gnote-body strong{font-size:1.12em;padding:0 2px;background:linear-gradient(transparent 55%,#ffd84d 55%)}' +
    '.gnote.point .gnote-btn{display:block;margin-top:8px;padding:8px 12px;border-radius:7px;font-size:14px;text-align:center}' +
    '.gnote.point.one{margin:8px 0;padding:0;border-width:1px;border-color:#ecdcae!important;background:#fffdf6!important;box-shadow:none;font-size:14px;line-height:1.3}' +
    '.gnote-one{display:flex;align-items:center;gap:8px;min-height:40px;padding:4px 6px 4px 12px;box-sizing:border-box;color:#222!important;text-decoration:none!important}' +
    '.gnote-one-t{flex:1;min-width:0;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;font-weight:700;color:#222}' +
    '.gnote-one-t strong{color:#d43f3f;font-weight:800}' +
    '.gnote-one-b{flex:none;padding:6px 11px;border-radius:6px;background:#1757a6;color:#fff;font-size:13px;font-weight:700;line-height:1.3;white-space:nowrap}' +
    '.gnote-one-b.kakao{background:#FEE500;color:#191919}.gnote-one-b.line{background:#fff;color:#1757a6;box-shadow:inset 0 0 0 1px #1757a6}' +
    'button.gnote-one{width:100%;margin:0;border:0;border-radius:0;background:none;font:inherit;text-align:left;cursor:pointer;-webkit-appearance:none;appearance:none;padding-right:12px;-webkit-tap-highlight-color:transparent}' +
    '.gnote-one-m{flex:none;color:#1757a6;font-size:12.5px;font-weight:700;white-space:nowrap}' +
    '.gnote-one-m:after{content:"더보기 ▾"}.gnote.one.open .gnote-one-m:after{content:"접기 ▴"}' +
    '.gnote.one.open .gnote-one-t{white-space:normal}' +
    '.gnote-one-x{display:none;padding:0 12px 12px}.gnote.one.open .gnote-one-x{display:block}' +
    '.gnote-one-i{font-size:13.5px;line-height:1.55;color:#333}' +
    '.gnote-ssf{display:inline-block;margin:0 0 6px;padding:2px 9px;border-radius:999px;background:#eaf7d9;color:#2c6e1a;font-size:12px;font-weight:700}' +
    '.gnote-test{position:absolute;top:6px;right:8px;padding:1px 6px;border-radius:3px;background:#ff8a00;color:#fff;font-size:11px;font-weight:700}' +
    '@media (max-width:767px){.gnote{padding:13px 15px;font-size:13px}.gnote.plain{padding:0}.gnote-title{font-size:15px}.gnote-btn{font-size:13px}.gnote-small{font-size:12px}.gnote.point{padding:11px 12px;font-size:13px}.gnote.point .gnote-title{font-size:15px}.gnote.point .gnote-btn{font-size:13.5px;padding:8px 10px}.gnote.point.one{font-size:13px}.gnote-one{gap:6px;padding:4px 5px 4px 10px}.gnote-one-b{font-size:12.5px;padding:6px 9px}button.gnote-one{padding-right:10px}.gnote-one-t{font-size:12.5px;letter-spacing:-.5px}.gnote.one.open .gnote-one-t{font-size:13px;letter-spacing:0}.gnote-one-m{font-size:12px}.gnote-one-x{padding:0 10px 11px}.gnote-one-i{font-size:13px}}';

  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); }
  function safeUrl(u) { u = String(u || '').trim(); return /^(https?:\/\/|tel:|\/)/i.test(u) ? u : ''; }
  // 버튼 주소의 {goodsNo} · {name} · {model} → 지금 보고 있는 상품 값 (없으면 빈칸)
  function pageInfo() {
    var h = document.querySelector('.item_detail_tit h3') || document.querySelector('.detail_info_top h3');
    var og = document.querySelector('meta[property="og:title"]');
    var name = String(C.name || (h && h.textContent) || (og && og.content) || '').replace(/\s+/g, ' ').replace(/^\s+|\s+$/g, '').slice(0, 90);
    var ms = []; try { ms = modelsOnPage(); } catch (e) { }
    return { goodsNo: goodsOnPage() || '', name: name, model: ms[0] || '' };
  }
  function fillUrl(u) {
    if (!u || u.indexOf('{') < 0) return u;
    var p = pageInfo();
    return u.replace(/\{(goodsNo|name|model)\}/g, function (_, k) { return encodeURIComponent(p[k] || ''); });
  }
  /* 삼세페 기간(2027-01-01 0시 ~ 02-15 KST) · 미리 보기 ?ssfpop=on */
  function ssfNow() { var n = Date.now(); return /[?&]ssfpop=on(&|$)/.test(location.search) || (n >= Date.parse('2027-01-01T00:00:00+09:00') && n < Date.parse('2027-02-16T00:00:00+09:00')); }
  function addCss(doc) {
    doc = doc || document;
    bind(doc);
    if (doc.getElementById('gnoteCss')) return;
    var st = doc.createElement('style'); st.id = 'gnoteCss'; st.textContent = CSS; (doc.head || doc.documentElement).appendChild(st);
  }
  // 문구 하나 → HTML (글자만 · 한 줄씩 · **색 굵게** · !!빨간 굵게!! · ※ 로 시작하는 줄은 작은 회색 · 이미지는 https 주소만)
  function html(n) {
    var t = TONES[n.tone] || TONES.blue;
    var body = String(n.body || '').split(/\r?\n/).map(function (line) {
      var h = esc(line).replace(/\*\*(.+?)\*\*/g, '<strong style="color:' + t.em + '">$1</strong>')
                       .replace(/!!(.+?)!!/g, '<strong style="color:#d43f3f">$1</strong>');
      // ※ 로 시작하거나 ~ 로 시작하는 줄은 작은 회색 (~ 는 떼고 보인다)
      var small = /^\s*[※~]/.test(line);
      if (/^\s*~/.test(line)) h = h.replace(/^\s*~\s?/, '');
      return '<div class="' + (small ? 'gnote-small' : 'gnote-line') + '">' + (h || '&nbsp;') + '</div>';
    }).join('');
    var url = fillUrl(safeUrl(n.url)), ext = /^https?:/i.test(url) && url.indexOf(location.host) < 0;
    var img = /^https:\/\//i.test(String(n.img || '')) ? String(n.img) : '';
    var point = /^\s*★/.test(String(n.title || '')) && n.tone !== 'plain';   // 제목이 ★ 로 시작 = 한 줄 안내(본문 있으면 더보기) · ★★ = 큰 강조 상자
    var big = /^\s*★\s*★/.test(String(n.title || ''));
    var title = String(n.title || '').replace(/^\s*(★\s*)+/, '');
    var imgHtml = img ? '<img class="gnote-img" src="' + esc(img) + '" alt="' + esc(title) + '">' : '';
    if (imgHtml && url && !n.btn) imgHtml = '<a href="' + esc(url) + '"' + (ext ? ' target="_blank" rel="noopener noreferrer"' : '') + '>' + imgHtml + '</a>';
    /* 한 줄 안내 — ★ 제목 (그림 없음 · ★★ 는 아래 큰 상자) : 본문이 있으면 [더보기]로 펼침 · 없으면 줄 전체가 링크 */
    if (point && !big && !img) {
      var tt = esc(title).replace(/!!(.+?)!!/g, '<strong>$1</strong>').replace(/\*\*(.+?)\*\*/g, '<strong>$1</strong>');
      var testTag = n.test ? '<span class="gnote-test" title="상태가 test라 주소에 gnote=on 이 있을 때만 보입니다">test</span>' : '';
      var linkAttr = url ? ' href="' + esc(url) + '"' + (ext ? ' target="_blank" rel="noopener noreferrer"' : '') : '';
      if (String(n.body || '').trim()) {
        return '<div class="gnote point one" data-gnote="' + esc(n.id || '') + '">' + testTag +
          '<button type="button" class="gnote-one" aria-expanded="false"><span class="gnote-one-t">' + tt + '</span><span class="gnote-one-m"></span></button>' +
          '<div class="gnote-one-x"><div class="gnote-one-i"><div class="gnote-body">' + body + '</div>' +
          (n.btn && url ? '<div><a class="gnote-btn ' + esc(n.btnTone || 'blue') + '"' + linkAttr + '>' + esc(n.btn) + '</a></div>' : '') +
          '</div></div></div>';
      }
      var inner = '<span class="gnote-one-t">' + tt + '</span>' + (n.btn && url ? '<span class="gnote-one-b ' + esc(n.btnTone || 'blue') + '">' + esc(n.btn) + '</span>' : '');
      return '<div class="gnote point one" data-gnote="' + esc(n.id || '') + '">' + testTag +
        (url ? '<a class="gnote-one"' + linkAttr + ' title="' + esc(title.replace(/!!|\*\*/g, '')) + '">' + inner + '</a>' : '<div class="gnote-one">' + inner + '</div>') +
        '</div>';
    }
    return '<div class="gnote' + (n.tone === 'plain' ? ' plain' : '') + (point ? ' point' : '') + '" data-gnote="' + esc(n.id || '') + '" style="background:' + t.bg + ';border-color:' + t.line + '">' +
      (n.test ? '<span class="gnote-test" title="상태가 test라 주소에 gnote=on 이 있을 때만 보입니다">test</span>' : '') +
      (point && ssfNow() ? '<span class="gnote-ssf">🍀 삼세페 진행 중 · 2. 15까지</span>' : '') +   // 2026-12-31 삼세페 기간 문의 상자 표시
      (title && n.tone !== 'plain' ? '<strong class="gnote-title">' + esc(title) + '</strong>' : '') +
      imgHtml +
      (String(n.body || '').trim() ? '<div class="gnote-body">' + body + '</div>' : '') +
      (n.btn && url ? '<div><a class="gnote-btn ' + esc(n.btnTone || 'kakao') + '" href="' + esc(url) + '"' + (ext ? ' target="_blank" rel="noopener noreferrer"' : '') + '>' + esc(n.btn) + '</a></div>' : '') +
      '</div>';
  }
  // 문구를 root(기본 document) 안의 정한 위치에 끼운다 — 요소가 없으면 가격 아래 → 상품명 영역 끝
  function place(n, root) {
    root = root || document;
    var t = target(n.pos, root); if (!t) return null;
    var el = t[0], how = t[1];
    var box = (root.ownerDocument || root).createElement('div'); box.innerHTML = html(n); box = box.firstChild;
    if (how === 'before') el.parentNode.insertBefore(box, el);
    else if (how === 'after') el.parentNode.insertBefore(box, el.nextSibling);
    else if (how === 'prepend') el.insertBefore(box, el.firstChild);
    else el.appendChild(box);
    return box;
  }
  // [더보기] · [접기] — 문서에 한 번만 건다
  function bind(doc) {
    if (doc.__gnoteBind) return; doc.__gnoteBind = 1;
    doc.addEventListener('click', function (e) {
      var b = e.target && e.target.closest ? e.target.closest('button.gnote-one') : null; if (!b) return;
      var box = b.parentNode, on = !/(^|\s)open(\s|$)/.test(box.className);
      box.className = box.className.replace(/(^|\s)open(?=\s|$)/g, '') + (on ? ' open' : '');
      b.setAttribute('aria-expanded', on ? 'true' : 'false');
    });
  }
  // 위치의 후보 중 페이지에 있는 첫 요소 → [요소, 넣는 법] (없으면 가격 아래 → 상품명 영역 끝) · CFG.anchors[pos] = [선택자, 넣는 법] 이 먼저
  function target(pos, root) {
    var a = (C.anchors || {})[pos], list = (a ? [a] : []).concat(POS[pos] || [], POS.price_below, LAST);
    for (var i = 0; i < list.length; i++) { var el = root.querySelector(list[i][0]); if (el) return [el, list[i][1]]; }
    return null;
  }
  function modelsOnPage() {
    var out = (C.models || []).slice();
    var h = document.querySelector('.item_detail_tit h3') || document.querySelector('.detail_info_top h3');
    var og = document.querySelector('meta[property="og:title"]');
    var name = (C.name || (h && h.textContent) || (og && og.content) || document.title || '');
    name.split(/[\s\/\[\]()+,]+/).forEach(function (w) { if (w.length >= 8 && /^[A-Z][A-Z][A-Z0-9-]+$/.test(w)) out.push(w); });
    return out;
  }
  function goodsOnPage() {
    if (C.goodsNo) return String(C.goodsNo);
    var m = /[?&]goodsNo=(\d+)/.exec(location.search); return m ? m[1] : null;
  }
  function run() {
    var goods = goodsOnPage(), models = modelsOnPage();
    if (!goods && !models.length) return;
    var test = /[?&]gnote=on(&|$)/.test(location.search);
    fetch(API, { method: 'POST', headers: { apikey: KEY, 'Content-Type': 'application/json' },
      body: JSON.stringify({ p_mall: C.mall || 'pm', p_goods: goods, p_models: models, p_test: test }) })
      .then(function (r) { return r.ok ? r.json() : []; })
      .then(function (list) {
        if (!list || !list.length) return;
        addCss();
        // 같은 위치에 여러 개면 순서(sort)대로 — after/prepend 는 뒤에서부터, before/append 는 앞에서부터 넣어야 순서가 유지된다
        var how = function (n) { var t = target(n.pos, document); return t ? t[1] : ''; };
        list.slice().reverse().forEach(function (n) { if (/^(after|prepend)$/.test(how(n))) place(n); });
        list.forEach(function (n) { if (/^(before|append)$/.test(how(n))) place(n); });
      })
      .catch(function () { /* 데이터센터를 못 읽으면 아무것도 안 한다 */ });
  }
  /* ── 시흥몰 상품 상세: 행운권 선물 단추 (2026-12-21) — 오른쪽 플로팅 메뉴 맨 위 작은 🎁 단추(lucky_gift.js · 누르면 안내 카드) ── */
  function luckyGift() {
    if ((C.mall || '') !== 'sh' || window.__luckyGift) return;
    var s = document.createElement('script'); s.async = true; s.charset = 'utf-8';
    s.src = 'https://db.samsungat.co.kr/sdp/note/lucky_gift.js?v=261221c';
    document.head.appendChild(s);
  }
  window.GoodsNote = { html: html, place: place, addCss: addCss, POS: POS, POS_LABEL: POS_LABEL, TONES: TONES };
  if (C.auto === false) return;
  /* 2026-12-31 삼세페 상세 팝업 — 시흥몰만 (sdp/note/pdp_popup.js 가 기간·하루 안 보기를 판단) */
  if (C.mall === 'sh') { var pp = document.createElement('script'); pp.src = 'https://db.samsungat.co.kr/sdp/note/pdp_popup.js'; pp.async = true; (document.head || document.documentElement).appendChild(pp); }
  luckyGift();
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', run); else run();
})();
