"""Steam trailer v2 (60 s, 1920x1080): "The Pact" - a gothic mini-film cut on gameplay, management first.
Writes clean per-shot clips (framing, grade, speed ramps and the baked effects: letterbox, royal pact
scene, noble duotone cards, sin-colour wipes, war-council grid) plus spec.json whose texts (Pirata One),
transitions and scene effects are CapCut-native. Usage: python edit_steam_v2.py <out_dir>  [ONLY=1,2]"""
import json, os, subprocess, sys
import numpy as np
from PIL import Image
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import v2fx as V

W, H, FPS, SR = 1920, 1080, 30, 48000
R1 = "/tmp/claude-0/c/rec/"
R2 = "/tmp/claude-0/c/rec2/"
SFX = "/tmp/claude-0/proj/audio/sfx/"
MUS = "/tmp/claude-0/c/music2/"
CAPSULE = "/mnt/user-data/uploads/lopus/capsule/store_capsule_main_1232x706.png"
FONT_FILE = "PirataOne-Regular.ttf"
FONT_SRC = "/mnt/user-data/uploads/lopus/videos/capcut/steam_trailer_v2/" + FONT_FILE
OUT = sys.argv[1]
GOLD = [0.96, 0.82, 0.5]
BONE = [0.95, 0.92, 0.86]
FULL = (0, 0, 3840)

SHOTS = []


def shot(kind, t0, t1, **kw):
    SHOTS.append(dict(kind=kind, t0=round(t0, 3), t1=round(t1, 3), **kw))


# ------------------------------------------------------------------ ACT I - THE PACT (music: Epic Endgame Cinematic)
shot("ui", 0.00, 1.30, src=R2 + "v_field.avi", first=14, win=((800, 560, 1900), (1050, 600, 1650)), letterbox=1.0)
shot("battle", 1.30, 2.80, src=R2 + "b_wide.avi", first=110, win=((500, 250, 2900), (750, 380, 2500)), letterbox_out=True,
     ramp=(0.45, 0.35, 0.8), transition=("Black_smoke", 0.4))
shot("pact", 2.80, 5.20)
shot("battle", 5.20, 6.60, src=R2 + "b_boss.avi", first=22, win=((1350, 420, 2000), (1550, 520, 1600)), transition=("Flash", 0.12))
for k, name in enumerate(["Wraith", "Pride", "Greeth", "Envy", "Lust", "Gluttony", "Despair"]):
    shot("noble", 6.60 + 0.55 * k, 7.15 + 0.55 * k, art=name, side=1 if k % 2 == 0 else -1)
shot("ui", 10.45, 12.55, src=R1 + "ui_hero4k.avi", first=14, win=((700, 80, 2440), (480, 0, 2880)), transition=("Light_Sweep_II", 0.35))
shot("battle", 12.55, 15.00, src=R2 + "b_wide.avi", first=20, win=((150, 200, 3200), (450, 300, 2900)), wipe_out=True)
# ------------------------------------------------------------------ ACT II - THE WAR COUNCIL (music: Laments of the War, 80 bpm)
B = 0.749  # one beat
shot("ui", 15.00, 15.00 + 3 * B, src=R2 + "v_shop.avi", first=8, win=((1100, 180, 2560), (1250, 240, 2400)), speed=0.55, wipe_in=True)
shot("battle", 17.25, 18.75, src=R2 + "b_boss.avi", first=124, win=((0, 0, 2700), (200, 80, 2300)), transition=("Horizontal_Blur_2", 0.2))
shot("ui", 18.75, 21.00, src=R2 + "v_field.avi", first=50, win=((1000, 200, 2700), (1250, 300, 2300)), transition=("Horizontal_Blur_2", 0.2))
shot("battle", 21.00, 22.50, src=R2 + "b_ogre.avi", first=80, win=((500, 200, 2900), (700, 300, 2500)), transition=("Horizontal_Blur_2", 0.2))
shot("ui", 22.50, 24.75, src=R2 + "v_ability.avi", first=16, win=((650, 420, 2600), (800, 500, 2300)), transition=("Horizontal_Blur_2", 0.2))
shot("battle", 24.75, 26.25, src=R1 + "t_summon.avi", first=95, win=((500, 250, 2900), (700, 330, 2600)), transition=("Horizontal_Blur_2", 0.2))
shot("ui", 26.25, 28.50, src=R2 + "v_encounter.avi", first=12, win=((650, 300, 2600), (780, 360, 2350)), transition=("Horizontal_Blur_2", 0.2))
shot("ui", 28.50, 30.75, src=R1 + "t_post.avi", first=20, win=((380, 120, 3000), (480, 160, 2800)), transition=("Horizontal_Blur_2", 0.2))
shot("battle", 30.75, 32.25, src=R1 + "t_bone.avi", first=100, win=((700, 200, 2700), (800, 260, 2500)), transition=("Horizontal_Blur_2", 0.2))
shot("ui", 32.25, 34.50, src=R2 + "v_stats.avi", first=6, win=((0, 480, 2400), (500, 560, 2200)), speed=0.33, transition=("Horizontal_Blur_2", 0.2))
shot("grid", 34.50, 36.75, transition=("White_Ink", 0.4))
shot("battle", 36.75, 39.00, src=R2 + "b_boss.avi", first=130, win=((300, 150, 3200), (600, 300, 2700)), ramp=(0.4, 0.4, 0.9), transition=("Black_Fade", 0.3))
# ------------------------------------------------------------------ ACT III - ONE CROWN (music: Blackmoor Colossus, 102 bpm, hit at 40.5)
C = 0.589 * 2
shot("battle", 39.00, 40.50, src=R2 + "b_boss.avi", first=36, win=((1500, 450, 1900), (1700, 560, 1450)), dark=True, transition=("Flash", 0.12))
for k, (src, first, win) in enumerate([
        (R2 + "b_ogre.avi", 60, ((800, 250, 2500), (950, 330, 2200))),
        (R2 + "b_boss.avi", 150, ((600, 200, 2700), (750, 280, 2400))),
        (R1 + "t_ogre.avi", 78, ((800, 300, 2600), (900, 360, 2400))),
        (R2 + "b_wide.avi", 128, ((500, 220, 2900), (650, 300, 2600))),
        (R1 + "t_boss.avi", 126, ((500, 250, 2900), (700, 350, 2500))),
        (R2 + "b_ogre.avi", 120, ((700, 200, 2700), (850, 280, 2400)))]):
    shot("battle", 40.50 + C * k, 40.50 + C * (k + 1), src=src, first=first, win=win, transition=("Flash", 0.12) if k < 5 else ("RGB_Glitch", 0.3))
for k, name in enumerate(["Greeth", "Pride", "Wraith", "Envy", "Despair", "Gluttony", "Lust"]):
    shot("noble", 47.58 + 0.3 * k, 47.88 + 0.3 * k, art=name, side=1 if k % 2 else -1, glitch=True)
shot("noble", 49.68, 51.60, art="Greeth", side=1, crown=True, transition=("Burn", 0.5))
shot("battle", 51.60, 53.50, src=R2 + "b_boss.avi", first=170, win=((600, 250, 2700), (800, 350, 2300)), speed=0.45, transition=("White_Flash_1", 0.3))
shot("end", 53.50, 60.00)


# ------------------------------------------------------------------ rendering
def run(cmd, **kw):
    return subprocess.run(cmd, check=True, **kw)


def encoder(path):
    return subprocess.Popen(["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{W}x{H}", "-r", str(FPS), "-i", "-",
                             "-c:v", "libx264", "-preset", "medium", "-crf", "17", "-pix_fmt", "yuv420p", path], stdin=subprocess.PIPE)


def decode(path, first, count, width=None):
    vf = f"select='between(n\\,{first}\\,{first + count - 1})'"
    probe = run(["ffprobe", "-v", "error", "-select_streams", "v", "-show_entries", "stream=width,height", "-of", "csv=p=0", path],
                capture_output=True, text=True).stdout.strip().split(",")
    sw, sh = int(probe[0]), int(probe[1])
    if width and sw != width:
        vf += f",scale={width}:-2:flags=lanczos"
        sh, sw = int(round(sh * width / sw / 2)) * 2, width
    raw = run(["ffmpeg", "-v", "error", "-i", path, "-vf", vf, "-vsync", "0", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"], capture_output=True).stdout
    fr = np.frombuffer(raw, np.uint8).reshape(-1, sh, sw, 3)
    if len(fr) < count:
        fr = np.concatenate([fr, np.repeat(fr[-1:], count - len(fr), 0)])
    return fr[:count], 3840.0 / sw


def time_map(n, s):
    """Source frame offsets for n output frames: constant `speed`, or `ramp`=(centre, width, min speed)
    in shot fractions - a slow-motion dip around the impact."""
    speed = s.get("speed", 1.0)
    if "ramp" not in s:
        return [i * speed for i in range(n)]
    c, w, lo = s["ramp"]
    out, pos = [], 0.0
    for i in range(n):
        d = min(1.0, abs(i / max(1, n - 1) - c) / (w / 2))
        out.append(pos)
        pos += lo + (1 - lo) * d * d
    return out


def grade(f, kind, dark=False):
    if kind == "battle":
        f = np.clip((f - 0.5) * 1.14 + 0.5, 0, 1) * np.array([1.05, 1.0, 0.92], np.float32)
        if dark:
            g = f.mean(-1, keepdims=True)
            f = (f * 0.35 + g * 0.65) * 0.55 * np.array([0.85, 1.0, 0.85], np.float32)
    else:
        f = np.clip((f - 0.5) * 1.06 + 0.5, 0, 1)
    return f * V.VIG


def window_frame(frame, k4, win0, win1, e):
    (x0, y0, w0), (x1, y1, w1) = win0, win1
    x, y, w = x0 + (x1 - x0) * e, y0 + (y1 - y0) * e, w0 + (w1 - w0) * e
    box = (x / k4, y / k4, (x + w) / k4, (y + w * 9 / 16) / k4)
    return np.asarray(Image.fromarray(frame).resize((W, H), Image.BICUBIC, box=box)).astype(np.float32) / 255.0


def footage_frames(s, n):
    """Yields graded 1920x1080 float frames for a ui/battle shot (window pan/zoom + time map)."""
    tm = time_map(n, s)
    count = int(np.ceil(tm[-1])) + 2
    width = 2560 if s["kind"] == "ui" else None
    frames, k4 = decode(s["src"], s["first"], count, width)
    win0, win1 = s["win"]
    for i in range(n):
        u = i / max(1, n - 1)
        e = u * u * (3 - 2 * u)
        a = tm[i]
        f0 = frames[min(int(a), len(frames) - 1)]
        f = window_frame(f0, k4, win0, win1, e)
        yield i, grade(f, s["kind"], s.get("dark", False))


def render_shot(s, n, path):
    enc = encoder(path)
    kind = s["kind"]
    if kind in ("ui", "battle"):
        gen = footage_frames(s, n)
    elif kind == "pact":
        gen = ((i, V.pact_frame(i, n)) for i in range(n))
    elif kind == "noble":
        if s.get("crown"):
            gen = ((i, crown_frame(i, n)) for i in range(n))
        else:
            gen = ((i, V.noble_frame(s["art"], i, n, s["side"], s.get("glitch", False))) for i in range(n))
    elif kind == "grid":
        gen = grid_frames(n)
    elif kind == "end":
        gen = ((i, end_frame(i, n)) for i in range(n))
    for i, f in gen:
        if s.get("letterbox"):
            f = V.letterbox(f, 1.0)
        if s.get("letterbox_out"):
            f = V.letterbox(f, 1.0 - V.smooth((i - 6) / 8.0))
        if s.get("wipe_out") and i >= n - 8:
            f = V.sin_wipe(f, (i - (n - 8)) / 16.0)
        if s.get("wipe_in") and i < 8:
            f = V.sin_wipe(f, 0.5 + i / 16.0)
        enc.stdin.write((np.clip(f, 0, 1) * 255).astype(np.uint8).tobytes())
    enc.stdin.close()
    enc.wait()


def crown_frame(i, n):
    """Greed's crown: the one noble who already wears one. The other colours bleed out of the frame."""
    u = i / max(1, n - 1)
    im = V.art("Greeth")
    x, y, w = 250 - 60 * u, 0, 600 - 120 * u
    crop = np.asarray(im.resize((W, H), Image.LANCZOS, box=(x, y, x + w, y + w * 9 / 16))).astype(np.float32) / 255.0
    g = crop.mean(-1, keepdims=True)
    gold = np.array([1.0, 0.78, 0.25], np.float32)
    isgold = np.clip((crop[..., 0:1] - crop[..., 2:3]) * 3 - 0.3, 0, 1)  # keep the warm gold, grey out the rest
    f = crop * isgold + g * (1 - isgold) * 0.5
    f = f * (0.55 + 0.45 * V.smooth(u * 2))
    f = f + max(0.0, 1.0 - i / 4.0) * gold * 0.7
    return np.clip(f * V.VIG, 0, 1)


def grid_frames(n):
    srcs = [(R2 + "v_shop.avi", 4, ((1100, 180, 2560),)), (R2 + "v_field.avi", 40, ((900, 140, 2900),)),
            (R2 + "v_ability.avi", 20, ((650, 420, 2600),)), (R2 + "v_stats.avi", 6, ((0, 480, 2400),))]
    decoded = []
    for path, first, win in srcs:
        fr, k4 = decode(path, first, n, 1920)
        decoded.append((fr, k4, win[0]))
    for i in range(n):
        tiles = []
        for t_i, (fr, k4, (x, y, w)) in enumerate(decoded):
            j = min(i, 40) if t_i == 0 else i  # the shop tile stops before the reroll
            box = (x / k4, y / k4, (x + w) / k4, (y + w * 9 / 16) / k4)
            tiles.append(np.asarray(Image.fromarray(fr[j]).resize((W, H), Image.BILINEAR, box=box)).astype(np.float32) / 255.0)
        yield i, V.grid_frame(tiles, i, n)


CAP = {}


def end_frame(i, n):
    """Logo: seven colour bars sweep across black and leave the capsule art behind."""
    if "cap" not in CAP:
        cap = Image.open(CAPSULE).convert("RGB")
        cw = 1500
        ch = int(cw * cap.height / cap.width)
        CAP["cap"] = (cap, cw, ch)
    cap, cw, ch = CAP["cap"]
    z = 1.0 + 0.035 * (i / n)
    w2, h2 = int(cw * z), int(ch * z)
    canvas = Image.new("RGB", (W, H), (0, 0, 0))
    canvas.paste(cap.resize((w2, h2), Image.LANCZOS), ((W - w2) // 2, 470 - h2 // 2))
    f = np.asarray(canvas).astype(np.float32) / 255.0
    if i < 22:
        u = i / 22.0
        base = np.zeros_like(f) if u < 0.5 else f
        f = V.sin_wipe(base, u)
    return f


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
            render_shot(s, n, f"{OUT}/v.mp4")
            if s["kind"] == "battle" and "ramp" not in s and s.get("speed", 1.0) == 1.0:
                a = read_audio(s["src"], s["first"] / FPS, n / FPS) * 0.35
            else:
                a = np.zeros((0, 2), np.float32)
            a = np.pad(a, ((0, max(0, int(n / FPS * SR) - len(a))), (0, 0)))[:int(n / FPS * SR)]
            run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", str(SR), "-ac", "2", "-i", "-", f"{OUT}/a.wav"], input=a.astype(np.float32).tobytes())
            run(["ffmpeg", "-v", "error", "-y", "-i", f"{OUT}/v.mp4", "-i", f"{OUT}/a.wav", "-c:v", "copy", "-af", "alimiter=limit=0.45:level=disabled",
                 "-c:a", "aac", "-b:a", "160k", f"{OUT}/{name}"])
            print(name, n, flush=True)
        entry = {"file": name, "start": f0 / FPS, "dur": n / FPS}
        if s.get("transition"):
            entry["transition"], entry["transition_dur"] = s["transition"]
        spec["shots"].append(entry)
    for tmp in ("v.mp4", "a.wav"):
        if os.path.exists(f"{OUT}/{tmp}"):
            os.remove(f"{OUT}/{tmp}")

    def text(t, start, dur, y=540, size=16, color=GOLD, intro="Blur", intro_dur=0.35, outro="Fade_Out", outro_dur=0.25, shadow="#000000"):
        d = {"text": t, "start": start, "dur": dur, "y": y, "size": size, "font_file": FONT_FILE, "font_name": "Pirata One",
             "color": color, "intro": intro, "intro_dur": intro_dur, "shadow": shadow}
        if outro:
            d["outro"], d["outro_dur"] = outro, outro_dur
        spec["texts"].append(d)

    # Act I - story beats (centre, large); Act II - systems (lower third); Act III - the hint and the call.
    text("The King sold his crown", 2.95, 1.2, y=860, size=14, color=BONE, intro="Typewriter", intro_dur=0.5, shadow="#1a5c22")
    text("to the ogres", 4.10, 1.1, y=860, size=16, color=[0.55, 0.95, 0.45], intro="Zoom_Out", intro_dur=0.3, shadow="#0b3d12")
    text("Seven nobles will not kneel", 6.65, 1.85, y=920, size=14, color=BONE, intro="Blur", intro_dur=0.3)
    text("Each hungers for more", 8.55, 1.85, y=920, size=14, color=BONE, intro="Blur", intro_dur=0.3)
    text("Choose three to lead", 10.55, 1.95, y=950, size=12)
    text("Raise the rebellion", 12.65, 2.0, y=540, size=18, intro="Zoom_Out", intro_dur=0.35)
    for t0, label in [(15.05, "Arm your champions"), (18.80, "Command the formation"), (22.55, "Shape their powers"),
                      (26.30, "Choose your battles"), (28.55, "Forge veterans from peasants"), (32.30, "Study every battle")]:
        text(label, t0, 2.15, y=965, size=11, intro="Wipe_Right", intro_dur=0.3)
    text("Plan every move", 34.55, 2.15, y=540, size=17, intro="Zoom_Out", intro_dur=0.3)
    text("...then watch it unfold", 36.85, 2.1, y=900, size=13, color=BONE, intro="Typewriter", intro_dur=0.6)
    text("The King's horde awaits", 39.05, 1.4, y=880, size=14, color=[0.55, 0.95, 0.45], intro="Blur", intro_dur=0.3, shadow="#0b3d12")
    text("Seven allies", 47.62, 2.0, y=540, size=19, color=BONE, intro="Fade_In", intro_dur=0.15, outro=None)
    text("Only one will rule", 49.72, 1.85, y=880, size=17, intro="Zoom_Out", intro_dur=0.35, shadow="#7a0a0a")
    text("Wishlist now on Steam", 56.0, 4.0, y=990, size=13, color=BONE, intro="Fade_In", intro_dur=0.6, outro=None, shadow="#1b2838")

    spec["scene_effects"] = [
        {"name": "Camera_Shake", "start": 1.35, "dur": 0.45},
        {"name": "Leak_2", "start": 6.6, "dur": 3.85},
        {"name": "Camera_Shake", "start": 40.5, "dur": 0.6},
        {"name": "Spark", "start": 40.5, "dur": 7.0},
        {"name": "Camera_Shake_1", "start": 51.6, "dur": 0.5},
    ]
    sfx = [("drag_pick_1.ogg", 0.25, 0.5), ("drag_drop.ogg", 1.1, 0.5), ("battle_start.ogg", 1.3, 0.5), ("hit_club_1.ogg", 1.45, 0.45),
           ("ogre_roar_3.ogg", 3.9, 0.35), ("ogre_roar_1.ogg", 5.25, 0.4), ("hit_club_2.ogg", 5.6, 0.4),
           ("coin_buy.ogg", 15.9, 0.45), ("drag_drop.ogg", 19.7, 0.5), ("ability_pick.ogg", 23.6, 0.5), ("card_select.ogg", 27.0, 0.5),
           ("level_up.ogg", 29.0, 0.35), ("ui_tab_1.ogg", 32.4, 0.5), ("betrayal.ogg", 47.58, 0.6), ("death_major_2.ogg", 49.7, 0.4),
           ("battle_start.ogg", 40.5, 0.45), ("hit_heavy_3.ogg", 51.62, 0.45), ("victory.ogg", 53.6, 0.25)]
    for k in range(7):
        sfx.append(("hit_blade_%d.ogg" % (k % 3 + 1), 6.6 + 0.55 * k, 0.25))
    for f, t, v in sfx:
        if not os.path.exists(f"{OUT}/{f}"):
            run(["cp", SFX + f, OUT])
        spec["sfx"].append({"file": f, "start": t, "volume": v})

    # Three soundtracks, pre-cut with fades; each overlaps the next by ~0.6 s.
    cuts = [("music_1_epic_endgame_cinematic.mp3", "ChoirChordsBassMaster.wav", 0.0, 0.11, 14.9, 0.05, 0.8),
            ("music_2_laments_of_the_war.mp3", "Lament_of_the_War_-_MP3_Preview_0.mp3", 19.62, 14.4, 24.6, 0.6, 0.6),
            ("music_3_blackmoor_colossus.mp3", "colossal/Colossal Boss Battle Theme/Blackmoor Colossus.mp3", 30.83, 38.4, 21.6, 0.6, 2.0)]
    for out, src, ss, start, dur, fi, fo in cuts:
        run(["ffmpeg", "-v", "error", "-y", "-ss", str(ss), "-t", str(dur), "-i", MUS + src, "-af",
             f"afade=t=in:d={fi},afade=t=out:st={dur - fo}:d={fo}", "-ar", "48000", "-b:a", "224k", f"{OUT}/{out}"])
        spec["music_tracks"].append({"file": out, "start": start, "volume": {"m": 0.6}.get("m") if "laments" in out else (0.85 if "endgame" in out else 0.5)})
    spec["music"] = spec["music_tracks"][0]
    run(["cp", CAPSULE, f"{OUT}/capsule_main.png"])
    spec["raw"] = ["capsule_main.png"]
    spec["credits"] = ("Music: \"Epic Endgame Cinematic\" by cynicmusic (CC0); \"Laments of the War\" by Cethiel (CC0); "
                       "\"Blackmoor Colossus\" (Colossal Boss Battle Theme) by Matthew Pablo, matthewpablo.com (CC-BY 3.0) - all via OpenGameArt.org. "
                       "Font: Pirata One by Rodrigo Fuenzalida & Nicolas Massi (SIL OFL 1.1).")
    json.dump(spec, open(f"{OUT}/spec.json", "w"), indent=1)
    print("done")


if __name__ == "__main__":
    main()
