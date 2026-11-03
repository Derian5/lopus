"""Builds res://audio/sfx/*.ogg from free sound packs (sources, licences and download
links: audio/sfx/CREDITS.md).

Usage: python tools/audio/build_sfx.py <download_dir> audio/sfx
<download_dir> layout: x/kenney_<pack>/ (unzipped Kenney packs), x/spells/ and
x/battle_sound_effects_0/ (unzipped OGA zips), voice/ (VoiceBosch .wav files),
theircoming3_0.ogg, extra/ (fanfare_3.ogg, Won!.ogg, fire-1.ogg, klbells.mp3),
extra2/ (drums.wav, incarnate.wav, sword_clash.1-10.ogg, troll-roars.ogg,
deep_impact.wav (first 1.2 MB of 001_0.wav), hjm_boom.wav).
Every source is trimmed, low-passed a little (dull, medieval), layered where noted,
peak-normalised and written as mono 22.05 kHz Ogg Vorbis. Needs ffmpeg and numpy.
"""
import subprocess, sys, os, numpy as np

SRC = sys.argv[1]
OUT = sys.argv[2]
RATE = 22050
K = SRC + "/x/kenney_"
RPG, IMP, IFC, UIA = K + "rpg-audio/Audio/", K + "impact-sounds/Audio/", K + "interface-sounds/Audio/", K + "ui-audio/Audio/"
SP = SRC + "/x/spells/"
BAT = SRC + "/x/battle_sound_effects_0/battle_sound_effects/"
VO = SRC + "/voice/"
EX = SRC + "/extra/"
EX2 = SRC + "/extra2/"  # drums.wav, incarnate.wav (first 1.5 MB of each is enough), sword_clash.N.ogg


def load(path, lp=None, hp=None, pitch=1.0):
    filt = []
    if pitch != 1.0:
        filt.append("asetrate=%d,aresample=%d" % (int(44100 * pitch), RATE))
    if lp: filt.append("lowpass=f=%d" % lp)
    if hp: filt.append("highpass=f=%d" % hp)
    cmd = ["ffmpeg", "-v", "error", "-i", path]
    if pitch != 1.0:
        cmd += ["-af", "aresample=44100," + ",".join(filt)]
    elif filt:
        cmd += ["-af", ",".join(filt)]
    cmd += ["-ac", "1", "-ar", str(RATE), "-f", "f32le", "-"]
    return np.frombuffer(subprocess.run(cmd, capture_output=True, check=True).stdout, np.float32).copy()


def trim_silence(a, thr=0.004):
    idx = np.nonzero(np.abs(a) > thr * max(1e-6, np.max(np.abs(a))))[0]
    if len(idx) == 0: return a
    s = max(0, idx[0] - int(0.004 * RATE))
    return a[s: idx[-1] + int(0.02 * RATE)]


def piece(path, start=0.0, dur=None, gain=1.0, fade=0.03, at=0.0, **kw):
    return dict(path=path, start=start, dur=dur, gain=gain, fade=fade, at=at, kw=kw)


def render(parts, length=None, fade=0.04, drive=0.0):
    layers = []
    for p in parts:
        a = load(p["path"], **p["kw"])
        a = a[int(p["start"] * RATE):]
        a = trim_silence(a)
        if p["dur"]:
            a = a[: int(p["dur"] * RATE)].copy()
            n = min(len(a), int(p["fade"] * RATE)) if p["fade"] else 0
            if n: a[-n:] *= np.linspace(1, 0, n) ** 2
        layers.append((int(p["at"] * RATE), a * p["gain"]))
    total = max(o + len(a) for o, a in layers)
    out = np.zeros(total, np.float32)
    for o, a in layers:
        out[o:o + len(a)] += a
    out = trim_silence(out, 0.003)
    if length: out = out[: int(length * RATE)].copy()
    n = min(len(out) // 3, int(fade * RATE))
    if n: out[-n:] *= np.linspace(1, 0, n) ** 2
    m = int(0.002 * RATE)
    out[:m] *= np.linspace(0, 1, m)
    if drive > 0.0:  # soft saturation: louder overall at the same peak
        out = np.tanh(out / max(1e-6, np.max(np.abs(out))) * drive)
    return out / max(1e-6, np.max(np.abs(out))) * 0.89


def write(name, a):
    pcm = (np.clip(a, -1, 1) * 32767).astype("<i2").tobytes()
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "s16le", "-ar", str(RATE), "-ac", "1", "-i", "-",
                    "-c:a", "libvorbis", "-q:a", "4", os.path.join(OUT, name + ".ogg")], input=pcm, check=True)


S = {}  # name -> list of variants (each a list of pieces, plus optional length)
def v(name, *parts, length=None, fade=0.04, drive=0.0):
    S.setdefault(name, []).append((parts, length, fade, drive))

# ---------- interface: leather, paper, wood ----------
for f in ["impactGeneric_light_001", "impactGeneric_light_003"]:
    v("ui_hover", piece(IMP + f + ".ogg", dur=0.09, lp=2500))
v("ui_click", piece(RPG + "bookClose.ogg", dur=0.2, lp=4000))
v("ui_click", piece(RPG + "bookPlace3.ogg", dur=0.2, lp=4000))
v("ui_confirm", piece(RPG + "metalLatch.ogg", lp=4500), piece(RPG + "bookPlace1.ogg", gain=0.6, lp=3000))
v("ui_tab", piece(RPG + "bookFlip2.ogg", lp=5000))
v("ui_tab", piece(RPG + "bookFlip3.ogg", lp=5000))
v("ui_error", piece(IMP + "impactWood_heavy_002.ogg", dur=0.18, lp=1500, pitch=0.85),
  piece(IMP + "impactWood_heavy_002.ogg", dur=0.25, lp=1500, pitch=0.75, at=0.13))
v("drag_pick", piece(RPG + "cloth2.ogg", lp=5000))
v("drag_pick", piece(RPG + "handleSmallLeather.ogg", lp=5000))
v("drag_drop", piece(RPG + "dropLeather.ogg", lp=4000))
v("drag_cancel", piece(RPG + "cloth3.ogg", lp=4000))
v("item_equip", piece(RPG + "drawKnife3.ogg", lp=6000), piece(RPG + "dropLeather.ogg", gain=0.5, lp=3000))
v("item_equip", piece(RPG + "beltHandle1.ogg", lp=5000), piece(RPG + "cloth4.ogg", gain=0.7, lp=4000))
v("coin_buy", piece(RPG + "handleCoins.ogg", lp=7000))
v("coin_sell", piece(RPG + "handleCoins2.ogg", lp=7000))
v("ability_pick", piece(SP + "enchant2.ogg", dur=1.3, fade=0.5, lp=5000), length=1.3, fade=0.4)
v("card_select", piece(RPG + "bookPlace1.ogg", lp=4000), piece(RPG + "cloth4.ogg", gain=0.5, lp=4000))
v("card_unselect", piece(RPG + "bookFlip3.ogg", lp=4000))
v("march", *[piece(RPG + "footstep0%d.ogg" % i, at=0.3 * i, lp=3000) for i in range(6)],
  *[piece(RPG + "footstep0%d.ogg" % (9 - i), at=0.3 * i + 0.11, gain=0.6, lp=2500) for i in range(6)])
# Level up and veterancy rank up: the opening of the victory jingle, short.
for key in ["level_up", "rank_up"]:
    v(key, piece(EX + "Won!.ogg", dur=1.7, fade=0.6, lp=8000), length=1.7, fade=0.55)
v("assign_job", piece(RPG + "chop.ogg", lp=4000))

# ---------- combat hits: dull flesh and wood ----------
for i, j in [(0, 0), (2, 1), (4, 0)]:
    v("hit_blade", piece(IMP + "impactPunch_medium_00%d.ogg" % i, lp=3000),
      piece(RPG + ("knifeSlice.ogg" if j == 0 else "knifeSlice2.ogg"), dur=0.2, gain=0.25, lp=3500))
for i in [1, 3]:
    v("hit_spear", piece(IMP + "impactPunch_medium_00%d.ogg" % i, lp=2600),
      piece(IMP + "impactWood_light_00%d.ogg" % i, gain=0.45, lp=2500))
# Militia: a bright ringing clash of steel on steel over a short body hit.
for i in [1, 3, 5, 7]:
    v("hit_militia", piece(EX2 + "sword_clash.%d.ogg" % i, dur=0.45, fade=0.25, lp=10000),
      piece(IMP + "impactPunch_medium_00%d.ogg" % (i % 5), gain=0.45, lp=2500))
# Ogres: a deep, loud club blow (heavy punch and heavy wood, pitched down) with a ground thud.
for i in range(4):
    v("hit_club", piece(IMP + "impactPunch_heavy_00%d.ogg" % i, lp=2200),
      piece(IMP + "impactWood_heavy_00%d.ogg" % i, gain=0.9, lp=2000),
      piece(IMP + "impactSoft_heavy_00%d.ogg" % i, gain=0.8, lp=900, pitch=0.85),
      piece(EX2 + "deep_impact.wav", dur=0.7, fade=0.45, gain=0.9, lp=900),
      piece(EX2 + "hjm_boom.wav", start=0.05 * i, dur=0.6, fade=0.45, gain=0.6, lp=500), length=0.75, fade=0.35, drive=2.5)
# Ogre roar as the club goes up: troll roars, a little lower.
for start in [0.0, 1.8, 3.6, 5.3, 9.3]:
    v("ogre_roar", piece(EX2 + "troll-roars.ogg", start=start, dur=0.9, fade=0.35, lp=4500, pitch=0.88), length=0.9, fade=0.3)
for i in range(5):
    v("hit_heavy", piece(IMP + "impactPunch_heavy_00%d.ogg" % i, lp=2200))
for i in range(3):
    v("hit_arrow", piece(IMP + "impactWood_medium_00%d.ogg" % i, dur=0.25, lp=2500),
      piece(IMP + "impactSoft_medium_00%d.ogg" % i, gain=0.6, lp=2000))
for i in range(2):
    v("hit_magic", piece(IMP + "impactSoft_heavy_00%d.ogg" % i, lp=2000),
      piece(SP + "forcepush.ogg", dur=0.5, fade=0.25, gain=0.7, lp=3000))
for s in [0.4, 1.6]:
    v("hit_fire", piece(EX + "fire-1.ogg", start=s, dur=0.6, fade=0.3, lp=4000),
      piece(IMP + "impactSoft_medium_00%d.ogg" % int(s), gain=0.8, lp=1800))
v("crit", piece(IMP + "impactPunch_heavy_004.ogg", lp=2600), piece(RPG + "chop.ogg", gain=0.6, lp=3500))
v("crit", piece(IMP + "impactPunch_heavy_002.ogg", lp=2600), piece(IMP + "impactPlank_medium_001.ogg", dur=0.3, gain=0.5, lp=2500))

# ---------- shots ----------
v("bow_shot", piece(BAT + "Bow.wav", lp=5000))
v("bow_shot", piece(BAT + "Bow.wav", lp=4500, pitch=0.92))
v("dart_shot", piece(BAT + "swish_2.wav", lp=4000))
v("dart_shot", piece(BAT + "swish_4.wav", lp=4000))
v("fire_shot", piece(SP + "flamethrower.ogg", dur=0.7, fade=0.3, lp=4000), piece(BAT + "swish_3.wav", gain=0.5, lp=3000))
v("magic_shot", piece(SP + "shot.ogg", dur=0.8, fade=0.35, lp=4500))
v("magic_shot", piece(SP + "shot2.ogg", dur=0.8, fade=0.35, lp=4500))

# ---------- spells ----------
v("cast_magic", piece(SP + "spell.ogg", dur=1.2, fade=0.5, lp=5000), length=1.2, fade=0.4)
v("cast_magic", piece(SP + "enchant.ogg", dur=1.2, fade=0.5, lp=4500), length=1.2, fade=0.4)
v("cast_fire", piece(SP + "explode4.ogg", dur=1.2, fade=0.5, lp=4000), piece(EX + "fire-1.ogg", dur=1.0, fade=0.5, gain=0.6, lp=4000), length=1.2, fade=0.4)
v("cast_curse", piece(SP + "curse.ogg", dur=1.5, fade=0.6, lp=4000), length=1.5, fade=0.5)
v("cast_curse", piece(SP + "curse4.ogg", dur=1.5, fade=0.6, lp=4000), length=1.5, fade=0.5)
v("heal", piece(SP + "heal.ogg", dur=1.4, fade=0.6, lp=5000), length=1.4, fade=0.5)
v("shield", piece(SP + "magicshield.ogg", dur=1.0, fade=0.4, lp=4000), length=1.0, fade=0.35)
# Summon: a low rune rumble with a dark cloth whoosh and a muffled bell, no synth sweep.
v("summon", piece(EX2 + "incarnate.wav", start=0.6, dur=1.3, fade=0.6, lp=3500), piece(BAT + "swish_3.wav", gain=0.6, lp=2000, pitch=0.8),
  piece(IMP + "impactBell_heavy_003.ogg", gain=0.35, lp=1800, pitch=0.7, dur=1.0, fade=0.5), length=1.3, fade=0.5)
v("stun", piece(IMP + "impactBell_heavy_000.ogg", dur=0.9, fade=0.5, lp=2500), piece(IMP + "impactPunch_medium_000.ogg", gain=0.6, lp=2000), length=0.9, fade=0.4)
v("stun", piece(IMP + "impactBell_heavy_002.ogg", dur=0.9, fade=0.5, lp=2500), piece(IMP + "impactPunch_medium_002.ogg", gain=0.6, lp=2000), length=0.9, fade=0.4)

# ---------- voices ----------
for n in [5, 6, 7, 11, 13, 14, 19, 20, 24, 25]:
    v("death", piece(VO + "%02d._death_groan_male.wav" % n, dur=1.5, fade=0.4, lp=5000), length=1.5, fade=0.35)
for n in [2, 10, 17]:
    v("death_major", piece(VO + "%02d._death_groan_male.wav" % n, dur=2.6, fade=0.6, lp=5000), length=2.6, fade=0.5)
for n in [4, 8, 22, 23]:
    v("death_monster", piece(VO + "%02d._death_groan_male.wav" % n, dur=1.9, fade=0.5, lp=3500, pitch=0.68), length=1.9, fade=0.45)

# ---------- key moments ----------
# Battle start: a deep cinematic impact, war drums and a ringing sword draw.
v("battle_start", piece(EX2 + "deep_impact.wav", dur=2.0, fade=1.0, lp=3000),
  piece(EX2 + "hjm_boom.wav", dur=1.2, fade=0.8, gain=0.5, lp=400),
  piece(EX2 + "drums.wav", dur=1.9, fade=0.7, lp=7000, gain=0.8, at=0.15),
  piece(RPG + "drawKnife3.ogg", gain=0.9, lp=9000, at=0.1), length=2.0, fade=0.7, drive=2.5)
v("victory", piece(EX + "Won!.ogg", lp=8000))
v("defeat", piece(EX + "klbells.mp3", dur=5.0, fade=1.8, lp=6000), length=5.0, fade=1.6)
v("betrayal", piece(SP + "curse3.ogg", dur=3.0, fade=1.0, lp=4000), piece(IMP + "impactBell_heavy_001.ogg", gain=0.6, lp=2000), length=3.0, fade=0.9)

os.makedirs(OUT, exist_ok=True)
for name, variants in S.items():
    for i, (parts, length, fade, drive) in enumerate(variants):
        a = render(parts, length, fade, drive)
        write(name if len(variants) == 1 else "%s_%d" % (name, i + 1), a)
    print(name, len(variants), "%.2fs" % (len(a) / RATE))
