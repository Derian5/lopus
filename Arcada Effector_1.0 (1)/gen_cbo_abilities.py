"""Generates one signature effect per ACTIVE ability of Heroes, Jobs and enemies for
Can Be Only One Hero as Arcaidia Effector library files (library/CBO Ab <Name>.json).
Independent of gen_cbo.py (only its helpers are reused); never rewrites other files.

Compositions (feet = the unit's feet / the ground point the game anchors to):
  BODY   256x320 -> 192x240 cells, feet at y=+100 (75 px below the cell centre)
  GROUND 512x320 -> 288x180 cells, isometric (cam 37), ground point at the centre
  HIT    256x256 -> 192x192 cells, the impact point at the centre
The game-side table (atlas id, when/where it plays, anchor) is written to
library/CBO Ab _layout.json for combat/vfx/combat_vfx.gd (ABILITY_VFX).
Usage: python gen_cbo_abilities.py"""
import json
import os

from gen_cbo import K, C, G, sprite, emitter, effect, flash, ring, sparks, swoosh, WHITE, FADE, FADE_LATE, HOT

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'library')
EFFECTS = {}
LAYOUT = {}
FEET = {"body": 75.0, "ground": 0.0, "hit": 0.0}


def ab(slug, title, kind, dur, layers, abilities, on="cast", at="target", frames=12, blend="add", t1=None, scale=1.0):
    """kind: body | ground | hit. abilities: ids that use it. on: cast | hit | status."""
    # The file/effect name drives the exported atlas name: "CBO Ab Deep Slumber" -> ab_deep_slumber.
    name = "CBO Ab " + slug.replace("_", " ").title()
    if kind == "body":
        doc = effect("ab_" + slug, name, 256, 320, dur, 4, frames // 4, frames, 192, 240, layers, cam=37,
                     t1=t1 if t1 else dur - 0.02)
    elif kind == "ground":
        doc = effect("ab_" + slug, name, 512, 320, dur, 4, frames // 4, frames, 288, 180, layers, cam=37,
                     t1=t1 if t1 else dur - 0.02)
    else:
        doc = effect("ab_" + slug, name, 256, 256, dur, 4, frames // 4, frames, 192, 192, layers,
                     t1=t1 if t1 else dur - 0.02)
    EFFECTS[name] = doc
    atlas = "ab_" + slug
    cell = {"body": [192, 240], "ground": [288, 180], "hit": [192, 192]}[kind]
    fps = round(frames / (doc["doc"]["exp"]["t1"] - doc["doc"]["exp"]["t0"]), 2)
    for ability in abilities:
        LAYOUT[ability] = {"fx": atlas, "on": on, "at": at, "kind": kind, "feet": FEET[kind], "blend": blend,
                           "scale": scale}
    LAYOUT.setdefault("_atlases", {})[atlas] = {"size": cell, "cols": 4, "frames": frames, "fps": fps,
                                               "additive": blend == "add"}


# ---------------------------------------------------------------- palettes
def grad(*cols):
    n = len(cols) - 1
    return G(*[(round(i / n, 3), c) for i, c in enumerate(cols)])


BLUE = grad([235, 245, 255], [140, 190, 255], [60, 110, 230], [20, 40, 120])
GREEN = grad([235, 255, 225], [140, 245, 120], [50, 190, 70], [15, 80, 30])
TOXIC = grad([240, 255, 200], [170, 255, 80], [90, 200, 40], [40, 90, 20])
ORANGE = grad([255, 245, 210], [255, 190, 90], [245, 120, 30], [140, 50, 10])
GOLDG = grad([255, 255, 240], [255, 230, 140], [245, 180, 60], [170, 100, 20])
PINK = grad([255, 240, 250], [255, 160, 210], [235, 80, 160], [130, 20, 80])
PURPLE = grad([250, 240, 255], [200, 150, 255], [140, 70, 230], [60, 20, 120])
RED = grad([255, 240, 220], [255, 140, 90], [220, 40, 30], [110, 10, 10])
TEAL = grad([235, 255, 250], [130, 245, 220], [40, 200, 180], [10, 90, 90])
MUD = grad([205, 190, 135], [160, 150, 100], [115, 110, 70], [70, 70, 45])
BONE = grad([245, 235, 215], [210, 195, 165], [150, 135, 110], [90, 80, 65])
SMOKE = grad([150, 145, 150], [110, 105, 112], [70, 68, 74], [40, 38, 44])
DARK = grad([120, 110, 150], [70, 60, 100], [40, 34, 60], [20, 18, 30])
HOLYG = grad([255, 255, 255], [255, 246, 205], [255, 220, 130], [230, 170, 70])


def rise(lid, rate, g, size=14, sx=80, sy=10, y=90, speed=160, life=0.7, shape='dot', glow=0.5, end=0.5, seed=1,
         start=0.0, turb=80, spread=10, gravY=0, blend='add', squash=0):
    return emitter(lid, "Rise",
                   {"y": y, "shape": "box", "sx": sx, "sy": sy, "dir": "dir", "angle": -90, "spread": spread,
                    "speed": speed, "speedRnd": 0.4, "rate": rate, "bursts": [], "seed": seed},
                   {"life": life, "lifeRnd": 0.3, "sprite": {"kind": "shape", "id": shape, "p": {}}, "size": size,
                    "sizeRnd": 0.5, "sizeOL": C((0, 0.4), (0.3, 1), (1, 0.2)), "opacityOL": FADE_LATE, "grad": g,
                    "drag": 0.8, "turbAmp": turb, "turbFreq": 2, "glow": glow, "gravY": gravY, "squash": squash,
                    "alignVel": shape in ('streak', 'flame'), "stretch": 1.5 if shape == 'streak' else 0},
                   blend=blend, start=start, end=end)


def puff(lid, n, g, size=70, y=60, sx=40, speed=140, life=0.9, gravY=-50, start=0.0, seed=1, drag=3, opacity=0.8,
         shape='smoke', dirmode='out', squash=0):
    return emitter(lid, "Puff",
                   {"y": y, "shape": "circle", "sx": sx, "sy": sx * 0.5, "dir": dirmode, "speed": speed,
                    "speedRnd": 0.5, "bursts": [{"t": 0, "n": n}], "seed": seed},
                   {"life": life, "lifeRnd": 0.3, "sprite": {"kind": "shape", "id": shape, "p": {}}, "size": size,
                    "sizeRnd": 0.4, "sizeOL": C((0, 0.5), (1, 1.4)),
                    "opacityOL": C((0, opacity), (0.5, opacity * 0.6), (1, 0)), "grad": g, "drag": drag,
                    "gravY": gravY, "spin": 50, "squash": squash},
                   blend='normal', start=start, end=start + 0.05)


def ground(lid, size, color, th=0.08, peak=0.9, grow=(0.2, 1.3), dur=0.45, start=0.0, y=0, glow=0.5):
    return ring(lid, size, color, th=th, peak=peak, grow=grow, dur=dur, start=start, squash=1, y=y, glow=glow)


def floor(lid, size, color, peak=0.45, dur=0.7, start=0.0, y=0):
    return sprite(lid, "Floor Glow", "soft", size, color, K((0, 0), (0.12, peak), (dur, 0)), K((0, 0.7), (dur, 1.1)),
                  y=y, squash=1, start=start, end=start + dur + 0.02)


def shaft(lid, height, color, peak=0.7, dur=0.7, start=0.0, y=-20, aspect=0.2):
    return sprite(lid, "Shaft", "soft", height, color, K((0, 0), (0.1, peak), (dur * 0.6, peak * 0.7), (dur, 0)),
                  K((0, 0.6), (0.12, 1.0), (dur, 1.05)), y=y, aspect=aspect, glow=0.3, start=start,
                  end=start + dur + 0.02)


def halo(lid, size, color, y=-40, start=0.0, dur=0.7, th=0.1):
    return sprite(lid, "Halo", "ring", size, color, K((0, 0), (0.1, 1.0), (dur * 0.6, 0.8), (dur, 0)),
                  K((0, 1.5), (0.15, 1.0), (dur, 0.95)), y=y, glow=0.6, squash=0.8, p={"th": th}, start=start,
                  end=start + dur + 0.02)


def converge(lid, rate, g, radius=110, y=40, life=0.35, end=0.4, start=0.0, size=22, seed=1, shape='streak'):
    return emitter(lid, "Converge",
                   {"y": y, "shape": "ring", "sx": radius, "sy": radius * 0.35, "dir": "in", "speed": radius / life,
                    "rate": rate, "bursts": [], "seed": seed},
                   {"life": life, "sprite": {"kind": "shape", "id": shape, "p": {}}, "size": size,
                    "sizeOL": C((0, 0.4), (1, 1)), "opacityOL": FADE_LATE, "grad": g, "alignVel": shape == 'streak',
                    "stretch": 1.4, "drag": 0, "glow": 0.5, "squash": 1}, start=start, end=end)


def spiral(lid, n, g, y=40, radius=60, speed=200, life=0.6, start=0.0, seed=1, shape='spark', size=18, up=-160):
    return emitter(lid, "Spiral",
                   {"y": y, "shape": "ring", "sx": radius, "sy": radius * 0.35, "dir": "out", "speed": speed * 0.3,
                    "bursts": [{"t": 0, "n": n}], "seed": seed},
                   {"life": life, "lifeRnd": 0.3, "sprite": {"kind": "shape", "id": shape, "p": {}}, "size": size,
                    "sizeRnd": 0.4, "sizeOL": C((0, 0.4), (0.3, 1), (1, 0.2)), "opacityOL": FADE_LATE, "grad": g,
                    "gravY": up, "drag": 1.2, "turbAmp": 260, "turbFreq": 3, "turbMode": "curl", "turbScale": 70,
                    "glow": 0.6, "spin": 120}, start=start, end=start + 0.05)


# ================================================================ HEROES
# --- Despair (blue): sleep, roots, sanctuary, burdened guard
ab("deep_slumber", "Dreadlord's Lullaby", "body", 1.0, [
    spiral("lr_ds_z", 10, BLUE, y=-40, radius=40, speed=120, life=0.9, shape='star', size=20, up=-90, seed=3),
    emitter("lr_ds_mist", "Sleep Mist",
            {"y": 20, "shape": "circle", "sx": 60, "sy": 30, "dir": "out", "speed": 40, "rate": 26, "bursts": [],
             "seed": 4},
            {"life": 0.9, "sprite": {"kind": "shape", "id": "smoke", "p": {}}, "size": 90, "sizeRnd": 0.4,
             "sizeOL": C((0, 0.5), (1, 1.3)), "opacityOL": C((0, 0), (0.3, 0.16), (1, 0)), "grad": BLUE,
             "drag": 1, "gravY": -30, "turbAmp": 60, "spin": 30}, end=0.6),
    halo("lr_ds_halo", 90, [150, 190, 255], y=-80, dur=0.85, th=0.08),
    flash("lr_ds_flash", 160, [120, 160, 255], peak=0.5, fade=0.35, y=0),
    floor("lr_ds_floor", 200, [90, 130, 255], peak=0.35, dur=0.85, y=100),
], ["ability.despair_deep_slumber"], on="status", t1=0.95)

ab("grasping_vines", "Entangling Mireroots", "ground", 0.9, [
    emitter("lr_gv_roots", "Roots",
            {"shape": "circle", "sx": 50, "sy": 18, "dir": "dir", "angle": -90, "spread": 35, "speed": 420,
             "speedRnd": 0.4, "bursts": [{"t": 0, "n": 14}, {"t": 0.08, "n": 10}], "seed": 7},
            {"life": 0.6, "sprite": {"kind": "shape", "id": "flame", "p": {"taper": 0.8}}, "size": 84,
             "sizeOL": C((0, 0.5), (0.3, 1), (1, 0.6)), "opacityOL": C((0, 1), (0.6, 0.9), (1, 0)),
             "grad": grad([200, 255, 170], [110, 210, 90], [50, 130, 50], [20, 60, 25]), "alignVel": True,
             "drag": 4, "gravY": 200, "zigzag": 400, "glow": 0.3}, blend='add', end=0.12),
    sparks("lr_gv_motes", 18, 160, 0.6, GREEN, size=10, shape='dot', drag=1.5, gravY=-120, seed=8, y=-10),
    ground("lr_gv_ring", 260, [90, 200, 110], th=0.06, dur=0.55, glow=0.4),
    puff("lr_gv_dirt", 10, MUD, size=50, y=0, sx=50, speed=160, life=0.6, gravY=200, seed=9, squash=1),
    floor("lr_gv_floor", 240, [60, 160, 80], peak=0.35, dur=0.75),
], ["ability.despair_grasping_vines"], on="status", blend="normal", t1=0.85)

ab("still_sanctuary", "Sanctuary of Stillness", "body", 1.1, [
    emitter("lr_ss_cyclone", "Quiet Cyclone",
            {"y": 60, "shape": "ring", "sx": 70, "sy": 22, "dir": "dir", "angle": -90, "spread": 6, "speed": 180,
             "rate": 60, "bursts": [], "seed": 11},
            {"life": 0.7, "sprite": {"kind": "shape", "id": "streak", "p": {}}, "size": 26, "sizeOL": C((0, 0.5), (1, 0.2)),
             "opacityOL": FADE_LATE, "grad": BLUE, "alignVel": True, "stretch": 1.5, "turbAmp": 300,
             "turbMode": "curl", "turbScale": 60, "glow": 0.5}, end=0.8),
    sprite("lr_ss_cocoon", "Cocoon", "soft", 230, [150, 200, 255], K((0, 0), (0.15, 0.45), (0.8, 0.35), (1.05, 0)),
           K((0, 0.7), (0.2, 1.0), (1.05, 1.05)), y=0, aspect=0.6, glow=0.4, end=1.07),
    halo("lr_ss_halo", 110, [200, 225, 255], y=-95, dur=1.0),
    ground("lr_ss_ring", 190, [160, 200, 255], th=0.05, dur=0.9, y=100),
], ["ability.despair_still_sanctuary"], on="direct", frames=16, t1=1.08)

ab("burdened_guard", "Burden of the Warden", "body", 0.9, [
    sprite("lr_bg_dome", "Shield Dome", "ring", 190, [130, 180, 255], K((0, 0), (0.1, 0.9), (0.6, 0.6), (0.85, 0)),
           K((0, 1.3), (0.15, 1.0), (0.85, 1.02)), y=10, aspect=0.85, glow=0.7, p={"th": 0.06}, end=0.87),
    sprite("lr_bg_fill", "Dome Fill", "soft", 200, [90, 140, 255], K((0, 0), (0.12, 0.3), (0.85, 0)),
           K((0, 0.9), (0.85, 1.0)), y=10, aspect=0.85, end=0.87),
    sparks("lr_bg_links", 14, 260, 0.5, grad([230, 240, 255], [150, 170, 210], [80, 90, 120]), size=16,
           shape='square', drag=2, gravY=500, seed=12, y=-20, glow=0.2),
    ground("lr_bg_ring", 200, [120, 170, 255], dur=0.6, y=100),
], ["ability.despair_burdened_guard"], on="cast", t1=0.86)

# --- Envy (green): darts, execute, illusion, theft
ab("dart_volley", "Fan of Jealous Barbs", "hit", 0.5, [
    sparks("lr_dv_drops", 16, 300, 0.4, TOXIC, size=14, shape='dot', gravY=700, drag=1.5, seed=13, glow=0.4),
    sparks("lr_dv_barbs", 10, 520, 0.22, GREEN, size=30, drag=2.5, seed=14),
    puff("lr_dv_cloud", 6, grad([150, 220, 110], [90, 160, 70], [50, 90, 40]), size=46, y=0, sx=14, speed=80,
         life=0.45, gravY=-40, seed=15, opacity=0.5),
    flash("lr_dv_flash", 90, [140, 255, 120], peak=0.7, fade=0.16),
], ["ability.envy_dart_volley"], on="status", t1=0.45, frames=8)

ab("execute", "Coveted Coup de Grace", "hit", 0.6, [
    sprite("lr_ex_blade", "Falling Blade", "streak", 300, [210, 255, 200], K((0, 0), (0.02, 1), (0.16, 0)),
           K((0, 0.6), (0.1, 1.1)), rot=90, aspect=0.08, glow=0.7, end=0.18),
    sparks("lr_ex_sparks", 28, 600, 0.3, GREEN, size=30, spread=160, angle=-90, dirmode='dir', gravY=700, seed=16),
    sprite("lr_ex_star", "Execution Star", "star", 170, [190, 255, 170], K((0, 1), (0.03, 1), (0.18, 0)),
           K((0, 0.4), (0.15, 1.15)), rot=45, glow=0.6, end=0.2, p={"n": 4, "inr": 0.15}),
    ring("lr_ex_ring", 200, [120, 255, 120], th=0.06, dur=0.35, glow=0.5),
    flash("lr_ex_flash", 200, [150, 255, 140], peak=0.8, fade=0.25),
], ["ability.envy_execute"], on="direct", t1=0.5)

ab("illusion", "Envious Mirror Image", "body", 0.8, [
    sparks("lr_il_shards", 22, 380, 0.5, grad([240, 255, 240], [170, 240, 190], [80, 160, 110]), size=22,
           shape='shard', drag=2, gravY=300, seed=17, y=0, glow=0.5),
    sprite("lr_il_ghost", "Mirror Ghost", "soft", 200, [160, 255, 180], K((0, 0), (0.1, 0.6), (0.4, 0.3), (0.75, 0)),
           K((0, 0.8), (0.75, 1.1)), y=0, aspect=0.45, glow=0.5, end=0.77),
    sprite("lr_il_glint", "Glint", "spark", 140, [235, 255, 235], K((0, 0), (0.05, 1), (0.25, 0)),
           K((0, 0.4), (0.2, 1.2)), y=-40, glow=0.6, end=0.27),
    ground("lr_il_ring", 180, [140, 240, 160], dur=0.5, y=100),
], ["ability.envy_illusion"], on="cast", at="source", t1=0.76)

ab("stat_theft", "Covetous Swap", "body", 0.8, [
    emitter("lr_st_out", "Stolen Essence",
            {"y": 0, "shape": "circle", "sx": 40, "dir": "out", "speed": 260, "bursts": [{"t": 0, "n": 26}], "seed": 18},
            {"life": 0.6, "sprite": {"kind": "shape", "id": "ember", "p": {}}, "size": 18, "sizeOL": C((0, 1), (1, 0.2)),
             "opacityOL": FADE, "grad": GREEN, "gravY": -260, "drag": 1.5, "turbAmp": 300, "turbMode": "curl",
             "turbScale": 50, "glow": 0.6}),
    converge("lr_st_pull", 50, GREEN, radius=90, y=0, end=0.35),
    sprite("lr_st_mark", "Covet Mark", "star", 120, [150, 255, 140], K((0, 0), (0.08, 0.8), (0.5, 0)),
           K((0, 1.4), (0.5, 0.8)), y=-10, rot=K((0, 0), (0.5, 90), m='lin'), glow=0.5, end=0.52, p={"n": 5, "inr": 0.4}),
    flash("lr_st_flash", 150, [120, 220, 110], peak=0.5, fade=0.3),
], ["ability.envy_stat_theft"], on="direct", t1=0.76)

# --- Gluttony (orange): grease, devour
ab("grease", "First-Circle Grease", "ground", 0.8, [
    puff("lr_gr_splash", 16, grad([70, 55, 35], [45, 35, 22], [25, 20, 14]), size=60, y=0, sx=60, speed=220,
         life=0.6, gravY=300, seed=19, drag=3.5, opacity=0.9, shape='blob', squash=1),
    sparks("lr_gr_drops", 20, 360, 0.45, grad([255, 200, 120], [180, 110, 40], [70, 40, 15]), size=12, shape='dot',
           spread=140, angle=-90, dirmode='dir', gravY=900, drag=0.8, seed=20, glow=0.1),
    sprite("lr_gr_pool", "Grease Pool", "blob", 320, [90, 62, 30], K((0, 0), (0.15, 0.85), (0.6, 0.7), (0.78, 0)),
           K((0, 0.3), (0.2, 1.0), (0.78, 1.08)), squash=1, glow=0, blend='normal', end=0.8),
    sprite("lr_gr_sheen", "Oily Sheen", "soft", 260, [255, 170, 80], K((0, 0), (0.2, 0.6), (0.75, 0)),
           K((0, 0.6), (0.75, 1.05)), squash=1, end=0.77),
], ["ability.gluttony_grease"], on="cast", blend="normal", t1=0.78)

ab("devour", "Devour", "hit", 0.55,
    swoosh("dvu", 70, -150, -30, 7, 0.9, [255, 200, 120], cx=0, cy=40, dt=0.012, life=0.18)
    + swoosh("dvl", 70, 30, 150, 7, 0.9, [255, 200, 120], cx=0, cy=-40, dt=0.012, life=0.18) + [
    sparks("lr_dvo_chunks", 18, 420, 0.4, grad([255, 200, 160], [220, 90, 60], [120, 30, 20]), size=16,
           shape='blob', gravY=800, drag=1.2, seed=21, glow=0, start=0.08),
    sparks("lr_dvo_glow", 14, 300, 0.35, ORANGE, size=24, drag=2.5, seed=22, start=0.08),
    flash("lr_dvo_flash", 170, [255, 160, 80], peak=0.8, fade=0.22, start=0.08),
], ["ability.gluttony_siphon"], on="hit", t1=0.5)

# --- Greed (gold): dagger nova, shadowstep, smoke bomb
ab("dagger_nova", "Invoiced Dagger Nova", "ground", 0.6, [
    emitter("lr_dn_daggers", "Daggers",
            {"shape": "point", "dir": "omni", "speed": 900, "speedRnd": 0.1, "bursts": [{"t": 0, "n": 24}], "seed": 23},
            {"life": 0.32, "lifeRnd": 0.1, "sprite": {"kind": "shape", "id": "streak", "p": {}}, "size": 38,
             "sizeOL": C((0, 1), (1, 0.6)), "opacityOL": FADE, "grad": GOLDG, "alignVel": True, "stretch": 2.4,
             "drag": 0.8, "glow": 0.6, "squash": 1}),
    sparks("lr_dn_coins", 16, 380, 0.5, GOLDG, size=16, shape='dot', drag=1.5, gravY=500, seed=24, glow=0.6),
    ground("lr_dn_ring", 420, [255, 220, 120], th=0.05, grow=(0.1, 1.2), dur=0.35, glow=0.6),
    sprite("lr_dn_star", "Gold Star", "star", 180, [255, 245, 200], K((0, 1), (0.03, 1), (0.15, 0)),
           K((0, 0.4), (0.13, 1.1)), glow=0.6, end=0.17, p={"n": 8, "inr": 0.3}),
    floor("lr_dn_floor", 300, [255, 200, 90], peak=0.4, dur=0.45),
], ["ability.greed_dagger_nova"], on="cast", at="source", t1=0.55)

ab("shadowstep", "Shadowstep to the Mark", "body", 0.6, [
    puff("lr_sh_smoke", 14, DARK, size=70, y=40, sx=30, speed=160, life=0.55, gravY=-60, seed=25, opacity=0.85),
    sparks("lr_sh_glints", 12, 240, 0.45, GOLDG, size=20, shape='spark', drag=2, seed=26, y=0, glow=0.6),
    converge("lr_sh_pull", 60, grad([200, 170, 255], [120, 80, 200], [50, 30, 90]), radius=80, y=20, end=0.2),
    flash("lr_sh_flash", 140, [190, 150, 255], peak=0.6, fade=0.2, y=10),
], ["ability.greed_shadowstep"], on="cast", at="source", blend="normal", t1=0.56)

ab("smoke_bomb", "Taffer's Smoke Bomb", "ground", 1.1, [
    puff("lr_sb_cloud", 30, SMOKE, size=110, y=-20, sx=70, speed=260, life=1.0, gravY=-30, seed=27, drag=3,
         opacity=0.85),
    puff("lr_sb_low", 14, SMOKE, size=90, y=10, sx=90, speed=200, life=1.0, gravY=0, seed=28, drag=3.5,
         opacity=0.7, squash=1),
    sparks("lr_sb_sparks", 14, 420, 0.3, GOLDG, size=22, drag=2.5, seed=29, y=-20, glow=0.5),
    sprite("lr_sb_flash", "Pop", "soft", 220, [255, 245, 220], K((0, 1), (0.03, 1), (0.14, 0)), K((0, 0.4), (0.12, 1.2)),
           y=-20, end=0.16, blend='add'),
], ["ability.greed_smoke_bomb"], on="cast", at="source", blend="normal", frames=16, t1=1.05)

# --- Lust (pink): guardian desire, irresistible chant
ab("guardian_desire", "Inner Fire of Desire", "body", 0.9, [
    emitter("lr_gd_hearts", "Hearts",
            {"y": 60, "shape": "circle", "sx": 50, "dir": "dir", "angle": -90, "spread": 25, "speed": 150,
             "bursts": [{"t": 0, "n": 8}, {"t": 0.15, "n": 6}], "seed": 30},
            {"life": 0.7, "sprite": {"kind": "shape", "id": "poly", "p": {"n": 3}}, "size": 22, "sizeRnd": 0.3,
             "sizeOL": C((0, 0.3), (0.3, 1), (1, 0.4)), "opacityOL": FADE_LATE, "grad": PINK, "rot": 180,
             "spin": 0, "drag": 1, "glow": 0.6}),
    sprite("lr_gd_aura", "Inner Fire", "soft", 220, [255, 120, 190], K((0, 0), (0.12, 0.5), (0.85, 0)),
           K((0, 0.7), (0.85, 1.05)), y=0, aspect=0.55, glow=0.4, end=0.87),
    ring("lr_gd_ring", 160, [255, 170, 220], th=0.06, dur=0.5, squash=1, y=100),
    rise("lr_gd_motes", 40, PINK, size=10, sx=70, y=90, speed=180, life=0.6, end=0.5, seed=31),
], ["ability.lust_guardian_desire"], on="direct", t1=0.86)

ab("irresistible", "Irresistible Chant", "body", 1.0, [
    spiral("lr_ir_hearts", 14, PINK, y=-30, radius=55, speed=150, life=0.9, shape='poly', size=24, up=-60, seed=32),
    sprite("lr_ir_ring", "Charm Ring", "ring", 170, [255, 150, 210], K((0, 0), (0.1, 1), (0.6, 0.7), (0.9, 0)),
           K((0, 1.6), (0.2, 1.0), (0.9, 0.85)), y=-60, squash=0.8, glow=0.7, p={"th": 0.07}, end=0.92),
    sprite("lr_ir_kiss", "Kiss Glint", "spark", 160, [255, 230, 245], K((0, 0), (0.06, 1), (0.3, 0)),
           K((0, 0.5), (0.25, 1.2)), y=-20, glow=0.6, end=0.32),
    flash("lr_ir_flash", 190, [255, 120, 200], peak=0.6, fade=0.35, y=0),
    ground("lr_ir_floor", 200, [255, 120, 190], dur=0.8, y=100),
], ["ability.lust_recruit"], on="cast", frames=16, t1=0.98)

# --- Pride (purple): dispel, dark tribute
ab("dispel", "Dispel Flaw", "body", 0.8, [
    shaft("lr_dp_shaft", 460, [210, 180, 255], peak=0.75, dur=0.6, y=-70, aspect=0.16),
    emitter("lr_dp_flakes", "Cast-off Flaws",
            {"y": 0, "shape": "circle", "sx": 40, "dir": "out", "speed": 200, "bursts": [{"t": 0.05, "n": 16}],
             "seed": 33},
            {"life": 0.6, "sprite": {"kind": "shape", "id": "shard", "p": {}}, "size": 14, "sizeOL": C((0, 1), (1, 0.3)),
             "opacityOL": FADE, "grad": DARK, "gravY": 400, "drag": 1.2}, blend='normal'),
    sparks("lr_dp_motes", 18, 220, 0.6, PURPLE, size=16, shape='star', angle=-90, spread=60, dirmode='dir',
           gravY=-100, seed=34, y=40),
    ground("lr_dp_ring", 190, [200, 160, 255], dur=0.6, y=100),
], ["ability.pride_cleanse"], on="cast", t1=0.76)

ab("dark_tribute", "Dark Tribute", "body", 1.0, [
    emitter("lr_dt_soul", "Taken Soul",
            {"y": 40, "shape": "circle", "sx": 30, "dir": "dir", "angle": -90, "spread": 15, "speed": 260,
             "bursts": [{"t": 0.05, "n": 22}], "seed": 35},
            {"life": 0.8, "sprite": {"kind": "shape", "id": "flame", "p": {"taper": 0.6}}, "size": 40,
             "sizeOL": C((0, 0.5), (0.3, 1), (1, 0.3)), "opacityOL": FADE_LATE, "grad": PURPLE, "alignVel": True,
             "drag": 0.6, "turbAmp": 220, "turbMode": "curl", "turbScale": 60, "glow": 0.6}),
    puff("lr_dt_smoke", 14, DARK, size=80, y=60, sx=40, speed=120, life=0.9, gravY=-90, seed=36, opacity=0.8),
    sprite("lr_dt_sigil", "Ritual Star", "star", 210, [180, 110, 255], K((0, 0), (0.1, 0.8), (0.6, 0.6), (0.9, 0)),
           K((0, 0.6), (0.2, 1.0), (0.9, 1.05)), y=100, rot=K((0, 0), (0.9, -45), m='lin'), squash=1, glow=0.6,
           end=0.92, p={"n": 5, "inr": 0.45}),
    ground("lr_dt_ring", 220, [160, 90, 255], th=0.05, dur=0.85, y=100),
], ["ability.pride_sacrifice"], on="cast", frames=16, t1=0.96)

# --- Wrath (red): frenzy, earthshock, heroic cataclysm
ab("frenzy", "Blind Bloodlust", "body", 0.9, [
    emitter("lr_fz_flames", "Rage Flames",
            {"y": 80, "shape": "box", "sx": 70, "sy": 10, "dir": "dir", "angle": -90, "spread": 12, "speed": 320,
             "rate": 90, "bursts": [], "seed": 37},
            {"life": 0.45, "sprite": {"kind": "shape", "id": "flame", "p": {}}, "size": 46, "sizeRnd": 0.4,
             "sizeOL": C((0, 0.6), (0.3, 1), (1, 0.2)), "opacityOL": C((0, 0), (0.25, 0.5), (1, 0)), "grad": RED,
             "alignVel": True, "drag": 1, "turbAmp": 160, "turbMode": "curl", "turbScale": 50, "glow": 0.3},
            end=0.6),
    puff("lr_fz_steam", 10, grad([200, 170, 160], [140, 110, 100], [80, 60, 55]), size=60, y=30, sx=40, speed=120,
         life=0.8, gravY=-120, seed=38, opacity=0.5),
    sparks("lr_fz_burst", 26, 520, 0.35, RED, size=28, seed=39, y=0),
    flash("lr_fz_flash", 220, [255, 70, 40], peak=0.7, fade=0.3, y=0, aspect=0.6),
    ground("lr_fz_ring", 200, [255, 80, 50], dur=0.5, y=100),
], ["ability.wrath_frenzy"], on="cast", at="source", t1=0.86)

ab("earthshock", "Earthshock Blow", "ground", 0.8, [
    emitter("lr_es_cracks", "Cracks",
            {"shape": "point", "dir": "omni", "speed": 700, "bursts": [{"t": 0, "n": 9}], "seed": 40},
            {"life": 0.28, "sprite": {"kind": "shape", "id": "streak", "p": {}}, "size": 30, "sizeOL": C((0, 1), (1, 0.8)),
             "opacityOL": C((0, 1), (0.7, 0.9), (1, 0)), "grad": RED, "alignVel": True, "stretch": 2.5, "drag": 3,
             "zigzag": 700, "glow": 0.8, "squash": 1, "render": "trail", "trailCore": 0.7}, glowL=1.2, glowLR=20),
    sparks("lr_es_rocks", 16, 460, 0.55, grad([180, 150, 120], [110, 90, 70], [60, 50, 40]), size=18, spread=80,
           angle=-90, dirmode='dir', gravY=1200, drag=0.5, shape='shard', glow=0, seed=41),
    ground("lr_es_ring", 380, [255, 120, 70], th=0.07, grow=(0.1, 1.15), dur=0.4, glow=0.6),
    puff("lr_es_dust", 20, MUD, size=70, y=0, sx=40, speed=360, life=0.7, gravY=-30, seed=42, drag=3.6, squash=1),
], ["ability.wrath_ground_slam"], on="hit", blend="normal", t1=0.75)

ab("cataclysm", "Heroic Cataclysm", "ground", 1.0, [
    sparks("lr_cy_embers", 34, 620, 0.6, HOT, size=30, spread=150, angle=-90, dirmode='dir', gravY=900, drag=1.2,
           seed=43),
    ground("lr_cy_hot", 460, [255, 150, 90], th=0.05, grow=(0.1, 1.2), dur=0.4, glow=0.7),
    ground("lr_cy_wide", 460, [255, 70, 40], th=0.14, peak=0.6, grow=(0.1, 1.05), dur=0.6, glow=0.4),
    sprite("lr_cy_crater", "Crater Glow", "soft", 260, [255, 90, 40], K((0, 0.9), (0.1, 0.8), (0.9, 0)),
           K((0, 0.5), (0.2, 1.0), (0.9, 1.1)), squash=1, end=0.92),
    sprite("lr_cy_pillar", "Impact Pillar", "soft", 320, [255, 200, 150], K((0, 1), (0.05, 0.9), (0.25, 0)),
           K((0, 0.4), (0.2, 1.0)), y=-100, aspect=0.25, end=0.27),
], ["ability.wrath_leap_slam"], on="hit", frames=16, t1=0.95)

# ================================================================ JOBS
ab("holy_light", "Holy Light", "body", 0.8, [
    shaft("lr_hl_shaft", 480, [255, 236, 170], peak=0.8, dur=0.65, y=-80, aspect=0.2),
    emitter("lr_hl_rain", "Light Rain",
            {"y": -200, "shape": "box", "sx": 50, "sy": 6, "dir": "dir", "angle": 90, "spread": 3, "speed": 700,
             "rate": 70, "bursts": [], "seed": 44},
            {"life": 0.4, "sprite": {"kind": "shape", "id": "streak", "p": {}}, "size": 24, "sizeOL": C((0, 0.7), (1, 0.3)),
             "opacityOL": FADE_LATE, "grad": HOLYG, "alignVel": True, "stretch": 2, "glow": 0.5}, end=0.3),
    sparks("lr_hl_cross", 8, 160, 0.6, HOLYG, size=36, shape='spark', angle=-90, spread=60, dirmode='dir',
           gravY=-80, seed=45, y=40, start=0.2),
    ground("lr_hl_ring", 170, [255, 220, 130], dur=0.5, y=100, start=0.2),
], ["ability.priest_heal"], on="cast", t1=0.76)

ab("cleansing_flame", "Cleansing Flame", "body", 0.9, [
    emitter("lr_cf_flames", "White Flames",
            {"y": 90, "shape": "box", "sx": 60, "sy": 8, "dir": "dir", "angle": -90, "spread": 10, "speed": 240,
             "rate": 80, "bursts": [], "seed": 46},
            {"life": 0.5, "sprite": {"kind": "shape", "id": "flame", "p": {}}, "size": 40, "sizeRnd": 0.4,
             "sizeOL": C((0, 0.5), (0.3, 1), (1, 0.2)), "opacityOL": C((0, 0), (0.25, 0.45), (1, 0)), "grad": HOLYG,
             "alignVel": True, "turbAmp": 140, "turbMode": "curl", "turbScale": 50, "glow": 0.4}, end=0.6),
    sprite("lr_cf_shell", "Ward", "ring", 170, [255, 240, 200], K((0, 0), (0.1, 0.8), (0.6, 0.6), (0.85, 0)),
           K((0, 1.3), (0.15, 1.0), (0.85, 1.02)), y=10, aspect=0.8, glow=0.6, p={"th": 0.05}, end=0.87),
    ground("lr_cf_ring", 180, [255, 230, 160], dur=0.6, y=100),
], ["ability.priest_professionalism_cleansing_flame_tier_1", "ability.priest_professionalism_cleansing_flame_tier_2"],
   on="cast", t1=0.86)

ab("convergence", "Convergence", "body", 0.9, [
    converge("lr_cv_pull", 90, TEAL, radius=130, y=60, end=0.45, size=26),
    spiral("lr_cv_spirits", 16, TEAL, y=20, radius=70, speed=200, life=0.7, shape='ember', size=20, up=-60, seed=47,
           start=0.4),
    flash("lr_cv_pop", 240, [180, 255, 240], peak=0.9, fade=0.3, start=0.42, y=0),
    ring("lr_cv_out", 220, [120, 255, 220], th=0.08, grow=(0.2, 1.4), dur=0.4, start=0.42, squash=1, y=100),
], ["ability.summoner_professionalism_merge_tier_1", "ability.summoner_professionalism_merge_tier_2"],
   on="cast", at="source", t1=0.86)

ab("pit_brawler", "Summon Pit Brawler", "ground", 0.8, [
    puff("lr_pb_earth", 14, MUD, size=60, y=0, sx=30, speed=260, life=0.6, gravY=500, seed=48, squash=1),
    sparks("lr_pb_rocks", 12, 420, 0.5, BONE, size=16, spread=70, angle=-90, dirmode='dir', gravY=1100, drag=0.4,
           shape='shard', glow=0, seed=49),
    ground("lr_pb_ring", 300, [140, 255, 230], th=0.1, peak=1.0, dur=0.5, glow=0.9),
    flash("lr_pb_flash", 240, [120, 255, 220], peak=0.8, fade=0.3, aspect=1.6),
    rise("lr_pb_spirit", 50, TEAL, size=12, sx=60, y=0, speed=220, life=0.6, end=0.4, seed=50, squash=1),
], ["ability.summoner_job_summon"], on="cast", at="source", t1=0.76)

# ================================================================ ENEMIES
ab("mire_rise", "Spawn More Spawnlings", "ground", 0.9, [
    puff("lr_mr_mud", 18, MUD, size=64, y=0, sx=40, speed=300, life=0.7, gravY=600, seed=51, drag=2.5, shape='blob',
         squash=1),
    rise("lr_mr_bubbles", 40, TOXIC, size=18, sx=70, y=0, speed=120, life=0.7, shape='ring', end=0.5, seed=52,
         squash=1),
    puff("lr_mr_gas", 10, grad([150, 190, 110], [100, 140, 80], [60, 80, 50]), size=90, y=-20, sx=40, speed=80,
         life=0.9, gravY=-80, seed=53, opacity=0.45),
    ground("lr_mr_ring", 320, [170, 255, 120], th=0.1, peak=1.0, dur=0.6, glow=0.8),
    flash("lr_mr_flash", 260, [150, 255, 110], peak=0.8, fade=0.35, aspect=1.6),
], ["ability.bog_king_call"], on="cast", at="source", blend="normal", t1=0.86)

ab("mire_clap", "Thunder Clap of the Mire", "ground", 0.8, [
    puff("lr_mc_wave", 36, MUD, size=80, y=0, sx=50, speed=480, life=0.7, gravY=-20, seed=54, drag=3.4, squash=1),
    sparks("lr_mc_clods", 18, 480, 0.55, grad([120, 110, 70], [80, 75, 45], [45, 42, 28]), size=16, spread=100,
           angle=-90, dirmode='dir', gravY=1100, drag=0.4, shape='blob', glow=0, seed=55),
    ground("lr_mc_ring", 460, [200, 255, 140], th=0.1, peak=1.0, grow=(0.1, 1.2), dur=0.45, glow=0.9),
    flash("lr_mc_flash", 300, [180, 255, 130], peak=0.8, fade=0.3, aspect=1.6),
], ["ability.bog_king_slam"], on="hit", blend="normal", t1=0.75)

ab("bone_crush", "Ogre Bash", "hit", 0.6, [
    sparks("lr_bc_bones", 16, 520, 0.45, BONE, size=20, spread=120, angle=-60, dirmode='dir', gravY=1100, drag=0.6,
           shape='shard', glow=0, seed=56),
    sprite("lr_bc_star", "Crunch", "star", 190, [255, 240, 210], K((0, 1), (0.03, 1), (0.16, 0)),
           K((0, 0.4), (0.14, 1.1)), rot=10, glow=0.5, end=0.18, p={"n": 7, "inr": 0.3}),
    ring("lr_bc_ring", 220, [255, 220, 180], th=0.08, dur=0.32, glow=0.4),
    puff("lr_bc_dust", 10, MUD, size=60, y=30, sx=30, speed=220, life=0.55, gravY=-40, seed=57, opacity=0.7),
], ["ability.ogre_bone_crush"], on="hit", t1=0.52)

ab("skull_crack", "Storm Bolt, Club Edition", "hit", 0.8, [
    sprite("lr_sc_crack", "Crack", "star", 170, [255, 250, 230], K((0, 1), (0.03, 1), (0.14, 0)),
           K((0, 0.4), (0.12, 1.1)), rot=30, glow=0.6, end=0.16, p={"n": 5, "inr": 0.2}),
    emitter("lr_sc_stars", "Dizzy Stars",
            {"y": -60, "shape": "ring", "sx": 50, "sy": 16, "dir": "out", "speed": 20, "bursts": [{"t": 0.05, "n": 5}],
             "seed": 58},
            {"life": 0.7, "lifeRnd": 0, "sprite": {"kind": "shape", "id": "star", "p": {"n": 5, "inr": 0.45}}, "size": 26,
             "sizeOL": C((0, 0.5), (0.2, 1), (1, 0.6)), "opacityOL": FADE_LATE, "grad": GOLDG, "turbAmp": 200,
             "turbFreq": 3, "spin": 200, "glow": 0.6}),
    ring("lr_sc_ring", 200, [255, 240, 200], th=0.07, dur=0.3, glow=0.5),
    flash("lr_sc_flash", 160, [255, 230, 180], peak=0.7, fade=0.2),
], ["ability.ogre_skull_crack"], on="hit", t1=0.76)

ab("envenomed_spit", "Envenomed Spit", "hit", 0.6, [
    sparks("lr_ve_splash", 22, 360, 0.45, TOXIC, size=16, shape='dot', gravY=800, drag=1.0, seed=59, glow=0.4),
    puff("lr_ve_cloud", 10, grad([150, 210, 80], [90, 150, 50], [50, 80, 30]), size=60, y=0, sx=20, speed=90,
         life=0.6, gravY=-60, seed=60, opacity=0.55),
    rise("lr_ve_bubbles", 30, TOXIC, size=14, sx=40, y=20, speed=120, life=0.5, shape='ring', end=0.35, seed=61),
    flash("lr_ve_flash", 120, [170, 255, 90], peak=0.7, fade=0.2),
], ["ability.troll_priest_poison"], on="status", t1=0.52)


ab("spawn_larva", "Spawn Larva", "ground", 0.8, [
    puff("lr_sl_mud", 10, MUD, size=50, y=0, sx=26, speed=220, life=0.6, gravY=500, seed=62, drag=2.5, shape='blob',
         squash=1),
    rise("lr_sl_bubbles", 30, TOXIC, size=14, sx=40, y=0, speed=100, life=0.6, shape='ring', end=0.4, seed=63,
         squash=1),
    ground("lr_sl_ring", 220, [170, 255, 120], th=0.1, peak=1.0, dur=0.5, glow=0.8),
    flash("lr_sl_flash", 200, [150, 255, 110], peak=0.8, fade=0.3, aspect=1.6),
], ["ability.enemy_summon"], on="cast", at="source", blend="normal", t1=0.76)

ab("troll_rage", "Berserker Upgrade", "body", 0.8, [
    emitter("lr_tr_veins", "Rage Steam",
            {"y": 60, "shape": "box", "sx": 60, "sy": 20, "dir": "dir", "angle": -90, "spread": 30, "speed": 200,
             "rate": 50, "bursts": [], "seed": 64},
            {"life": 0.6, "sprite": {"kind": "shape", "id": "smoke", "p": {}}, "size": 50, "sizeOL": C((0, 0.4), (1, 1.2)),
             "opacityOL": C((0, 0), (0.3, 0.45), (1, 0)), "grad": grad([230, 120, 90], [170, 60, 50], [90, 30, 30]),
             "drag": 1, "turbAmp": 120}, blend='normal', end=0.5),
    sparks("lr_tr_burst", 20, 460, 0.32, grad([255, 230, 180], [240, 120, 60], [150, 40, 20]), size=26, seed=65),
    sprite("lr_tr_eyes", "Red Glare", "spark", 120, [255, 90, 60], K((0, 0), (0.05, 1), (0.35, 0)),
           K((0, 0.6), (0.3, 1.2)), y=-70, glow=0.7, end=0.37),
    ground("lr_tr_ring", 180, [255, 110, 70], dur=0.45, y=100),
], ["ability.troll_berserk"], on="cast", at="source", t1=0.76)

ab("bone_leap", "Back-Line Leap", "ground", 0.9, [
    sparks("lr_bl_bones", 20, 520, 0.55, BONE, size=20, spread=120, angle=-90, dirmode='dir', gravY=1100, drag=0.5,
           shape='shard', glow=0, seed=66),
    puff("lr_bl_dust", 28, MUD, size=80, y=0, sx=40, speed=440, life=0.8, gravY=-30, seed=67, drag=3.5, squash=1),
    ground("lr_bl_ring", 420, [230, 210, 170], th=0.07, grow=(0.1, 1.15), dur=0.45, glow=0.5),
], ["ability.ogre_bone_leap"], on="hit", blend="normal", t1=0.86)

ab("healing_ward", "Healing Ward Chant", "body", 0.8, [
    rise("lr_hw_spirits", 50, grad([230, 255, 210], [140, 230, 120], [60, 160, 80]), size=16, sx=50, y=90, speed=200,
         life=0.6, shape='ember', end=0.5, seed=68),
    sprite("lr_hw_totem", "Ward Glow", "soft", 360, [120, 220, 110], K((0, 0), (0.1, 0.6), (0.7, 0)),
           K((0, 0.6), (0.15, 1.0), (0.7, 1.05)), y=-40, aspect=0.18, glow=0.3, end=0.72),
    sprite("lr_hw_mask", "Spirit Mask", "poly", 70, [200, 255, 170], K((0, 0), (0.12, 0.8), (0.5, 0)),
           K((0, 0.6), (0.4, 1.1)), y=-90, glow=0.6, end=0.52, p={"n": 6}),
    ground("lr_hw_ring", 170, [130, 230, 120], dur=0.5, y=100),
], ["ability.troll_priest_heal"], on="cast", t1=0.76)


def main():
    os.makedirs(OUT, exist_ok=True)
    for name, data in EFFECTS.items():
        with open(os.path.join(OUT, name + '.json'), 'w', encoding='utf-8', newline='\n') as f:
            json.dump(data, f, indent=1)
    with open(os.path.join(OUT, 'CBO Ab _layout.json'), 'w', encoding='utf-8', newline='\n') as f:
        json.dump(LAYOUT, f, indent=1)
    print(len(EFFECTS), "effects;", len([k for k in LAYOUT if not k.startswith('_')]), "abilities")


if __name__ == '__main__':
    main()
