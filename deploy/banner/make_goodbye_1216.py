# 2026-12-16 Goodbye 2026 · 1월 Big 세일 사전예약 — 받은 그림 2장(1200x628 · 1080x1080)을 슬롯 크기로.
# 그림은 그대로 두고 남색 배경 가장자리를 늘려 비율만 맞춘다 (글자·트리 손대지 않음).
import sys
from PIL import Image, ImageFilter
src = sys.argv[1]  # 받은 그림 폴더
wide = Image.open(src + '/1.png').convert('RGB')     # 1200x628
sq = Image.open(src + '/2.webp').convert('RGB')      # 1080x1080

def fit(im, W, H):
    w, h = im.size
    s = min(W / w, H / h)
    nw, nh = round(w * s), round(h * s)
    im2 = im.resize((nw, nh), Image.LANCZOS)
    x, y = (W - nw) // 2, (H - nh) // 2
    F = 22  # 섞는 폭 (그림 가장자리 그늘 띠 · 글자·트리 없음)
    # 배경: 가장자리 안쪽(가장자리 그늘을 피해 F~F+40px) 색을 한 줄로 평균 내 늘림
    if x:
        l = im2.crop((4, 0, 18, nh)).resize((1, nh), Image.BOX).resize((x + F, nh))
        r = im2.crop((nw - 18, 0, nw - 4, nh)).resize((1, nh), Image.BOX).resize((W - x - nw + F, nh))
        bg = Image.new('RGB', (W, H)); bg.paste(l, (0, y)); bg.paste(r, (x + nw - F, y))
    else:
        t = im2.crop((0, 4, nw, 18)).resize((nw, 1), Image.BOX).resize((nw, y + F))
        b = im2.crop((0, nh - 18, nw, nh - 4)).resize((nw, 1), Image.BOX).resize((nw, H - y - nh + F))
        bg = Image.new('RGB', (W, H)); bg.paste(t, (x, 0)); bg.paste(b, (x, y + nh - F))
    bg = bg.filter(ImageFilter.GaussianBlur(10))
    # 그림을 가장자리 F px 동안 서서히 섞어 얹음
    m = Image.new('L', (nw, nh), 255)
    px = m.load()
    for i in range(F):
        a = int(255 * (i + 1) / (F + 1))
        if x:
            for yy in range(nh): px[i, yy] = min(px[i, yy], a); px[nw - 1 - i, yy] = min(px[nw - 1 - i, yy], a)
        else:
            for xx in range(nw): px[xx, i] = min(px[xx, i], a); px[xx, nh - 1 - i] = min(px[xx, nh - 1 - i], a)
    bg.paste(im2, (x, y), m)
    return bg

out = {
    'goodbye_main_pc_1920x820.jpg': fit(wide, 1920, 820),
    'goodbye_gudok_1983x793.jpg': fit(wide, 1983, 793),
    'goodbye_main_mo_1122x1402.jpg': fit(sq, 1122, 1402),
    'goodbye_popup_1080.jpg': sq,
}
# 팝업은 같은 날 오후에 받은 3.webp(혜택 상자 흰 바탕 판)로 바꿈 → goodbye_popup_1080_b.jpg (그림 그대로 JPG 저장 · 품질 90)
for n, im in out.items():
    im.save(n, quality=88, optimize=True, progressive=True)
    print(n, im.size)
