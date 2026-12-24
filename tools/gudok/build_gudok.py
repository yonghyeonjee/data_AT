# -*- coding: utf-8 -*-
"""구독센터 독립 페이지(웹FTP /data/gudok/) 생성기 — 2026-10-30 판

    python -I tools/gudok/build_gudok.py                 # 고도몰 업로드용 → <repo>/dist/gudok_godo/  (+ sitemap_gudok.xml)
    python -I tools/gudok/build_gudok.py --test          # 데이터센터 시험용 → <repo>/gudok/  (https://db.samsungat.co.kr/gudok/…)
    python -I tools/gudok/build_gudok.py --out <폴더> --site https://www.samsungsh.co.kr --dir /data/gudok/

만드는 것
  index.html                 구독센터 홈
  <품목>.html                 품목별 구독 가격 (18개)
  bundle.html                다품목 구독 계산기 (2026-10-30)
  card.html · guide.html     제휴카드 혜택 · 구독 안내
  find.html                  구독 상품 찾기
  m/<모델>.html               모델별 구독 상품 정적 페이지 (2026-11-04 · 검색엔진용 · 계산기는 sub_view.js)
  view.html?model=모델명       예전 주소 — 정적 페이지가 있으면 그리로 넘긴다(location.replace)
  ../sdp/sub/sub_static.js    정적 페이지가 있는 모델 목록 (구독센터 JS 가 링크를 정적 주소로)
  sitemap_gudok.xml          검색엔진 제출용 (구독센터 페이지 + 모델 페이지 전부)

빠르게 뜨도록 (2026-10-30)
  - version.js 한 번 받은 뒤 요금표(sub_index)·카탈로그(sub_catalog)·카드표·정책·화면 파일을 한꺼번에 써서 브라우저가 동시에 받는다 (예전엔 하나씩 차례로)
  - 상품명·사진은 배포본 sub_catalog.js 에서 읽어 RPC(1초 안팎)를 기다리지 않는다 (없으면 예전처럼 RPC)
  - 품목 페이지는 그 품목 요금표를, 상품 페이지는 계산기(sub_tab)를 미리 받아 둔다(preload)
고도몰 템플릿을 거치지 않는 html 이라 <head>·제목·설명을 파일이 직접 갖는다 (관리자 SEO 설정 불필요).
본문 글·FAQ 는 build_sub_pages.py 의 것을 쓰고, 목록·가격·메뉴는 데이터센터 sub_shop.js · sub_find.js · sub_view.js · sub_bundle.js 가 그린다.
"""
import argparse, datetime, json, os, re, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_sub_pages as B  # noqa: E402
import model_pages as MP  # noqa: E402  모델별 정적 페이지 (2026-11-04)
import guide_pages as GP  # noqa: E402  질문형 가이드 글 g/<주제>.html (2026-11-04)

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SHOP = 'https://www.samsungsh.co.kr'
ICON = SHOP + '/data/common/favicon.ico'   # 쇼핑몰 본 사이트와 같은 파비콘 (2026-11-03 · 예전 관리자 주소는 로그인으로 넘어가 깨졌다)
CONSULT = SHOP + '/main/html.php?htmid=service/SamSungSubscription.html'   # 절대 주소 — 시험 서버(db.samsungat.co.kr)에서도 상담 신청은 쇼핑몰로
GOODS_URL = SHOP + '/goods/goods_view.php?goodsNo='
e = B.e

# 품목 페이지 → 요금표 품목 키 (sub_shop.js 의 PAGES 와 같다) — 그 품목 요금표를 미리 받기 위해
PAGE_CATS = {'ref': ['ref'], 'kimchi': ['kimchi'], 'aicombo': ['laundry'], 'washer': ['laundry'], 'dryer': ['laundry'], 'airdresser': ['laundry'],
             'aircon': ['aircon'], 'sysaircon': ['sysaircon'], 'tv': ['tv'], 'water': ['water'], 'airpurifier': ['airpurifier'], 'cleaner': ['cleaner'],
             'dishwasher': ['cooking'], 'induction': ['cooking'], 'monitor': ['monitor'], 'galaxy': ['tab', 'book'], 'audio': ['audio'], 'dehumid': ['dehumid']}
HOME_CATS = ['laundry', 'cooking']   # 홈은 세부유형으로 나뉘는 품목 요금표만 (sub_shop.js 와 같다)


class Site:
    def __init__(self, site, dir_, out):
        self.site, self.dir, self.out = site.rstrip('/'), dir_, out
        self.url = self.site + dir_
        self.links = dict(homeUrl=dir_ + 'index.html', catUrl=dir_, cardUrl=dir_ + 'card.html', guideUrl=dir_ + 'guide.html', eventUrl=dir_ + 'event.html',
                          findUrl=dir_ + 'find.html', viewUrl=dir_ + 'view.html?model=', viewStatic=dir_ + 'm/', guideDir=dir_ + 'g/', bundleUrl=dir_ + 'bundle.html', rentalUrl=dir_ + 'rental.html', consultUrl=CONSULT)

    def remap(self, s):
        """build_sub_pages 본문의 고도몰 주소(htmid=subscribe/…)를 이 사이트 주소로"""
        s = s.replace(B.SITE + '/main/html.php?htmid=', '/main/html.php?htmid=')
        s = s.replace('/main/html.php?htmid=subscribe/sub_home.html', self.dir + 'index.html')
        s = re.sub(r'/main/html\.php\?htmid=subscribe/sub_c_(\w+)\.html', self.dir + r'\1.html', s)
        s = re.sub(r'/main/html\.php\?htmid=subscribe/sub_(card|guide|find|event)\.html', self.dir + r'\1.html', s)
        s = s.replace('/main/html.php?htmid=service/SamSungSubscription.html', CONSULT)
        assert 'htmid=subscribe' not in s, s[s.find('htmid=subscribe') - 80:][:200]
        return s

    def js_links(self):
        return ',\n        '.join("%s: '%s'" % kv for kv in self.links.items())

    def head(self, title, desc, keywords, canonical, extra_css='', og_image='', extra_head=''):
        return '''<!DOCTYPE html>
<html lang="ko">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<link rel="icon" href="%(icon)s">
<title>%(title)s</title>
<meta name="description" content="%(desc)s">
<meta name="keywords" content="%(kw)s">
%(canon)s<meta property="og:type" content="website">
<meta property="og:site_name" content="삼성스토어 구독센터 시흥">
<meta property="og:title" content="%(title)s">
<meta property="og:description" content="%(desc)s">
<meta property="og:url" content="%(url)s">
%(ogimg)s%(xhead)s<link rel="preconnect" href="%(dc_origin)s" crossorigin>
<link rel="dns-prefetch" href="%(dc_origin)s">
<link rel="preconnect" href="https://cdn.jsdelivr.net" crossorigin>
<link rel="preconnect" href="https://images.samsung.com">
<link rel="stylesheet" href="https://cdn.jsdelivr.net/gh/orioncactus/pretendard@v1.3.9/dist/web/static/pretendard-dynamic-subset.min.css">
<style>
  body { margin:0; background:#fff; color:#111; font-family:'Pretendard','Noto Sans KR',sans-serif; -webkit-text-size-adjust:100%%; }
  .gd-top { border-bottom:1px solid #eee; background:#fff; }
  .gd-top .in { max-width:1080px; margin:0 auto; padding:12px 16px; display:flex; align-items:center; justify-content:space-between; gap:12px; font-size:14px; }
  .gd-top a { color:#111; text-decoration:none; }
  .gd-top .home { font-weight:800; }
  .gd-top .tel { color:#1d6fe8; font-weight:700; white-space:nowrap; }
  b, strong { font-weight:700; }
  .gd-main { max-width:1080px; margin:0 auto; padding:24px 16px 64px; }
  .gd-foot { border-top:1px solid #eee; background:#fafafa; color:#777; font-size:13px; line-height:1.7; }
  .gd-foot .in { max-width:1080px; margin:0 auto; padding:20px 16px 32px; }
  .gd-foot a { color:#555; }
%(css)s</style>
</head>
<body>
<div class="gd-top"><div class="in">
    <a class="home" href="%(shop)s/">삼성스토어 시흥점<i class="gd-own-bar"> | </i><span class="gd-own">(주)삼성앤텍</span></a>
    <a class="tel" href="tel:%(tel)s">구독 상담 %(tel)s</a>
</div></div>
<main class="gd-main">
''' % dict(icon=ICON, title=e(title), desc=e(desc), kw=e(keywords), url=e(canonical), tel=B.TEL, css=extra_css, shop=SHOP,
           canon=('<link rel="canonical" href="%s">\n' % e(canonical)) if canonical else '',
           ogimg=('<meta property="og:image" content="%s">\n' % e(og_image)) if og_image else '', xhead=extra_head,
           dc_origin=re.sub(r'^(https?://[^/]+).*$', r'\1', B.DC))

    @staticmethod
    def finish(html_, home=False):
        """깜빡임 줄이기 (2026-11-07)
           1) 본문 끝에 있던 데이터센터 CSS(sdp/sub/*.css)를 <head> 로 옮긴다 — 끝에 두면 스타일 없이 한 번 그렸다가 다시 그린다
           2) 인증점 띠(#ssTrustBar) 자리를 원본 HTML 에 둔다 — JS 가 나중에 끼우면 화면 전체가 한 칸 밀린다 (sub_shop.js 가 빈 띠를 채운다)
           3) JS 가 채우는 칸(메뉴·검색, 홈은 품목·인기 제품 등)의 높이를 비어 있을 때 미리 잡아 둔다"""
        i = html_.index('</head>')
        links = re.findall(r'<link rel="stylesheet" href="https://db\.samsungat\.co\.kr/sdp/sub/[a-z_]+\.css">\n', html_[i:])
        for l in links:
            html_ = html_[:i] + html_[i:].replace(l, '', 1)
        keep = ('[data-ss="nav"]:empty { min-height:109px; } [data-ss="search"]:empty { min-height:56px; } .ss-trustbar:empty { min-height:38px; }\n'
                '@media (max-width:760px) { [data-ss="nav"]:empty { min-height:129px; } [data-ss="search"]:empty { min-height:52px; } .ss-trustbar:empty { min-height:37px; } }\n')
        if home:
            keep += ('[data-ss="bands"]:empty { min-height:1071px; } [data-ss="cats"]:empty { min-height:445px; } [data-ss="pick"]:empty { min-height:500px; } [data-ss="popular"]:empty { min-height:1465px; }\n'
                     '@media (max-width:760px) { [data-ss="bands"]:empty { min-height:1910px; } [data-ss="cats"]:empty { min-height:985px; } [data-ss="pick"]:empty { min-height:455px; } [data-ss="popular"]:empty { min-height:2576px; } }\n')
        html_ = html_.replace('</head>', ''.join(links) + '<style>\n' + keep + '</style>\n</head>', 1)
        if 'id="ssTrustBar"' not in html_ and '<main class="gd-main">' in html_:
            html_ = html_.replace('<main class="gd-main">', '<div id="ssTrustBar" class="ss-trustbar"></div>\n<main class="gd-main">', 1)
        return html_

    def foot(self):
        return '''</main>
<footer class="gd-foot"><div class="in">
    삼성스토어 시흥점 · (주)삼성앤텍 · 삼성 구독센터 · 구독 상담 <a href="tel:%(tel)s">%(tel)s</a><br>
    <a href="%(shop)s/">쇼핑몰 홈</a> · <a href="%(home)s">구독센터</a> · <a href="%(bundle)s">다품목 계산기</a> · <a href="%(consult)s">구독 상담 신청</a> · <a href="%(sitemap)s">전체 페이지</a><br>
    표시된 월 구독료는 약정·케어·카드 조건에 따라 달라지며, 실제 납부액은 상담 때 안내해 드립니다.
</div></footer>
''' % dict(tel=B.TEL, home=self.dir + 'index.html', bundle=self.dir + 'bundle.html', consult=CONSULT, shop=SHOP, sitemap=self.dir + 'sitemap.html')

    def loader(self, name, cfg_var, ready_var, page, key='', cats=None, preload=None, before_ui='', cfg_extra=''):
        """데이터센터 파일을 HTML 에 정적 태그로 적는다 → 브라우저가 HTML 을 받자마자 전부 동시에 내려받는다 (2026-11-02 · 전엔 version.js → 데이터 → 화면 3단계 순차)
           - 데이터 파일(version·index·catalog·cards·policy·plans) 은 <script src> 로 바로 실행 (순서대로 실행되므로 안전)
           - 화면 파일(sub_<name>.js · 메뉴용 sub_shop.js · 계산기 sub_tab.js) 은 <link rel=preload> 로 먼저 받아 두고, 데이터센터를 읽었는지 판단한 뒤 같은 주소로 실행
           - 캐시: 데이터센터(GitHub Pages) 는 max-age=600 이라 ?v= 없이도 10분 안에 새 판이 된다 → 데이터센터일 땐 c.noVer=true 로 화면 JS 도 ?v= 를 안 붙인다
             (preload 주소와 실행 주소가 같아야 다시 받지 않는다). 예비 사본(/data/js/sub/)은 전처럼 ?v=판 번호
           name: 화면 파일 이름(shop·find·view·bundle) / cats: 같이 받아 둘 요금표 품목 / preload: 미리 받아 둘 파일
           before_ui: sub_index.js 바로 뒤에 끼울 JS (상품 페이지가 모델의 품목 요금표를 preload 하는 데 쓴다)"""
        extra = {
            'shop': """page: '%s', key: '%s',
        catalogApi: { url: '%s', key: '%s', timeout: 3000 },
        site: '%s',""" % (page, key, B.API, B.API_KEY, self.site),
            'find': """goodsApi: { url: '%s', key: '%s', timeout: 4000 },
        catalogApi: { url: '%s', key: '%s', timeout: 4000 },
        goodsVer: '',
        goodsUrl: '%s',
        pageSize: 24,""" % (B.API.replace('fn_sub_catalog', 'fn_sub_goods_map'), B.API_KEY, B.API, B.API_KEY, GOODS_URL),
            'view': """goodsApi: { url: '%s', key: '%s' },
        catalogApi: { url: '%s', key: '%s' },
        goodsUrl: '%s',
        site: '%s',
        extraPoints: [],""" % (B.API.replace('fn_sub_catalog', 'fn_sub_goods_map'), B.API_KEY, B.API, B.API_KEY, GOODS_URL, self.site),
            'bundle': """catalogApi: { url: '%s', key: '%s', timeout: 3000 },
        site: '%s',""" % (B.API, B.API_KEY, self.site),
        }[name] + cfg_extra
        c = cfg_var
        dc = B.DC
        data = ['sub_index.js', 'sub_static.js', 'sub_catalog.js', 'sub_cards.js', 'sub_policy.js'] + ['sub_plans_%s.js' % k for k in (cats or [])]
        css = ['sub_shop.css'] + (['sub_%s.css' % name] if name != 'shop' else []) + (['sub_tab.css'] if name == 'view' else [])
        pre = ['sub_%s.js' % name] + (['sub_shop.js'] if name != 'shop' else []) + [f for f in (preload or []) if f not in ('sub_%s.js' % name, 'sub_shop.js')]
        tag_css = ''.join('<link rel="stylesheet" href="%s%s">\n' % (dc, f) for f in css)
        tag_data = '<script src="%sversion.js"></script>\n<script src="%ssub_index.js" charset="utf-8"></script>\n' % (dc, dc) + before_ui + \
            ''.join('<script src="%s%s" charset="utf-8"></script>\n' % (dc, f) for f in data[1:])
        tag_pre = ''.join('<link rel="preload" as="script" href="%s%s">\n' % (dc, f) for f in pre)
        return '''<script>
    var %(c)s = { ver: '%(ver)s',
        dcBase: '%(dc)s',
        dataBase: '/data/js/sub/',
        %(extra)s
        %(links)s,
        tel: '%(tel)s',
        defaultCard: '삼성카드'
    };
    /* 데이터센터를 먼저 쓴다 (아래 정적 태그가 그 주소다) — 못 읽으면 뒤에서 예비 사본(/data/js/sub/)으로 돌아간다 */
    (function (c) { c.localBase = c.dataBase; c.localVer = c.ver; if (c.dcBase) { c.dataBase = c.dcBase; c.noVer = true; } })(%(c)s);
</script>
%(tag_css)s%(tag_data)s%(tag_pre)s<script>
    /* 화면 파일 불러오기 (2026-11-26: document.write 대신 스크립트 태그를 붙인다 — 브라우저가 화면 그리기를 막지 않게)
       데이터센터를 못 읽었으면(요금표 없음) 예비 사본으로 · 화면 파일을 못 받아도 예비 사본으로 */
    (function (c) {
        var d = document, at = d.body || d.documentElement;
        var css = function (b, v) { %(css_json)s.forEach(function (f) { var l = d.createElement('link'); l.rel = 'stylesheet'; l.href = b + f + (v ? '?v=' + v : ''); d.head.appendChild(l); }); };
        var js = function (src, err) { var s = d.createElement('script'); s.src = src; s.charset = 'utf-8'; s.async = false; if (err) s.onerror = err; at.appendChild(s); };
        var local = function () {
            c.dataBase = c.localBase; c.ver = c.localVer; c.noVer = false;
            var v = encodeURIComponent(c.ver); css(c.dataBase, v); js(c.dataBase + 'sub_%(n)s.js?v=' + v);
        };
        if (window.SUB_INDEX) { if (window.SUB_VER) c.ver = window.SUB_VER; }
        else if (c.dcBase) {
            c.dcFailed = true; c.noVer = false; c.dataBase = c.localBase; c.ver = c.localVer;
            var v = encodeURIComponent(c.ver); css(c.dataBase, v);
            %(data_json)s.forEach(function (f) { js(c.dataBase + f + '?v=' + v); });
        }
        js(c.dataBase + 'sub_%(n)s.js' + (c.noVer ? '' : '?v=' + encodeURIComponent(c.ver)), c.localBase && !c.dcFailed ? function () { if (!window.%(r)s) local(); } : null);
    })(%(c)s);
</script>
''' % dict(c=c, r=ready_var, n=name, ver=B.VER, dc=dc, extra=extra, links=self.js_links(), tel=B.TEL,
           tag_css=tag_css, tag_data=tag_data, tag_pre=tag_pre, css_json=json.dumps(css), data_json=json.dumps(data))

    # ---------- 페이지 ----------
    def shop_page(self, fname, title, desc, kw, body, kind, key):
        cats = PAGE_CATS.get(key, []) if kind == 'cat' else HOME_CATS if kind == 'home' else []
        band = self.bundle_band() if kind in ('home', 'cat') else ''
        body = self.inject_home(body, self.persona_section(), band) if kind == 'home' else body + band
        # 2026-11-04 (2·3순위): 원본 HTML 에 모델 목록·가격 제목·구조화 데이터 — JS 가 못 도는 검색 로봇(네이버 Yeti)도 읽게
        lds, M = [], getattr(self, 'M', None)
        crumbs = [{'@type': 'ListItem', 'position': 1, 'name': '구독센터', 'item': self.site + self.dir + 'index.html'}]
        if kind == 'cat' and M:
            models = MP.cat_models(M, key, cats)
            if models:
                name = re.sub(r'^삼성 | 구독 가격.*$', '', re.search(r'<h1>([^<]*)</h1>', body).group(1))
                low = min(M.idx['m'][m][1] for m in models)
                title = '삼성 %s 구독 가격 월 %s원~ | %s개 모델 비교 · 삼성 온라인 구독센터 시흥' % (name, MP.fmt(low), MP.fmt(len(models)))
                desc = '삼성 %s 구독 %s개 모델의 월 구독료를 한 번에 비교하세요. 월 %s원부터, 제휴카드 할인·선납 할인·방문케어 주기별 요금까지. 삼성 온라인 구독센터 시흥(삼성스토어 시흥) 구독 상담.' % (name, MP.fmt(len(models)), MP.fmt(low))
                body = body.replace('<div data-ss="list"></div>', '<div data-ss="list">%s</div>' % MP.cat_list_html(M, models, self.static_href), 1)
                crumbs.append({'@type': 'ListItem', 'position': 2, 'name': name + ' 구독', 'item': self.site + self.dir + fname})
                lds.append({'@context': 'https://schema.org', '@type': 'ItemList', 'name': '삼성 %s 구독 가격' % name, 'numberOfItems': min(len(models), 100),
                            'itemListElement': [{'@type': 'ListItem', 'position': n + 1, 'url': self.site + self.static_href(m), 'name': M.product_name(M.info(m)) + ' ' + m}
                                                for n, m in enumerate(models[:100])]})
        if kind == 'cat':
            lds.append({'@context': 'https://schema.org', '@type': 'BreadcrumbList', 'itemListElement': crumbs})
        if kind == 'home':
            lds.append(MP.store_ld(self.site, self.dir + 'index.html'))
            lds.append({'@context': 'https://schema.org', '@type': 'WebSite', 'name': '삼성스토어 구독센터 시흥', 'alternateName': ['삼성 온라인 구독센터 시흥', '삼성 온라인 구독 센터 시흥', '삼성스토어 구독센터', '삼성 구독센터 시흥', '삼성스토어 시흥 구독센터', '시흥 삼성 구독센터', '삼성 구독센터'], 'url': self.site + self.dir + 'index.html', 'inLanguage': 'ko-KR', 'publisher': {'@type': 'Organization', 'name': '(주)삼성앤텍'}})
        if kind == 'guide' and getattr(self, 'articles', None):   # 구독 안내 페이지에 가이드 글 목록
            mk = '    <section class="ss-sec">\n        <h2>자주 묻는 질문</h2>'
            if mk in body: body = body.replace(mk, GP.Guides.index_html(self.articles, self.links) + mk, 1)
        faq = MP.faq_items(body)
        if faq:
            lds.append({'@context': 'https://schema.org', '@type': 'FAQPage', 'mainEntity': faq})
        return (self.head(title, desc, kw, self.url + fname, og_image=MP.OG_IMG, extra_head=MP.ld_tag(lds) if lds else '') +
                '<div id="subShopRoot">\n    <div data-ss="nav"></div>\n' + self.remap(body) +
                '    <section class="ss-sec"><div data-ss="cta"></div></section>\n</div>\n' +
                self.foot() + self.loader('shop', 'SUB_SHOP_CONFIG', 'SUB_SHOP_READY', kind, key, cats=cats) + '</body>\n</html>\n')

    def bundle_band(self):
        return '''
    <section class="ss-sec"><div class="ss-bundle-band">
        <div><h2>여러 대를 한 번에 — 다품목 구독 계산기</h2>
        <p>냉장고 + 세탁기 + TV처럼 묶어서 약정·케어·선납·제휴카드까지 넣은 <b>월 납부 합계</b>를 바로 계산해 보세요. 모델 카드의 [+ 담기]로 담깁니다.</p></div>
        <a class="ss-btn" href="%(bundle)s" data-cta="bundle">묶음 월 구독료 계산하기</a>
    </div></section>
''' % dict(bundle=self.dir + 'bundle.html')

    @staticmethod
    def persona_section():
        return '''
    <section class="ss-sec">
        <h2>생활 유형별 추천 묶음</h2>
        <p class="ss-sub">신혼집·새 아파트 입주·이사처럼 한 번에 여러 대가 필요할 때, 대표 모델로 묶음 월 구독료를 먼저 보고 모델은 자유롭게 바꾸세요.</p>
        <div data-ss="persona"></div>
    </section>
'''

    @staticmethod
    def inject_home(body, persona, band):
        # 홈: "품목별 대표 구독 모델" 앞에 다품목 띠, 그 뒤에 생활 유형별 추천
        marker = '    <section class="ss-sec">\n        <h2>품목별 대표 구독 모델</h2>'
        if 'id="bundle"' in body: return body   # 2026-11-11 새 홈은 다품목 띠·추천 묶음을 본문에 직접 넣는다
        assert marker in body, '홈 본문 구조가 바뀌었습니다'
        i = body.index(marker)
        j = body.index('    </section>', i) + len('    </section>\n')
        return body[:i] + band + body[i:j] + persona + body[j:]

    def find_page(self):
        css = '''  .sf-hero { text-align:center; margin:20px 0 28px; }
  .sf-hero .eyebrow { color:#1d6fe8; font-size:14px; font-weight:700; margin:0 0 8px; }
  .sf-hero h1 { font-size:28px; font-weight:800; line-height:1.4; margin:0 0 10px; }
  .sf-hero .desc { font-size:15px; color:#666; line-height:1.7; margin:0; }
  @media (max-width:640px) { .sf-hero h1 { font-size:22px; } .sf-hero .desc { font-size:13.5px; } }
'''
        return (self.head('삼성 가전 구독 상품 찾기 · 월 구독료 한눈에 | 삼성스토어 시흥',
                          '냉장고·김치냉장고·에어컨·TV·세탁기·정수기·청소기 등 삼성 AI 구독 가능 모델과 월 구독료를 한 번에 검색하세요. 삼성스토어 시흥 구독 전문 상담.',
                          '삼성 가전 구독, 삼성 구독료, AI 구독클럽, 냉장고 구독, 에어컨 구독, TV 구독, 세탁기 구독, 정수기 구독, 삼성스토어 시흥',
                          self.url + 'find.html', css) + '''<div class="sf-hero">
    <p class="eyebrow">삼성 구독센터 · 삼성스토어 시흥</p>
    <h1>구독 상품 찾기</h1>
    <p class="desc">모델명이나 제품 종류로 검색하고, 월 구독료를 바로 비교하세요.<br>색상만 다른 모델은 하나로 묶어 보여 드리고, 마음에 드는 모델은 [+ 담기]로 묶음 계산기에 담을 수 있습니다.</p>
</div>
<div id="subFindRoot"><p class="sf-count">구독 상품을 불러오는 중…</p></div>
''' + self.foot() + self.loader('find', 'SUB_FIND_CONFIG', 'SUB_FIND_READY', 'find') + '</body>\n</html>\n')

    def view_page(self):
        # 모델마다 주소가 달라(view.html?model=…) canonical·제목은 sub_view.js 가 모델에 맞춰 바꾼다. 계산기(sub_tab)와 그 품목 요금표·특장점 요약은 미리 받아 둔다
        pre_js = '''<script>
    /* 상품 페이지: 주소의 모델로 품목을 알아내 그 요금표를 미리 받아 둔다 (sub_view.js 가 같은 주소로 부른다 · 계산기 sub_tab.js 는 아래 preload) */
    (function (c) {
        try {
            var m = decodeURIComponent((location.search.match(/[?&]model=([^&]*)/) || [])[1] || '').replace(/\\s+/g, '').toUpperCase();
            var en = window.SUB_INDEX && window.SUB_INDEX.m && window.SUB_INDEX.m[m];
            if (!en) return;
            document.write('<link rel="preload" as="script" href="' + c.dataBase + 'sub_plans_' + en[0] + '.js' + (c.noVer ? '' : '?v=' + encodeURIComponent(c.ver)) + '">');
        } catch (e) {}
    })(SUB_VIEW_CONFIG);
</script>
'''
        # 2026-11-04: 원본에 canonical 을 두지 않는다(모델마다 같은 view.html 을 가리키던 것) · 정적 페이지(m/<모델>.html)가 있으면 그리로 넘긴다
        go = '''<script src="%(dc)ssub_static.js" charset="utf-8"></script>
<script>
    (function () {
        var m = (location.search.match(/[?&]model=([^&]*)/) || [])[1]; if (!m) return;
        try { m = decodeURIComponent(m.replace(/\\+/g, ' ')); } catch (e) {}
        m = m.replace(/\\s+/g, '').toUpperCase();
        var S = window.SUB_STATIC; if (!S || (' ' + S.m + ' ').indexOf(' ' + m + ' ') < 0) return;
        var q = location.search.replace(/([?&])model=[^&]*&?/, '$1').replace(/[?&]$/, '');
        location.replace('%(dir)sm/' + m.replace(/\\//g, '_') + '.html' + q + location.hash);
    })();
</script>
''' % dict(dc=B.DC, dir=self.dir)
        return (self.head('삼성 가전 구독 상품 | 삼성스토어 시흥',
                          '삼성 AI 구독 모델의 약정·케어·제휴카드별 월 구독료를 확인하고 구독 상담을 신청하세요. 삼성스토어 시흥.',
                          '삼성 가전 구독, 삼성 구독료, AI 구독클럽, 삼성스토어 시흥', self.url + 'view.html', extra_head=go).replace(
                              '<link rel="canonical" href="%s">\n' % e(self.url + 'view.html'), '') +
                '<div id="subViewRoot"><p class="sv-loading">구독 상품을 불러오는 중…</p></div>\n' +
                self.foot() + self.loader('view', 'SUB_VIEW_CONFIG', 'SUB_VIEW_READY', 'view', before_ui=pre_js, preload=['sub_tab.js']) + '</body>\n</html>\n')

    def static_href(self, m):
        return self.dir + 'm/' + m.replace('/', '_') + '.html'   # 사운드바 HW-Q990H/KR 처럼 / 가 든 모델명은 _ 로 (JS 도 같다)

    def model_page(self, M, m):
        i = M.info(m)
        title, full, desc, kw = MP.page_meta(M, i)
        canon = self.site + self.static_href(m)
        ld = MP.json_ld(M, i, title, canon, self.site, self.links)
        body = MP.body_html(M, i, title, self.links, self.static_href)
        return (self.head(full, desc, kw, canon, og_image=i['img'], extra_head=ld) +
                '<div id="subViewRoot" data-model="%s">%s</div>\n' % (e(m), body) +
                self.foot() + self.loader('view', 'SUB_VIEW_CONFIG', 'SUB_VIEW_READY', 'view', preload=['sub_tab.js', 'sub_plans_%s.js' % i['cat']],
                                          cfg_extra="\n        model: '%s'," % m) + '</body>\n</html>\n')

    def bundle_page(self):
        css = '''  .sb-hero { margin:16px 0 24px; }
  .sb-hero .eyebrow { color:#1d6fe8; font-size:14px; font-weight:700; margin:0 0 8px; }
  .sb-hero h1 { font-size:30px; font-weight:800; line-height:1.35; margin:0 0 10px; letter-spacing:-.02em; }
  .sb-hero .desc { font-size:15px; color:#666; line-height:1.7; margin:0; }
  .sb-steps { display:flex; flex-wrap:wrap; gap:8px; list-style:none; margin:14px 0 0; padding:0; font-size:13px; }
  .sb-steps li { padding:6px 12px; border-radius:16px; background:#f5f7fa; }
  .sb-steps li b { color:#1d6fe8; margin-right:4px; }
  .sb-faq { max-width:760px; margin:48px auto 0; }
  .sb-faq h2 { font-size:20px; margin:0 0 8px; }
  @media (max-width:640px) { .sb-hero h1 { font-size:23px; } .sb-hero .desc { font-size:13.5px; } }
'''
        faq = B.faq_html([
            ('여러 대를 같이 구독하면 더 싸지나요?', '네. 신규 고객이 2품목 이상 동시 구독하면 대마다 약정 기간에 따라 월 구독료가 추가 할인됩니다 (2026년 11월 기준 3년 2% · 4~5년 3% · 6년 5%, 로봇청소기 5년 5%). 이 계산기는 그 할인과 자동납부 할인·선납 할인·제휴카드 청구할인, 스마트 패키지 품목 수별 포인트까지 넣은 월 납부 합계를 보여 줍니다. 정수기는 본사 표가 따로 있어 상담 때 안내하며, 할인율은 시기마다 달라질 수 있습니다.'),
            ('제휴카드 할인은 대마다 받을 수 있나요?', '카드사 기준에 따라 다릅니다. 이 계산기는 구독 건마다 할인이 적용되는 것으로 계산하며, 실적 구간·건수·기간 조건은 상담 때 카드사 기준으로 확인해 드립니다.'),
            ('담은 묶음은 어디에 저장되나요?', '이 브라우저에만 저장됩니다. [묶음 링크 복사]로 주소를 만들어 가족에게 보내거나 매장에 가져오시면 같은 조건으로 바로 열립니다.'),
            ('모델은 어떻게 바꾸나요?', '왼쪽 목록에서 다른 모델을 [+ 담기] 하고 기존 모델은 × 로 빼면 됩니다. 색상만 다른 모델은 하나로 묶어 보여 드리며, 상품 페이지에서 다른 색상을 고를 수 있습니다.'),
        ])
        return (self.head('삼성 가전 다품목 구독 계산기 · 여러 대 묶음 월 구독료 | 삼성스토어 시흥',
                          '냉장고·세탁기·TV·에어컨을 묶어 구독할 때 월 납부 합계를 바로 계산하세요. 약정·케어·선납·제휴카드 할인까지 넣은 다품목 구독 견적. 삼성스토어 시흥 구독센터.',
                          '삼성 다품목 구독, 가전 묶음 구독, 삼성 구독 계산기, 신혼 가전 구독, 입주 가전 구독, 삼성 AI 구독클럽, 삼성스토어 시흥',
                          self.url + 'bundle.html', css) + '''<div class="sb-hero">
    <p class="eyebrow">삼성 구독센터 · 삼성스토어 시흥</p>
    <h1>다품목 구독 계산기</h1>
    <p class="desc">냉장고 + 세탁기 + TV처럼 여러 대를 묶어 구독할 때의 <b>월 납부 합계</b>를 계산합니다.
        대마다 약정·케어·선납을 고르고 제휴카드를 넣으면 한 대씩 본 금액과 똑같은 기준으로 합계가 나옵니다.</p>
    <ul class="sb-steps"><li><b>1</b>상품 담기</li><li><b>2</b>약정 · 케어 · 선납 고르기</li><li><b>3</b>제휴카드 넣기</li><li><b>4</b>묶음 월 납부액 확인 · 상담</li></ul>
</div>
<div id="subBundleRoot"><p class="sb-empty">계산기를 불러오는 중…</p></div>
<section class="sb-faq"><h2>다품목 구독, 자주 묻는 질문</h2>
''' + faq + '''
</section>
''' + self.foot() + self.loader('bundle', 'SUB_BUNDLE_CONFIG', 'SUB_BUNDLE_READY', 'bundle', preload=['sub_tab.js']) + '</body>\n</html>\n')

    def rental_page(self):
        """B2B 렌탈 (2026-12-04) — 사업자몰(samsungat.com) 렌탈 카테고리의 상품명·상세 링크·이미지를 그대로 쓴다 (tools/gudok/rental_b2b.json)"""
        D = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'rental_b2b.json'), encoding='utf-8'))
        items = D['items']
        css = '''  .rt-hero { margin:16px 0 20px; }
  .rt-hero .eyebrow { color:#1d6fe8; font-size:14px; font-weight:700; margin:0 0 8px; }
  .rt-hero h1 { font-size:30px; font-weight:800; line-height:1.35; margin:0 0 10px; letter-spacing:-.02em; }
  .rt-hero .desc { font-size:15px; color:#666; line-height:1.7; margin:0; }
  .rt-jump { display:flex; flex-wrap:wrap; gap:8px; list-style:none; margin:16px 0 0; padding:0; font-size:14px; }
  .rt-jump a { display:block; padding:7px 13px; border:1px solid #e3e6ea; border-radius:18px; color:#111; text-decoration:none; background:#fff; }
  .rt-jump a:hover { border-color:#1d6fe8; color:#1d6fe8; }
  .rt-jump small { color:#888; margin-left:4px; }
  .rt-sec { margin:36px 0 0; scroll-margin-top:16px; }
  .rt-sec h2 { font-size:21px; margin:0 0 14px; }
  .rt-sec h2 small { font-size:14px; font-weight:500; color:#888; margin-left:6px; }
  .rt-grid { display:grid; grid-template-columns:repeat(4,1fr); gap:16px; list-style:none; margin:0; padding:0; }
  .rt-card { display:flex; flex-direction:column; border:1px solid #eceef1; border-radius:14px; overflow:hidden; background:#fff; }
  .rt-card:hover { border-color:#1d6fe8; box-shadow:0 6px 18px rgba(0,0,0,.06); }
  .rt-card .ph { display:block; aspect-ratio:1/1; background:#f6f7f9; }
  .rt-card .ph img { width:100%%; height:100%%; object-fit:contain; display:block; }
  .rt-card .tx { display:flex; flex-direction:column; gap:6px; flex:1; padding:12px 14px 14px; }
  .rt-card .nm { font-size:14.5px; font-weight:700; line-height:1.45; color:#111; text-decoration:none; }
  .rt-card .nm:hover { color:#1d6fe8; }
  .rt-card .cd { font-size:13px; line-height:1.5; color:#555; margin:0; }
  .rt-card .go { margin-top:auto; padding-top:8px; font-size:13px; font-weight:700; color:#1d6fe8; text-decoration:none; }
  .rt-cta { margin:44px 0 0; padding:22px 24px; border-radius:16px; background:#f5f7fa; display:flex; flex-wrap:wrap; align-items:center; justify-content:space-between; gap:14px; }
  .rt-cta h2 { font-size:19px; margin:0 0 4px; }
  .rt-cta p { margin:0; font-size:14px; color:#666; }
  .rt-cta .btns { display:flex; flex-wrap:wrap; gap:8px; }
  .rt-cta a { padding:11px 18px; border-radius:10px; font-size:14px; font-weight:700; text-decoration:none; background:#1d6fe8; color:#fff; }
  .rt-cta a.sub { background:#fff; color:#111; border:1px solid #dfe3e8; }
  .rt-note { margin:18px 0 0; font-size:13px; color:#888; line-height:1.7; }
  @media (max-width:900px) { .rt-grid { grid-template-columns:repeat(3,1fr); } }
  @media (max-width:640px) { .rt-hero h1 { font-size:23px; } .rt-hero .desc { font-size:13.5px; } .rt-grid { grid-template-columns:repeat(2,1fr); gap:10px; } .rt-card .tx { padding:10px 11px 12px; } .rt-card .nm { font-size:13.5px; } .rt-card .cd { font-size:12px; } .rt-sec h2 { font-size:18px; } }
'''
        view = 'https://samsungat.com/goods/goods_view.php?goodsNo='
        utm = '&utm_source=gudok&utm_medium=rental&utm_campaign=b2b_rental'   # 사업자몰로 나가는 링크 꼬리표 (구조화 데이터 주소에는 안 붙인다)
        groups = []
        for it in items:
            if it['group'] not in groups: groups.append(it['group'])

        def split(name):   # 상품명 그대로 — 끝의 (월…/3년약정/…) · […] 조건만 줄을 나눠 보여 준다
            m = re.match(r'^(.*?)\s*[\(\[]\s*(월[^\)\]]*)[\)\]]\s*$', name)
            return (m.group(1), m.group(2).replace('/', ' · ')) if m else (name, '')

        def card(it):
            nm, cond = split(it['name'])
            href = view + it['no'] + utm + '&utm_content=' + it['no']
            return ('<li class="rt-card"><a class="ph" href="%(h)s" target="_blank" rel="noopener" data-cta="rental_img"><img src="%(img)s" alt="%(alt)s" loading="lazy" width="280" height="280"></a>'
                    '<div class="tx"><a class="nm" href="%(h)s" target="_blank" rel="noopener" data-cta="rental_name">%(nm)s</a>%(cd)s'
                    '<a class="go" href="%(h)s" target="_blank" rel="noopener" data-cta="rental_view">상세 보기 →</a></div></li>') % dict(
                        h=e(href), img=e(it['img']), alt=e(it['name']), nm=e(nm), cd=('<p class="cd">%s</p>' % e(cond)) if cond else '')

        secs = []
        for n, g in enumerate(groups):
            its = [it for it in items if it['group'] == g]
            secs.append('<section class="rt-sec" id="rt%d"><h2>%s<small>%d개</small></h2>\n<ul class="rt-grid">\n%s\n</ul></section>' % (n + 1, e(g), len(its), '\n'.join(card(it) for it in its)))
        jump = ''.join('<li><a href="#rt%d">%s<small>%d</small></a></li>' % (n + 1, e(g), sum(1 for it in items if it['group'] == g)) for n, g in enumerate(groups))
        b2b_consult = SHOP + '/main/html.php?htmid=service/b2b_form.html&utm_source=gudok&utm_medium=rental&utm_campaign=b2b_rental&utm_content=consult_btn'   # 사업자 문의 양식 (2026-12-08 · 구독 상담 양식이 아니라 B2B 양식으로)
        title = '삼성 B2B 렌탈 · 복합기·프린터·공기청정기 사업자 렌탈 | 삼성 온라인 구독센터 시흥'
        desc = '사무실·매장용 삼성 복합기·레이저 프린터·공기청정기 렌탈 상품 %d개. 월 렌탈료와 약정 조건을 확인하고 사업자 렌탈 상담을 신청하세요. 삼성스토어 시흥 구독 상담 %s.' % (len(items), B.TEL)
        ld = {'@context': 'https://schema.org', '@type': 'ItemList', 'name': '삼성 B2B 렌탈 상품', 'numberOfItems': len(items),
              'itemListElement': [{'@type': 'ListItem', 'position': n + 1, 'url': view + it['no'], 'name': it['name']} for n, it in enumerate(items)]}
        crumb = {'@context': 'https://schema.org', '@type': 'BreadcrumbList', 'itemListElement': [
            {'@type': 'ListItem', 'position': 1, 'name': '구독센터', 'item': self.site + self.dir + 'index.html'},
            {'@type': 'ListItem', 'position': 2, 'name': 'B2B 렌탈', 'item': self.url + 'rental.html'}]}
        body = '''<div class="rt-hero">
    <p class="eyebrow">사업자 전용 · 삼성스토어 시흥</p>
    <h1>B2B 렌탈</h1>
    <p class="desc">사무실·매장에서 쓰는 삼성 복합기·레이저 프린터·공기청정기 렌탈 상품입니다.<br>가전 구독과는 별도인 렌탈 상품이며, 상품을 누르면 사업자몰 상세 페이지에서 월 렌탈료·약정·기본 매수 조건을 볼 수 있습니다.</p>
    <ul class="rt-jump">%(jump)s</ul>
</div>
%(secs)s
<section class="rt-cta">
    <div><h2>사업자 렌탈 상담</h2><p>설치 환경·사용 매수에 맞는 모델과 조건 안내</p></div>
    <div class="btns"><a href="%(consult)s" data-cta="rental_consult">렌탈 상담 신청</a><a class="sub" href="tel:%(tel)s" data-cta="rental_tel">전화 상담 %(tel)s</a><a class="sub" href="%(src)s" target="_blank" rel="noopener" data-cta="rental_mall">사업자몰 렌탈 전체 보기</a></div>
</section>
<p class="rt-note">상품명·조건은 사업자몰(samsungat.com) 렌탈 상품 기준이며, 실제 렌탈료와 조건은 상담 때 안내해 드립니다.</p>
''' % dict(jump=jump, secs='\n'.join(secs), consult=e(b2b_consult), tel=B.TEL, src=e(D['source'] + utm + '&utm_content=all_btn'))
        return (self.head(title, desc, '삼성 복합기 렌탈, 삼성 프린터 렌탈, 사무실 복합기 렌탈, 공기청정기 렌탈, 삼성 B2B 렌탈, 사업자 렌탈, 삼성스토어 시흥',
                          self.url + 'rental.html', css, og_image=items[0]['img'], extra_head=MP.ld_tag([ld, crumb])) +
                '<div id="subShopRoot">\n    <div data-ss="nav"></div>\n' + body + '</div>\n' +
                self.foot() + self.loader('shop', 'SUB_SHOP_CONFIG', 'SUB_SHOP_READY', 'rental', '') + '</body>\n</html>\n')

    def sitemap_html(self, pages, models_by_cat, cat_names):
        css = """  .sm h1 { font-size:26px; margin:16px 0 6px; }
  .sm .lead { color:#666; font-size:14px; margin:0 0 24px; }
  .sm h2 { font-size:17px; margin:28px 0 8px; padding-top:16px; border-top:1px solid #eee; }
  .sm ul { list-style:none; margin:0; padding:0; display:grid; grid-template-columns:repeat(auto-fill,minmax(220px,1fr)); gap:4px 16px; font-size:13.5px; }
  .sm a { color:#333; text-decoration:none; }
  .sm a:hover { color:#1d6fe8; text-decoration:underline; }
  .sm .top ul { grid-template-columns:repeat(auto-fill,minmax(180px,1fr)); font-size:14px; font-weight:600; }
"""
        body = ['<div class="sm"><h1>삼성 온라인 구독센터 시흥 전체 페이지</h1><p class="lead">구독센터의 모든 페이지와 구독 가능한 삼성 가전 모델별 상품 페이지 목록입니다. 모델을 누르면 약정·케어·제휴카드별 월 구독료를 바로 계산할 수 있습니다.</p>']
        body.append('<section class="top"><h2>구독센터</h2><ul>' + ''.join('<li><a href="%s">%s</a></li>' % (self.dir + f, e(n)) for f, n in pages) + '</ul></section>')
        for cat, models in models_by_cat:
            body.append('<section><h2>삼성 %s 구독 모델 <small>(%d개)</small></h2><ul>' % (e(cat_names.get(cat, cat)), len(models)) +
                        ''.join('<li><a href="%s">%s</a></li>' % (self.static_href(m), m) for m in models) + '</ul></section>')
        body.append('</div>')
        return (self.head('삼성 가전 구독 전체 페이지 · 모델별 구독 상품 목록 | 삼성 온라인 구독센터 시흥',
                          '삼성 온라인 구독센터 시흥(삼성스토어 시흥)의 모든 페이지와 구독 가능한 삼성 가전 모델 전체 목록. 냉장고·세탁기·TV·에어컨 등 모델별 월 구독료 페이지로 바로 이동하세요.',
                          '삼성 구독 모델 목록, 삼성 가전 구독 전체, 삼성 온라인 구독센터 시흥, 삼성스토어 구독센터', self.url + 'sitemap.html', css) +
                chr(10).join(body) + chr(10) + self.foot() + '</body>' + chr(10) + '</html>' + chr(10))

    # ---------- 전체 ----------
    def build(self, index_js):
        os.makedirs(self.out, exist_ok=True)
        self.M = MP.Models(os.path.dirname(index_js))   # 품목 페이지 목록·모델 페이지가 같이 쓴다
        self.G = GP.Guides(os.path.dirname(index_js)); self.articles = self.G.articles(self.links)
        pages = []   # (파일, 내용, (우선순위, 주기))
        for fname, t, d, k, body, kind, key in B.page_list():
            new = 'index.html' if fname == 'sub_home.html' else re.sub(r'^sub_(c_)?', '', fname)
            pri = {'home': ('1.0', 'daily'), 'cat': ('0.9', 'daily'), 'card': ('0.7', 'weekly'), 'guide': ('0.6', 'monthly'), 'event': ('0.8', 'daily')}[kind]
            pages.append((new, self.shop_page(new, t, d, k, body, kind, key), pri))
        pages.append(('bundle.html', self.bundle_page(), ('0.8', 'weekly')))
        pages.append(('find.html', self.find_page(), ('0.6', 'daily')))
        pages.append(('rental.html', self.rental_page(), ('0.7', 'weekly')))   # B2B 렌탈 (2026-12-04)
        pages.append(('view.html', self.view_page(), None))
        # HTML 사이트맵 — 웹FTP 가 .xml 을 못 받으므로 링크 목록 페이지도 같이 (검색엔진이 링크를 따라온다)
        models_by_cat, cat_names = [], {}
        if index_js and os.path.exists(index_js):
            idx0 = json.loads(re.search(r'=\s*(\{.*\})\s*;?\s*$', open(index_js, encoding='utf-8').read(), re.S).group(1))
            cat_names = idx0.get('cats', {})
            grp = {}
            for m, ent in idx0['m'].items():
                grp.setdefault(ent[0], []).append(m)
            models_by_cat = [(c, sorted(ms)) for c, ms in sorted(grp.items(), key=lambda kv: -len(kv[1]))]
        page_links = [(f, t_.split(' | ')[0]) for f, t_, *_ in [(p[0], re.search(r'<title>([^<]*)</title>', p[1]).group(1)) for p in pages if p[2]]]
        pages.append(('sitemap.html', self.sitemap_html(page_links, models_by_cat, cat_names), ('0.4', 'weekly')))
        for fname, html_, _ in pages:
            assert '{' + '=' not in html_ and '{ #' not in html_, fname   # 고도몰 템플릿 문법이 남지 않게
            with open(os.path.join(self.out, fname), 'w', encoding='utf-8', newline='\n') as f:
                f.write(self.finish(html_, home=fname == 'index.html'))
        # 모델별 정적 페이지 (2026-11-04)
        M = self.M
        mdir = os.path.join(self.out, 'm'); os.makedirs(mdir, exist_ok=True)
        for old in os.listdir(mdir):
            if old.endswith('.html'): os.remove(os.path.join(mdir, old))
        models = M.models()
        for m in models:
            fn = m.replace('/', '_')
            assert re.match(r'^[A-Z0-9_-]+$', fn), m   # 파일 이름으로 쓸 수 있는 모델명만
            with open(os.path.join(mdir, fn + '.html'), 'w', encoding='utf-8', newline='\n') as f:
                f.write(self.finish(self.model_page(M, m)))
        MP.static_js(models, os.path.join(os.path.dirname(index_js), 'sub_static.js'))
        # 질문형 가이드 글 (2026-11-04)
        gdir = os.path.join(self.out, 'g'); os.makedirs(gdir, exist_ok=True)
        for a in self.articles:
            html_ = self.G.page(self, a, self.links, self.head, self.foot, lambda: self.loader('shop', 'SUB_SHOP_CONFIG', 'SUB_SHOP_READY', 'guide', ''))
            with open(os.path.join(gdir, a['slug'] + '.html'), 'w', encoding='utf-8', newline='\n') as f:
                f.write(self.finish(html_))

        today = datetime.date.today().isoformat()
        sm = ['<?xml version="1.0" encoding="UTF-8"?>', '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">']
        for fname, _, pri in pages:
            if pri:
                sm.append('<url><loc>%s</loc><lastmod>%s</lastmod><changefreq>%s</changefreq><priority>%s</priority></url>' % (e(self.url + fname), today, pri[1], pri[0]))
        for a in self.articles:
            sm.append('<url><loc>%s</loc><lastmod>%s</lastmod><changefreq>monthly</changefreq><priority>0.6</priority></url>' % (e(self.site + self.links['guideDir'] + a['slug'] + '.html'), today))
        n_models = 0
        if index_js and os.path.exists(index_js):
            src = open(index_js, encoding='utf-8').read()
            idx = json.loads(re.search(r'=\s*(\{.*\})\s*;?\s*$', src, re.S).group(1))
            for model in sorted(idx['m']):
                sm.append('<url><loc>%s</loc><lastmod>%s</lastmod><changefreq>weekly</changefreq><priority>0.5</priority></url>' % (e(self.site + self.static_href(model)), today))
                n_models += 1
        sm.append('</urlset>')
        with open(os.path.join(self.out, 'sitemap_gudok.xml'), 'w', encoding='utf-8', newline='\n') as f:
            f.write('\n'.join(sm) + '\n')
        sys.stdout.buffer.write(('%d pages → %s\nsitemap %d urls (모델 %d) · %s\n' % (len(pages), self.out, len(sm) - 3, n_models, os.path.join(self.out, 'sitemap_gudok.xml'))).encode('utf-8'))


if __name__ == '__main__':
    ap = argparse.ArgumentParser()
    ap.add_argument('--test', action='store_true', help='데이터센터 시험용 (db.samsungat.co.kr/gudok/)')
    ap.add_argument('--out'); ap.add_argument('--site'); ap.add_argument('--dir')
    ap.add_argument('--index', default=os.path.join(REPO, 'sdp', 'sub', 'sub_index.js'))
    ap.add_argument('--dc', help='데이터센터 주소 바꿔 끼우기 (PC 에서 시험할 때 http://localhost:8765/sdp/sub/)')
    ap.add_argument('--only-rental', action='store_true', help='rental.html 만 다시 만든다 (다른 페이지는 그대로)')
    a = ap.parse_args()
    if a.dc: B.DC = a.dc
    if a.test:
        s = Site(a.site or 'https://db.samsungat.co.kr', a.dir or '/gudok/', a.out or os.path.join(REPO, 'gudok'))
    else:
        s = Site(a.site or SHOP, a.dir or '/data/gudok/', a.out or os.path.join(REPO, 'dist', 'gudok_godo'))
    if a.only_rental:
        os.makedirs(s.out, exist_ok=True)
        with open(os.path.join(s.out, 'rental.html'), 'w', encoding='utf-8', newline='\n') as f:
            f.write(s.finish(s.rental_page()))
        print('rental.html ->', s.out)
    else:
        s.build(a.index)
