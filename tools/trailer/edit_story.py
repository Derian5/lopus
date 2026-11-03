"""20 s vertical story short: seven heroes rose against the king, only one will rule.
Reuses the helpers of edit_strategy.py. Story lines sit over dimmed slow-motion battle."""
import subprocess, sys, numpy as np
from PIL import Image, ImageFilter
import edit_strategy as E

W, H, FPS, SR = E.W, E.H, E.FPS, E.SR
REC = E.REC
OUT = sys.argv[1] if len(sys.argv) > 1 else "/tmp/claude-0/c/story.mp4"
MUSIC = "/tmp/claude-0/c/music/for_the_king_part.ogg"  # "For the King", Alexandr Zhelanov, CC-BY 4.0
MUSIC_START = 26.9
SFX = E.SFX

SHOTS = [
    dict(kind="story", dur=2.80, src="s_march.avi", first=20, speed=0.55, lines=["SEVEN HEROES", "ROSE AGAINST", "THE KING"], flash=False),
    dict(kind="battle", dur=1.80, src="s_march.avi", first=95, caption="THEY RAISED AN ARMY"),
    dict(kind="battle", dur=1.60, src="s_ogre.avi", first=40, shake=True, caption="AND MARCHED TO WAR"),
    dict(kind="ui", dur=1.30, src="m_shop.avi", first=5, win=((2700, 100, 1130), (2700, 180, 1040)), caption="GOLD BUYS STEEL"),
    dict(kind="battle", dur=1.70, src="s_hero.avi", first=70, caption="EVERY HERO IS A SIN"),
    dict(kind="ui", dur=1.30, src="m_field.avi", first=8, win=((980, 60, 1200), (1100, 60, 1140)), caption="PLAN YOUR WAR"),
    dict(kind="story", dur=1.80, src="s_boss.avi", first=24, speed=0.6, lines=["BUT THE CROWN", "FITS ONLY ONE"], crown=True),
    dict(kind="battle", dur=2.00, src="s_boss.avi", first=60, caption="BLOOD FOR THE THRONE"),
    dict(kind="battle", dur=1.30, src="s_ogre.avi", first=108, shake=True),
    dict(kind="story", dur=1.70, src="s_hero.avi", first=110, speed=0.6, lines=["ALLIES TODAY", "RIVALS TOMORROW"]),
    dict(kind="title", dur=2.70, src="s_boss.avi", first=105),
]


import os, json
CLIPS = os.environ.get("CLIPS_DIR", "")  # when set: one clean clip per shot (no text) + a CapCut spec


def main():
    caps = {}
    title_small = E.text_layer("CAN BE ONLY", 120, stroke=9)
    title_big = E.text_layer("ONE HERO", 220, stroke=12)
    coming = E.text_layer("COMING SOON", 70, fill=(230, 225, 215), stroke=6, glow=(120, 60, 20))
    crown = E.crown_layer()
    enc = subprocess.Popen(["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{W}x{H}", "-r", str(FPS), "-i", "-",
                            "-c:v", "libx264", "-preset", "slow", "-crf", "17", "-pix_fmt", "yuv420p", "/tmp/claude-0/c/story_video.mp4"],
                           stdin=subprocess.PIPE)
    audio_parts, cut_frames, t_frame = [], [], 0
    rng = np.random.default_rng(7)
    for s in SHOTS:
        n = int(round(s["dur"] * FPS))
        kind = s["kind"]
        speed = s.get("speed", 0.5 if kind == "title" else 1.0)
        cut_frames.append(t_frame)
        shot_index = len(cut_frames) - 1
        if CLIPS:
            enc_shot = subprocess.Popen(["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{W}x{H}", "-r", str(FPS), "-i", "-",
                                         "-c:v", "libx264", "-preset", "medium", "-crf", "18", "-pix_fmt", "yuv420p", f"{CLIPS}/shot_{shot_index:02d}_v.mp4"],
                                        stdin=subprocess.PIPE)
        count = int(np.ceil(n * speed)) + 1
        frames, k4 = E.decode(REC + s["src"], s["first"], count, E.DEC if kind == "ui" else None)
        if kind in ("ui", "battle"):
            a = E.read_audio(REC + s["src"], s["first"] / FPS, s["dur"])
        else:
            a = np.zeros((0, 2), np.float32)
        a = np.pad(a[:int(s["dur"] * SR)], ((0, max(0, int(s["dur"] * SR) - len(a))), (0, 0)))
        audio_parts.append(a * (0.5 if kind == "ui" else 1.0))
        cap = s.get("caption")
        if cap and cap not in caps:
            caps[cap] = E.text_layer(cap, 112)
        lines = []
        if s.get("lines"):
            from PIL import ImageFont, ImageDraw
            size = 150
            probe = ImageDraw.Draw(Image.new("RGBA", (10, 10)))
            for t in s["lines"]:
                while probe.textbbox((0, 0), t, font=ImageFont.truetype(E.FONT, size), stroke_width=10)[2] > W - 170:
                    size = int(size * 0.95)
            lines = [E.text_layer(t, size) for t in s["lines"]]
        for i in range(n):
            u = i / max(1, n - 1)
            fi = min(int(i * speed), len(frames) - 1)
            if kind == "ui":
                (x0, y0, w0), (x1, y1, w1) = s["win"]
                e = u * u * (3 - 2 * u)
                sc = 1.0 / k4
                f = E.window(frames[fi], (x0 + (x1 - x0) * e) * sc, (y0 + (y1 - y0) * e) * sc, (w0 + (w1 - w0) * e) * sc)
                f = np.clip((f - 0.5) * 1.08 + 0.5, 0, 1)
                f = E.zoom(f, 1.0 + 0.06 * max(0.0, 1.0 - i / 5.0) ** 2)
            else:
                f = frames[fi].astype(np.float32) / 255.0
                if kind == "title":
                    img = Image.fromarray((f * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(14))
                    f = np.asarray(img).astype(np.float32) / 255.0 * 0.42
                    f = E.zoom(f, 1.06 + 0.06 * u)
                else:
                    punch = 0.10 * max(0.0, 1.0 - i / 6.0) ** 2 if kind == "battle" else 0.0
                    sh = rng.normal(0, 10, 2) * max(0.0, 1.0 - i / 8.0) if s.get("shake") else (0, 0)
                    f = E.zoom(f, 1.0 + punch + (0.08 if kind == "story" else 0.05) * u, sh[0], sh[1])
                    f = np.clip((f - 0.5) * 1.12 + 0.5, 0, 1) * np.array([1.04, 1.0, 0.94], np.float32)
                    if kind == "story":
                        gray = f.mean(axis=2, keepdims=True)
                        f = (f * 0.7 + gray * 0.3) * 0.5
            f = f * E.VIG
            if s.get("flash", True) and i < 3:
                f = f + (1 - f) * (0.4 * (1 - i / 3.0))
            if CLIPS:
                enc_shot.stdin.write((np.clip(f, 0, 1) * 255).astype(np.uint8).tobytes())
            if cap:
                f = f * E.TOP_SHADE
                kk = min(1.0, i / 5.0)
                f = E.over(f, caps[cap], W / 2, 250, 1.3 - 0.3 * kk, kk)
            if kind == "story":
                base = 900 - (len(lines) - 1) * 95
                if s.get("crown"):
                    kk = min(1.0, i / 6.0)
                    f = E.over(f, crown, W / 2, base - 230, 1.25 - 0.25 * kk, kk)
                for li, layer in enumerate(lines):
                    kk = min(1.0, max(0.0, (i - li * 7) / 6.0))
                    f = E.over(f, layer, W / 2, base + li * 190, 1.3 - 0.3 * kk, kk)
            if kind == "title":
                k1 = min(1.0, i / 6.0)
                f = E.over(f, crown, W / 2, 560, 1.2 - 0.2 * k1, k1)
                f = E.over(f, title_small, W / 2, 800, 1.25 - 0.25 * k1, k1)
                k2 = min(1.0, max(0.0, (i - 6) / 6.0))
                f = E.over(f, title_big, W / 2, 970, 1.4 - 0.4 * k2, k2)
                k3 = min(1.0, max(0.0, (i - 24) / 10.0))
                f = E.over(f, coming, W / 2, 1210, 1.0, k3)
                if i > n - 10:
                    f = f * ((n - i) / 10.0)
            enc.stdin.write((np.clip(f, 0, 1) * 255).astype(np.uint8).tobytes())
            t_frame += 1
        print(s["src"], kind, n, flush=True)
        if CLIPS:
            enc_shot.stdin.close()
            enc_shot.wait()
            wav = f"{CLIPS}/shot_{shot_index:02d}_a.wav"
            subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", str(SR), "-ac", "2", "-i", "-", wav],
                           input=(audio_parts[-1] * 0.42).astype(np.float32).tobytes(), check=True)
            subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", f"{CLIPS}/shot_{shot_index:02d}_v.mp4", "-i", wav, "-c:v", "copy", "-c:a", "aac",
                            "-b:a", "160k", "-shortest", f"{CLIPS}/shot_{shot_index:02d}.mp4"], check=True)
            os.remove(wav)
            os.remove(f"{CLIPS}/shot_{shot_index:02d}_v.mp4")
    enc.stdin.close()
    enc.wait()
    total = int(t_frame / FPS * SR)
    game = np.concatenate(audio_parts)[:total]
    game = np.pad(game, ((0, total - len(game)), (0, 0)))
    music = E.read_audio(MUSIC, MUSIC_START, total / SR + 0.1)[:total]
    music = np.pad(music, ((0, total - len(music)), (0, 0)))
    fin, fout = int(0.4 * SR), int(1.2 * SR)
    music[:fin] *= np.linspace(0, 1, fin)[:, None]
    music[-fout:] *= np.linspace(1, 0, fout)[:, None]
    mix = music * 1.0 + game * 0.42

    def add(path, t, gain):
        x = E.read_audio(path)
        i = int(t * SR)
        x = x[:max(0, total - i)]
        mix[i:i + len(x)] += x * gain

    for c, s in zip(cut_frames, SHOTS):
        if s["kind"] == "story":
            add(SFX + "hit_club_2.ogg", c / FPS, 0.5)
    add(SFX + "ogre_roar_1.ogg", 0.3, 0.35)
    add(SFX + "battle_start.ogg", cut_frames[1] / FPS, 0.7)
    add(SFX + "battle_start.ogg", cut_frames[-1] / FPS, 0.8)
    mix = np.tanh(mix * 1.1) / np.tanh(1.1)
    mix *= 0.93 / max(1e-6, np.abs(mix).max())
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", str(SR), "-ac", "2", "-i", "-", "/tmp/claude-0/c/story_audio.wav"],
                   input=mix.astype(np.float32).tobytes(), check=True)
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", "/tmp/claude-0/c/story_video.mp4", "-i", "/tmp/claude-0/c/story_audio.wav",
                    "-c:v", "libx264", "-preset", "slow", "-crf", "20", "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "192k", "-shortest",
                    "-movflags", "+faststart", OUT], check=True)
    print("done", t_frame, [round(c / FPS, 2) for c in cut_frames])
    if CLIPS:
        spec = {"fps": FPS, "width": W, "height": H, "shots": [], "texts": [], "images": [], "sfx": []}
        for c, s in zip(cut_frames, SHOTS):
            start = c / FPS
            spec["shots"].append({"file": f"shot_{len(spec['shots']):02d}.mp4", "start": start, "dur": round(int(round(s['dur'] * FPS)) / FPS, 4)})
            dur = round(int(round(s['dur'] * FPS)) / FPS, 4)
            if s.get("caption"):
                spec["texts"].append({"text": s["caption"], "start": start, "dur": dur, "y": 250, "size": 11})
            if s["kind"] == "story":
                base = 900 - (len(s["lines"]) - 1) * 95
                spec["texts"].append({"text": "\n".join(s["lines"]), "start": start + 0.1, "dur": dur - 0.1, "y": base + (len(s["lines"]) - 1) * 95, "size": 14})
                if s.get("crown"):
                    spec["images"].append({"file": "crown.png", "start": start, "dur": dur, "y": base - 230})
            if s["kind"] == "title":
                spec["images"].append({"file": "crown.png", "start": start, "dur": dur, "y": 560})
                spec["texts"].append({"text": "CAN BE ONLY\nONE HERO", "start": start + 0.15, "dur": dur - 0.15, "y": 890, "size": 17})
                spec["texts"].append({"text": "COMING SOON", "start": start + 0.8, "dur": dur - 0.8, "y": 1210, "size": 7})
            if s["kind"] == "story":
                spec["sfx"].append({"file": "hit.ogg", "start": start, "volume": 0.5})
        spec["sfx"] += [{"file": "roar.ogg", "start": 0.3, "volume": 0.35}, {"file": "battle_start.ogg", "start": cut_frames[1] / FPS, "volume": 0.7},
                        {"file": "battle_start.ogg", "start": cut_frames[-1] / FPS, "volume": 0.8}]
        spec["music"] = {"file": "music_for_the_king.mp3", "start": 0.0}
        crown_img = (E.crown_layer() * 255).astype(np.uint8)
        Image.fromarray(crown_img).save(f"{CLIPS}/crown.png")
        json.dump(spec, open(f"{CLIPS}/spec.json", "w"), indent=1)


if __name__ == "__main__":
    main()
