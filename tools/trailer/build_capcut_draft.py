"""Builds an editable CapCut (desktop 9.x) draft from a trailer spec.json.

Usage (Linux shell on the user's PC, VectCutAPI checkout for pyJianYingDraft):
  python3 build_capcut_draft.py <media_dir_vm> <media_dir_windows> <capcut_drafts_dir_vm> <draft_name> <vectcut_dir>
Media stays in the project folder; the draft references it by its Windows path.
Clips go on the main video track, crown images on an overlay track, texts on a text
track (editable in CapCut), music and sound effects on two audio tracks.
"""
import json, os, sys, shutil, uuid, time

media_vm, media_win, drafts_vm, name, vectcut = sys.argv[1:6]
sys.path.insert(0, vectcut)
os.chdir(vectcut)
import pyJianYingDraft as draft
from pyJianYingDraft import Timerange, Clip_settings, Text_style, Text_border, Text_shadow
from pyJianYingDraft import Font_type, CapCut_Text_intro, CapCut_Text_outro, CapCut_Transition_type, CapCut_Video_scene_effect_type

SEC = 1_000_000
spec = json.load(open(os.path.join(media_vm, "spec.json")))
W, H = spec["width"], spec["height"]
script = draft.Script_file(W, H, spec["fps"])
script.add_track(draft.Track_type.video, "main")
script.add_track(draft.Track_type.video, "overlay", relative_index=1)
script.add_track(draft.Track_type.text, "titles", relative_index=2)

script.add_track(draft.Track_type.audio, "music")
script.add_track(draft.Track_type.audio, "sfx")


def media(kind, fname):
    path = os.path.join(media_vm, fname)
    win = media_win.rstrip("/\\") + "/" + fname
    if kind == "audio":
        return draft.Audio_material(path=path, replace_path=win)
    return draft.Video_material(kind, path=path, replace_path=win)


def place(seg, track_type, base):
    """Adds seg to the first track named base, base 2, base 3... where it fits."""
    k = 1
    while True:
        tname = base if k == 1 else f"{base} {k}"
        if k > 1 and tname not in script.tracks:
            script.add_track(track_type, tname, relative_index=k + 2)
        try:
            script.add_segment(seg, tname)
            return
        except Exception as error:
            if "overlap" not in type(error).__name__.lower():
                raise
            k += 1


def us(t):
    return int(round(t * SEC))


def ty(y):
    """Pixel centre (from the top) -> CapCut transform_y (half canvas heights, up is +)."""
    return (H / 2 - y) / (H / 2)


cursor = 0
for shot in spec["shots"]:
    mat = media("video", shot["file"])
    start = cursor if abs(cursor - us(shot["start"])) < 2000 else us(shot["start"])
    end = us(shot["start"] + shot["dur"])
    length = min(end - start, int(mat.duration)) if getattr(mat, "duration", 0) else end - start
    seg = draft.Video_segment(mat, Timerange(start, length), source_timerange=Timerange(0, length))
    if shot.get("transition"):
        seg.add_transition(getattr(CapCut_Transition_type, shot["transition"]), duration=us(shot.get("transition_dur", 0.3)))
    cursor = start + length
    script.add_segment(seg, "main")

for img in spec["images"]:
    mat = media("photo", img["file"])
    seg = draft.Video_segment(mat, Timerange(us(img["start"]), us(img["dur"])),
                              clip_settings=Clip_settings(transform_y=ty(img["y"])))
    script.add_segment(seg, "overlay")

gold = (0.95, 0.85, 0.63)
for t in spec["texts"]:
    kwargs = {}
    if t.get("font") and not t.get("font_file"):
        kwargs["font"] = getattr(Font_type, t["font"])
    seg = draft.Text_segment(t["text"], Timerange(us(t["start"]), us(t["dur"])),
                             style=Text_style(size=t["size"], color=tuple(t.get("color", gold)), align=1, bold=bool(t.get("bold", False))),
                             border=Text_border(color=(0.05, 0.02, 0.0), width=45),
                             shadow=Text_shadow(has_shadow=True, color=t.get("shadow", "#ff8c28"), alpha=0.6, distance=0, smoothing=0.9),
                             clip_settings=Clip_settings(transform_y=ty(t["y"])), **kwargs)
    if t.get("intro"):
        seg.add_animation(getattr(CapCut_Text_intro, t["intro"]), us(t.get("intro_dur", 0.5)))
    if t.get("outro"):
        seg.add_animation(getattr(CapCut_Text_outro, t["outro"]), us(t.get("outro_dur", 0.4)))
    place(seg, draft.Track_type.text, "titles")

for k, fx in enumerate(spec.get("scene_effects", [])):
    tname = f"fx {k + 1}"
    script.add_track(draft.Track_type.effect, tname, relative_index=10 + k)
    script.add_effect(getattr(CapCut_Video_scene_effect_type, fx["name"]), Timerange(us(fx["start"]), us(fx["dur"])), tname)

# One or more soundtracks: spec["music_tracks"] (each on the first music track it fits, pre-faded files) or spec["music"].
total_us = us(sum(s["dur"] for s in spec["shots"]))
for track in spec.get("music_tracks") or [spec["music"]]:
    music = media("audio", track["file"])
    start = us(track.get("start", 0.0))
    place(draft.Audio_segment(music, Timerange(start, min(music.duration, total_us - start)), volume=track.get("volume", 1.0)),
          draft.Track_type.audio, "music")
for fx in spec["sfx"]:
    mat = media("audio", fx["file"])
    place(draft.Audio_segment(mat, Timerange(us(fx["start"]), mat.duration), volume=fx["volume"]), draft.Track_type.audio, "sfx")

content = json.loads(script.dumps())

# Custom fonts: a text with "font_file" (a .ttf next to spec.json) gets that file as its font,
# the same way CapCut stores an imported font (style font path + material font_path).
custom = [t for t in spec["texts"] if t.get("font_file")]
if custom:
    by_text = {}
    for t in custom:
        by_text.setdefault(t["text"], t)
    for mat in content["materials"].get("texts", []):
        body = json.loads(mat["content"])
        t = by_text.get(body.get("text", ""))
        if t is None:
            continue
        win_font = media_win.replace("\\", "/").rstrip("/") + "/" + t["font_file"]
        for style in body.get("styles", []):
            style["font"] = {"id": "", "path": win_font}
        mat["content"] = json.dumps(body, ensure_ascii=False)
        mat["font_path"] = win_font
        mat["font_name"] = t.get("font_name", os.path.splitext(t["font_file"])[0])
        mat["font_title"] = mat["font_name"]
        mat["font_id"] = ""
        mat["font_resource_id"] = ""

# CapCut 9.x keeps the timeline in Timelines/<timeline id>/ next to a project.json and
# timeline_layout.json. Clone the newest draft this CapCut install made (its whole folder),
# then drop our timeline into it under fresh ids.
existing = [d for d in os.listdir(drafts_vm) if os.path.isfile(os.path.join(drafts_vm, d, "Timelines", "project.json")) and d != name]
existing.sort(key=lambda d: os.path.getmtime(os.path.join(drafts_vm, d, "draft_meta_info.json")))
reference = os.path.join(drafts_vm, existing[-1])
ref_content = json.load(open(os.path.join(reference, "draft_content.json"), encoding="utf-8"))
merged = dict(ref_content)
for key in ("tracks", "duration", "canvas_config", "fps"):
    merged[key] = content[key]
materials = dict(ref_content["materials"])
for key in materials:
    materials[key] = []
for key, value in content["materials"].items():
    materials[key] = value
merged["materials"] = materials
for key in ("keyframes",):
    if key in content:
        merged[key] = content[key]
timeline_id = str(uuid.uuid4()).upper()
project_id = str(uuid.uuid4()).upper()
draft_id = str(uuid.uuid4()).upper()
merged["id"] = timeline_id
merged["name"] = ""
body = json.dumps(merged, ensure_ascii=False)

target = os.path.join(drafts_vm, name)
if os.path.exists(os.path.join(target, ".locked")):
    sys.exit(f"'{name}' is open in CapCut (.locked) - close it in CapCut first; nothing was changed.")
if os.path.exists(target):
    shutil.rmtree(target)
# Only the folder skeleton is reused: compound clips (subdraft) and the edit patches of the
# reference draft carry its old materials (e.g. Pro text animations) and must not leak in.
shutil.copytree(reference, target, ignore=shutil.ignore_patterns(".locked", "draft_cover.jpg", "subdraft", "patch", "template.tmp"))
os.makedirs(os.path.join(target, "subdraft"), exist_ok=True)
old_tl = os.path.join(target, "Timelines")
for entry in os.listdir(old_tl):
    if os.path.isdir(os.path.join(old_tl, entry)):
        os.rename(os.path.join(old_tl, entry), os.path.join(old_tl, timeline_id))
        break
for folder in (target, os.path.join(old_tl, timeline_id)):
    for fname in ("draft_content.json", "draft_content.json.bak", "template-2.tmp"):
        open(os.path.join(folder, fname), "w", encoding="utf-8").write(body)
    cover = os.path.join(folder, "draft_cover.jpg")
    if os.path.exists(cover):
        os.remove(cover)
now = int(time.time() * 1e6)
project = json.load(open(os.path.join(old_tl, "project.json"), encoding="utf-8"))
project.update({"id": project_id, "main_timeline_id": timeline_id, "create_time": now, "update_time": now})
project["timelines"] = [dict(project["timelines"][0], id=timeline_id, create_time=now, update_time=now)]
for fname in ("project.json", "project.json.bak"):
    json.dump(project, open(os.path.join(old_tl, fname), "w", encoding="utf-8"), ensure_ascii=False)
layout = json.load(open(os.path.join(target, "timeline_layout.json"), encoding="utf-8"))
layout["dockItems"][0]["timelineIds"] = [timeline_id]
json.dump(layout, open(os.path.join(target, "timeline_layout.json"), "w", encoding="utf-8"), ensure_ascii=False)

total = int(round(sum(s["dur"] for s in spec["shots"]) * SEC))
size = sum(os.path.getsize(os.path.join(media_vm, f)) for f in os.listdir(media_vm) if not f.endswith((".json", ".py")))
meta = json.load(open(os.path.join(target, "draft_meta_info.json"), encoding="utf-8"))
root_win = meta.get("draft_root_path", "").replace("\\", "/")
meta.update({"draft_id": draft_id, "draft_name": name, "draft_fold_path": root_win + "/" + name, "draft_cover": "",
             "tm_draft_create": now, "tm_draft_modified": now, "tm_duration": total,
             "draft_materials": [{"type": 0, "value": []}], "draft_timeline_materials_size_": size})
# Media panel: every file the timeline uses, so it can be re-dragged from CapCut's media bin.
import subprocess, posixpath
bin_items = []
used = [x["file"] for x in spec["shots"]] + [x["file"] for x in spec["images"]] + [x["file"] for x in (spec.get("music_tracks") or [spec["music"]])] + [x["file"] for x in spec["sfx"]] + spec.get("raw", [])
seen = set()
for fname in used:
    if fname in seen:
        continue
    seen.add(fname)
    path = os.path.normpath(os.path.join(media_vm, fname))
    probe = json.loads(subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration:stream=width,height,codec_type", "-of", "json", path],
                                      capture_output=True, text=True).stdout or "{}")
    streams = probe.get("streams", [])
    video = next((st for st in streams if st.get("codec_type") == "video"), {})
    kind = "photo" if fname.endswith(".png") else ("video" if fname.endswith(".mp4") else "music")
    dur = 5000000 if kind == "photo" else int(float(probe.get("format", {}).get("duration", 0)) * SEC)
    t = int(time.time())
    bin_items.append({"ai_group_type": "", "create_time": t, "duration": dur, "enter_from": 0, "extra_info": os.path.basename(fname),
                      "file_Path": posixpath.normpath(media_win.replace("\\", "/").rstrip("/") + "/" + fname), "height": int(video.get("height", 0)), "id": str(uuid.uuid4()),
                      "import_time": t, "import_time_ms": int(time.time() * 1e6), "item_source": 1, "material_color_tag": "", "md5": "",
                      "metetype": kind, "roughcut_time_range": {"duration": dur, "start": 0}, "sub_time_range": {"duration": -1, "start": -1},
                      "type": 0, "width": int(video.get("width", 0))})
meta["draft_materials"] = [{"type": 0, "value": bin_items}] + [{"type": k, "value": []} for k in (1, 2, 3, 6, 7, 8)]
json.dump(meta, open(os.path.join(target, "draft_meta_info.json"), "w", encoding="utf-8"), ensure_ascii=False)
store_path = os.path.join(target, "draft_virtual_store.json")
store = json.load(open(store_path, encoding="utf-8"))
for group in store.get("draft_virtual_store", []):
    if group.get("type") == 1:
        group["value"] = [{"child_id": item["id"], "parent_id": ""} for item in bin_items]
json.dump(store, open(store_path, "w", encoding="utf-8"), ensure_ascii=False)

# Register the draft in CapCut's project list (a backup of the list is kept).
root_meta_path = os.path.join(drafts_vm, "root_meta_info.json")
shutil.copy(root_meta_path, root_meta_path + ".claude_backup")
root_meta = json.load(open(root_meta_path, encoding="utf-8"))
root = root_meta["root_path"]
root_meta["all_draft_store"] = [e for e in root_meta["all_draft_store"] if e.get("draft_name") != name]
entry = dict(root_meta["all_draft_store"][0])
entry.update({"draft_cover": "", "draft_fold_path": f"{root}/{name}", "draft_id": draft_id, "draft_json_file": f"{root}/{name}\\draft_content.json",
              "draft_name": name, "tm_draft_create": now, "tm_draft_modified": now, "tm_duration": total, "draft_timeline_materials_size": size})
root_meta["all_draft_store"].insert(0, entry)
json.dump(root_meta, open(root_meta_path, "w", encoding="utf-8"), ensure_ascii=False)
print("draft written:", target, "timeline", timeline_id, "segments:", sum(len(t["segments"]) for t in merged["tracks"]))
