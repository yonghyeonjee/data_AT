# 2026-12-16 메인 PC 슬라이드용 글자 없는 배경 — 받은 가로 그림(1200x628)에서 글자·흰 상자를 지우고 트리만 남긴다.
# 남색 배경을 매끄러운 곡면(3차 다항식)으로 맞춰 왼쪽을 다시 칠하고, 오른쪽 트리 쪽은 원본 그대로 서서히 섞는다.
import sys
import numpy as np
from PIL import Image, ImageFilter
src = sys.argv[1]
im = Image.open(src + '/1.png').convert('RGB')
a = np.asarray(im).astype(np.float64)
H, W, _ = a.shape
yy, xx = np.mgrid[0:H, 0:W]
x = xx / W; y = yy / H
r, g, b = a[..., 0], a[..., 1], a[..., 2]
# 배경 = 어두운 청록 (글자·상자·리본·진주·솔잎 제외)
bgmask = (r < 22) & (g < 75) & (b < 100) & (b > g) & (g > r + 12)
terms = [x**i * y**j for i in range(4) for j in range(4 - i)]
A = np.stack([t[bgmask] for t in terms], axis=1)
fit = np.zeros_like(a)
for c in range(3):
    coef, *_ = np.linalg.lstsq(A, a[..., c][bgmask], rcond=None)
    fit[..., c] = sum(k * t for k, t in zip(coef, terms))
fit = np.clip(fit, 0, 255)
# 트리 영역(x >= 817 · 흰 상자 오른쪽 끝 793 과 리본 왼쪽 끝 821 사이)은 원본, 그 왼쪽은 맞춘 배경 · 17px 동안 섞음
X0, F = 817, 17
w = np.clip((xx - (X0 - F)) / F, 0, 1)[..., None]
out = fit * (1 - w) + a * w
# 띠 무늬 방지용 아주 약한 잡음
rng = np.random.default_rng(7)
out = np.clip(out + rng.normal(0, 0.6, out.shape) * (1 - w), 0, 255)
clean = Image.fromarray(out.astype(np.uint8))
clean.save('goodbye_bg_clean_1200x628.png')
print('bg pixels', int(bgmask.sum()), 'of', H * W)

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


big = fit(clean, 1920, 820)
big.save('goodbye_main_pc_bg_1920x820.jpg', quality=90, optimize=True, progressive=True)
print('goodbye_main_pc_bg_1920x820.jpg', big.size)
