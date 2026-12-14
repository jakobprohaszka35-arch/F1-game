"""Baut ein fiktives Low Poly Formelauto und exportiert es als .glb für Godot.

Aufruf (headless):
    blender --background --factory-startup --python tools/blender/build_formula_car.py -- [--out PFAD.glb] [--preview PFAD.png]

Konventionen (passen zu src/race/car_visual.gd):
  * Blender +X = Fahrtrichtung vorne, +Z = oben. Der glTF Export dreht auf Y oben,
    in Godot ist dann +X vorne und +Y oben.
  * Ursprung: Mitte zwischen den Achsen, auf Bodenhöhe.
  * Lackierung über drei Materialien, die im Spiel pro Team überschrieben werden:
      Livery_Primary, Livery_Secondary, Livery_Accent
    Feste Materialien: Carbon, Tyre, Rim, Cockpit, BrakeLight.
  * Räder sind eigene Objekte (Wheel_FL, Wheel_FR, Wheel_RL, Wheel_RR) mit Ursprung
    in der Radnabe, damit Godot sie lenken und drehen kann.
  * Bremslicht ist ein eigenes Objekt (BrakeLight) zum Ein und Ausblenden.

Alles selbst modelliert, keine fremden Assets, keine echten Teams oder Marken.
"""

import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Vector

REPO = Path(__file__).resolve().parents[2]


def parse_args():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    out = REPO / "assets" / "models" / "cars" / "formula_car.glb"
    preview = None
    i = 0
    while i < len(argv):
        if argv[i] == "--out":
            out = Path(argv[i + 1]); i += 2
        elif argv[i] == "--preview":
            preview = Path(argv[i + 1]); i += 2
        else:
            i += 1
    return out, preview


# ---------------------------------------------------------------- Szene

def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def make_mat(name, color, metallic=0.0, roughness=0.5, emission=None):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (*color, 1.0)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    if emission:
        bsdf.inputs["Emission Color"].default_value = (*emission, 1.0)
        bsdf.inputs["Emission Strength"].default_value = 4.0
    m.diffuse_color = (*color, 1.0)
    return m


def srgb(hexstr):
    h = hexstr.lstrip("#")
    c = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return tuple(x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c)


MATS = {}


def materials():
    # Standardfarben = neutrale Werkslackierung, im Spiel pro Team überschrieben
    MATS["primary"] = make_mat("Livery_Primary", srgb("#c9ced6"), 0.3, 0.35)
    MATS["secondary"] = make_mat("Livery_Secondary", srgb("#1f6feb"), 0.3, 0.35)
    MATS["accent"] = make_mat("Livery_Accent", srgb("#ffffff"), 0.2, 0.4)
    # Endmaterialien für den Export: "livery" (Karosserie, Maske in Vertexfarben, UV für
    # livery.png) und "helmet" (eigene UVs für helmet.png)
    MATS["livery"] = make_mat("livery", (1.0, 1.0, 1.0), 0.3, 0.35)
    MATS["helmet"] = make_mat("helmet", srgb("#ffffff"), 0.1, 0.3)
    MATS["carbon"] = make_mat("Carbon", srgb("#17191c"), 0.1, 0.45)
    MATS["tyre"] = make_mat("Tyre", srgb("#151515"), 0.0, 0.9)
    MATS["rim"] = make_mat("Rim", srgb("#5b6068"), 0.9, 0.3)
    # Reifenmischung: im Spiel umfärben (weich rot, mittel gelb, hart weiß, Intermediate grün, Regen blau)
    MATS["compound"] = make_mat("Tyre_Compound", srgb("#e8c21a"), 0.0, 0.7)
    MATS["cockpit"] = make_mat("Cockpit", srgb("#060708"), 0.0, 0.6)
    MATS["brake"] = make_mat("BrakeLight", srgb("#ff2020"), 0.0, 0.4, emission=srgb("#ff2020"))


def new_obj(name, bm, mat_keys, smooth=False):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for k in mat_keys:
        me.materials.append(MATS[k])
    if smooth:
        for p in me.polygons:
            p.use_smooth = True
    ob = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(ob)
    return ob


# ---------------------------------------------------------------- Formen

def ring(cx, hw, zb, zt, n, power):
    """Querschnitt als Superellipse: hw halbe Breite, zb unten, zt oben."""
    zc, hh = (zb + zt) / 2, (zt - zb) / 2
    pts = []
    for i in range(n):
        a = 2 * math.pi * i / n
        c, s = math.cos(a), math.sin(a)
        y = hw * math.copysign(abs(c) ** (2 / power), c)
        z = zc + hh * math.copysign(abs(s) ** (2 / power), s)
        pts.append(Vector((cx, y, z)))
    return pts


def loft(name, sections, mat="primary", n=16, smooth=True, mat_bottom=None):
    """sections: Liste von (x, halbe Breite, z unten, z oben, Rundheit)."""
    bm = bmesh.new()
    rings = []
    for x, hw, zb, zt, pw in sections:
        rings.append([bm.verts.new(p) for p in ring(x, hw, zb, zt, n, pw)])
    for r0, r1 in zip(rings, rings[1:]):
        for i in range(n):
            j = (i + 1) % n
            f = bm.faces.new((r0[i], r0[j], r1[j], r1[i]))
            if mat_bottom is not None:
                # untere Hälfte (sin < 0) bekommt zweites Material
                a = 2 * math.pi * (i + 0.5) / n
                f.material_index = 1 if math.sin(a) < -0.2 else 0
    bm.faces.new(list(reversed(rings[0])))
    bm.faces.new(rings[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    keys = [mat] + ([mat_bottom] if mat_bottom else [])
    return new_obj(name, bm, keys, smooth)


def box(name, size, loc, mat, bevel=0.0):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co = Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2])) + Vector(loc)
    ob = new_obj(name, bm, [mat])
    if bevel:
        mod = ob.modifiers.new("bevel", "BEVEL")
        mod.width = bevel
        mod.segments = 1
    return ob


def wing(name, x, z, span, chord, thick, mat, sweep=0.0, droop=0.0, n_span=6):
    """Flügelprofil: dünnes, leicht gewölbtes Blatt über die Spannweite."""
    bm = bmesh.new()
    prof = [(0.0, 0.0), (0.15, 0.6), (0.5, 1.0), (1.0, 0.25),
            (1.0, -0.05), (0.5, 0.1), (0.15, -0.1)]
    rows = []
    for k in range(n_span + 1):
        t = k / n_span
        y = -span / 2 + span * t
        off = abs(2 * t - 1)
        row = []
        for px, pz in prof:
            row.append(bm.verts.new(Vector((
                x - px * chord - sweep * off,
                y,
                z + pz * thick - droop * (1 - off) + 0.25 * thick * px,
            ))))
        rows.append(row)
    m = len(prof)
    for r0, r1 in zip(rows, rows[1:]):
        for i in range(m):
            j = (i + 1) % m
            bm.faces.new((r0[i], r0[j], r1[j], r1[i]))
    bm.faces.new(rows[0])
    bm.faces.new(list(reversed(rows[-1])))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return new_obj(name, bm, [mat])


def tube(name, pts, radius, mat, n=8):
    bm = bmesh.new()
    rings = []
    for i, p in enumerate(pts):
        d = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
        up = Vector((0, 0, 1)) if abs(d.z) < 0.9 else Vector((1, 0, 0))
        a = d.cross(up).normalized()
        b = d.cross(a).normalized()
        rings.append([bm.verts.new(p + radius * (math.cos(t) * a + math.sin(t) * b))
                      for t in (2 * math.pi * k / n for k in range(n))])
    for r0, r1 in zip(rings, rings[1:]):
        for k in range(n):
            bm.faces.new((r0[k], r0[(k + 1) % n], r1[(k + 1) % n], r1[k]))
    bm.faces.new(list(reversed(rings[0])))
    bm.faces.new(rings[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return new_obj(name, bm, [mat], smooth=True)


def wheel(name, loc, radius, width, rim_r):
    """Reifen plus Felge, Ursprung in der Nabe, Achse entlang Y."""
    bm = bmesh.new()
    n = 24
    s0 = rim_r + (radius - rim_r) * 0.45
    s1 = rim_r + (radius - rim_r) * 0.62
    prof = [  # (radius, y) Querschnitt des Reifens von innen nach außen
        (rim_r, -width / 2), (s0, -width / 2), (s1, -width / 2),
        (radius - 0.04, -width / 2), (radius, -width / 2 + 0.05),
        (radius, width / 2 - 0.05), (radius - 0.04, width / 2),
        (s1, width / 2), (s0, width / 2), (rim_r, width / 2),
    ]
    stripe_segments = {1, 7}  # Ring auf beiden Flanken: Farbe der Reifenmischung
    rings = []
    for r, y in prof:
        rings.append([bm.verts.new(Vector((r * math.cos(2 * math.pi * k / n), y,
                                           r * math.sin(2 * math.pi * k / n))))
                      for k in range(n)])
    for si, (r0, r1) in enumerate(zip(rings, rings[1:])):
        for k in range(n):
            f = bm.faces.new((r0[k], r0[(k + 1) % n], r1[(k + 1) % n], r1[k]))
            if si in stripe_segments:
                f.material_index = 2
    # Felgenscheiben links und rechts, leicht eingesetzt
    for side in (-1, 1):
        y = side * (width / 2 - 0.03)
        c = bm.verts.new(Vector((0, y - side * 0.03, 0)))
        rim = [bm.verts.new(Vector((rim_r * math.cos(2 * math.pi * k / n), y,
                                    rim_r * math.sin(2 * math.pi * k / n)))) for k in range(n)]
        outer = rings[0] if side < 0 else rings[-1]
        for k in range(n):
            f1 = bm.faces.new((outer[k], outer[(k + 1) % n], rim[(k + 1) % n], rim[k]))
            f1.material_index = 1
            f2 = bm.faces.new((rim[k], rim[(k + 1) % n], c))
            f2.material_index = 1
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    ob = new_obj(name, bm, ["tyre", "rim", "compound"], smooth=True)
    ob.location = loc
    ob.data.polygons.foreach_set("use_smooth", [True] * len(ob.data.polygons))
    return ob


# ---------------------------------------------------------------- Auto

WHEELBASE_HALF = 1.8
TRACK_F, TRACK_R = 0.80, 0.78
R_F, R_R = 0.33, 0.36
W_F, W_R = 0.34, 0.40


def build_car():
    parts = []
    # Monocoque und Nase in einem Stück, unten Carbon
    parts.append(loft("Monocoque", [
        (3.05, 0.06, 0.16, 0.24, 2.2),
        (2.70, 0.11, 0.15, 0.32, 2.4),
        (2.10, 0.17, 0.14, 0.42, 2.6),
        (1.40, 0.25, 0.12, 0.55, 3.0),
        (0.80, 0.32, 0.10, 0.66, 3.4),
        (0.15, 0.40, 0.08, 0.72, 3.6),
        (-0.55, 0.36, 0.08, 0.80, 3.4),
        (-1.40, 0.26, 0.10, 0.66, 3.0),
        (-2.05, 0.14, 0.14, 0.48, 2.6),
        (-2.45, 0.08, 0.20, 0.36, 2.2),
    ], mat="primary", mat_bottom="carbon"))

    # Seitenkästen links und rechts
    for side, tag in ((1, "L"), (-1, "R")):
        sp = loft(f"Sidepod_{tag}", [
            (0.60, 0.20, 0.24, 0.48, 5.0),
            (0.45, 0.24, 0.16, 0.52, 5.0),
            (-0.10, 0.25, 0.10, 0.50, 4.5),
            (-0.80, 0.20, 0.10, 0.40, 3.5),
            (-1.60, 0.08, 0.12, 0.24, 2.6),
        ], mat="primary", mat_bottom="secondary", n=16)
        sp.location = (0, side * 0.46, 0)
        parts.append(sp)
        # Lufteinlass schwarz, in die Front des Seitenkastens eingesetzt
        parts.append(box(f"Intake_{tag}", (0.06, 0.30, 0.16), (0.60, side * 0.48, 0.38), "cockpit"))

    # Motorabdeckung mit Airbox und Finne
    parts.append(loft("EngineCover", [
        (-0.30, 0.16, 0.70, 1.02, 2.6),
        (-0.70, 0.20, 0.66, 1.00, 2.8),
        (-1.40, 0.15, 0.55, 0.82, 2.6),
        (-2.10, 0.06, 0.40, 0.55, 2.2),
    ], mat="primary", n=12))
    parts.append(box("Airbox", (0.04, 0.20, 0.16), (-0.28, 0, 0.92), "cockpit"))
    fin = bmesh.new()
    vs = [fin.verts.new(v) for v in [(-0.70, -0.01, 0.98), (-2.30, -0.01, 0.62), (-2.30, -0.01, 0.98),
                                     (-0.70, 0.01, 0.98), (-2.30, 0.01, 0.62), (-2.30, 0.01, 0.98)]]
    fin.faces.new((vs[0], vs[1], vs[2])); fin.faces.new((vs[5], vs[4], vs[3]))
    fin.faces.new((vs[0], vs[3], vs[4], vs[1])); fin.faces.new((vs[1], vs[4], vs[5], vs[2]))
    fin.faces.new((vs[2], vs[5], vs[3], vs[0]))
    bmesh.ops.recalc_face_normals(fin, faces=fin.faces)
    parts.append(new_obj("SharkFin", fin, ["accent"]))

    # Cockpit Öffnung und Kopfstütze
    parts.append(loft("CockpitOpening", [
        (0.55, 0.20, 0.66, 0.74, 3.0),
        (0.05, 0.24, 0.66, 0.79, 3.0),
        (-0.30, 0.20, 0.66, 0.82, 3.0),
    ], mat="cockpit", n=12))
    parts.append(loft("Helmet", [
        (0.05, 0.08, 0.72, 0.90, 2.0),
        (-0.08, 0.13, 0.72, 0.98, 2.0),
        (-0.24, 0.12, 0.72, 0.96, 2.0),
        (-0.32, 0.06, 0.74, 0.88, 2.0),
    ], mat="helmet", n=12))

    # Halo
    halo_pts = [Vector((0.55, 0, 0.74)), Vector((0.40, 0, 0.92)), Vector((0.15, 0, 0.98))]
    for k in range(9):
        a = math.pi * k / 8
        halo_pts.append(Vector((-0.05 - 0.28 * math.sin(a), 0.26 * math.cos(a), 0.98)))
    parts.append(tube("Halo_Top", halo_pts[2:], 0.025, "carbon"))
    parts.append(tube("Halo_Pillar", halo_pts[:3], 0.03, "carbon"))
    for side in (1, -1):
        parts.append(tube(f"Halo_Leg{side}", [Vector((-0.33, side * 0.26, 0.98)),
                                              Vector((-0.40, side * 0.28, 0.78))], 0.025, "carbon"))

    # Frontflügel: zwei Elemente plus Endplatten
    parts.append(wing("FrontWing_Main", 3.30, 0.08, 1.90, 0.42, 0.035, "secondary", sweep=0.10, droop=0.0))
    parts.append(wing("FrontWing_Flap", 3.00, 0.15, 1.86, 0.26, 0.03, "accent", sweep=0.08, droop=0.04))
    parts.append(wing("FrontWing_Flap2", 2.80, 0.22, 1.80, 0.18, 0.025, "secondary", sweep=0.06, droop=0.07))
    # Seitliche Leitbleche vor den Seitenkästen und Kante am Unterboden
    for side in (1, -1):
        parts.append(box(f"SideDeflector_{side}", (0.50, 0.015, 0.30), (0.95, side * 0.40, 0.25), "carbon"))
        parts.append(box(f"FloorEdge_{side}", (2.20, 0.03, 0.06), (-0.40, side * 0.70, 0.08), "secondary"))
    # Kamera auf der Airbox (Akzentfarbe)
    parts.append(box("TCam", (0.10, 0.16, 0.03), (-0.20, 0, 1.06), "accent"))
    for side in (1, -1):
        parts.append(box(f"FrontEndplate_{side}", (0.50, 0.02, 0.22), (3.00, side * 0.94, 0.15), "secondary"))
    parts.append(box("NosePylon", (0.30, 0.05, 0.10), (2.95, 0, 0.17), "carbon"))

    # Heckflügel
    parts.append(wing("RearWing_Main", -2.30, 0.86, 1.00, 0.34, 0.04, "secondary"))
    parts.append(wing("RearWing_Flap", -2.48, 0.98, 1.00, 0.20, 0.03, "accent"))
    for side in (1, -1):
        parts.append(box(f"RearEndplate_{side}", (0.60, 0.02, 0.62), (-2.45, side * 0.51, 0.70), "secondary"))
    parts.append(box("RearWingPylon", (0.20, 0.03, 0.40), (-2.30, 0, 0.62), "carbon"))
    parts.append(wing("Beamwing", -2.40, 0.36, 0.96, 0.20, 0.025, "carbon"))

    # Unterboden und Diffusor
    parts.append(box("Floor", (4.40, 1.40, 0.03), (-0.10, 0, 0.05), "carbon"))
    diff = bmesh.new()
    v = [diff.verts.new(p) for p in [(-2.30, -0.60, 0.035), (-2.30, 0.60, 0.035),
                                     (-2.80, 0.60, 0.30), (-2.80, -0.60, 0.30)]]
    diff.faces.new(v)
    bmesh.ops.solidify(diff, geom=diff.faces[:], thickness=0.02)
    parts.append(new_obj("Diffuser", diff, ["carbon"]))

    # Radaufhängung (Querlenker) als dünne Röhren
    for x, track, zc in ((WHEELBASE_HALF, TRACK_F, R_F), (-WHEELBASE_HALF, TRACK_R, R_R)):
        for side in (1, -1):
            hub = Vector((x, side * (track - 0.12), zc))
            body_x = x - 0.15 if x > 0 else x + 0.15
            for dz in (0.10, -0.08):
                parts.append(tube("Wishbone", [Vector((body_x, side * 0.22, zc + dz * 0.6)),
                                               hub + Vector((0, 0, dz))], 0.016, "carbon", n=6))

    # Spiegel
    for side in (1, -1):
        parts.append(box(f"Mirror_{side}", (0.06, 0.14, 0.07), (0.45, side * 0.50, 0.78), "secondary"))
        parts.append(tube(f"MirrorStalk_{side}", [Vector((0.47, side * 0.28, 0.62)),
                                                  Vector((0.46, side * 0.44, 0.77))], 0.014, "carbon", n=6))

    # Bremslicht (eigenes Objekt, im Spiel ein und ausblenden), am Crashelement
    parts.append(box("BrakeLight", (0.03, 0.10, 0.06), (-2.46, 0, 0.29), "brake"))

    # Rumpf zusammenführen, bewegliche Teile bleiben getrennt
    body_parts = [p for p in parts if p.name != "BrakeLight"]
    bpy.ops.object.select_all(action="DESELECT")
    for p in body_parts:
        p.select_set(True)
    bpy.context.view_layer.objects.active = body_parts[0]
    for p in body_parts:
        for m in p.modifiers:
            bpy.context.view_layer.objects.active = p
            bpy.ops.object.modifier_apply(modifier=m.name)
    bpy.context.view_layer.objects.active = body_parts[0]
    bpy.ops.object.join()
    body = bpy.context.view_layer.objects.active
    body.name = "Body"
    body.data.name = "Body"
    livery_setup(body)

    wheels = []
    for name, x, track, r, w in (("Wheel_FL", WHEELBASE_HALF, TRACK_F, R_F, W_F),
                                 ("Wheel_FR", WHEELBASE_HALF, -TRACK_F, R_F, W_F),
                                 ("Wheel_RL", -WHEELBASE_HALF, TRACK_R, R_R, W_R),
                                 ("Wheel_RR", -WHEELBASE_HALF, -TRACK_R, R_R, W_R)):
        wheels.append(wheel(name, (x, track, r), r, w, r * 0.62))

    root = bpy.data.objects.new("FormulaCar", None)
    bpy.context.collection.objects.link(root)
    for ob in [body, bpy.data.objects["BrakeLight"], *wheels]:
        ob.parent = root
    return root


# ---------------------------------------------------------------- Lackierung

TEMPLATE_DIR = REPO / "assets" / "templates"
MASK = {"Livery_Primary": (1, 0, 0), "Livery_Secondary": (0, 1, 0), "Livery_Accent": (0, 0, 1)}
TEMPLATE_COLORS = {"Livery_Primary": "#9fb7d9", "Livery_Secondary": "#f0a35e", "Livery_Accent": "#8fd18a",
                   "helmet": "#d9d9d9"}


def _select_faces(me, names):
    idx = {i for i, m in enumerate(me.materials) if m and m.name in names}
    for p in me.polygons:
        p.select = p.material_index in idx
    return idx


def _unwrap(ob, names, template_path):
    me = ob.data
    bpy.ops.object.mode_set(mode="OBJECT")
    _select_faces(me, names)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(60), island_margin=0.006,
                             area_weight=0.0, correct_aspect=True, scale_to_bounds=True)
    bpy.ops.object.mode_set(mode="OBJECT")
    TEMPLATE_DIR.mkdir(parents=True, exist_ok=True)
    write_uv_template(me, names, template_path)


def write_uv_template(me, names, path, size=2048):
    """UV Vorlage ohne GPU: Flächen in Bereichsfarbe füllen, Kanten dunkel zeichnen."""
    import numpy as np
    img = np.zeros((size, size, 4), dtype=np.float32)
    img[..., :3] = 0.12
    img[..., 3] = 1.0
    uv = me.uv_layers.active.data
    idx = {i: m for i, m in enumerate(me.materials) if m and m.name in names}
    me.calc_loop_triangles()
    ys, xs = np.mgrid[0:size, 0:size]
    for tri in me.loop_triangles:
        m = idx.get(tri.material_index)
        if m is None:
            continue
        col = np.array(srgb_to_display(TEMPLATE_COLORS.get(m.name, "#cccccc")))
        p = np.array([uv[li].uv[:] for li in tri.loops]) * (size - 1)
        x0, y0 = np.floor(p.min(0)).astype(int)
        x1, y1 = np.ceil(p.max(0)).astype(int)
        x0, y0, x1, y1 = max(x0, 0), max(y0, 0), min(x1, size - 1), min(y1, size - 1)
        if x1 < x0 or y1 < y0:
            continue
        X = xs[y0:y1 + 1, x0:x1 + 1] + 0.5
        Y = ys[y0:y1 + 1, x0:x1 + 1] + 0.5
        (ax, ay), (bx, by), (cx, cy) = p
        d = (by - cy) * (ax - cx) + (cx - bx) * (ay - cy)
        if abs(d) < 1e-9:
            continue
        l1 = ((by - cy) * (X - cx) + (cx - bx) * (Y - cy)) / d
        l2 = ((cy - ay) * (X - cx) + (ax - cx) * (Y - cy)) / d
        l3 = 1 - l1 - l2
        inside = (l1 >= -0.002) & (l2 >= -0.002) & (l3 >= -0.002)
        img[y0:y1 + 1, x0:x1 + 1, :3][inside] = col
    # Kanten der Polygone (nicht der Dreiecke) als Linien
    for poly in me.polygons:
        if poly.material_index not in idx:
            continue
        pts = [np.array(uv[li].uv[:]) * (size - 1) for li in poly.loop_indices]
        for a, b in zip(pts, pts[1:] + pts[:1]):
            n = int(max(abs(b - a).max(), 1)) * 2
            t = np.linspace(0, 1, n)[:, None]
            q = np.clip(np.round(a + (b - a) * t).astype(int), 0, size - 1)
            img[q[:, 1], q[:, 0], :3] = 0.05
    im = bpy.data.images.new(path.stem, size, size, alpha=True)
    im.pixels.foreach_set(img.ravel())
    im.filepath_raw = str(path)
    im.file_format = "PNG"
    im.save()
    print(f"[car] Vorlage: {path}")


def srgb_to_display(hexstr):
    h = hexstr.lstrip("#")
    return [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]


def livery_setup(body):
    """Karosserie: Maske für Primär/Sekundär/Akzent in Vertexfarben (R/G/B), UVs für eine
    2048er Lackierungstextur, Vorlagen als PNG. Danach ein einziges Material "livery"."""
    me = body.data
    bpy.context.view_layer.objects.active = body
    body.select_set(True)
    if not me.uv_layers:
        me.uv_layers.new(name="UVMap")

    # Vertexfarben als Maske, alles andere weiß (Godot nutzt Vertexfarben sonst als Grundfarbe)
    col = me.color_attributes.new("Col", "BYTE_COLOR", "CORNER")
    for p in me.polygons:
        m = me.materials[p.material_index]
        rgb = MASK.get(m.name if m else "", (1, 1, 1))
        for li in p.loop_indices:
            col.data[li].color = (*rgb, 1.0)
    me.color_attributes.active_color = col

    # Vorlagen in gut unterscheidbaren Farben
    for m in me.materials:
        if m and m.name in TEMPLATE_COLORS:
            m.diffuse_color = (*srgb(TEMPLATE_COLORS[m.name]), 1.0)
    _unwrap(body, set(MASK), TEMPLATE_DIR / "car_livery_template.png")
    _unwrap(body, {"helmet"}, TEMPLATE_DIR / "helmet_template.png")

    # Die drei Lackierungsslots zu einem Material "livery" zusammenlegen
    livery_idx = len(me.materials)
    me.materials.append(MATS["livery"])
    old = {i for i, m in enumerate(me.materials) if m and m.name in MASK}
    for p in me.polygons:
        if p.material_index in old:
            p.material_index = livery_idx
    for i in sorted(old, reverse=True):
        me.materials.pop(index=i)

# ---------------------------------------------------------------- Ausgabe

def export_glb(path):
    path.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.export_scene.gltf(
        filepath=str(path),
        export_format="GLB",
        use_selection=True,
        export_apply=True,
        export_yup=True,
        export_materials="EXPORT",
        export_vertex_color="ACTIVE",
    )
    print(f"[car] exportiert: {path}")


def preview_livery_mat(cols, i):
    """Wie der Godot Shader: Farbe = Primär*R + Sekundär*G + Akzent*B aus der Vertexmaske."""
    m = MATS["livery"].copy()
    m.name = f"livery_preview_{i}"
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    attr = nt.nodes.new("ShaderNodeVertexColor")
    attr.layer_name = "Col"
    sep = nt.nodes.new("ShaderNodeSeparateColor")
    nt.links.new(attr.outputs["Color"], sep.inputs["Color"])
    acc = None
    for ch, key in (("Red", "primary"), ("Green", "secondary"), ("Blue", "accent")):
        mix = nt.nodes.new("ShaderNodeMix")
        mix.data_type = "RGBA"
        mix.inputs["A"].default_value = (0, 0, 0, 1)
        mix.inputs["B"].default_value = (*srgb(cols[key]), 1)
        nt.links.new(sep.outputs[ch], mix.inputs["Factor"])
        if acc is None:
            acc = mix.outputs["Result"]
        else:
            add = nt.nodes.new("ShaderNodeMix")
            add.data_type = "RGBA"
            add.blend_type = "ADD"
            add.inputs["Factor"].default_value = 1.0
            nt.links.new(acc, add.inputs["A"])
            nt.links.new(mix.outputs["Result"], add.inputs["B"])
            acc = add.outputs["Result"]
    nt.links.new(acc, bsdf.inputs["Base Color"])
    return m


def render_preview(path):
    """Drei Autos in Beispielfarben aus data/teams.json, als Test für die Lackierung."""
    import json
    teams = json.loads((REPO / "data" / "teams.json").read_text(encoding="utf-8"))["teams"]
    picks = [teams[0], teams[1], teams[2]]
    root = bpy.data.objects["FormulaCar"]
    cars = [root]
    for i in range(1, 3):
        new_root = root.copy()
        bpy.context.collection.objects.link(new_root)
        for ch in root.children:
            c = ch.copy()
            c.data = ch.data.copy()
            bpy.context.collection.objects.link(c)
            c.parent = new_root
        cars.append(new_root)
    for i, (car, team) in enumerate(zip(cars, picks)):
        car.location = (i * -1.2, (i - 1) * 2.6, 0)
        cols = team["colors"]
        remap = {"livery": preview_livery_mat(cols, i), "helmet": MATS["helmet"].copy()}
        remap["helmet"].node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = \
            (*srgb(cols["accent"]), 1)
        for ch in car.children:
            for slot in ch.material_slots:
                if slot.material and slot.material.name in remap:
                    slot.material = remap[slot.material.name]

    # Boden, Licht, Kamera
    bpy.ops.mesh.primitive_plane_add(size=40, location=(0, 0, 0))
    ground = bpy.context.active_object
    ground.data.materials.append(make_mat("Ground", srgb("#3a3d42"), 0.0, 0.8))
    sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
    sun.data.energy = 3.5
    sun.rotation_euler = (math.radians(50), 0, math.radians(140))
    bpy.context.collection.objects.link(sun)
    world = bpy.data.worlds.new("World")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.55, 0.62, 0.72, 1)
    world.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.9
    bpy.context.scene.world = world
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
    cam.data.lens = 50
    bpy.context.collection.objects.link(cam)
    cam.location = (7.5, -7.5, 3.6)
    target = Vector((-1.0, 0.0, 0.4))
    cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
    sc = bpy.context.scene
    sc.camera = cam
    sc.render.resolution_x, sc.render.resolution_y = 1600, 900
    sc.render.film_transparent = False
    try:
        sc.render.engine = "BLENDER_EEVEE"
    except TypeError:
        sc.render.engine = "BLENDER_EEVEE_NEXT"
    sc.render.filepath = str(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.render.render(write_still=True)
    print(f"[car] Vorschau: {path}")


def main():
    out, preview = parse_args()
    reset_scene()
    materials()
    build_car()
    export_glb(out)
    if preview:
        render_preview(preview)
    tris = sum(len(o.data.loop_triangles) for o in bpy.data.objects
               if o.type == "MESH" and (o.data.calc_loop_triangles() or True) and o.name != "Plane")
    print(f"[car] Dreiecke gesamt (inkl. Vorschau Kopien): {tris}")


main()
