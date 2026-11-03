"""Baked visual pieces for the Steam trailer v2: the royal pact scene, the noble duotone cards,
the sin-colour wipe, the letterbox and the 2x2 war-council grid."""
import math
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

W, H, FPS = 1920, 1080, 30
ASSETS = "/tmp/claude-0/c/v2assets/"
ART = "/tmp/claude-0/proj/arts/v1/"
MUGROT = "/tmp/claude-0/proj/graphics/units/enemies/mugrot/Орк-воин с гигантским молотом.png"

# Sin colours in banner order (gold Greed, purple Pride, red Wrath, green Envy, blue Despair, orange Gluttony, pink Lust).
SIN_ORDER = ["Greeth", "Pride", "Wraith", "Envy", "Despair", "Gluttony", "Lust"]
SIN = {"Wraith": (220, 30, 30), "Pride": (140, 60, 230), "Greeth": (240, 190, 40), "Envy": (40, 190, 80),
       "Lust": (240, 90, 170), "Gluttony": (255, 130, 30), "Despair": (40, 110, 240)}

yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
R = np.sqrt(((xx - W / 2) / (W / 2)) ** 2 + ((yy - H / 2) / (H / 2)) ** 2)
VIG = np.clip(1.0 - 0.5 * np.clip(R - 0.6, 0, 1) ** 1.3, 0, 1)[..., None].astype(np.float32)


def smooth(u):
    u = min(1.0, max(0.0, u))
    return u * u * (3 - 2 * u)


# ---------------------------------------------------------------- letterbox
def letterbox(f, amount):
    """Cinematic 2.39:1 bars; amount 1 = full bars, 0 = none."""
    bar = int(round(138 * amount))
    if bar > 0:
        f[:bar] = 0
        f[H - bar:] = 0
    return f


# ---------------------------------------------------------------- sin wipe
def sin_wipe(f, u, direction=1):
    """Seven slanted colour bars sweep across. u 0..1: 0-0.5 bars cover the frame, 0.5-1 they leave."""
    out = f.copy()
    for k, name in enumerate(SIN_ORDER):
        col = np.array(SIN[name], np.float32) / 255.0
        delay = k * 0.06
        uu = (u - delay) / (1 - 6 * 0.06)
        if uu <= 0 or uu >= 1:
            continue
        # leading and trailing edges, slanted 18 degrees
        lead = smooth(min(1.0, uu * 2)) * (W + 500) - 250
        trail = smooth(max(0.0, uu * 2 - 1)) * (W + 500) - 250
        x = xx + (yy - H / 2) * 0.32
        if direction < 0:
            x = W - x
        band_w = (W + 500) / 7.0
        lo = trail - band_w * (6 - k) * 0.0
        mask = (x < lead - k * 40) & (x > trail - k * 40)
        out[mask] = out[mask] * 0.15 + col * 0.85
    return out


# ---------------------------------------------------------------- the royal pact
def draw_crown(size=620):
    """A royal crown silhouette mask (ornate peaks with fleurons), drawn at 2x and downsampled. Returns L image."""
    S = size * 2
    img = Image.new("L", (S, int(S * 0.85)), 0)
    d = ImageDraw.Draw(img)
    w, h = S * 0.86, S * 0.5
    cx, top = S / 2, S * 0.16
    base = top + h
    peaks = 7
    pts = [(cx - w / 2, base)]
    for k in range(peaks):
        x0 = cx - w / 2 + w * k / (peaks - 1)
        lift = [0.34, 0.2, 0.1, 0.0, 0.1, 0.2, 0.34][k]
        if k > 0:
            xm = cx - w / 2 + w * (k - 0.5) / (peaks - 1)
            pts.append((xm - 14, top + h * 0.66))
            pts.append((xm + 14, top + h * 0.66))
        pts.append((x0 - 16, top + h * lift + 40))
        pts.append((x0, top + h * lift))
        pts.append((x0 + 16, top + h * lift + 40))
    pts.append((cx + w / 2, base))
    d.polygon(pts, fill=255)
    for k in range(peaks):
        x0 = cx - w / 2 + w * k / (peaks - 1)
        lift = [0.34, 0.2, 0.1, 0.0, 0.1, 0.2, 0.34][k]
        py = top + h * lift
        r = 30 if k == 3 else 22
        d.ellipse((x0 - r, py - r * 2.1, x0 + r, py - r * 0.1), fill=255)
        if k == 3:  # the cross on the middle peak
            d.rectangle((x0 - 9, py - r * 4.2, x0 + 9, py - r * 1.6), fill=255)
            d.rectangle((x0 - 34, py - r * 3.5, x0 + 34, py - r * 3.0), fill=255)
    d.rounded_rectangle((cx - w / 2 - 22, base - 10, cx + w / 2 + 22, base + h * 0.3), radius=24, fill=255)
    # cut-outs: jewel sockets and arches read through the rim light
    for k in range(7):
        jx = cx - w / 2 + w * (k + 0.5) / 7
        jy = base + h * 0.14
        r = 24 if k == 3 else 16
        d.ellipse((jx - r, jy - r, jx + r, jy + r), fill=60)
    for k in range(peaks - 1):
        xm = cx - w / 2 + w * (k + 0.5) / (peaks - 1)
        d.ellipse((xm - 34, top + h * 0.72, xm + 34, base - 30), fill=90)
    return img.resize((size, int(size * 0.85)), Image.LANCZOS)


_cache = {}


def mugrot_layer():
    if "mugrot" not in _cache:
        im = Image.open(MUGROT).convert("RGB")
        a = np.asarray(im).astype(np.float32)
        key = (a[..., 0] > 180) & (a[..., 2] > 180) & (a[..., 1] < 90)
        alpha = Image.fromarray(((~key) * 255).astype(np.uint8)).filter(ImageFilter.MinFilter(5)).filter(ImageFilter.GaussianBlur(2))
        rgba = im.convert("RGBA")
        rgba.putalpha(alpha)
        _cache["mugrot"] = rgba.crop(rgba.getbbox())
    return _cache["mugrot"]


def pact_frame(i, n):
    """The King's crown in the dark; the ogre warlord rises behind it in bog-green light."""
    u = i / max(1, n - 1)
    t = i / FPS
    f = np.zeros((H, W, 3), np.float32) + np.array([0.02, 0.018, 0.016], np.float32)
    # green bog haze from below
    haze = np.clip(1.0 - np.abs(yy - H * 0.95) / (H * 0.9), 0, 1) ** 2
    f += haze[..., None] * np.array([0.05, 0.16, 0.06], np.float32) * (0.4 + 0.6 * smooth(u * 1.4))
    # the ogre: rises and grows behind the crown, a dark silhouette with a green rim
    og = mugrot_layer()
    oh = int(H * (1.25 + 0.12 * u))
    ow = int(og.width * oh / og.height)
    ogi = og.resize((ow, oh), Image.LANCZOS)
    oa = np.asarray(ogi).astype(np.float32) / 255.0
    rise = smooth(u * 1.3)
    ox = W // 2 - ow // 2 + 60
    oy = int(H * 0.05 + (1 - rise) * H * 0.55)
    alpha = oa[..., 3:4]
    rim = np.asarray(Image.fromarray((oa[..., 3] * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(14))).astype(np.float32)[..., None] / 255.0
    rim = np.clip(rim - alpha * 0.85, 0, 1)
    body = oa[..., :3] * 0.07 * np.array([0.7, 1.0, 0.7], np.float32)
    layer = np.zeros((oh, ow, 3), np.float32)
    layer += rim * np.array([0.2, 0.8, 0.3], np.float32) * 1.1
    lay_a = np.clip(alpha + rim, 0, 1)
    layer = layer + body * alpha
    x0, y0 = max(0, ox), max(0, oy)
    x1, y1 = min(W, ox + ow), min(H, oy + oh)
    if x1 > x0 and y1 > y0:
        sub = layer[y0 - oy:y1 - oy, x0 - ox:x1 - ox]
        sa = lay_a[y0 - oy:y1 - oy, x0 - ox:x1 - ox] * smooth(u * 2.0)
        f[y0:y1, x0:x1] = f[y0:y1, x0:x1] * (1 - sa) + sub * sa
    # glowing eyes once he is up
    if u > 0.45:
        e = smooth((u - 0.45) * 5)
        hx = ox + int(ow * 0.62)
        hy = oy + int(oh * 0.17)
        for dx in (-26, 26):
            g = np.exp(-(((xx - hx - dx) ** 2) + ((yy - hy) ** 2) * 2.5) / 90.0)
            f += g[..., None] * np.array([0.6, 1.0, 0.4], np.float32) * e * 1.5
    # the crown: a dark metal silhouette with a gold rim light and a sweeping glint,
    # its gold souring to the ogre's green as he rises.
    if "crown" not in _cache:
        m = draw_crown(600)
        _cache["crown"] = m
    m = _cache["crown"]
    scale = 1.0 + 0.07 * u
    cw, ch = int(m.width * scale), int(m.height * scale)
    mi = m.resize((cw, ch), Image.LANCZOS)
    ma = np.asarray(mi).astype(np.float32)[..., None] / 255.0
    solid = (ma > 0.9).astype(np.float32)
    edge = np.asarray(mi.filter(ImageFilter.FIND_EDGES).filter(ImageFilter.GaussianBlur(1.6))).astype(np.float32)[..., None] / 255.0
    halo = np.asarray(mi.filter(ImageFilter.GaussianBlur(26))).astype(np.float32)[..., None] / 255.0
    gold = np.array([1.0, 0.74, 0.32], np.float32)
    green = np.array([0.35, 1.0, 0.4], np.float32)
    k = smooth((u - 0.35) * 1.8)
    rimc = gold * (1 - k) + green * k
    ys = np.linspace(0, 1, ch)[:, None, None]
    body = (0.10 + 0.10 * (1 - ys)) * gold * (1 - k * 0.6) + 0.02
    xs = np.arange(cw)[None, :, None]
    sweep_x = (t * 0.55 % 1.6 - 0.3) * cw
    glint = np.exp(-((xs - sweep_x - ys * 120) ** 2) / (2 * 40.0 ** 2)) * solid * 0.9
    col = body + glint * gold
    cx, cy = W // 2 - cw // 2, int(H * 0.58) - ch // 2 + int(6 * math.sin(t * 2))
    region = f[cy:cy + ch, cx:cx + cw]
    region += halo * rimc * 0.35
    region[:] = region * (1 - ma) + col * ma
    region += edge * rimc * 2.2
    fade = smooth(t / 0.4)
    return np.clip(f * fade * VIG, 0, 1)


# ---------------------------------------------------------------- noble duotone cards
DETAIL = {"Wraith": (110, 60, 820), "Pride": (120, 20, 800), "Greeth": (110, 0, 860), "Envy": (90, 0, 840),
          "Lust": (100, 110, 820), "Gluttony": (60, 180, 900), "Despair": (100, 30, 840)}


def art(name):
    if name not in _cache:
        im = Image.open(ART + name + ".png").convert("RGBA")
        bg = Image.new("RGBA", im.size, (0, 0, 0, 255))
        _cache[name] = Image.alpha_composite(bg, im).convert("RGB")
    return _cache[name]


def sigil(name, height):
    key = ("sigil", name, height)
    if key not in _cache:
        s = Image.open(ASSETS + f"sigil_{name}.png").convert("RGBA")
        _cache[key] = np.asarray(s.resize((int(s.width * height / s.height), height), Image.LANCZOS)).astype(np.float32) / 255.0
    return _cache[key]


def paste(f, layer, x, y, alpha=1.0):
    h, w = layer.shape[:2]
    x0, y0, x1, y1 = max(0, x), max(0, y), min(W, x + w), min(H, y + h)
    if x1 <= x0 or y1 <= y0:
        return f
    l = layer[y0 - y:y1 - y, x0 - x:x1 - x]
    a = l[..., 3:4] * alpha
    f[y0:y1, x0:x1] = f[y0:y1, x0:x1] * (1 - a) + l[..., :3] * a
    return f


def noble_frame(name, i, n, side=1, glitch=False):
    """A noble's face in a two-tone of their colour, their sigil burning beside it."""
    u = i / max(1, n - 1)
    col = np.array(SIN[name], np.float32) / 255.0
    x, y, w = DETAIL[name]
    z = 1.0 - 0.08 * u
    w2 = w * z
    x2, y2 = x + (w - w2) / 2, y + (w - w2) * 9 / 32
    im = art(name)
    # portrait fills a 1150 px column on one side
    pw = 1150
    crop = im.resize((pw, H), Image.LANCZOS, box=(x2, y2, x2 + w2, y2 + w2 * H / pw))
    p = np.asarray(crop).astype(np.float32) / 255.0
    lum = p.mean(-1, keepdims=True)
    lum = np.clip((lum - 0.08) * 1.35, 0, 1)
    duo = np.where(lum < 0.55, lum / 0.55 * col, col + (lum - 0.55) / 0.45 * (1 - col))
    duo = duo * 0.75 + p * 0.25 * col
    f = np.zeros((H, W, 3), np.float32) + col * 0.05
    px = W - pw if side > 0 else 0
    # feather the inner edge of the portrait
    edge = np.linspace(0, 1, 260)
    feather = np.ones(pw, np.float32)
    if side > 0:
        feather[:260] = edge
    else:
        feather[-260:] = edge[::-1]
    f[:, px:px + pw] = f[:, px:px + pw] * (1 - feather[None, :, None]) + duo * feather[None, :, None]
    # the sigil on the empty side, with a colour bloom
    sg = sigil(name, 420)
    sx = (W - pw) // 2 - sg.shape[1] // 2 + 60 if side > 0 else W - (W - pw) // 2 - sg.shape[1] // 2 - 60
    sy = H // 2 - sg.shape[0] // 2 - 60
    bloom = np.exp(-(((xx - sx - sg.shape[1] / 2) ** 2) + (yy - sy - sg.shape[0] / 2) ** 2) / (2 * 260.0 ** 2))
    f += bloom[..., None] * col * 0.35
    paste(f, sg, sx, sy, alpha=smooth(i / 4.0))
    if glitch:
        shift = int(18 * math.sin(i * 2.7))
        f[..., 0] = np.roll(f[..., 0], shift, axis=1)
        f[..., 2] = np.roll(f[..., 2], -shift, axis=1)
        if i % 3 == 1:
            band = slice((i * 137) % (H - 80), (i * 137) % (H - 80) + 70)
            f[band] = np.roll(f[band], 60, axis=1)
    f = f + max(0.0, 1.0 - i / 2.5) * 0.6  # hard white pop on the cut
    return np.clip(f * VIG, 0, 1)


# ---------------------------------------------------------------- 2x2 war council grid
def grid_frame(tiles, i, n):
    """tiles: four HxWx3 float frames (already 1920x1080). Each tile scales in, gold hairlines between."""
    u = i / max(1, n - 1)
    f = np.zeros((H, W, 3), np.float32) + 0.015
    gap = 10
    tw, th = (W - 3 * gap) // 2, (H - 3 * gap) // 2
    for k, t in enumerate(tiles):
        appear = smooth((i - k * 3) / 6.0)
        if appear <= 0:
            continue
        small = np.asarray(Image.fromarray((np.clip(t, 0, 1) * 255).astype(np.uint8)).resize((tw, th), Image.BILINEAR)).astype(np.float32) / 255.0
        gx, gy = gap + (k % 2) * (tw + gap), gap + (k // 2) * (th + gap)
        f[gy:gy + th, gx:gx + tw] = small * appear + f[gy:gy + th, gx:gx + tw] * (1 - appear)
    gold = np.array([0.75, 0.6, 0.3], np.float32)
    f[gap + th:gap + th + gap, :] = gold * 0.6
    f[:, gap + tw:gap + tw + gap] = gold * 0.6
    return np.clip(f, 0, 1)
