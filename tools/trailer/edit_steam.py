"""60 s Steam trailer (1920x1080) for CapCut: clean per-shot clips + spec.json.
Texts, transitions and scene effects are CapCut-native; clips carry only framing, grade
and the sin-colour washes on the noble portraits. Usage: python edit_steam.py <out_dir>"""
import json, os, subprocess, sys
import numpy as np
from PIL import Image, ImageFilter

W, H, FPS, SR = 1920, 1080, 30, 48000
REC = "/tmp/claude-0/c/rec/"
ART = "/tmp/claude-0/proj/arts/v1/"
SFX = "/tmp/claude-0/proj/audio/sfx/"
MUS = "/tmp/claude-0/c/music/"
CAPSULE = "/mnt/user-data/uploads/lopus/capsule/store_capsule_main_1232x706.png"
OUT = sys.argv[1]
GOLD = [0.95, 0.83, 0.55]
IVORY = [0.94, 0.91, 0.86]

# Sin colours (the in-game hero colours), used only as light, never named.
SIN = {"Wraith": (220, 30, 30), "Pride": (140, 60, 230), "Greeth": (240, 190, 40), "Envy": (40, 190, 80),
       "Lust": (240, 90, 170), "Gluttony": (255, 130, 30), "Despair": (40, 110, 240)}
# Detail crops (x, y, w) in art pixels at the start and end of each cut (16:9 windows).
DETAIL = {"Wraith": ((60, 80, 900), (120, 120, 800)), "Pride": ((80, 40, 880), (140, 80, 780)),
          "Greeth": ((60, 0, 960), (140, 40, 820)), "Envy": ((40, 0, 940), (120, 40, 800)),
          "Lust": ((60, 120, 900), (140, 160, 780)), "Gluttony": ((20, 200, 980), (120, 240, 840)),
          "Despair": ((40, 40, 940), (140, 80, 800))}
ORDER = ["Wraith", "Pride", "Greeth", "Envy", "Lust", "Gluttony", "Despair"]

FULL = (0, 0, 3840)
BZ0, BZ1 = (0, 0, 3840), (230, 160, 3300)  # slow push into a battle

# kind: battle (1080p recording) / ui (4K) / art / end.  Times are timeline seconds.
SHOTS = []


def shot(kind, t0, t1, **kw):
    SHOTS.append(dict(kind=kind, t0=t0, t1=t1, **kw))


# ACT I - the hook and the story (music: Dark Descent)
shot("battle", 0.00, 1.80, src="t_ogre.avi", first=62, win=((420, 300, 3000), (700, 420, 2500)), transition=("White_Flash", 0.25))
shot("ui", 1.80, 4.20, src="t_menu.avi", first=40, win=((0, 0, 3840), (300, 0, 3240)), banner=True, transition=("Dissolve", 0.4))
for k, name in enumerate(ORDER):
    shot("art", 4.20 + 0.6 * k, 4.80 + 0.6 * k, art=name, transition=("Flash", 0.12) if k < 6 else ("Black_Fade", 0.3))
shot("battle", 8.40, 10.40, src="t_march.avi", first=24, win=((0, 200, 3000), (500, 260, 2800)), transition=("Horizontal_Blur", 0.25))
shot("battle", 10.40, 12.20, src="t_hero.avi", first=86, win=BZ0, win1=BZ1, transition=("Horizontal_Blur", 0.25))
shot("ui", 12.20, 14.40, src="ui_hero4k.avi", first=14, win=((700, 80, 2440), (480, 0, 2880)), transition=("Light_Beam", 0.4))
# ACT II - the systems (music: For the King)
shot("ui", 14.40, 16.60, src="m_shop.avi", first=6, win=((1050, 150, 2700), (1150, 200, 2560)), transition=("Horizontal_Blur", 0.25))
shot("battle", 16.60, 18.00, src="t_bone.avi", first=88, win=((600, 300, 2900), (800, 380, 2600)), transition=("Horizontal_Blur", 0.25))
shot("ui", 18.00, 20.20, src="m_field.avi", first=8, win=((900, 140, 2900), (1100, 220, 2560)), transition=("Horizontal_Blur", 0.25))
shot("battle", 20.20, 21.60, src="t_summon.avi", first=95, win=BZ0, win1=BZ1, transition=("Horizontal_Blur", 0.25))
shot("ui", 21.60, 23.80, src="m_encounter.avi", first=10, win=((700, 300, 2560), (600, 260, 2700)), transition=("Horizontal_Blur", 0.25))
shot("battle", 23.80, 25.20, src="t_boss.avi", first=60, win=((300, 300, 3000), (500, 380, 2700)), transition=("Horizontal_Blur", 0.25))
shot("ui", 25.20, 27.40, src="m_ability.avi", first=22, win=((1000, 700, 2200), (1150, 760, 2000)), transition=("Horizontal_Blur", 0.25))
shot("battle", 27.40, 28.80, src="t_ogre.avi", first=110, win=((500, 250, 3000), (700, 330, 2700)), transition=("Horizontal_Blur", 0.25))
shot("ui", 28.80, 31.00, src="t_post.avi", first=20, win=((380, 120, 3000), (480, 160, 2800)), transition=("Horizontal_Blur", 0.25))
shot("ui", 31.00, 33.20, src="m_stats.avi", first=8, win=((0, 120, 2700), (1100, 120, 2700)), transition=("Horizontal_Blur", 0.25))
shot("battle", 33.20, 34.60, src="t_hero.avi", first=120, win=((400, 200, 3100), (600, 280, 2800)), transition=("Horizontal_Blur", 0.25))
shot("battle", 34.60, 36.00, src="t_bone.avi", first=128, win=BZ0, win1=BZ1, transition=("Black_Fade", 0.3))
# ACT III - the war for the crown (music: Dream Raid, the big hit at 44.0)
shot("battle", 36.00, 38.20, src="t_boss.avi", first=96, win=((0, 0, 3840), (500, 300, 3000)), transition=("Horizontal_Blur", 0.25))
shot("battle", 38.20, 40.00, src="t_march.avi", first=96, win=((500, 250, 3000), (700, 330, 2700)), transition=("Black_Fade", 0.25))
for k, name in enumerate(ORDER):
    shot("art", 40.00 + 0.28 * k, 40.28 + 0.28 * k, art=name, dark=True)
shot("art", 41.96, 44.00, art="Envy", crown=True, transition=("White_Flash", 0.2))
shot("battle", 44.00, 45.80, src="t_boss.avi", first=126, win=((500, 250, 2900), (700, 350, 2500)), transition=("Flash", 0.15))
shot("battle", 45.80, 47.20, src="t_ogre.avi", first=78, win=((800, 300, 2600), (900, 360, 2400)), transition=("Flash", 0.15))
shot("battle", 47.20, 48.60, src="t_bone.avi", first=100, win=((700, 200, 2700), (800, 260, 2500)), transition=("Flash", 0.15))
shot("battle", 48.60, 50.00, src="t_hero.avi", first=96, win=((900, 200, 2600), (1000, 260, 2400)), transition=("Flash", 0.15))
shot("battle", 50.00, 52.60, src="t_boss.avi", first=150, win=((400, 200, 3000), (700, 360, 2500)), speed=0.5, transition=("Black_Fade", 0.5))
shot("end", 52.60, 60.00)


def run(cmd, **kw):
    return subprocess.run(cmd, check=True, **kw)


def zoompan_clip(s, n, path):
    """Pan/zoom a recording with ffmpeg; coordinates are in 4K pixels (1080p is upscaled 2x)."""
    (x0, y0, w0), (x1, y1, w1) = s["win"] if "win1" not in s else (s["win"], s["win1"])
    speed = s.get("speed", 1.0)
    u = f"(on/{max(1, n - 1)})"
    e = f"({u}*{u}*(3-2*{u}))"
    wexp = f"({w0}+({w1 - w0})*{e})"
    vf = [f"select='gte(n\\,{s['first']})'", "setpts=N/30/TB"]
    if speed != 1.0:
        vf += [f"setpts=PTS/{speed}", "fps=30"]
    vf += ["scale=3840:2160:flags=lanczos",
           f"zoompan=z='3840/{wexp}':x='{x0}+({x1 - x0})*{e}':y='{y0}+({y1 - y0})*{e}':d=1:s={W}x{H}:fps={FPS}"]
    if s["kind"] == "battle":
        vf += ["eq=contrast=1.12:saturation=1.08:brightness=-0.01", "colorchannelmixer=rr=1.05:bb=0.93"]
    else:
        vf += ["eq=contrast=1.06:saturation=1.05"]
    vf += ["vignette=angle=0.5"]
    run(["ffmpeg", "-v", "error", "-y", "-i", REC + s["src"], "-vf", ",".join(vf), "-frames:v", str(n),
         "-c:v", "libx264", "-preset", "medium", "-crf", "17", "-pix_fmt", "yuv420p", "-an", path])


def banner_clip(s, n, path):
    """The seven noble banners from the main menu as a letterboxed frieze (the old title panel cut away)."""
    raw = run(["ffmpeg", "-v", "error", "-i", REC + s["src"], "-vf", f"select='gte(n\\,{s['first']})'", "-vsync", "0",
               "-frames:v", str(n), "-f", "rawvideo", "-pix_fmt", "rgb24", "-"], capture_output=True).stdout
    frames = np.frombuffer(raw, np.uint8).reshape(-1, 1080, 1920, 3)
    enc = encoder(path)
    for i in range(n):
        f = frames[min(i, len(frames) - 1)]
        z = 0.96 + 0.04 * i / n
        strip = Image.fromarray(f[0:212]).resize((int(1920 * z), int(212 * z)), Image.LANCZOS)
        canvas = Image.new("RGB", (W, H), (6, 4, 3))
        canvas.paste(strip, ((W - strip.width) // 2, 420 - strip.height // 2))
        a = np.asarray(canvas).astype(np.float32) / 255.0
        fade = min(1.0, i / 8.0)
        enc.stdin.write((np.clip(a * VIG * fade, 0, 1) * 255).astype(np.uint8).tobytes())
    enc.stdin.close(); enc.wait()


yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
r = np.sqrt(((xx - W / 2) / (W / 2)) ** 2 + ((yy - H / 2) / (H / 2)) ** 2)
VIG = np.clip(1.0 - 0.5 * np.clip(r - 0.6, 0, 1) ** 1.3, 0, 1)[..., None].astype(np.float32)
EDGE = np.clip((r - 0.45) / 0.9, 0, 1)[..., None].astype(np.float32)


def encoder(path):
    return subprocess.Popen(["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{W}x{H}", "-r", str(FPS), "-i", "-",
                             "-c:v", "libx264", "-preset", "medium", "-crf", "17", "-pix_fmt", "yuv420p", path], stdin=subprocess.PIPE)


ARTS = {}


def art_clip(s, n, path):
    """A close detail of one noble's portrait, washed in that noble's colour."""
    name = s["art"]
    if name not in ARTS:
        im = Image.open(ART + name + ".png").convert("RGBA")
        bg = Image.new("RGBA", im.size, (0, 0, 0, 255))
        ARTS[name] = Image.alpha_composite(bg, im).convert("RGB")
    im = ARTS[name]
    col = np.array(SIN[name], np.float32) / 255.0
    (x0, y0, w0), (x1, y1, w1) = DETAIL[name]
    if s.get("crown"):  # Envy lifting the crown of thorns: hold on the crown and the reaching hands
        (x0, y0, w0), (x1, y1, w1) = (150, 0, 760), (230, 20, 600)
    enc = encoder(path)
    for i in range(n):
        u = i / max(1, n - 1)
        e = u * u * (3 - 2 * u)
        x, y, w = x0 + (x1 - x0) * e, y0 + (y1 - y0) * e, w0 + (w1 - w0) * e
        h = w * 9 / 16
        f = np.asarray(im.resize((W, H), Image.LANCZOS, box=(x, y, x + w, y + h))).astype(np.float32) / 255.0
        if s.get("crown"):
            f = f * (0.55 + 0.25 * e) * np.array([1.0, 0.92, 0.78], np.float32)
            flash = max(0.0, 1.0 - i / 5.0)
            f = f + flash * 0.8
        else:
            glow = EDGE * col * (0.75 if s.get("dark") else 0.5)
            f = f * (1 - 0.55 * EDGE) + glow
            if s.get("dark"):
                f = f * 0.62
            f = f + max(0.0, 1.0 - i / 3.0) * col * 0.45  # a sharp colour flash on the cut
        f = f * VIG
        enc.stdin.write((np.clip(f, 0, 1) * 255).astype(np.uint8).tobytes())
    enc.stdin.close(); enc.wait()


def end_clip(n, path):
    cap = Image.open(CAPSULE).convert("RGB")
    enc = encoder(path)
    for i in range(n):
        t = i / FPS
        z = 1.0 + 0.045 * (i / n)
        cw = int(1500 * z)
        ch = int(cw * cap.height / cap.width)
        canvas = Image.new("RGB", (W, H), (0, 0, 0))
        im = cap.resize((cw, ch), Image.LANCZOS)
        canvas.paste(im, ((W - cw) // 2, 470 - ch // 2))
        a = np.asarray(canvas).astype(np.float32) / 255.0
        fade = min(1.0, t / 0.8)
        enc.stdin.write((np.clip(a * fade, 0, 1) * 255).astype(np.uint8).tobytes())
    enc.stdin.close(); enc.wait()


def read_audio(path, start_s, dur):
    raw = run(["ffmpeg", "-v", "error", "-ss", str(start_s), "-i", path, "-t", str(dur), "-ac", "2", "-ar", str(SR), "-f", "f32le", "-"],
              capture_output=True).stdout
    return np.frombuffer(raw, np.float32).reshape(-1, 2).copy()


def main():
    os.makedirs(OUT, exist_ok=True)
    spec = {"fps": FPS, "width": W, "height": H, "shots": [], "texts": [], "images": [], "sfx": [], "scene_effects": [], "music_tracks": []}
    only = os.environ.get("ONLY")
    for idx, s in enumerate(SHOTS):
        f0, f1 = int(round(s["t0"] * FPS)), int(round(s["t1"] * FPS))
        n = f1 - f0
        name = f"shot_{idx:02d}.mp4"
        if not only or str(idx) in only.split(","):
            if s["kind"] == "art":
                art_clip(s, n, f"{OUT}/v.mp4")
            elif s["kind"] == "end":
                end_clip(n, f"{OUT}/v.mp4")
            elif s.get("banner"):
                banner_clip(s, n, f"{OUT}/v.mp4")
            else:
                zoompan_clip(s, n, f"{OUT}/v.mp4")
            if s["kind"] == "battle" and s.get("speed", 1.0) == 1.0:
                a = read_audio(REC + s["src"], s["first"] / FPS, n / FPS) * 0.4
            else:
                a = np.zeros((0, 2), np.float32)
            a = np.pad(a, ((0, max(0, int(n / FPS * SR) - len(a))), (0, 0)))[:int(n / FPS * SR)]
            run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", str(SR), "-ac", "2", "-i", "-", f"{OUT}/a.wav"], input=a.astype(np.float32).tobytes())
            run(["ffmpeg", "-v", "error", "-y", "-i", f"{OUT}/v.mp4", "-i", f"{OUT}/a.wav", "-c:v", "copy", "-c:a", "aac", "-b:a", "160k", f"{OUT}/{name}"])
            print(name, n, flush=True)
        entry = {"file": name, "start": f0 / FPS, "dur": n / FPS}
        if s.get("transition"):
            entry["transition"], entry["transition_dur"] = s["transition"]
        spec["shots"].append(entry)
    for tmp in ("v.mp4", "a.wav"):
        if os.path.exists(f"{OUT}/{tmp}"):
            os.remove(f"{OUT}/{tmp}")

    def text(t, start, dur, y=905, size=9, color=GOLD, intro="Blur", intro_dur=0.35, outro="Fade_Out", outro_dur=0.25, shadow=None):
        d = {"text": t, "start": start, "dur": dur, "y": y, "size": size, "font": "PlayfairDisplay_Bold", "color": color,
             "intro": intro, "intro_dur": intro_dur}
        if outro:
            d["outro"], d["outro_dur"] = outro, outro_dur
        if shadow:
            d["shadow"] = shadow
        spec["texts"].append(d)

    # Story (centred, larger) and systems (lower third) captions.
    text("THE OLD KING CLINGS TO HIS THRONE", 1.95, 2.2, y=660, size=10, intro="Typewriter", intro_dur=0.7)
    text("SEVEN NOBLES RISE AGAINST HIM", 4.25, 2.05, y=540, size=12, intro="Zoom_Out", intro_dur=0.3)
    text("EACH DRIVEN BY A HUNGER", 6.35, 2.0, y=540, size=12, color=IVORY, intro="Zoom_Out", intro_dur=0.3, shadow="#b01818")
    text("ONE REBELLION", 8.5, 1.85, y=540, size=13, intro="Zoom_Out", intro_dur=0.3)
    text("ONE THRONE TO TAKE", 10.45, 1.7, y=540, size=13, intro="Zoom_Out", intro_dur=0.3)
    text("CHOOSE YOUR CHAMPIONS", 12.35, 2.0)
    text("ARM YOUR CHAMPIONS", 14.5, 2.05)
    text("COMMAND THE FIELD", 18.1, 2.05)
    text("CHOOSE YOUR BATTLES", 21.7, 2.05)
    text("UNLEASH FORBIDDEN POWERS", 25.3, 2.05)
    text("FORGE VETERANS FROM PEASANTS", 28.9, 2.05)
    text("READ THE WAR", 31.1, 2.05)
    text("EVERY CHOICE HAS A PRICE", 33.3, 2.6, y=540, size=12, intro="Zoom_Out", intro_dur=0.3)
    text("THE KING'S LEGIONS AWAIT", 36.15, 2.0, y=540, size=12, intro="Zoom_Out", intro_dur=0.3)
    text("SEVEN ALLIES.", 40.05, 1.9, y=540, size=14, color=IVORY, intro="Fade_In", intro_dur=0.2, outro=None)
    text("ONE CROWN.", 42.0, 1.95, y=540, size=16, intro="Zoom_Out", intro_dur=0.35, shadow="#c01010")
    text("ONLY ONE WILL WEAR IT", 50.1, 2.4, y=540, size=13, intro="Blur", intro_dur=0.5)
    text("WISHLIST ON STEAM", 55.6, 4.4, y=985, size=10, color=IVORY, intro="Fade_In", intro_dur=0.6, outro=None, shadow="#66c0f4")

    spec["scene_effects"] = [
        {"name": "Camera_Shake", "start": 0.45, "dur": 0.5},
        {"name": "Leak_1", "start": 4.2, "dur": 4.2},
        {"name": "Camera_Shake", "start": 44.0, "dur": 0.7},
        {"name": "Spark", "start": 44.0, "dur": 8.6},
        {"name": "Vignette", "start": 40.0, "dur": 4.0},
    ]
    sfx = [("battle_start.ogg", 0.0, 0.5), ("hit_club_1.ogg", 0.5, 0.55), ("ogre_roar_2.ogg", 0.15, 0.35),
           ("coin_buy.ogg", 15.3, 0.5), ("drag_drop.ogg", 18.9, 0.6), ("card_select.ogg", 22.6, 0.6), ("ability_pick.ogg", 26.1, 0.6),
           ("level_up.ogg", 29.4, 0.45), ("betrayal.ogg", 41.95, 0.9), ("battle_start.ogg", 44.0, 0.6), ("hit_heavy_2.ogg", 44.05, 0.5),
           ("hit_club_3.ogg", 45.85, 0.6), ("death_major_1.ogg", 50.3, 0.5)]
    for k in range(7):
        sfx.append(("hit_blade_1.ogg" if k % 2 else "hit_blade_2.ogg", 4.2 + 0.6 * k, 0.35))
    for f, t, v in sfx:
        if not os.path.exists(f"{OUT}/{f}"):
            run(["cp", SFX + f, OUT])
        spec["sfx"].append({"file": f, "start": t, "volume": round(v * 0.75, 3)})

    # Three soundtracks on their own tracks, pre-cut with fades (crossfades overlap 0.6 s).
    cuts = [("music_1_dark_descent.mp3", "dark_descent.mp3", 1.6, 0.0, 14.8, 0.2, 0.8),
            ("music_2_for_the_king.mp3", "for_the_king_part.ogg", 29.3, 14.2, 22.3, 0.6, 0.9),
            ("music_3_dream_raid.mp3", "dream_raid_part.mp3", 35.6, 35.6, 24.4, 0.6, 1.6)]
    for out, src, ss, start, dur, fi, fo in cuts:
        run(["ffmpeg", "-v", "error", "-y", "-ss", str(ss), "-t", str(dur), "-i", MUS + src, "-af",
             f"afade=t=in:d={fi},afade=t=out:st={dur - fo}:d={fo}", "-ar", "48000", "-b:a", "224k", f"{OUT}/{out}"])
        spec["music_tracks"].append({"file": out, "start": start, "volume": 0.6})
    spec["music"] = spec["music_tracks"][0]
    run(["cp", CAPSULE, f"{OUT}/capsule_main.png"])
    spec["raw"] = ["capsule_main.png"]
    spec["credits"] = ("Music: \"Dark Descent\" and \"Dream Raid\" by Matthew Pablo (matthewpablo.com), CC-BY 3.0; "
                       "\"For the King\" by Alexandr Zhelanov, CC-BY 4.0 - all via OpenGameArt.org")
    json.dump(spec, open(f"{OUT}/spec.json", "w"), indent=1)
    print("done")


if __name__ == "__main__":
    main()
