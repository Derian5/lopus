"""10 s vertical teaser about management and strategy (same style as edit_teaser.py).
UI footage is 4K landscape; each shot pans a 9:16 window across it."""
import subprocess, numpy as np, sys
from PIL import Image, ImageDraw, ImageFont, ImageFilter

REC = "/tmp/claude-0/c/rec/"
OUT = sys.argv[1] if len(sys.argv) > 1 else "/tmp/claude-0/c/strategy.mp4"
W, H, FPS, SR = 1080, 1920, 30, 48000
FONT = "/tmp/claude-0/proj/graphics/fonts/IMFellEnglish-Regular.ttf"
MUSIC = "/tmp/claude-0/c/music/battle_march.mp3"  # PlayOnLoop "Battle March", CC-BY 3.0
SFX = "/tmp/claude-0/proj/audio/sfx/"
DEC = 2880  # 4K footage is decoded at this width (crop coordinates below are in 4K px)


def decode(path, start, count, width=None):
    vf = f"select='between(n\\,{start}\\,{start + count - 1})'"
    probe = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v", "-show_entries", "stream=width,height", "-of", "csv=p=0", path],
                           capture_output=True, text=True).stdout.strip().split(",")
    sw, sh = int(probe[0]), int(probe[1])
    if width and sw > width:
        vf += f",scale={width}:-2"
        sh = int(round(sh * width / sw / 2)) * 2
        sw = width
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-vf", vf, "-vsync", "0", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"],
                         capture_output=True, check=True).stdout
    frames = np.frombuffer(raw, np.uint8).reshape(-1, sh, sw, 3)
    if len(frames) < count:
        frames = np.concatenate([frames, np.repeat(frames[-1:], count - len(frames), 0)])
    return frames[:count], (3840 / sw if sw in (DEC,) else 1.0)


def read_audio(path, start_s=0.0, dur=None):
    cmd = ["ffmpeg", "-v", "error", "-ss", str(start_s), "-i", path]
    if dur:
        cmd += ["-t", str(dur)]
    cmd += ["-ac", "2", "-ar", str(SR), "-f", "f32le", "-"]
    return np.frombuffer(subprocess.run(cmd, capture_output=True, check=True).stdout, np.float32).reshape(-1, 2).copy()


def text_layer(text, size, fill=(243, 217, 160), stroke=10, glow=(255, 140, 40), width_limit=W - 170):
    font = ImageFont.truetype(FONT, size)
    img = Image.new("RGBA", (W, int(size * 1.6)), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    bbox = d.textbbox((0, 0), text, font=font, stroke_width=stroke)
    while bbox[2] - bbox[0] > width_limit:
        size = int(size * 0.92)
        font = ImageFont.truetype(FONT, size)
        bbox = d.textbbox((0, 0), text, font=font, stroke_width=stroke)
    x = (W - (bbox[2] - bbox[0])) // 2 - bbox[0]
    y = (img.height - (bbox[3] - bbox[1])) // 2 - bbox[1]
    g = Image.new("RGBA", img.size, (0, 0, 0, 0))
    ImageDraw.Draw(g).text((x, y), text, font=font, fill=glow + (200,), stroke_width=stroke + 6, stroke_fill=glow + (160,))
    g = g.filter(ImageFilter.GaussianBlur(18))
    img.alpha_composite(g)
    ImageDraw.Draw(img).text((x, y), text, font=font, fill=fill + (255,), stroke_width=stroke, stroke_fill=(12, 6, 4, 255))
    return np.asarray(img).astype(np.float32) / 255.0


def crown_layer(size=260):
    img = Image.new("RGBA", (W, size + 80), (0, 0, 0, 0))
    cx, top = W // 2, 40
    w, h = size * 1.3, size * 0.75
    pts = [(cx - w / 2, top + h), (cx - w / 2, top + h * 0.25), (cx - w / 4, top + h * 0.6), (cx, top), (cx + w / 4, top + h * 0.6),
           (cx + w / 2, top + h * 0.25), (cx + w / 2, top + h)]
    glow = Image.new("RGBA", img.size, (0, 0, 0, 0))
    ImageDraw.Draw(glow).polygon(pts, fill=(255, 140, 40, 200))
    glow = glow.filter(ImageFilter.GaussianBlur(22))
    img.alpha_composite(glow)
    d = ImageDraw.Draw(img)
    d.polygon(pts, fill=(226, 180, 104, 255), outline=(20, 10, 4, 255), width=8)
    d.rectangle((cx - w / 2, top + h, cx + w / 2, top + h + size * 0.16), fill=(200, 150, 80, 255), outline=(20, 10, 4, 255), width=8)
    for px in (cx - w / 2, cx, cx + w / 2):
        py = top + (0 if px == cx else h * 0.25)
        d.ellipse((px - 16, py - 16, px + 16, py + 16), fill=(180, 40, 30, 255), outline=(20, 10, 4, 255), width=5)
    return np.asarray(img).astype(np.float32) / 255.0


def over(frame, layer, cx, cy, scale=1.0, alpha=1.0):
    if scale != 1.0:
        im = Image.fromarray((layer * 255).astype(np.uint8))
        im = im.resize((max(1, int(im.width * scale)), max(1, int(im.height * scale))), Image.BILINEAR)
        layer = np.asarray(im).astype(np.float32) / 255.0
    h, w = layer.shape[:2]
    x0, y0 = int(cx - w / 2), int(cy - h / 2)
    fx0, fy0, fx1, fy1 = max(0, x0), max(0, y0), min(W, x0 + w), min(H, y0 + h)
    if fx1 <= fx0 or fy1 <= fy0:
        return frame
    l = layer[fy0 - y0:fy1 - y0, fx0 - x0:fx1 - x0]
    a = l[..., 3:4] * alpha
    frame[fy0:fy1, fx0:fx1] = frame[fy0:fy1, fx0:fx1] * (1 - a) + l[..., :3] * a
    return frame


def window(img, x, y, w):
    """Crops a 9:16 window (x, y, w in the image's own px) and scales it to W x H."""
    h = w * 16 / 9
    im = Image.fromarray(img)
    return np.asarray(im.transform((W, H), Image.EXTENT, (x, y, x + w, y + h), Image.BICUBIC)).astype(np.float32) / 255.0


def zoom(frame, z, dx=0.0, dy=0.0):
    if abs(z - 1.0) < 1e-3 and dx == 0 and dy == 0:
        return frame
    im = Image.fromarray((np.clip(frame, 0, 1) * 255).astype(np.uint8))
    w, h = W / z, H / z
    x0, y0 = W / 2 - w / 2 + dx, H / 2 - h / 2 + dy
    return np.asarray(im.transform((W, H), Image.EXTENT, (x0, y0, x0 + w, y0 + h), Image.BILINEAR)).astype(np.float32) / 255.0


y_, x_ = np.mgrid[0:H, 0:W]
r_ = np.sqrt(((x_ - W / 2) / (W / 2)) ** 2 + ((y_ - H / 2) / (H / 2)) ** 2)
VIG = np.clip(1.0 - 0.45 * np.clip(r_ - 0.55, 0, 1) ** 1.4, 0, 1)[..., None].astype(np.float32)
TOP_SHADE = (1.0 - 0.62 * np.clip(1.0 - (np.arange(H, dtype=np.float32)[:, None, None] - 120) / 380.0, 0, 1)).astype(np.float32)

# Shot list. kind: "ui" (4K landscape, pan window (x0,y0,w0)->(x1,y1,w1) in 4K px),
# "battle" (portrait footage), "card" (interstitial over a blurred battle frame).
SHOTS = [
    dict(kind="card", dur=0.70, src="r2.avi", first=120, lines=["SEVEN HEROES"], flash=False),
    dict(kind="card", dur=0.70, src="r1.avi", first=130, lines=["ONE CROWN"], crown=True),
    dict(kind="ui", dur=0.75, src="m_shop.avi", first=5, win=((2700, 100, 1130), (2700, 160, 1060)), caption="ARM YOUR HEROES"),
    dict(kind="ui", dur=0.35, src="m_shop.avi", first=40, win=((440, 60, 1050), (480, 80, 1000)), caption="ARM YOUR HEROES"),
    dict(kind="ui", dur=0.70, src="m_field.avi", first=10, win=((980, 60, 1200), (1080, 60, 1150)), caption="POSITION YOUR ARMY"),
    dict(kind="card", dur=0.35, src="r2.avi", first=150, lines=["ONLY ONE"]),
    dict(kind="ui", dur=0.70, src="m_ability.avi", first=26, win=((1900, 160, 1000), (2050, 220, 920)), caption="CHOOSE YOUR POWER"),
    dict(kind="ui", dur=0.70, src="m_encounter.avi", first=12, win=None, caption="PICK YOUR BATTLES"),
    dict(kind="card", dur=0.35, src="r1.avi", first=160, lines=["WILL BE KING"], crown=True),
    dict(kind="battle", dur=0.35, src="r1.avi", first=74, shake=True),
    dict(kind="battle", dur=0.70, src="r2.avi", first=100),
    dict(kind="ui", dur=0.70, src="m_stats.avi", first=8, win=((60, 20, 1200), (2500, 20, 1200)), caption="STUDY EVERY BATTLE"),
    dict(kind="ui", dur=0.70, src="m_stats.avi", first=52, win=((0, 40, 1200), (400, 40, 1150)), caption="PLAN EVERY MOVE"),
    dict(kind="battle", dur=0.75, src="r1.avi", first=120, shake=True, caption="EVERY CHOICE MATTERS"),
    dict(kind="title", dur=1.50, src="r1.avi", first=176),
]


def main(encounter_win):
    for s in SHOTS:
        if s["src"] == "m_encounter.avi" and s["win"] is None:
            s["win"] = encounter_win
    caps = {}
    title_small = text_layer("CAN BE ONLY", 120, stroke=9)
    title_big = text_layer("ONE HERO", 220, stroke=12)
    coming = text_layer("COMING SOON", 70, fill=(230, 225, 215), stroke=6, glow=(120, 60, 20))
    crown = crown_layer()
    enc = subprocess.Popen(["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{W}x{H}", "-r", str(FPS), "-i", "-",
                            "-c:v", "libx264", "-preset", "slow", "-crf", "17", "-pix_fmt", "yuv420p", "/tmp/claude-0/c/strategy_video.mp4"],
                           stdin=subprocess.PIPE)
    audio_parts, cut_frames, t_frame = [], [], 0
    rng = np.random.default_rng(5)
    for s in SHOTS:
        n = int(round(s["dur"] * FPS))
        kind = s["kind"]
        cut_frames.append(t_frame)
        count = n if kind != "title" else n // 2 + 1
        frames, k4 = decode(REC + s["src"], s["first"], count + 1, DEC if kind == "ui" else None)
        a = read_audio(REC + s["src"], s["first"] / FPS, s["dur"]) if kind in ("ui", "battle") else np.zeros((0, 2), np.float32)
        a = np.pad(a[:int(s["dur"] * SR)], ((0, max(0, int(s["dur"] * SR) - len(a))), (0, 0)))
        audio_parts.append(a * (0.5 if kind == "ui" else 1.0))
        cap = s.get("caption")
        if cap and cap not in caps:
            caps[cap] = text_layer(cap, 112)
        lines = [text_layer(t, 170) for t in s.get("lines", [])]
        for i in range(n):
            u = i / max(1, n - 1)
            if kind == "ui":
                (x0, y0, w0), (x1, y1, w1) = s["win"]
                e = u * u * (3 - 2 * u)
                sc = 1.0 / k4
                f = window(frames[i], (x0 + (x1 - x0) * e) * sc, (y0 + (y1 - y0) * e) * sc, (w0 + (w1 - w0) * e) * sc)
                f = np.clip((f - 0.5) * 1.08 + 0.5, 0, 1)
            else:
                f = frames[min(i if kind != "title" else i // 2, len(frames) - 1)].astype(np.float32) / 255.0
                if kind in ("card", "title"):
                    img = Image.fromarray((f * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(16))
                    f = np.asarray(img).astype(np.float32) / 255.0 * (0.32 if kind == "card" else 0.42)
                    f = zoom(f, 1.08 + 0.06 * u)
                else:
                    punch = 0.10 * max(0.0, 1.0 - i / 6.0) ** 2
                    sh = rng.normal(0, 10, 2) * max(0.0, 1.0 - i / 8.0) if s.get("shake") else (0, 0)
                    f = zoom(f, 1.0 + punch + 0.05 * u, sh[0], sh[1])
                    f = np.clip((f - 0.5) * 1.12 + 0.5, 0, 1) * np.array([1.04, 1.0, 0.94], np.float32)
            if kind == "ui":
                punch = 0.06 * max(0.0, 1.0 - i / 5.0) ** 2
                f = zoom(f, 1.0 + punch)
            f = f * VIG
            if s.get("flash", True) and i < 3:
                f = f + (1 - f) * (0.4 * (1 - i / 3.0))
            if cap:
                f = f * TOP_SHADE
                kk = min(1.0, i / 4.0)
                f = over(f, caps[cap], W / 2, 250, 1.35 - 0.35 * kk, kk)
            if kind == "card":
                kk = min(1.0, i / 3.0)
                if s.get("crown"):
                    f = over(f, crown, W / 2, 700, 1.3 - 0.3 * kk, kk)
                for li, layer in enumerate(lines):
                    f = over(f, layer, W / 2, 960 + li * 200, 1.45 - 0.45 * kk, kk)
            if kind == "title":
                k1 = min(1.0, i / 5.0)
                f = over(f, crown, W / 2, 560, 1.2 - 0.2 * k1, k1)
                f = over(f, title_small, W / 2, 800, 1.25 - 0.25 * k1, k1)
                k2 = min(1.0, max(0.0, (i - 4) / 5.0))
                f = over(f, title_big, W / 2, 970, 1.4 - 0.4 * k2, k2)
                k3 = min(1.0, max(0.0, (i - 16) / 8.0))
                f = over(f, coming, W / 2, 1210, 1.0, k3)
                if i > n - 6:
                    f = f * ((n - i) / 6.0)
            enc.stdin.write((np.clip(f, 0, 1) * 255).astype(np.uint8).tobytes())
            t_frame += 1
        print(s["src"], kind, n, flush=True)
    enc.stdin.close()
    enc.wait()
    total = int(t_frame / FPS * SR)
    game = np.concatenate(audio_parts)[:total]
    game = np.pad(game, ((0, total - len(game)), (0, 0)))
    music = read_audio(MUSIC, 0.0, total / SR + 0.1)[:total]
    music = np.pad(music, ((0, total - len(music)), (0, 0)))
    fade = int(0.6 * SR)
    music[-fade:] *= np.linspace(1, 0, fade)[:, None]
    mix = music * 1.0 + game * 0.45

    def add(path, t, gain):
        x = read_audio(path)
        i = int(t * SR)
        x = x[:max(0, total - i)]
        mix[i:i + len(x)] += x * gain

    for c, s in zip(cut_frames, SHOTS):
        if s["kind"] == "card":
            add(SFX + "hit_club_2.ogg", c / FPS, 0.55)
    add(SFX + "battle_start.ogg", cut_frames[-1] / FPS, 0.8)
    add(SFX + "level_up.ogg", cut_frames[-1] / FPS + 0.3, 0.5)
    mix = np.tanh(mix * 1.1) / np.tanh(1.1)
    mix *= 0.93 / max(1e-6, np.abs(mix).max())
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", str(SR), "-ac", "2", "-i", "-", "/tmp/claude-0/c/strategy_audio.wav"],
                   input=mix.astype(np.float32).tobytes(), check=True)
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", "/tmp/claude-0/c/strategy_video.mp4", "-i", "/tmp/claude-0/c/strategy_audio.wav",
                    "-c:v", "libx264", "-preset", "slow", "-crf", "20", "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "192k", "-shortest",
                    "-movflags", "+faststart", OUT], check=True)
    print("done", t_frame, [round(c / FPS, 2) for c in cut_frames])


if __name__ == "__main__":
    main(((760, 120, 1200), (1880, 120, 1200)))
