"""Rough preview of a spec.json (hard cuts, drawtext captions, all audio mixed). Usage: preview_spec.py <dir> <out.mp4>"""
import json, subprocess, sys, os
D, OUT = sys.argv[1], sys.argv[2]
spec = json.load(open(f"{D}/spec.json"))
FONT = "/tmp/claude-0/proj/graphics/fonts/IMFellEnglish-Regular.ttf"
with open(f"{D}/list.txt", "w") as f:
    for s in spec["shots"]:
        f.write(f"file '{s['file']}'\n")
subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "concat", "-safe", "0", "-i", f"{D}/list.txt", "-c", "copy", f"{D}/_cat.mp4"], check=True)
W, H = spec["width"], spec["height"]
dt = []
for t in spec["texts"]:
    size = int(t["size"] * 7.2)
    for k, line in enumerate(t["text"].split("\n")):
        txt = line.replace("'", "’").replace(":", "\\:").replace(",", "\\,")
        c = "#%02x%02x%02x" % tuple(int(v * 255) for v in t["color"])
        y = t["y"] - size / 2 + k * size * 1.1
        dt.append(f"drawtext=fontfile={FONT}:text='{txt}':fontsize={size}:fontcolor={c}:borderw=4:bordercolor=black:"
                  f"x=(w-tw)/2:y={y}:enable='between(t,{t['start']},{t['start'] + t['dur']})'")
inputs = ["-i", f"{D}/_cat.mp4"]
amix = ["[0:a]volume=1[a0]"]
labels = ["[a0]"]
tracks = spec.get("music_tracks") or [spec["music"]]
for k, a in enumerate(tracks + spec["sfx"]):
    inputs += ["-i", f"{D}/{a['file']}"]
    ms = int(a["start"] * 1000)
    amix.append(f"[{k + 1}:a]aresample=48000,volume={a.get('volume', 1.0)},adelay={ms}|{ms}[a{k + 1}]")
    labels.append(f"[a{k + 1}]")
fc = ";".join(amix) + ";" + "".join(labels) + f"amix=inputs={len(labels)}:normalize=0:duration=first[aout];[0:v]{','.join(dt)}[vout]"
subprocess.run(["ffmpeg", "-v", "error", "-y"] + inputs + ["-filter_complex", fc, "-map", "[vout]", "-map", "[aout]", "-c:v", "libx264",
                "-preset", "fast", "-crf", "22", "-c:a", "aac", "-b:a", "192k", OUT], check=True)
os.remove(f"{D}/_cat.mp4"); os.remove(f"{D}/list.txt")
print("ok")
