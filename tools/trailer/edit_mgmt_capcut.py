"""10 s Shorts for CapCut: management and data analysis, then an epic battle.
Writes clean clips (crop/pan, grade; no text, no flashes) and a spec.json whose texts,
transitions and effects are CapCut-native (editable in CapCut). Helpers from edit_strategy.py.
Usage: python edit_mgmt_capcut.py <out_dir>"""
import json, os, subprocess, sys, numpy as np
from PIL import Image
import edit_strategy as E

W, H, FPS, SR = E.W, E.H, E.FPS, E.SR
REC = E.REC
OUT = sys.argv[1]
MUSIC = "/tmp/claude-0/c/music/dream_raid_part.mp3"  # "Dream Raid" by Matthew Pablo, CC-BY 3.0
MUSIC_START = 37.6  # drum hit at 38.9 -> 1.3 s, the big orchestral hit at 44.0 -> 6.4 s
GOLD = [0.95, 0.83, 0.55]

# Cuts sit on the music: 0, 1.3, 2.5, 3.8, 5.15, 6.4 (hit), 7.2, 8.2, 10.0
SHOTS = [
    dict(kind="ui", t0=0.00, t1=1.30, src="m_shop.avi", first=6, win=((2700, 100, 1130), (2700, 180, 1040)),
         text="PLAN YOUR WAR", transition=("Horizontal_Blur", 0.25)),
    dict(kind="ui", t0=1.30, t1=2.50, src="m_field.avi", first=8, win=((980, 60, 1200), (1100, 60, 1140)),
         text="POSITION EVERY SOLDIER", transition=("Horizontal_Blur", 0.25)),
    dict(kind="ui", t0=2.50, t1=3.80, src="m_ability.avi", first=22, win=((1900, 160, 1000), (2050, 220, 920)),
         text="CHOOSE YOUR POWER", transition=("Horizontal_Blur", 0.25)),
    dict(kind="ui", t0=3.80, t1=5.15, src="m_stats.avi", first=8, win=((60, 20, 1200), (2500, 20, 1200)),
         text="READ THE NUMBERS", transition=("Horizontal_Blur", 0.25)),
    dict(kind="ui", t0=5.15, t1=6.40, src="m_stats.avi", first=52, win=((0, 40, 1200), (400, 40, 1150)),
         text="OUTSMART THE ODDS", transition=("White_Flash", 0.3)),
    dict(kind="battle", t0=6.40, t1=7.20, src="s_ogre.avi", first=72, transition=("Flash", 0.2)),
    dict(kind="battle", t0=7.20, t1=8.20, src="s_boss.avi", first=60, transition=("Black_Fade", 0.3)),
    dict(kind="title", t0=8.20, t1=10.00, src="s_hero.avi", first=70, speed=0.6),
]


def main():
    os.makedirs(OUT, exist_ok=True)
    spec = {"fps": FPS, "width": W, "height": H, "shots": [], "texts": [], "images": [], "sfx": [], "scene_effects": []}
    for idx, s in enumerate(SHOTS):
        f0, f1 = int(round(s["t0"] * FPS)), int(round(s["t1"] * FPS))
        n = f1 - f0
        speed = s.get("speed", 1.0)
        frames, k4 = E.decode(REC + s["src"], s["first"], int(np.ceil(n * speed)) + 1, E.DEC if s["kind"] == "ui" else None)
        enc = subprocess.Popen(["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{W}x{H}", "-r", str(FPS), "-i", "-",
                                "-c:v", "libx264", "-preset", "medium", "-crf", "18", "-pix_fmt", "yuv420p", f"{OUT}/v.mp4"], stdin=subprocess.PIPE)
        for i in range(n):
            u = i / max(1, n - 1)
            fi = min(int(i * speed), len(frames) - 1)
            if s["kind"] == "ui":
                (x0, y0, w0), (x1, y1, w1) = s["win"]
                e = u * u * (3 - 2 * u)
                sc = 1.0 / k4
                f = E.window(frames[fi], (x0 + (x1 - x0) * e) * sc, (y0 + (y1 - y0) * e) * sc, (w0 + (w1 - w0) * e) * sc)
                f = np.clip((f - 0.5) * 1.08 + 0.5, 0, 1) * E.TOP_SHADE
            else:
                f = frames[fi].astype(np.float32) / 255.0
                f = E.zoom(f, 1.0 + 0.06 * u)
                f = np.clip((f - 0.5) * 1.14 + 0.5, 0, 1) * np.array([1.05, 1.0, 0.93], np.float32)
                if s["kind"] == "title":
                    f = f * (0.62 - 0.12 * u)
            f = f * E.VIG
            enc.stdin.write((np.clip(f, 0, 1) * 255).astype(np.uint8).tobytes())
        enc.stdin.close()
        enc.wait()
        # Game sound for battle shots only (UI clicks would clutter the music).
        if s["kind"] == "battle":
            a = E.read_audio(REC + s["src"], s["first"] / FPS, n / FPS) * 0.5
        else:
            a = np.zeros((0, 2), np.float32)
        a = np.pad(a, ((0, max(0, int(n / FPS * SR) - len(a))), (0, 0)))[:int(n / FPS * SR)]
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", str(SR), "-ac", "2", "-i", "-", f"{OUT}/a.wav"],
                       input=a.astype(np.float32).tobytes(), check=True)
        name = f"shot_{idx:02d}.mp4"
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", f"{OUT}/v.mp4", "-i", f"{OUT}/a.wav", "-c:v", "copy", "-c:a", "aac", "-b:a", "160k", f"{OUT}/{name}"], check=True)
        shot = {"file": name, "start": f0 / FPS, "dur": n / FPS}
        if s.get("transition"):
            shot["transition"], shot["transition_dur"] = s["transition"]
        spec["shots"].append(shot)
        if s.get("text"):
            spec["texts"].append({"text": s["text"], "start": f0 / FPS, "dur": n / FPS, "y": 300, "size": 12, "font": "PlayfairDisplay_Bold",
                                  "color": GOLD, "intro": "Blur", "intro_dur": 0.35})
        print(name, n, flush=True)
    for tmp in ("v.mp4", "a.wav"):
        os.remove(f"{OUT}/{tmp}")
    # Battle part: one word that slams in, then the title over the slowed battle.
    spec["texts"].append({"text": "CONQUER", "start": 6.4, "dur": 1.8, "y": 330, "size": 22, "font": "PlayfairDisplay_Bold",
                          "color": GOLD, "intro": "Zoom_In", "intro_dur": 0.3})
    spec["texts"].append({"text": "CAN BE ONLY\nONE HERO", "start": 8.25, "dur": 1.75, "y": 900, "size": 18, "font": "PlayfairDisplay_Bold",
                          "color": GOLD, "intro": "Blur", "intro_dur": 0.5})
    spec["texts"].append({"text": "COMING SOON", "start": 8.9, "dur": 1.1, "y": 1180, "size": 7, "font": "PlayfairDisplay_Bold",
                          "color": [0.92, 0.9, 0.86], "intro": "Fade_In", "intro_dur": 0.4})
    spec["scene_effects"] = [{"name": "Camera_Shake", "start": 6.4, "dur": 0.6}, {"name": "Grain", "start": 6.4, "dur": 3.6},
                             {"name": "Gold_Dust", "start": 8.2, "dur": 1.8}]
    for f in ("hit_club_1.ogg", "battle_start.ogg", "ogre_roar_2.ogg"):
        subprocess.run(["cp", E.SFX + f, OUT], check=True)
    spec["sfx"] = [{"file": "battle_start.ogg", "start": 6.4, "volume": 0.8}, {"file": "hit_club_1.ogg", "start": 6.5, "volume": 0.7},
                   {"file": "ogre_roar_2.ogg", "start": 5.9, "volume": 0.45}]
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-ss", str(MUSIC_START), "-t", "10", "-i", MUSIC, "-af",
                    "afade=t=in:d=0.3,afade=t=out:st=9.2:d=0.8", "-b:a", "192k", f"{OUT}/music_dream_raid.mp3"], check=True)
    spec["music"] = {"file": "music_dream_raid.mp3", "start": 0.0, "volume": 1.0}
    spec["credits"] = "Music: \"Dream Raid\" by Matthew Pablo (http://www.matthewpablo.com), CC-BY 3.0, OpenGameArt"
    json.dump(spec, open(f"{OUT}/spec.json", "w"), indent=1)
    print("done")


if __name__ == "__main__":
    main()
