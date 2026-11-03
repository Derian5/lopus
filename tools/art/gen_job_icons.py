"""Minimal job icons (one flat engraved silhouette each) -> graphics/ui/jobs/<job>.png.

Drawn at 4x and downsampled for clean edges. Parchment fill with a thin dark outline so the
icon reads on both the dark UI panels and the gold buttons. Usage: python tools/art/gen_job_icons.py
"""
import math, os
from PIL import Image, ImageDraw, ImageFilter

S = 512           # drawing size
OUT = 128         # exported size
FILL = (236, 220, 184, 255)
# One colour per Job, kept clear of the seven Sin colours (blue, green, orange, gold,
# pink, purple, red): leather brown, moss olive, steel, ivory, iron slate, spirit teal.
COLORS = {
    "militia": (176, 120, 78),
    "archer": (150, 172, 92),
    "warrior": (196, 206, 216),
    "priest": (246, 238, 214),
    "shieldbearer": (116, 136, 148),
    "summoner": (64, 206, 184),
}
LINE = (24, 14, 8, 255)
HERE = os.path.dirname(os.path.abspath(__file__))
DEST = os.path.join(HERE, "..", "..", "graphics", "ui", "jobs")


def poly(d, pts, width=14):
    d.polygon(pts, fill=FILL, outline=LINE, width=width)


def rot(points, angle, cx=S / 2, cy=S / 2):
    c, s = math.cos(angle), math.sin(angle)
    return [(cx + (x - cx) * c - (y - cy) * s, cy + (x - cx) * s + (y - cy) * c) for x, y in points]


def thick_line(d, a, b, w):
    """A line as a polygon (so it gets the same outline as every other shape)."""
    (x0, y0), (x1, y1) = a, b
    l = math.hypot(x1 - x0, y1 - y0)
    nx, ny = -(y1 - y0) / l * w / 2, (x1 - x0) / l * w / 2
    poly(d, [(x0 + nx, y0 + ny), (x1 + nx, y1 + ny), (x1 - nx, y1 - ny), (x0 - nx, y0 - ny)])


def militia(d):
    # A spear: broad leaf blade, lashing and a stout shaft, on the diagonal.
    a = -math.pi / 4
    shaft = [(230, 150), (282, 150), (282, 486), (230, 486)]
    blade = [(256, 14), (318, 112), (290, 178), (222, 178), (194, 112)]
    lash = [(206, 170), (306, 170), (306, 214), (206, 214)]
    for shape in (shaft, lash, blade):
        poly(d, rot(shape, a), 12)


def archer(d):
    # A drawn bow with an arrow.
    box = (96, 40, 420, 472)
    d.arc(box, 108, 252, fill=LINE, width=92)
    d.arc(box, 108, 252, fill=FILL, width=66)
    cx, cy, rx, ry = 258, 256, 162, 216
    top = (cx + rx * math.cos(math.radians(252)), cy + ry * math.sin(math.radians(252)))
    bottom = (cx + rx * math.cos(math.radians(108)), cy + ry * math.sin(math.radians(108)))
    d.line([top, (340, 256), bottom], fill=LINE, width=18)
    thick_line(d, (140, 256), (410, 256), 44)
    poly(d, [(492, 256), (396, 196), (416, 256), (396, 316)], 12)
    poly(d, [(170, 256), (100, 200), (126, 256), (100, 312)], 12)


def warrior(d):
    # A broad longsword, point up.
    poly(d, [(256, 16), (316, 104), (316, 320), (196, 320), (196, 104)], 12)
    poly(d, [(110, 312), (402, 312), (402, 368), (110, 368)], 12)
    poly(d, [(226, 368), (286, 368), (286, 446), (226, 446)], 12)
    d.ellipse((206, 430, 306, 506), fill=FILL, outline=LINE, width=12)


def priest(d):
    # A sun cross: eight bold rays behind a disc with a cut-out cross.
    for k in range(8):
        ang = k * math.pi / 4 + math.pi / 8
        r0, r1 = 150, 246
        p = [(256 + r0 * math.cos(ang - 0.26), 256 + r0 * math.sin(ang - 0.26)), (256 + r1 * math.cos(ang), 256 + r1 * math.sin(ang)),
             (256 + r0 * math.cos(ang + 0.26), 256 + r0 * math.sin(ang + 0.26))]
        poly(d, p, 12)
    d.ellipse((76, 76, 436, 436), fill=FILL, outline=LINE, width=14)
    d.polygon([(220, 120), (292, 120), (292, 220), (392, 220), (392, 292), (292, 292), (292, 392), (220, 392), (220, 292),
               (120, 292), (120, 220), (220, 220)], fill=LINE)


def shieldbearer(d):
    # A heater shield with a raised boss and a band.
    outer = [(256, 24), (448, 84), (436, 276), (392, 384), (256, 496), (120, 384), (76, 276), (64, 84)]
    poly(d, outer, 16)
    d.line([(256, 70), (256, 452)], fill=LINE, width=18)
    d.line([(96, 214), (416, 214)], fill=LINE, width=18)
    d.ellipse((204, 162, 308, 266), fill=FILL, outline=LINE, width=14)


def summoner(d):
    # A summoning sigil: thick ring, inscribed triangle, a bound spirit flame in the middle.
    d.ellipse((40, 40, 472, 472), fill=None, outline=LINE, width=84)
    d.ellipse((52, 52, 460, 460), fill=None, outline=FILL, width=58)
    tri = [(256 + 180 * math.cos(a), 256 + 180 * math.sin(a)) for a in (-math.pi / 2, math.pi / 6, 5 * math.pi / 6)]
    d.line(tri + [tri[0], tri[1]], fill=LINE, width=56, joint="curve")
    d.line(tri + [tri[0], tri[1]], fill=FILL, width=30, joint="curve")
    poly(d, [(256, 170), (306, 262), (290, 312), (256, 330), (222, 312), (206, 262)], 12)


ICONS = {"militia": militia, "archer": archer, "warrior": warrior, "priest": priest, "shieldbearer": shieldbearer, "summoner": summoner}

if __name__ == "__main__":
    os.makedirs(DEST, exist_ok=True)
    for name, draw in ICONS.items():
        FILL = COLORS[name] + (255,)
        img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
        draw(ImageDraw.Draw(img))
        # A soft dark halo keeps the silhouette readable on gold buttons.
        halo = Image.new("RGBA", (S, S), (0, 0, 0, 0))
        alpha = img.split()[3].filter(ImageFilter.MaxFilter(9)).filter(ImageFilter.GaussianBlur(8))
        halo.putalpha(alpha.point(lambda v: int(v * 0.55)))
        out = Image.alpha_composite(halo, img).resize((OUT, OUT), Image.LANCZOS)
        out.save(os.path.join(DEST, name + ".png"))
        print("wrote", name)
