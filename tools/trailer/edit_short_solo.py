"""TikTok / YouTube Shorts cut (CapCut text animations limited to free ones: no Zoom Out / "Отдаление"): "1 HERO vs 22 OGRES" (vertical 1080x1920, ~30 s).

Input: the portrait take from tools/trailer/record_solo.gd (main.mp4 + main.json, see the
command in that file; Wrath L16, abilities L4, raider*18 + ogre_bonebreaker*4, SCALE 2.0).
Output (OUT dir): shot_XX.mp4 clips with baked camera moves/grade, endcard.mp4, music cut,
sfx, spec.json for build_capcut_draft.py (texts stay editable in CapCut), cover.jpg and
preview.mp4 (the same edit with the texts burned in, for a quick look / direct upload).
Usage: python3 edit_short_solo.py <rec_dir> <out_dir>
"""
import json, os, subprocess, sys, shutil
from PIL import Image, ImageDraw, ImageFont, ImageFilter, ImageEnhance
import numpy as np

REC, OUT = sys.argv[1], sys.argv[2]
SRC = os.path.join(REC, "main.mp4")
os.makedirs(OUT, exist_ok=True)
W, H, FPS = 1080, 1920, 30
ANTON = "/mnt/user-data/uploads/lopus/videos/capcut/short_one_vs_army/Anton-Regular.ttf"
PIRATA = "/tmp/claude-0/c/steam2/PirataOne-Regular.ttf"
ART = "/tmp/claude-0/proj/arts/v1/Wraith.png"
MUSIC = "/tmp/claude-0/c/music2/colossal/Colossal Boss Battle Theme/Blackmoor Colossus (No Vocals).mp3"
SFX = "/tmp/claude-0/c/steam2/"
# Game frame: black bars above/below the arena in the portrait take.
CONTENT_Y, CONTENT_H = 150, 1485
CROP_W = int(CONTENT_H * W / H)

moments = json.load(open(os.path.join(REC, "main.json")))
kills = [(m["f"] / 30.0, m["kills"]) for m in moments if m["t"] == "death"]

# (src_start, src_end, speed, zoom_from, zoom_to, punch src time or None, shake (a, b) src or None, tint)
SHOTS = [
    (5.70, 7.10, 0.70, 1.00, 1.22, 6.40, (6.40, 6.85), None),      # hook: leap into the horde
    (3.40, 4.90, 1.00, 1.18, 1.05, None, None, None),               # alone in front of the wall
    (12.00, 15.50, 1.00, 1.08, 1.16, 12.35, (12.35, 12.7), None),   # frenzy + slam, first kills
    (20.90, 22.90, 1.00, 1.05, 1.18, 21.15, (21.15, 21.5), None),   # second leap
    (24.70, 26.50, 1.00, 1.12, 1.04, 24.85, (24.85, 25.2), None),   # slam, double kill
    (33.10, 35.30, 1.00, 1.04, 1.16, 33.45, (33.45, 33.8), None),   # leap + 645 crit
    (42.20, 44.40, 1.00, 1.10, 1.20, 43.10, (43.1, 43.4), None),    # triple kill
    (47.60, 50.00, 1.00, 1.20, 1.30, None, None, "danger"),          # 30 % HP
    (55.40, 58.40, 1.00, 1.06, 1.18, 55.85, (55.85, 56.2), None),   # frenzy run
    (59.60, 60.40, 1.00, 1.15, 1.22, None, None, None),             # last ones...
    (60.40, 61.20, 0.50, 1.22, 1.32, 60.80, (60.8, 61.1), None),    # final kill in slow motion
    (61.60, 63.60, 0.80, 1.32, 1.02, None, None, "victory"),        # standing on the pile
]
END_DUR = 4.5


def run(cmd):
    subprocess.run(cmd, check=True)


def out_time(shot_index, src_t):
    t = sum((s[1] - s[0]) / s[2] for s in SHOTS[:shot_index])
    s = SHOTS[shot_index]
    return t + (src_t - s[0]) / s[2]


def make_shot(i, s):
    a, b, speed, z0, z1, punch, shake, tint = s
    dur = (b - a) / speed
    n = int(round(dur * FPS))
    # zoom: ease between z0 -> z1, plus a quick extra punch at impact
    zexpr = f"({z0}+({z1}-{z0})*(on/{n})*(on/{n})*(3-2*on/{n}))"
    if punch is not None:
        pf = (punch - a) / speed * FPS
        zexpr += f"+0.09*exp(-pow((on-{pf:.1f})/4,2))"
    sx = sy = "0"
    if shake:
        f0, f1 = (shake[0] - a) / speed * FPS, (shake[1] - a) / speed * FPS
        sx = f"(between(on,{f0:.1f},{f1:.1f})*14*sin(on*2.7))"
        sy = f"(between(on,{f0:.1f},{f1:.1f})*10*cos(on*3.3))"
    vf = [
        f"trim={a}:{b}", "setpts=PTS-STARTPTS", f"setpts=PTS/{speed}", f"fps={FPS}",
        f"crop={CROP_W}:{CONTENT_H}:{(W - CROP_W) // 2}:{CONTENT_Y}",
        f"scale={W * 2}:{H * 2}:flags=lanczos",
        f"zoompan=z='{zexpr}':x='iw/2-(iw/zoom/2)+{sx}*2':y='ih/2-(ih/zoom/2)+{sy}*2':d=1:s={W}x{H}:fps={FPS}",
        "eq=contrast=1.12:saturation=1.18:gamma=0.97",
        "unsharp=5:5:0.6",
    ]
    if punch is not None:
        pt = (punch - a) / speed
        vf.append(f"eq=brightness=0.22:enable='between(t,{pt:.3f},{pt + 0.07:.3f})'")
    if tint == "danger":
        vf.append("colorchannelmixer=rr=1.15:gg=0.82:bb=0.78")
        vf.append("vignette=angle=PI/4")
    if tint == "victory":
        vf.append("colorchannelmixer=rr=1.08:gg=0.98:bb=0.85")
        vf.append("vignette=angle=PI/4.5")
    af = f"atrim={a}:{b},asetpts=PTS-STARTPTS,volume=0.75"
    if speed != 1.0:
        af += f",atempo={speed}"
    path = os.path.join(OUT, f"shot_{i:02d}.mp4")
    run(["ffmpeg", "-v", "error", "-y", "-i", SRC, "-filter_complex", f"[0:v]{','.join(vf)}[v];[0:a]{af}[a]",
         "-map", "[v]", "-map", "[a]", "-t", f"{dur:.3f}", "-c:v", "libx264", "-preset", "medium", "-crf", "16",
         "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "192k", "-ar", "48000", path])
    return dur


def frame_at(src_t, path):
    run(["ffmpeg", "-v", "error", "-y", "-ss", str(src_t), "-i", SRC, "-frames:v", "1", path])
    im = Image.open(path).convert("RGB")
    return im.crop(((W - CROP_W) // 2, CONTENT_Y, (W - CROP_W) // 2 + CROP_W, CONTENT_Y + CONTENT_H)).resize((W, H), Image.LANCZOS)


HERO_PAD = 70


def hero_layer(scale, glow=True):
    """Hero art on a canvas padded by HERO_PAD on every side, so the glow is not
    clipped into a hard edge at the art's bounds."""
    art = Image.open(ART).convert("RGBA")
    art = art.resize((int(art.width * scale), int(art.height * scale)), Image.LANCZOS)
    hero = Image.new("RGBA", (art.width + HERO_PAD * 2, art.height + HERO_PAD * 2), (0, 0, 0, 0))
    hero.alpha_composite(art, (HERO_PAD, HERO_PAD))
    if not glow:
        return hero
    g = Image.new("RGBA", hero.size, (255, 50, 20, 0))
    g.putalpha(hero.split()[3].filter(ImageFilter.MaxFilter(9)).filter(ImageFilter.GaussianBlur(16)).point(lambda v: int(v * 0.8)))
    return Image.alpha_composite(g, hero)


def grade(im, red=1.12, dark=0.8):
    a = np.asarray(ImageEnhance.Contrast(im).enhance(1.2)).astype(np.float32) / 255.0
    a[..., 0] = np.clip(a[..., 0] * red + 0.02, 0, 1)
    a[..., 1] *= 0.85
    a[..., 2] *= 0.75
    yy, xx = np.mgrid[0:H, 0:W]
    a *= (1.0 - dark * np.clip(((xx - W / 2) / (W * 0.8)) ** 2 + ((yy - H * 0.5) / (H * 0.65)) ** 2, 0, 1))[..., None]
    return Image.fromarray((np.clip(a, 0, 1) * 255).astype(np.uint8)).convert("RGBA")


def text_img(s, size, fill, font=ANTON, stroke=None, glow=None, rot=0.0):
    f = ImageFont.truetype(font, size)
    stroke = stroke if stroke is not None else max(4, size // 11)
    d = ImageDraw.Draw(Image.new("RGBA", (1, 1)))
    box = d.textbbox((0, 0), s, font=f, stroke_width=stroke)
    t = Image.new("RGBA", (box[2] - box[0] + 90, box[3] - box[1] + 90), (0, 0, 0, 0))
    ImageDraw.Draw(t).text((45 - box[0], 45 - box[1]), s, font=f, fill=fill, stroke_width=stroke, stroke_fill=(10, 4, 2))
    if glow:
        g = Image.new("RGBA", t.size, glow)
        g.putalpha(t.split()[3].filter(ImageFilter.GaussianBlur(16)))
        t = Image.alpha_composite(g, t)
    if rot:
        t = t.rotate(rot, expand=True, resample=Image.BICUBIC)
    return t


def paste_center(canvas, t, cx, cy):
    canvas.alpha_composite(t, (int(cx - t.width / 2), int(cy - t.height / 2)))


# ---------------------------------------------------------------- shots
spec = {"fps": FPS, "width": W, "height": H, "shots": [], "texts": [], "images": [], "sfx": [], "scene_effects": [], "music_tracks": []}
cursor = 0.0
for i, s in enumerate(SHOTS):
    redo = not os.environ.get("SKIP_SHOTS") or str(i) in os.environ.get("REDO", "").split(",")
    d = make_shot(i, s) if redo else (s[1] - s[0]) / s[2]
    spec["shots"].append({"file": f"shot_{i:02d}.mp4", "start": round(cursor, 3), "dur": round(d, 3)})
    cursor += d
body_end = cursor

# ---------------------------------------------------------------- end card
# Heavy blur + desaturation: only the mood of the battlefield remains, no HUD (HP bars).
pile = grade(frame_at(63.0, os.path.join(OUT, "_pile.png")), dark=0.9).filter(ImageFilter.GaussianBlur(16))
pile = ImageEnhance.Brightness(ImageEnhance.Color(pile).enhance(0.15)).enhance(0.5)
card = pile.copy()
hero = hero_layer(0.95)
card.alpha_composite(hero, ((W - hero.width) // 2, H - hero.height + 120 + HERO_PAD))
shade = Image.new("RGBA", (W, H), (0, 0, 0, 0))
sd = ImageDraw.Draw(shade)
for y in range(H):
    v = max(0.0, (y - H * 0.42) / (H * 0.58))
    sd.line([(0, y), (W, y)], fill=(0, 0, 0, int(225 * min(1.0, v * 1.4))))
card.alpha_composite(shade)
card.convert("RGB").save(os.path.join(OUT, "_endcard.png"))
run(["ffmpeg", "-v", "error", "-y", "-loop", "1", "-i", os.path.join(OUT, "_endcard.png"), "-f", "lavfi", "-i", "anullsrc=r=48000:cl=stereo",
     "-filter_complex", f"[0:v]scale={W * 2}:{H * 2},zoompan=z='1.0+0.06*on/{int(END_DUR * FPS)}':x='iw/2-iw/zoom/2':y='ih/2-ih/zoom/2':d=1:s={W}x{H}:fps={FPS},fade=t=in:st=0:d=0.25[v]",
     "-map", "[v]", "-map", "1:a", "-t", str(END_DUR), "-c:v", "libx264", "-preset", "medium", "-crf", "16", "-pix_fmt", "yuv420p",
     "-c:a", "aac", "-ar", "48000", os.path.join(OUT, "endcard.mp4")])
spec["shots"].append({"file": "endcard.mp4", "start": round(cursor, 3), "dur": END_DUR})
total = cursor + END_DUR

# ---------------------------------------------------------------- texts
WHITE, RED, YEL, GOLD, BONE = [1, 1, 1], [1, 0.2, 0.13], [1, 0.84, 0.25], [1, 0.86, 0.55], [0.94, 0.86, 0.7]
burn = []  # (png, start, dur, cy) for the preview


def text(s, start, dur, y, size, color, px, font="anton", intro=None, outro=None, shadow="#000000", rot=0.0, glow=None):
    font_file, font_name, font_path = ("Anton-Regular.ttf", "Anton", ANTON) if font == "anton" else ("PirataOne-Regular.ttf", "Pirata One", PIRATA)
    d = {"text": s, "start": round(start, 3), "dur": round(dur, 3), "y": y, "size": size, "color": color,
         "font_file": font_file, "font_name": font_name, "shadow": shadow}
    if intro:
        d["intro"], d["intro_dur"] = intro, 0.25
    if outro:
        d["outro"], d["outro_dur"] = outro, 0.2
    spec["texts"].append(d)
    png = os.path.join(OUT, f"_t{len(burn):02d}.png")
    text_img(s, px, tuple(int(c * 255) for c in color), font_path, glow=glow, rot=rot).save(png)
    burn.append((png, start, dur, y))


t_hook_end = spec["shots"][2]["start"]
# Hook: on screen from the very first frame, so any frame works as the Shorts thumbnail.
text("1 HERO", 0.0, t_hook_end, 300, 30, WHITE, 230, rot=-3)
text("VS 22 OGRES", 0.0, t_hook_end, 520, 22, RED, 150, shadow="#ff3010", rot=-3, glow=(255, 60, 0, 190))
text("NO ARMY. NO HELP.", spec["shots"][1]["start"], spec["shots"][1]["dur"], 1500, 14, YEL, 96, intro="Fade_In")
# Kill counter, one segment per value.
count_start = spec["shots"][2]["start"]
events = []
# the count already reached when each later shot starts (kills between shots)
for i, s in enumerate(SHOTS[2:], start=2):
    events.append((out_time(i, s[0]) + 0.001, max([n for (t, n) in kills if t <= s[0]] + [0])))
for k, (src_t, n) in enumerate(kills):
    for i, s in enumerate(SHOTS):
        if s[0] <= src_t < s[1]:
            events.append((out_time(i, src_t), n))
            break
values = [(count_start, max([n for (t, n) in events if t <= count_start] + [kills[0][1] if kills[0][0] < SHOTS[2][0] else 0]))]
for t, n in sorted(events):
    if t > count_start and n > values[-1][1]:
        if t - values[-1][0] < 0.15 and len(values) > 1:
            values[-1] = (values[-1][0], n)  # simultaneous kills: jump straight to the total
        else:
            values.append((t, n))
counter_end = body_end
for k, (t, n) in enumerate(values):
    end = values[k + 1][0] if k + 1 < len(values) else counter_end
    final = n == 22
    text(f"KILLS {n} / 22", t, end - t, 1640, 13 if not final else 16, GOLD if not final else YEL, 92 if not final else 120,
         intro=None)
s7 = spec["shots"][6]
text("TRIPLE KILL!", out_time(6, 43.1), s7["start"] + s7["dur"] - out_time(6, 43.1), 560, 20, YEL, 150, intro="Fade_In", rot=-4, glow=(255, 150, 0, 170))
s8 = spec["shots"][7]
text("HP 30%...", s8["start"], s8["dur"], 520, 20, RED, 150, intro="Typewriter", glow=(255, 0, 0, 160))
text("SHE'S NOT GONNA MAKE IT", s8["start"] + 0.6, s8["dur"] - 0.6, 700, 12, WHITE, 82)
s10 = spec["shots"][9]
text("LAST ONE...", s10["start"], spec["shots"][10]["start"] + 0.4 - s10["start"], 560, 18, WHITE, 140)
s12 = spec["shots"][11]
text("SHE ACTUALLY DID IT", s12["start"], s12["dur"], 470, 18, YEL, 128, intro="Fade_In", glow=(255, 160, 0, 150))
e = spec["shots"][12]["start"]
text("ONLY ONE HERO", e + 0.15, END_DUR - 0.15, 1180, 26, BONE, 190, font="pirata", intro="Blur", shadow="#ff3010", glow=(255, 40, 0, 150))
text("COULD YOUR HERO SURVIVE THIS?", e + 0.6, END_DUR - 0.6, 1390, 11, WHITE, 74, intro="Fade_In")
text("WISHLIST ON STEAM", e + 1.1, END_DUR - 1.1, 1560, 16, YEL, 110, intro="Fade_In", glow=(255, 150, 0, 150))

# ---------------------------------------------------------------- audio
run(["ffmpeg", "-v", "error", "-y", "-ss", "33.0", "-t", f"{total:.2f}", "-i", MUSIC,
     "-af", f"afade=t=out:st={total - 1.6:.2f}:d=1.6", "-c:a", "libmp3lame", "-b:a", "256k", os.path.join(OUT, "music_blackmoor_colossus.mp3")])
spec["music_tracks"].append({"file": "music_blackmoor_colossus.mp3", "start": 0.0, "volume": 0.7})
spec["music"] = spec["music_tracks"][0]
for f, t, v in [("hit_heavy_3.ogg", out_time(0, 6.40) - 0.03, 0.9), ("ogre_roar_1.ogg", spec["shots"][1]["start"] + 0.05, 0.7),
                ("death_major_2.ogg", out_time(10, 60.8), 0.8), ("level_up.ogg", s12["start"] + 0.1, 0.6)]:
    shutil.copy(SFX + f, os.path.join(OUT, f))
    spec["sfx"].append({"file": f, "start": round(t, 3), "volume": v})
spec["raw"] = ["Anton-Regular.ttf", "PirataOne-Regular.ttf", "cover.jpg"]
spec["credits"] = "Music: \"Blackmoor Colossus\" by Matthew Pablo (CC-BY 3.0, opengameart.org). Fonts: Anton, Pirata One (SIL OFL)."
json.dump(spec, open(os.path.join(OUT, "spec.json"), "w"), indent=1)

# ---------------------------------------------------------------- cover
bg = grade(frame_at(6.6, os.path.join(OUT, "_cover_bg.png")))
hero = hero_layer(0.78)
bg.alpha_composite(hero, (-170 - HERO_PAD, H - hero.height + 40 + HERO_PAD))
top = Image.new("RGBA", (W, H), (0, 0, 0, 0))
td = ImageDraw.Draw(top)
for y in range(int(H * 0.36)):
    td.line([(0, y), (W, y)], fill=(0, 0, 0, int(200 * (1 - y / (H * 0.36)) ** 1.4)))
for y in range(int(H * 0.8), H):
    td.line([(0, y), (W, y)], fill=(0, 0, 0, int(220 * ((y - H * 0.8) / (H * 0.2)) ** 1.3)))
bg.alpha_composite(top)
paste_center(bg, text_img("1 HERO", 250, (255, 255, 255), rot=-3), W / 2, 230)
paste_center(bg, text_img("VS 22 OGRES", 160, (255, 50, 34), glow=(255, 60, 0, 200), rot=-3), W / 2, 470)
paste_center(bg, text_img("IMPOSSIBLE?", 140, (255, 214, 64), glow=(255, 140, 0, 160), rot=5), W * 0.6, 1420)
# arrow towards the horde
arrow = Image.new("RGBA", (300, 300), (0, 0, 0, 0))
ad = ImageDraw.Draw(arrow)
ad.line([(40, 260), (230, 70)], fill=(10, 4, 2), width=46)
ad.polygon([(270, 30), (150, 70), (230, 150)], fill=(10, 4, 2))
ad.line([(48, 252), (226, 74)], fill=(255, 40, 30), width=28)
ad.polygon([(256, 44), (170, 76), (224, 130)], fill=(255, 40, 30))
bg.alpha_composite(arrow, (560, 1040))
paste_center(bg, text_img("ONLY ONE HERO", 110, (240, 214, 160), PIRATA, glow=(255, 40, 0, 140)), W / 2, 1790)
bg.convert("RGB").save(os.path.join(OUT, "cover.jpg"), quality=94)

# ---------------------------------------------------------------- burned-in preview
listfile = os.path.join(OUT, "_concat.txt")
open(listfile, "w").write("".join(f"file '{x['file']}'\n" for x in spec["shots"]))
run(["ffmpeg", "-v", "error", "-y", "-f", "concat", "-safe", "0", "-i", listfile, "-c", "copy", os.path.join(OUT, "_body.mp4")])
inputs = ["-i", os.path.join(OUT, "_body.mp4"), "-i", os.path.join(OUT, "music_blackmoor_colossus.mp3")]
for f in spec["sfx"]:
    inputs += ["-i", os.path.join(OUT, f["file"])]
for png, *_ in burn:
    inputs += ["-loop", "1", "-i", png]
chain, last = [], "[0:v]"
base = 2 + len(spec["sfx"])
for k, (png, st, du, cy) in enumerate(burn):
    idx = base + k
    chain.append(f"[{idx}:v]format=rgba,fade=t=in:st={st:.3f}:d=0.12:alpha=1,trim=0:{total:.3f}[t{k}]")
    chain.append(f"{last}[t{k}]overlay=x=(W-w)/2:y={cy}-h/2:enable='between(t,{st:.3f},{st + du:.3f})'[v{k}]")
    last = f"[v{k}]"
mix = [f"[0:a]volume=1.0[ga]", f"[1:a]volume=0.7[ma]"]
labels = ["[ga]", "[ma]"]
for k, f in enumerate(spec["sfx"]):
    ms = int(f["start"] * 1000)
    mix.append(f"[{2 + k}:a]adelay={ms}|{ms},volume={f['volume']}[s{k}]")
    labels.append(f"[s{k}]")
mix.append(f"{''.join(labels)}amix=inputs={len(labels)}:normalize=0,alimiter=limit=0.95[aout]")
run(["ffmpeg", "-v", "error", "-y", *inputs, "-filter_complex", ";".join(chain + mix), "-map", last, "-map", "[aout]",
     "-t", f"{total:.3f}", "-c:v", "libx264", "-preset", "medium", "-crf", "18", "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "192k",
     "-movflags", "+faststart", os.path.join(OUT, "preview.mp4")])
print("total %.2f s, %d shots, %d texts" % (total, len(spec["shots"]), len(spec["texts"])))
