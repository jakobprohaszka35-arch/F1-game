"""Baut den Streckenbausatz (Low Poly) und exportiert jedes Teil als eigene .glb für Godot.

Aufruf (headless):
    blender --background --factory-startup --python tools/blender/build_track_kit.py -- [--preview PFAD.png]

Ausgabe: assets/models/track/<teil>.glb

Konventionen (siehe assets/README.md):
  * Ursprung auf Bodenhöhe. Blender +X = entlang der Strecke, +Z oben.
  * Die Seite zur Strecke zeigt in Blender nach +Y, in Godot nach -Z.
  * Segmente (Leitplanke, Mauern, Boxen) haben eine feste Länge entlang X und beginnen bei x = 0,
    damit sie sich lückenlos aneinanderreihen lassen.
  * Umfärbbare Materialien heißen klein: team_color, seats, billboard, belt, flag.
  * Startampel: Lampen Light_1 bis Light_5 als eigene Objekte, Material start_light.

Alles selbst modelliert, keine fremden Assets, keine echten Marken oder Logos.
"""

import math
import random
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Vector

REPO = Path(__file__).resolve().parents[2]
OUT = REPO / "assets" / "models" / "track"
random.seed(7)


def srgb(hexstr):
    h = hexstr.lstrip("#")
    c = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return tuple(x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c)


M = {}


def mat(key, name, hexcol, metallic=0.0, roughness=0.7, alpha=1.0, emission=None):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*srgb(hexcol), 1)
    b.inputs["Metallic"].default_value = metallic
    b.inputs["Roughness"].default_value = roughness
    if alpha < 1.0:
        b.inputs["Alpha"].default_value = alpha
        m.surface_render_method = "BLENDED"
    if emission:
        b.inputs["Emission Color"].default_value = (*srgb(emission), 1)
        b.inputs["Emission Strength"].default_value = 2.0
    m.diffuse_color = (*srgb(hexcol), alpha)
    M[key] = m


def materials():
    mat("steel", "steel", "#b9bec4", 0.8, 0.35)
    mat("post", "steel_dark", "#5f646b", 0.7, 0.5)
    mat("tyre", "tyre", "#1a1a1a", 0.0, 0.9)
    mat("belt", "belt", "#d8d8d8", 0.0, 0.6)          # Förderband vor dem Reifenstapel, umfärbbar
    mat("concrete", "concrete", "#a7a59f", 0.0, 0.9)
    mat("stripe_r", "paint_red", "#c8202a", 0.0, 0.6)
    mat("stripe_w", "paint_white", "#efefef", 0.0, 0.6)
    mat("fence", "fence", "#9aa0a6", 0.3, 0.6, alpha=0.35)
    mat("seats", "seats", "#2f6fd1", 0.0, 0.6)          # Tribünensitze, umfärbbar
    mat("roof", "roof", "#e9ecef", 0.2, 0.5)
    mat("billboard", "billboard", "#ffffff", 0.0, 0.5)  # Werbefläche, UV 0..1 für eigene Textur
    mat("frame", "frame", "#30343a", 0.5, 0.5)
    mat("bark", "bark", "#5a3f2a", 0.0, 0.9)
    mat("leaf", "leaf", "#3f7a35", 0.0, 0.8)
    mat("leaf_dark", "leaf_dark", "#2c5a2b", 0.0, 0.8)
    mat("pine", "pine", "#2a5034", 0.0, 0.8)
    mat("glass", "glass", "#30465c", 0.3, 0.15)
    mat("wall", "building", "#d6d9de", 0.0, 0.7)
    mat("team", "team_color", "#1f6feb", 0.2, 0.5)      # Teamfarbe am Boxengebäude, umfärbbar
    mat("garage", "garage_dark", "#24272c", 0.0, 0.7)
    mat("flag", "flag", "#f2c21a", 0.0, 0.7)           # Flagge am Streckenposten, umfärbbar
    mat("light_off", "start_light", "#2a0606", 0.0, 0.3, emission="#000000")
    mat("asphalt", "asphalt", "#3a3c40", 0.0, 0.9)
    mat("lamp", "lamp", "#fff6d8", 0.0, 0.2, emission="#fff1c2")   # Scheinwerfer, leuchtet


# ---------------------------------------------------------------- Grundkörper

def _obj(name, bm, keys, smooth=False):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for k in keys:
        me.materials.append(M[k])
    if smooth:
        for p in me.polygons:
            p.use_smooth = True
    ob = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(ob)
    return ob


def box(name, mn, mx, key, parent=None):
    """Quader von Ecke mn bis Ecke mx, UVs pro Seite 0..1."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0, calc_uvs=True)
    c = (Vector(mn) + Vector(mx)) / 2
    s = Vector(mx) - Vector(mn)
    for v in bm.verts:
        v.co = Vector((v.co.x * s.x, v.co.y * s.y, v.co.z * s.z)) + c
    ob = _obj(name, bm, [key])
    if parent:
        ob.parent = parent
    return ob


def cyl(name, center, radius, depth, key, axis="Z", segs=12, parent=None, r2=None, smooth=True):
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=segs, radius1=radius,
                          radius2=radius if r2 is None else r2, depth=depth, calc_uvs=True)
    # zyklisches Vertauschen der Achsen = Drehung, Normalen bleiben richtig
    if axis == "X":
        for v in bm.verts:
            v.co = Vector((v.co.z, v.co.x, v.co.y))
    elif axis == "Y":
        for v in bm.verts:
            v.co = Vector((v.co.y, v.co.z, v.co.x))
    for v in bm.verts:
        v.co += Vector(center)
    ob = _obj(name, bm, [key], smooth)
    if parent:
        ob.parent = parent
    return ob


def ico(name, center, radius, key, scale=(1, 1, 1), parent=None, jitter=0.12):
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=1, radius=radius)
    for v in bm.verts:
        j = 1 + random.uniform(-jitter, jitter)
        v.co = Vector((v.co.x * scale[0] * j, v.co.y * scale[1] * j, v.co.z * scale[2] * j)) + Vector(center)
    ob = _obj(name, bm, [key])
    if parent:
        ob.parent = parent
    return ob


def root(name):
    r = bpy.data.objects.new(name, None)
    bpy.context.collection.objects.link(r)
    return r


def join_children(r):
    """Alle Kinder eines Teils zu einem Mesh zusammenfassen (weniger Draw Calls).
    Objekte mit Namen Light_* bleiben einzeln."""
    kids = [c for c in r.children if c.type == "MESH" and not c.name.startswith("Light_")]
    if len(kids) < 2:
        return
    bpy.ops.object.select_all(action="DESELECT")
    for k in kids:
        k.select_set(True)
    bpy.context.view_layer.objects.active = kids[0]
    bpy.ops.object.join()
    j = bpy.context.view_layer.objects.active
    j.name = r.name + "_mesh"
    j.data.name = j.name


# ---------------------------------------------------------------- Teile

PARTS = {}


def part(fn):
    PARTS[fn.__name__] = fn
    return fn


@part
def barrier_armco():
    """Leitplanke, 4 m Segment, doppelte Profilschiene auf Pfosten."""
    r = root("barrier_armco")
    L = 4.0
    for x in (0.25, 2.25):
        box("post", (x - 0.04, -0.1, 0), (x + 0.04, -0.02, 0.85), "post", r)
    for z in (0.45, 0.72):
        bm = bmesh.new()
        prof = [(0.0, -0.15), (0.06, -0.10), (0.03, 0.0), (0.06, 0.10), (0.0, 0.15)]
        rows = []
        for x in (0.0, L):
            rows.append([bm.verts.new((x, y, z + dz)) for y, dz in prof])
        for i in range(len(prof) - 1):
            bm.faces.new((rows[0][i], rows[0][i + 1], rows[1][i + 1], rows[1][i]))
        bmesh.ops.solidify(bm, geom=bm.faces[:], thickness=0.006)
        o = _obj("rail", bm, ["steel"])
        o.parent = r
    return r


@part
def tyre_wall():
    """Reifenstapel, 4 m Segment, 2 Reihen, 4 Lagen, vorne Förderband."""
    r = root("tyre_wall")
    rad, h = 0.32, 0.24
    for row in range(2):
        y = -0.35 - row * 0.62
        for i in range(6):
            x = 0.33 + i * 0.66 + (0.0 if row == 0 else 0.0)
            for lay in range(4):
                cyl("tyre", (x, y, h / 2 + lay * h), rad, h - 0.01, "tyre", segs=10, parent=r)
    box("belt", (0, -0.02, 0.0), (4.0, 0.0, 0.98), "belt", r)
    for x in (0.0, 1.0, 2.0, 3.0):
        box("belt_stripe", (x + 0.02, 0.0, 0.40), (x + 0.48, 0.005, 0.58), "stripe_r", r)
    return r


@part
def concrete_wall():
    """Betonmauer mit Fangzaun, 4 m Segment, rot weiße Bemalung unten."""
    r = root("concrete_wall")
    box("wall", (0, -0.35, 0), (4.0, 0.0, 1.0), "concrete", r)
    box("paint_r", (0, 0.0, 0.0), (2.0, 0.005, 0.25), "stripe_r", r)
    box("paint_w", (2.0, 0.0, 0.0), (4.0, 0.005, 0.25), "stripe_w", r)
    for x in (0.05, 2.05):
        box("pole", (x, -0.30, 1.0), (x + 0.07, -0.23, 4.0), "post", r)
    for z in (1.6, 2.4, 3.2, 3.95):
        cyl("cable", (2.0, -0.26, z), 0.012, 4.0, "post", axis="X", segs=5, parent=r, smooth=False)
    box("fence", (0, -0.27, 1.0), (4.0, -0.26, 4.0), "fence", r)
    return r


@part
def grandstand():
    """Tribüne, 24 m lang, 10 Reihen, Dach auf Stützen."""
    r = root("grandstand")
    L, rows = 24.0, 10
    depth, step_h = 0.8, 0.42
    for i in range(rows):
        y0 = -1.0 - i * depth
        z = 0.8 + i * step_h
        box("step", (0, y0 - depth, 0), (L, y0, z), "concrete", r)
        box("seats", (0.2, y0 - 0.45, z), (L - 0.2, y0 - 0.1, z + 0.38), "seats", r)
        box("seat_back", (0.2, y0 - 0.55, z), (L - 0.2, y0 - 0.45, z + 0.62), "seats", r)
    back = -1.0 - rows * depth
    top = 0.8 + rows * step_h
    box("back_wall", (0, back - 0.3, 0), (L, back, top + 1.2), "wall", r)
    box("front_wall", (0, -1.0, 0), (L, -0.8, 1.6), "wall", r)
    for x in (0.3, L / 3, 2 * L / 3, L - 0.3):
        box("roof_post", (x - 0.12, back - 0.25, top), (x + 0.12, back - 0.05, top + 4.0), "frame", r)
    bm = bmesh.new()
    v = [bm.verts.new(p) for p in [(0, back - 0.4, top + 4.0), (L, back - 0.4, top + 4.0),
                                   (L, -0.6, top + 3.0), (0, -0.6, top + 3.0)]]
    bm.faces.new(v)
    bmesh.ops.solidify(bm, geom=bm.faces[:], thickness=0.25)
    o = _obj("roof", bm, ["roof"])
    o.parent = r
    return r


@part
def billboard():
    """Werbetafel 6 x 1,5 m auf Gestell, Fläche mit UV 0..1 für eine eigene Textur."""
    r = root("billboard")
    for x in (0.4, 5.6):
        box("leg", (x - 0.06, -0.06, 0), (x + 0.06, 0.06, 2.8), "frame", r)
    box("panel_back", (0, -0.08, 1.2), (6.0, -0.02, 2.8), "frame", r)
    bm = bmesh.new()
    vs = [bm.verts.new(p) for p in [(0.05, 0.0, 1.25), (5.95, 0.0, 1.25), (5.95, 0.0, 2.75), (0.05, 0.0, 2.75)]]
    f = bm.faces.new(vs)
    uv = bm.loops.layers.uv.new("UVMap")
    for loop, (u, w) in zip(f.loops, [(0, 0), (1, 0), (1, 1), (0, 1)]):
        loop[uv].uv = (u, w)
    o = _obj("panel", bm, ["billboard"])
    o.parent = r
    return r


def _tree_round(name, h, crown):
    r = root(name)
    cyl("trunk", (0, 0, h * 0.25), 0.18, h * 0.5, "bark", segs=7, parent=r, r2=0.12)
    ico("crown", (0, 0, h * 0.62), crown, "leaf", (1, 1, 0.9), r)
    ico("crown2", (crown * 0.45, crown * 0.3, h * 0.5), crown * 0.6, "leaf_dark", (1, 1, 0.9), r)
    ico("crown3", (-crown * 0.4, -crown * 0.35, h * 0.55), crown * 0.55, "leaf", (1, 1, 0.9), r)
    return r


@part
def tree_round():
    """Laubbaum, etwa 7 m."""
    return _tree_round("tree_round", 7.0, 2.4)


@part
def tree_pine():
    """Nadelbaum, etwa 10 m, passt zum Inntal."""
    r = root("tree_pine")
    cyl("trunk", (0, 0, 1.0), 0.2, 2.0, "bark", segs=7, parent=r, r2=0.15)
    for i, (z, rad) in enumerate([(2.2, 2.0), (4.2, 1.6), (6.0, 1.2), (7.6, 0.8)]):
        cyl("cone", (0, 0, z + 1.1), rad, 2.6, "pine", segs=8, parent=r, r2=0.05, smooth=False)
    return r


@part
def bush():
    """Busch, etwa 1,2 m."""
    r = root("bush")
    ico("b1", (0, 0, 0.5), 0.7, "leaf", (1.2, 1.0, 0.8), r)
    ico("b2", (0.5, 0.2, 0.4), 0.5, "leaf_dark", (1, 1, 0.8), r)
    return r


@part
def marshal_post():
    """Streckenposten: kleines Häuschen mit Flaggenmast."""
    r = root("marshal_post")
    box("base", (0, -1.2, 0), (2.0, 0.0, 0.2), "concrete", r)
    box("booth", (0.2, -1.1, 0.2), (1.8, -0.1, 2.4), "wall", r)
    box("window", (0.35, -0.11, 1.3), (1.65, -0.08, 2.1), "glass", r)
    box("roof", (0.0, -1.3, 2.4), (2.0, 0.1, 2.55), "stripe_w", r)
    box("stripe", (0.2, -0.105, 2.15), (1.8, -0.09, 2.35), "stripe_r", r)
    box("mast", (1.95, -0.05, 0.2), (2.02, 0.02, 3.6), "post", r)
    box("flag", (2.02, -0.03, 2.9), (2.8, 0.0, 3.5), "flag", r)
    return r


@part
def pit_garage():
    """Boxengebäude, ein Garagenmodul 8 m breit, aneinanderreihbar. Vorne die Boxengasse."""
    r = root("pit_garage")
    W, D, H = 8.0, 14.0, 7.0
    box("floor", (0, -D, 0), (W, 0, 0.05), "concrete", r)
    box("back", (0, -D, 0), (W, -D + 0.3, H), "wall", r)
    box("side", (0, -D, 0), (0.25, 0, H), "wall", r)
    box("upper", (0, -0.6, 4.2), (W, 0, H), "wall", r)
    box("roof", (0, -D, H), (W, 0.6, H + 0.3), "wall", r)
    box("glass_band", (0.25, 0.0, 4.6), (W, 0.03, 6.4), "glass", r)
    box("team_band", (0.25, 0.0, 3.8), (W, 0.04, 4.2), "team", r)
    box("garage_dark", (0.25, -D + 0.3, 0.05), (W, -3.0, 4.2), "garage", r)
    box("inner_wall", (0.25, -3.05, 0.05), (W, -3.0, 4.2), "team", r)
    box("garage_ceiling", (0.25, -3.0, 4.15), (W, -0.6, 4.2), "garage", r)
    return r


@part
def pit_wall():
    """Boxenmauer, 4 m Segment, Betonmauer mit Kommandostand Dach."""
    r = root("pit_wall")
    box("wall", (0, -0.3, 0), (4.0, 0.0, 1.1), "concrete", r)
    box("paint", (0, 0.0, 0.0), (4.0, 0.005, 1.1), "stripe_w", r)
    box("desk", (0.2, -1.4, 0.0), (3.8, -0.3, 1.0), "frame", r)
    for x in (0.25, 3.75):
        box("post", (x - 0.05, -1.4, 1.0), (x + 0.05, -1.3, 2.8), "post", r)
    box("canopy", (0.0, -1.8, 2.8), (4.0, -0.1, 2.9), "team", r)
    box("screens", (0.6, -0.9, 1.0), (3.4, -0.8, 1.5), "glass", r)
    return r


@part
def start_gantry():
    """Startampel Brücke über 20 m (x von 0 bis 20, quer über die Strecke).
    Ursprung am linken Pfosten. Lampen Light_1 bis Light_5 einzeln zum Schalten."""
    r = root("start_gantry")
    S = 20.0
    for x in (0.0, S):
        box("pillar", (x - 0.3, -0.3, 0), (x + 0.3, 0.3, 7.2), "frame", r)
    box("beam", (-0.3, -0.35, 6.4), (S + 0.3, 0.35, 7.2), "frame", r)
    box("beam_stripe", (-0.3, 0.35, 6.6), (S + 0.3, 0.37, 7.0), "stripe_w", r)
    cx = S / 2
    box("light_panel", (cx - 2.2, 0.35, 5.0), (cx + 2.2, 0.55, 6.4), "frame", r)
    for i in range(5):
        x = cx - 1.6 + i * 0.8
        for z in (5.45, 5.95):
            lamp = cyl(f"Light_{i + 1}" if z > 5.5 else f"Light_{i + 1}_b", (x, 0.58, z), 0.2, 0.06,
                       "light_off", axis="Y", segs=12, parent=r)
    # untere Lampenreihe zur oberen dazuhängen, damit Light_N genau ein Objekt ist
    for i in range(5):
        a = bpy.data.objects[f"Light_{i + 1}"]
        b = bpy.data.objects[f"Light_{i + 1}_b"]
        bpy.ops.object.select_all(action="DESELECT")
        a.select_set(True)
        b.select_set(True)
        bpy.context.view_layer.objects.active = a
        bpy.ops.object.join()
    return r


# 7 Segment Ziffern aus Quadern, Segmente a b c d e f g
SEG = {"0": "abcdef", "1": "bc", "2": "abged", "3": "abgcd", "4": "fgbc", "5": "afgcd",
       "6": "afgedc", "7": "abc", "8": "abcdefg", "9": "abcdfg"}


def digits(text, x0, z0, h, y, key, parent, mirror_x=None):
    """Ziffern auf einer Fläche bei y, linke untere Ecke x0, z0, Höhe h. Von +Y aus gesehen liegt
    +X links, darum mit mirror_x um diese Achse spiegeln, damit die Zahl richtig herum steht."""
    w, t = h * 0.55, h * 0.12
    for k, ch in enumerate(text):
        x = x0 + k * (w + h * 0.25)
        segs = {
            "a": ((x, z0 + h - t), (x + w, z0 + h)), "g": ((x, z0 + h / 2 - t / 2), (x + w, z0 + h / 2 + t / 2)),
            "d": ((x, z0), (x + w, z0 + t)), "f": ((x, z0 + h / 2), (x + t, z0 + h)),
            "b": ((x + w - t, z0 + h / 2), (x + w, z0 + h)), "e": ((x, z0), (x + t, z0 + h / 2)),
            "c": ((x + w - t, z0), (x + w, z0 + h / 2)),
        }
        for s in SEG[ch]:
            (ax, az), (bx, bz) = segs[s]
            if mirror_x is not None:
                ax, bx = 2 * mirror_x - bx, 2 * mirror_x - ax
            box("digit", (ax, y, az), (bx, y + 0.01, bz), key, parent)


def _distance_board(meters):
    """Bremspunkt Tafel 1,4 x 1,1 m auf zwei Pfosten, Zahl zur Strecke (+Y)."""
    r = root(f"distance_board_{meters}")
    for x in (0.15, 1.25):
        box("leg", (x - 0.04, -0.12, 0), (x + 0.04, -0.04, 1.0), "post", r)
    box("panel", (0, -0.06, 0.9), (1.4, 0.0, 2.0), "stripe_w", r)
    box("rim", (0, -0.08, 0.88), (1.4, -0.06, 2.02), "frame", r)
    digits(str(meters), 0.16, 1.15, 0.6, 0.0, "frame", r, mirror_x=0.7)
    return r


@part
def distance_board_100():
    """Bremspunkt Tafel 100 m."""
    return _distance_board(100)


@part
def distance_board_200():
    """Bremspunkt Tafel 200 m."""
    return _distance_board(200)


@part
def distance_board_300():
    """Bremspunkt Tafel 300 m."""
    return _distance_board(300)


@part
def footbridge():
    """Fußgängerbrücke quer über die Strecke, Spannweite 30 m (x 0 bis 30) wie die Startampel.
    Werbefläche auf beiden Seiten (Material billboard, UV 0..1)."""
    r = root("footbridge")
    S, Z = 30.0, 6.0
    # Treppentürme an beiden Enden
    for x0 in (-3.0, S):
        box("tower", (x0, -1.6, 0), (x0 + 3.0, 1.6, Z + 3.0), "wall", r)
        box("tower_glass", (x0 + 0.3, 1.6, 1.0), (x0 + 2.7, 1.63, Z + 2.5), "glass", r)
        box("tower_roof", (x0 - 0.2, -1.8, Z + 3.0), (x0 + 3.2, 1.8, Z + 3.3), "roof", r)
    # Fachwerkträger: Unter und Obergurt, Pfosten, Diagonalen
    box("deck", (0, -1.4, Z), (S, 1.4, Z + 0.3), "frame", r)
    box("walk", (0, -1.2, Z + 0.3), (S, 1.2, Z + 0.32), "concrete", r)
    box("roof", (0, -1.6, Z + 2.8), (S, 1.6, Z + 3.0), "roof", r)
    for y in (-1.3, 1.3):
        box("top_chord", (0, y - 0.1, Z + 2.6), (S, y + 0.1, Z + 2.8), "frame", r)
        for k in range(11):
            x = k * S / 10
            box("strut", (x - 0.08, y - 0.08, Z + 0.3), (x + 0.08, y + 0.08, Z + 2.6), "frame", r)
        box("glass_side", (0, y - 0.02, Z + 1.3), (S, y + 0.02, Z + 2.6), "glass", r)
    # Werbebänder unter dem Geländer, Seite zur anrollenden Strecke und Rückseite
    for y, flip in ((1.42, False), (-1.42, True)):
        bm = bmesh.new()
        ya = y
        pts = [(0.3, ya, Z + 0.35), (S - 0.3, ya, Z + 0.35), (S - 0.3, ya, Z + 1.25), (0.3, ya, Z + 1.25)]
        if flip:
            pts = list(reversed(pts))
        f = bm.faces.new([bm.verts.new(p) for p in pts])
        uv = bm.loops.layers.uv.new("UVMap")
        uvs = [(0, 0), (1, 0), (1, 1), (0, 1)]
        if flip:
            uvs = [(0, 1), (1, 1), (1, 0), (0, 0)]
            uvs = [(1 - u, 1 - v) for u, v in uvs]
        for loop, (u, v) in zip(f.loops, uvs):
            loop[uv].uv = (u, v)
        o = _obj("banner", bm, ["billboard"])
        o.parent = r
    return r


@part
def tv_tower():
    """Kameraturm: Gerüst 5 m mit Plattform, Kamera und Sonnenschirm."""
    r = root("tv_tower")
    H = 5.0
    for x in (0.0, 2.0):
        for y in (-2.0, 0.0):
            box("leg", (x - 0.06, y - 0.06, 0), (x + 0.06, y + 0.06, H), "post", r)
    for z in (1.6, 3.2):
        box("brace_x", (0, -0.04, z), (2.0, 0.04, z + 0.08), "post", r)
        box("brace_x2", (0, -2.04, z), (2.0, -1.96, z + 0.08), "post", r)
        box("brace_y", (-0.04, -2.0, z), (0.04, 0.0, z + 0.08), "post", r)
        box("brace_y2", (1.96, -2.0, z), (2.04, 0.0, z + 0.08), "post", r)
    box("platform", (-0.2, -2.2, H), (2.2, 0.2, H + 0.12), "frame", r)
    box("rail_front", (-0.2, 0.15, H + 0.12), (2.2, 0.2, H + 1.1), "stripe_w", r)
    box("cam_body", (0.8, -0.6, H + 1.0), (1.3, -0.1, H + 1.3), "frame", r)
    cyl("cam_lens", (1.05, 0.05, H + 1.15), 0.1, 0.35, "glass", axis="Y", segs=10, parent=r)
    box("tripod", (1.0, -0.4, H + 0.12), (1.1, -0.3, H + 1.0), "post", r)
    box("operator", (0.85, -1.2, H + 0.12), (1.25, -0.9, H + 1.6), "flag", r)
    cyl("umbrella_pole", (1.0, -1.0, H + 1.6), 0.03, 1.6, "post", segs=6, parent=r)
    cyl("umbrella", (1.0, -1.0, H + 2.6), 1.3, 0.4, "stripe_r", segs=12, parent=r, r2=0.05, smooth=False)
    return r


@part
def floodlight():
    """Flutlichtmast 18 m mit Scheinwerferfeld zur Strecke (+Y)."""
    r = root("floodlight")
    cyl("mast", (0, 0, 9.0), 0.28, 18.0, "post", segs=10, parent=r, r2=0.16)
    box("base", (-0.6, -0.6, 0), (0.6, 0.6, 0.4), "concrete", r)
    box("frame", (-1.8, 0.1, 17.0), (1.8, 0.3, 19.4), "frame", r)
    for i in range(4):
        for j in range(3):
            x = -1.35 + i * 0.9
            z = 17.4 + j * 0.75
            cyl("lamp", (x, 0.35, z), 0.3, 0.12, "lamp", axis="Y", segs=10, parent=r)
    return r


@part
def paddock_tent():
    """Hospitality Zelt im Fahrerlager, 10 x 6 m, Dachrand in Teamfarbe (team_color)."""
    r = root("paddock_tent")
    W, D, H = 10.0, 6.0, 2.6
    box("floor", (0, -D, 0), (W, 0, 0.15), "frame", r)
    for x in (0.1, W / 2, W - 0.1):
        for y in (-D + 0.1, -0.1):
            box("pole", (x - 0.05, y - 0.05, 0.15), (x + 0.05, y + 0.05, H), "post", r)
    box("valance", (0, -D, H - 0.4), (W, 0, H), "team", r)
    box("back_wall", (0, -D, 0.15), (W, -D + 0.05, H - 0.4), "roof", r)
    bm = bmesh.new()
    v = [bm.verts.new(p) for p in [(0, -D, H), (W, -D, H), (W, 0, H), (0, 0, H),
                                   (0, -D / 2, H + 1.4), (W, -D / 2, H + 1.4)]]
    for f in ((v[0], v[1], v[5], v[4]), (v[4], v[5], v[2], v[3]), (v[0], v[4], v[3]), (v[1], v[2], v[5])):
        bm.faces.new(f)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    o = _obj("roof", bm, ["roof"])
    o.parent = r
    for x in (2.0, 5.0, 8.0):
        cyl("table", (x, -3.0, 0.9), 0.45, 0.05, "roof", segs=10, parent=r)
        cyl("table_leg", (x, -3.0, 0.5), 0.04, 0.75, "post", segs=6, parent=r)
    return r


# ---------------------------------------------------------------- Ausgabe

def export(r, path):
    bpy.ops.object.select_all(action="DESELECT")
    r.select_set(True)
    for c in r.children_recursive:
        c.select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(path), export_format="GLB", use_selection=True,
                              export_apply=True, export_yup=True, export_materials="EXPORT")


def render_preview(roots, path):
    x = 0.0
    layout = {
        "barrier_armco": (0, 0), "tyre_wall": (6, 0), "concrete_wall": (12, 0), "pit_wall": (18, 0),
        "billboard": (24, 0), "marshal_post": (32, 0),
        "bush": (36, 0), "tree_round": (40, -2), "tree_pine": (46, -3),
        "grandstand": (0, -12), "pit_garage": (26, -10), "start_gantry": (0, 8),
        "distance_board_300": (50, 0), "distance_board_200": (52.5, 0), "distance_board_100": (55, 0),
        "tv_tower": (58, -1), "floodlight": (14, -24), "paddock_tent": (52, -10),
        "footbridge": (66, -12),
    }
    for name, r in roots.items():
        px, py = layout.get(name, (x, -30))
        r.location = (px, py, 0)
        if name == "footbridge":
            r.rotation_euler = (0, 0, math.radians(90))   # quer über die Straße
        if name == "pit_garage":
            for k in (1, 2):
                c = r.copy()
                bpy.context.collection.objects.link(c)
                for ch in r.children:
                    cc = ch.copy()
                    bpy.context.collection.objects.link(cc)
                    cc.parent = c
                c.location = (px + 8 * k, py, 0)
    bpy.ops.mesh.primitive_plane_add(size=200, location=(20, 0, -0.01))
    g = bpy.context.active_object
    g.data.materials.append(M["leaf_dark"])
    bpy.ops.mesh.primitive_plane_add(size=1, location=(20, 4.0, 0.0))
    road = bpy.context.active_object
    road.scale = (70, 6, 1)
    road.data.materials.append(M["asphalt"])
    sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
    sun.data.energy = 3.5
    sun.rotation_euler = (math.radians(50), 0, math.radians(200))
    bpy.context.collection.objects.link(sun)
    world = bpy.data.worlds.new("World")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.55, 0.65, 0.8, 1)
    bpy.context.scene.world = world
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
    cam.data.lens = 18
    bpy.context.collection.objects.link(cam)
    cam.location = (38, 44, 22)
    tgt = Vector((36, -6, 1.0))
    cam.rotation_euler = (tgt - cam.location).to_track_quat("-Z", "Y").to_euler()
    sc = bpy.context.scene
    sc.camera = cam
    sc.render.resolution_x, sc.render.resolution_y = 1800, 1000
    try:
        sc.render.engine = "BLENDER_EEVEE"
    except TypeError:
        sc.render.engine = "BLENDER_EEVEE_NEXT"
    sc.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)
    print(f"[kit] Vorschau: {path}")


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    preview = Path(argv[argv.index("--preview") + 1]) if "--preview" in argv else None
    bpy.ops.wm.read_factory_settings(use_empty=True)
    materials()
    OUT.mkdir(parents=True, exist_ok=True)
    roots = {}
    for name, fn in PARTS.items():
        r = fn()
        join_children(r)
        export(r, OUT / f"{name}.glb")
        tris = 0
        for c in r.children:
            c.data.calc_loop_triangles()
            tris += len(c.data.loop_triangles)
        print(f"[kit] {name}.glb  {tris} Dreiecke")
        roots[name] = r
    if preview:
        render_preview(roots, preview)


main()
