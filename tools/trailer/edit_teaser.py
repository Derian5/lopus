"""Edits the 10 s vertical teaser from Godot movie-maker footage.
Frames are composed with numpy/PIL and piped to ffmpeg; audio is mixed in numpy."""
import subprocess, numpy as np, os, sys
from PIL import Image, ImageDraw, ImageFont, ImageFilter

REC = "/tmp/claude-0/c/rec/"
OUT = sys.argv[1] if len(sys.argv) > 1 else "/tmp/claude-0/c/teaser.mp4"
W, H, FPS = 1080, 1920, 30
SR = 48000
FONT = "/tmp/claude-0/proj/graphics/fonts/IMFellEnglish-Regular.ttf"
MUSIC = "/tmp/claude-0/c/music/generic_trailer.mp3"
MUSIC_START = 80.9  # the drop after the silence lands at 82.1 s -> t = 1.2 s
SFX = "/tmp/claude-0/proj/audio/sfx/"


def read_frames(path, start, count, crop=None):
    vf = []
    if crop:
        x, y, w, h = crop
        vf.append(f"crop={w}:{h}:{x}:{y}")
    vf.append(f"scale={W}:{H}:flags=lanczos")
    cmd = ["ffmpeg", "-v", "error", "-i", path, "-vf", f"select='between(n\\,{start}\\,{start + count - 1})'," + ",".join(vf),
           "-vsync", "0", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"]
    raw = subprocess.run(cmd, capture_output=True, check=True).stdout
    frames = np.frombuffer(raw, np.uint8).reshape(-1, H, W, 3)
    if len(frames) < count:
        frames = np.concatenate([frames, np.repeat(frames[-1:], count - len(frames), 0)])
    return frames[:count]


def read_audio(path, start_s=0.0, dur=None):
    cmd = ["ffmpeg", "-v", "error", "-ss", str(start_s), "-i", path]
    if dur:
        cmd += ["-t", str(dur)]
    cmd += ["-ac", "2", "-ar", str(SR), "-f", "f32le", "-"]
    return np.frombuffer(subprocess.run(cmd, capture_output=True, check=True).stdout, np.float32).reshape(-1, 2).copy()


UI = (1420, 200, 1000, 1778)
# (name, duration s, source, first source frame, crop, caption, flash at cut, speed)
SHOTS = [
    ("hook", 1.20, "r1.avi", 30, None, "THE HORDE IS COMING", False, 1.0),
    ("slam", 1.00, "r1.avi", 74, None, None, True, 1.0),
    ("army", 1.00, "r2.avi", 58, None, "LEAD YOUR ARMY", True, 1.0),
    ("pride", 0.40, "ui_hero4k.avi", 14, UI, "CHOOSE YOUR HEROES", True, 1.0),
    ("greed", 0.40, "ui_hero4k.avi", 44, UI, "CHOOSE YOUR HEROES", True, 1.0),
    ("wrath", 0.60, "ui_hero4k.avi", 74, UI, "CHOOSE YOUR HEROES", True, 1.0),
    ("burn", 0.45, "r2.avi", 100, None, "BURN", True, 1.0),
    ("summon", 0.65, "r1.avi", 152, None, "SUMMON", True, 1.0),
    ("conquer", 1.10, "r1.avi", 120, None, "CONQUER", True, 1.0),
    ("brawl", 1.15, "r2.avi", 138, None, None, True, 1.0),
    ("title", 2.05, "r1.avi", 176, None, None, True, 0.5),
]


def text_layer(text, size, fill=(243, 217, 160), stroke=10, glow=(255, 140, 40)):
    font = ImageFont.truetype(FONT, size)
    img = Image.new("RGBA", (W, int(size * 1.6)), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    bbox = d.textbbox((0, 0), text, font=font, stroke_width=stroke)
    while bbox[2] - bbox[0] > W - 170:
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
    region = frame[fy0:fy1, fx0:fx1]
    frame[fy0:fy1, fx0:fx1] = region * (1 - a) + l[..., :3] * a
    return frame


def zoom(frame, z, cx=0.5, cy=0.5, dx=0.0, dy=0.0):
    if abs(z - 1.0) < 1e-3 and dx == 0 and dy == 0:
        return frame
    im = Image.fromarray((np.clip(frame, 0, 1) * 255).astype(np.uint8))
    w, h = W / z, H / z
    x0 = cx * W - w / 2 + dx
    y0 = cy * H - h / 2 + dy
    im = im.transform((W, H), Image.EXTENT, (x0, y0, x0 + w, y0 + h), Image.BILINEAR)
    return np.asarray(im).astype(np.float32) / 255.0


def vignette():
    y, x = np.mgrid[0:H, 0:W]
    r = np.sqrt(((x - W / 2) / (W / 2)) ** 2 + ((y - H / 2) / (H / 2)) ** 2)
    return np.clip(1.0 - 0.45 * np.clip(r - 0.55, 0, 1) ** 1.4, 0, 1)[..., None].astype(np.float32)


VIG = vignette()
_y = np.arange(H, dtype=np.float32)[:, None, None]
TOP_SHADE = (1.0 - 0.6 * np.clip(1.0 - (_y - 120) / 380.0, 0, 1)).astype(np.float32)
title_big = text_layer("ONE HERO", 220, stroke=12)
title_small = text_layer("CAN BE ONLY", 120, stroke=9)
coming = text_layer("COMING SOON", 70, fill=(230, 225, 215), stroke=6, glow=(120, 60, 20))
captions = {}

enc = subprocess.Popen(["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{W}x{H}", "-r", str(FPS), "-i", "-",
                        "-c:v", "libx264", "-preset", "slow", "-crf", "17", "-pix_fmt", "yuv420p", "/tmp/claude-0/c/teaser_video.mp4"],
                       stdin=subprocess.PIPE)
import json
CLIPS = os.environ.get("CLIPS_DIR", "")  # when set: clean per-shot clips + spec.json for a CapCut draft
audio_parts = []
t_frame = 0
rng = np.random.default_rng(3)
cut_frames = []
for name, dur, src, first, crop, caption, flash, speed in SHOTS:
    n = int(round(dur * FPS))
    src_count = int(np.ceil(n * speed)) + 1
    frames = read_frames(REC + src, first, src_count, crop).astype(np.float32) / 255.0
    cut_frames.append(t_frame)
    shot_index = len(cut_frames) - 1
    if CLIPS:
        enc_shot = subprocess.Popen(["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{W}x{H}", "-r", str(FPS), "-i", "-",
                                     "-c:v", "libx264", "-preset", "medium", "-crf", "18", "-pix_fmt", "yuv420p", f"{CLIPS}/shot_{shot_index:02d}_v.mp4"],
                                    stdin=subprocess.PIPE)
    # Source audio for the shot (game sounds), at source speed.
    a = read_audio(REC + src, first / FPS, src_count / FPS)
    if speed != 1.0:
        a = np.zeros((int(dur * SR), 2), np.float32)
    a = a[:int(dur * SR)]
    if len(a) < int(dur * SR):
        a = np.concatenate([a, np.zeros((int(dur * SR) - len(a), 2), np.float32)])
    audio_parts.append(a)
    if caption and caption not in captions:
        captions[caption] = text_layer(caption, 150 if len(caption) < 10 else 112)
    first_cap_frame = None
    for i in range(n):
        f = frames[min(int(i * speed), len(frames) - 1)]
        u = i / max(1, n - 1)
        if name == "title":
            img = Image.fromarray((f * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(14))
            f = np.asarray(img).astype(np.float32) / 255.0 * 0.45
            f = zoom(f, 1.06 + 0.06 * u)
        else:
            # Punch-in at the cut, then a slow push.
            punch = 0.10 * max(0.0, 1.0 - i / 6.0) ** 2
            z = 1.0 + punch + 0.05 * u
            sh = (rng.normal(0, 10, 2) * max(0.0, 1.0 - i / 8.0)) if name in ("slam", "conquer") else (0, 0)
            f = zoom(f, z, dx=sh[0], dy=sh[1])
            if name == "hook":
                gray = f.mean(axis=2, keepdims=True)
                f = (f * 0.75 + gray * 0.25) * (0.85 + 0.2 * u)
            # Warm contrast grade.
            f = np.clip((f - 0.5) * 1.12 + 0.5, 0, 1) * np.array([1.04, 1.0, 0.94], np.float32)
        f = f * VIG
        if flash and i < 3:
            f = f + (1 - f) * (0.4 * (1 - i / 3.0))
        if caption:
            f = f * TOP_SHADE
        if CLIPS:
            clean = f
            if name == "title" and i > n - 8:
                clean = f * ((n - i) / 8.0)
            enc_shot.stdin.write((np.clip(clean, 0, 1) * 255).astype(np.uint8).tobytes())
        if caption:
            cap = captions[caption]
            k = min(1.0, i / 4.0) if (name not in ("greed", "wrath") ) else 1.0
            sc = 1.35 - 0.35 * k
            f = over(f, cap, W / 2, 260, sc, k)
        if name == "title":
            k1 = min(1.0, i / 5.0)
            f = over(f, title_small, W / 2, 760, 1.25 - 0.25 * k1, k1)
            k2 = min(1.0, max(0.0, (i - 4) / 5.0))
            f = over(f, title_big, W / 2, 930, 1.4 - 0.4 * k2, k2)
            k3 = min(1.0, max(0.0, (i - 22) / 8.0))
            f = over(f, coming, W / 2, 1180, 1.0, k3)
            if i > n - 8:
                f = f * ((n - i) / 8.0)
        enc.stdin.write((np.clip(f, 0, 1) * 255).astype(np.uint8).tobytes())
        t_frame += 1
    print(name, n, flush=True)
    if CLIPS:
        enc_shot.stdin.close()
        enc_shot.wait()
        wav = f"{CLIPS}/shot_{shot_index:02d}_a.wav"
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", str(SR), "-ac", "2", "-i", "-", wav],
                       input=np.pad(audio_parts[-1] * 0.55, ((0, max(0, int(n / FPS * SR) - len(audio_parts[-1]))), (0, 0)))[:int(n / FPS * SR)].astype(np.float32).tobytes(), check=True)
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", f"{CLIPS}/shot_{shot_index:02d}_v.mp4", "-i", wav, "-c:v", "copy", "-c:a", "aac",
                        "-b:a", "160k", f"{CLIPS}/shot_{shot_index:02d}.mp4"], check=True)
        os.remove(wav)
        os.remove(f"{CLIPS}/shot_{shot_index:02d}_v.mp4")
enc.stdin.close()
enc.wait()

# Audio: music + game sounds + extra impacts on the big hits.
total = int(t_frame / FPS * SR)
game = np.concatenate(audio_parts)[:total]
game = np.pad(game, ((0, total - len(game)), (0, 0)))
music = read_audio(MUSIC, MUSIC_START, total / SR + 0.1)[:total]
music = np.pad(music, ((0, total - len(music)), (0, 0)))
fade = int(0.7 * SR)
music[-fade:] *= np.linspace(1, 0, fade)[:, None]
mix = music * 0.9 + game * 0.55


def add(path, t, gain):
    s = read_audio(path)
    i = int(t * SR)
    s = s[:max(0, total - i)]
    mix[i:i + len(s)] += s * gain


add(SFX + "hit_club_1.ogg", 1.2, 0.9)
add(SFX + "ogre_roar_2.ogg", 0.2, 0.6)
add(SFX + "hit_club_3.ogg", cut_frames[8] / FPS, 0.8)
add(SFX + "battle_start.ogg", cut_frames[10] / FPS, 0.9)
mix = np.tanh(mix * 1.1) / np.tanh(1.1)
mix *= 0.93 / max(1e-6, np.abs(mix).max())
subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", str(SR), "-ac", "2", "-i", "-", "/tmp/claude-0/c/teaser_audio.wav"],
               input=mix.astype(np.float32).tobytes(), check=True)
subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", "/tmp/claude-0/c/teaser_video.mp4", "-i", "/tmp/claude-0/c/teaser_audio.wav",
                "-c:v", "copy", "-c:a", "aac", "-b:a", "192k", "-shortest", "-movflags", "+faststart", OUT], check=True)
print("done", t_frame, "frames ->", OUT)
if CLIPS:
    spec = {"fps": FPS, "width": W, "height": H, "shots": [], "texts": [], "images": [], "sfx": []}
    for c, (name, dur, src, first, crop, caption, flash, speed) in zip(cut_frames, SHOTS):
        d = int(round(dur * FPS)) / FPS
        start = c / FPS
        spec["shots"].append({"file": f"shot_{len(spec['shots']):02d}.mp4", "start": start, "dur": d})
        if caption:
            # Repeated captions (the three hero cards) become one text across those shots.
            if spec["texts"] and spec["texts"][-1]["text"] == caption and abs(spec["texts"][-1]["start"] + spec["texts"][-1]["dur"] - start) < 0.02:
                spec["texts"][-1]["dur"] = round(spec["texts"][-1]["dur"] + d, 4)
            else:
                spec["texts"].append({"text": caption, "start": start, "dur": d, "y": 260, "size": 15 if len(caption) < 10 else 11})
        if name == "title":
            spec["texts"].append({"text": "CAN BE ONLY", "start": start, "dur": d, "y": 760, "size": 12})
            spec["texts"].append({"text": "ONE HERO", "start": start + 4 / FPS, "dur": d - 4 / FPS, "y": 930, "size": 22})
            spec["texts"].append({"text": "COMING SOON", "start": start + 22 / FPS, "dur": d - 22 / FPS, "y": 1180, "size": 7})
    spec["sfx"] = [{"file": "hit_club_1.ogg", "start": 1.2, "volume": 0.9}, {"file": "ogre_roar_2.ogg", "start": 0.2, "volume": 0.6},
                   {"file": "hit_club_3.ogg", "start": cut_frames[8] / FPS, "volume": 0.8}, {"file": "battle_start.ogg", "start": cut_frames[10] / FPS, "volume": 0.9}]
    spec["music"] = {"file": "music_generic_trailer.mp3", "start": 0.0, "volume": 0.9}
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-ss", str(MUSIC_START), "-t", str(t_frame / FPS), "-i", MUSIC, "-af",
                    f"afade=t=out:st={t_frame / FPS - 0.7}:d=0.7", "-b:a", "192k", f"{CLIPS}/music_generic_trailer.mp3"], check=True)
    for f in ("hit_club_1.ogg", "ogre_roar_2.ogg", "hit_club_3.ogg", "battle_start.ogg"):
        subprocess.run(["cp", SFX + f, CLIPS], check=True)
    json.dump(spec, open(f"{CLIPS}/spec.json", "w"), indent=1)
