"""
Build a ~3,000-triangle 3D model of the tall ship Lady Washington (Puget Sound brig)
with animatable billowing sails (Shape Keys + looping Animation),
save art/lady_washington.blend, export assets/models/lady_washington.glb,
and render preview images.

Run via:
  /Applications/Blender.app/Contents/MacOS/Blender --background --python tools/build_lady_washington.py
"""

import math
import os
import sys
import bpy
import bmesh
from mathutils import Vector, Matrix, Euler

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
REPO_ROOT = os.path.dirname(SCRIPT_DIR)
BLEND_OUT = os.path.join(REPO_ROOT, "art", "lady_washington.blend")
GLB_OUT = os.path.join(REPO_ROOT, "assets", "models", "lady_washington.glb")
PREVIEW_DIR = os.environ.get("LADY_WASHINGTON_PREVIEW_DIR", os.path.join(REPO_ROOT, "art"))

# Coordinate convention:
#   +Y = Bow (forward)   -> exports to -Z in glTF/Godot (Godot forward)
#   -Y = Stern (aft)
#   +X = Starboard (right)
#   -X = Port (left)
#   +Z = Up, Z = 0.0 is the waterline


# ---------------------------------------------------------------------------
# Scene Reset & Helpers
# ---------------------------------------------------------------------------
def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def _hash2(ix, iy):
    """Deterministic pseudo-random float in [0, 1) for procedural texture pixels."""
    n = (ix * 374761393 + iy * 668265263) ^ (ix * 1274126177)
    n = (n ^ (n >> 13)) * 1274126177
    return ((n ^ (n >> 16)) & 0xFFFFFF) / 16777216.0


def _smooth_noise(x, y):
    ix = int(math.floor(x))
    iy = int(math.floor(y))
    fx = x - ix
    fy = y - iy
    ux = fx * fx * (3.0 - 2.0 * fx)
    uy = fy * fy * (3.0 - 2.0 * fy)
    a = _hash2(ix, iy)
    b = _hash2(ix + 1, iy)
    c = _hash2(ix, iy + 1)
    d = _hash2(ix + 1, iy + 1)
    return (a * (1.0 - ux) + b * ux) * (1.0 - uy) + (c * (1.0 - ux) + d * ux) * uy


def _fbm(x, y, octaves=4):
    val = 0.0
    amp = 0.5
    freq = 1.0
    for _ in range(octaves):
        val += amp * _smooth_noise(x * freq, y * freq)
        freq *= 2.03
        amp *= 0.5
    return val


def _height_to_normal_image(name, heights, size, strength=2.0):
    """Convert a size*size height list in [0, 1] to a packed tangent-space normal map."""
    img = bpy.data.images.new(name=name, width=size, height=size, alpha=False)
    img.colorspace_settings.name = 'Non-Color'
    pixels = [0.0] * (size * size * 4)
    for y in range(size):
        ym = (y - 1) % size
        yp = (y + 1) % size
        row_m = ym * size
        row_0 = y * size
        row_p = yp * size
        for x in range(size):
            xm = (x - 1) % size
            xp = (x + 1) % size
            dx = (heights[row_0 + xp] - heights[row_0 + xm]) * strength
            dy = (heights[row_p + x] - heights[row_m + x]) * strength
            nx, ny, nz = -dx, -dy, 1.0
            inv_len = 1.0 / math.sqrt(nx * nx + ny * ny + nz * nz)
            idx = (row_0 + x) * 4
            pixels[idx]     = nx * inv_len * 0.5 + 0.5
            pixels[idx + 1] = ny * inv_len * 0.5 + 0.5
            pixels[idx + 2] = nz * inv_len * 0.5 + 0.5
            pixels[idx + 3] = 1.0
    img.pixels.foreach_set(pixels)
    img.pack()
    return img


def generate_sail_canvas_textures(size=512):
    """Generate woven sailcloth canvas albedo + normal map with vertical stitched panels & reef bands."""
    albedo = bpy.data.images.new(name="Sail_Canvas_Albedo", width=size, height=size, alpha=False)
    pixels = [0.0] * (size * size * 4)
    heights = [0.5] * (size * size)

    num_panels = 6
    for y in range(size):
        v = y / size  # 0 = bottom (foot), 1 = top (head)
        for x in range(size):
            u = x / size
            # Fine woven canvas warp & weft
            warp = math.sin(u * size * 0.5 * math.pi)
            weft = math.sin(v * size * 0.5 * math.pi)
            weave = 0.5 + 0.25 * warp * weft + 0.12 * (warp + weft)

            # Soft organic cloth mottling & salt/weathering stains (slightly darker near foot)
            mottle = _fbm(u * 7.0 + 1.3, v * 7.0 + 2.7, octaves=4)
            fine = _fbm(u * 38.0, v * 38.0, octaves=2)
            weather_grad = 0.91 + 0.09 * v  # slightly cleaner higher up

            # Vertical stitched canvas panels
            panel_pos = (u * num_panels) % 1.0
            dist_seam = min(panel_pos, 1.0 - panel_pos)
            seam_dark = 0.0
            seam_h = 0.0
            if dist_seam < 0.022:
                seam_dark = (1.0 - dist_seam / 0.022) * 0.14
                seam_h = -0.25 * (1.0 - dist_seam / 0.022)
            elif dist_seam < 0.042:
                # Slight double-stitched lap ridge
                seam_h = 0.12

            # Horizontal reef bands at v ~ 0.30 and v ~ 0.58
            reef_dark = 0.0
            reef_h = 0.0
            for rv in (0.30, 0.58):
                dv = abs(v - rv)
                if dv < 0.016:
                    t = 1.0 - dv / 0.016
                    reef_dark = max(reef_dark, t * 0.10)
                    reef_h = max(reef_h, t * 0.18)

            # Edge bolt-rope / reinforced hem around perimeter
            edge_d = min(u, 1.0 - u, v, 1.0 - v)
            hem_dark = (1.0 - edge_d / 0.03) * 0.16 if edge_d < 0.03 else 0.0
            hem_h = (1.0 - edge_d / 0.03) * 0.22 if edge_d < 0.03 else 0.0

            # Warm unbleached cream canvas color
            shade = weather_grad * (0.88 + 0.14 * mottle + 0.04 * fine + 0.03 * (weave - 0.5))
            shade = max(0.0, min(1.0, shade - seam_dark - reef_dark - hem_dark))
            r = min(1.0, 0.91 * shade)
            g = min(1.0, 0.85 * shade)
            b = min(1.0, 0.72 * shade)

            idx = (y * size + x) * 4
            pixels[idx]     = r
            pixels[idx + 1] = g
            pixels[idx + 2] = b
            pixels[idx + 3] = 1.0

            heights[y * size + x] = 0.5 + 0.14 * (weave - 0.5) + 0.06 * (fine - 0.5) + seam_h + reef_h + hem_h

    albedo.pixels.foreach_set(pixels)
    albedo.pack()
    normal = _height_to_normal_image("Sail_Canvas_Normal", heights, size, strength=2.2)
    return albedo, normal


def generate_deck_painted_wood_textures(size=512):
    """Generate weathered maritime painted wood plank albedo + normal map (planks run along V)."""
    albedo = bpy.data.images.new(name="Deck_PaintedWood_Albedo", width=size, height=size, alpha=False)
    pixels = [0.0] * (size * size * 4)
    heights = [0.5] * (size * size)

    num_planks = 12
    for y in range(size):
        v = y / size  # along plank length (fore-aft)
        for x in range(size):
            u = x / size  # across planks (port-starboard)
            plank_f = u * num_planks
            plank_id = int(math.floor(plank_f))
            plank_u = plank_f - plank_id

            # Staggered butt-joint per plank
            butt_offset = _hash2(plank_id, 17)
            butt_v = (v * 2.0 + butt_offset) % 1.0

            # Plank-to-plank slight paint tone variation
            plank_var = (_hash2(plank_id, 43) - 0.5) * 0.08

            # Elongated wood grain showing softly through deck paint
            grain_n = _fbm(u * 46.0 + plank_id * 3.1, v * 6.5 + plank_id * 1.7, octaves=4)
            grain_rings = 0.5 + 0.5 * math.sin((plank_u * 6.0 + grain_n * 3.5) * math.pi)
            wear = _fbm(u * 9.0 + 5.1, v * 9.0 + 2.3, octaves=3)

            # Base painted deck color: warm weathered buff/ochre-cream maritime deck paint
            # with slightly worn timber undertones showing through the grain
            paint_r = 0.56 + plank_var
            paint_g = 0.45 + plank_var * 0.85
            paint_b = 0.31 + plank_var * 0.70

            wood_r, wood_g, wood_b = 0.36, 0.25, 0.14
            # Subtle paint wear along grain ridges & traffic patches
            wear_amt = max(0.0, min(0.55, (wear - 0.38) * 0.75 + (grain_rings - 0.5) * 0.22))
            r = paint_r * (1.0 - wear_amt) + wood_r * wear_amt
            g = paint_g * (1.0 - wear_amt) + wood_g * wear_amt
            b = paint_b * (1.0 - wear_amt) + wood_b * wear_amt

            # Dark pitched caulking seams between planks + butt joints
            seam_u = min(plank_u, 1.0 - plank_u)
            seam_v = min(butt_v, 1.0 - butt_v)
            in_caulk = 0.0
            if seam_u < 0.045:
                in_caulk = max(in_caulk, 1.0 - seam_u / 0.045)
            if seam_v < 0.012:
                in_caulk = max(in_caulk, 1.0 - seam_v / 0.012)

            if in_caulk > 0.0:
                caulk_factor = min(1.0, in_caulk * 0.88)
                r = r * (1.0 - caulk_factor) + 0.08 * caulk_factor
                g = g * (1.0 - caulk_factor) + 0.06 * caulk_factor
                b = b * (1.0 - caulk_factor) + 0.04 * caulk_factor

            idx = (y * size + x) * 4
            pixels[idx]     = max(0.0, min(1.0, r))
            pixels[idx + 1] = max(0.0, min(1.0, g))
            pixels[idx + 2] = max(0.0, min(1.0, b))
            pixels[idx + 3] = 1.0

            h = 0.55 + 0.08 * (grain_rings - 0.5) + 0.05 * (grain_n - 0.5) - 0.42 * in_caulk
            heights[y * size + x] = h

    albedo.pixels.foreach_set(pixels)
    albedo.pack()
    normal = _height_to_normal_image("Deck_PaintedWood_Normal", heights, size, strength=2.6)
    return albedo, normal


def make_textured_material(name, albedo_img, normal_img=None, roughness=0.75,
                           normal_strength=0.65, double_sided=False):
    mat = bpy.data.materials.new(name=name)
    nodes = mat.node_tree.nodes
    links = mat.node_tree.links
    bsdf = next(n for n in nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Roughness"].default_value = roughness

    tex_col = nodes.new("ShaderNodeTexImage")
    tex_col.image = albedo_img
    tex_col.location = (-450, 220)
    links.new(tex_col.outputs["Color"], bsdf.inputs["Base Color"])

    if normal_img is not None:
        tex_nrm = nodes.new("ShaderNodeTexImage")
        tex_nrm.image = normal_img
        tex_nrm.location = (-500, -140)
        nrm_map = nodes.new("ShaderNodeNormalMap")
        nrm_map.inputs["Strength"].default_value = normal_strength
        nrm_map.location = (-220, -140)
        links.new(tex_nrm.outputs["Color"], nrm_map.inputs["Color"])
        links.new(nrm_map.outputs["Normal"], bsdf.inputs["Normal"])

    mat.use_backface_culling = not double_sided
    return mat


def make_material(name, base_color, roughness=0.7, metallic=0.0, double_sided=False, alpha=1.0):
    mat = bpy.data.materials.new(name=name)
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (*base_color, 1.0)
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metallic
    if alpha < 1.0:
        bsdf.inputs["Alpha"].default_value = alpha
    mat.use_backface_culling = not double_sided
    return mat


def create_materials():
    sail_albedo, sail_normal = generate_sail_canvas_textures(size=512)
    deck_albedo, deck_normal = generate_deck_painted_wood_textures(size=512)
    return {
        "hull_white":   make_material("Hull_White",    (0.86, 0.87, 0.85), roughness=0.55),
        "hull_black":   make_material("Hull_Black",    (0.06, 0.065, 0.075), roughness=0.60),
        "hull_ochre":   make_material("Hull_Ochre",    (0.72, 0.48, 0.14), roughness=0.55),
        "hull_blue":    make_material("Hull_Blue",     (0.12, 0.28, 0.48), roughness=0.55),
        "deck_wood":    make_textured_material(
            "Deck_Painted_Wood", deck_albedo, deck_normal,
            roughness=0.72, normal_strength=0.70, double_sided=False
        ),
        "dark_wood":    make_material("Dark_Wood",     (0.18, 0.12, 0.07), roughness=0.70),
        "spar_wood":    make_material("Spar_Wood",     (0.42, 0.28, 0.14), roughness=0.65),
        "sail_canvas":  make_textured_material(
            "Sail_Canvas", sail_albedo, sail_normal,
            roughness=0.88, normal_strength=0.60, double_sided=True
        ),
        "rigging":      make_material("Rigging_Rope",  (0.14, 0.12, 0.10), roughness=0.90),
        "brass":        make_material("Brass",         (0.75, 0.58, 0.20), roughness=0.35, metallic=0.8),
        "flag_wa":      make_material("Flag_WA_Green", (0.04, 0.42, 0.18), roughness=0.80, double_sided=True),
        "flag_us":      make_material("Flag_US_Red",   (0.68, 0.10, 0.12), roughness=0.80, double_sided=True),
        "flag_pennant": make_material("Flag_Pennant",  (0.85, 0.85, 0.82), roughness=0.80, double_sided=True),
    }


def link_obj(obj, parent=None):
    bpy.context.collection.objects.link(obj)
    if parent is not None:
        obj.parent = parent
    return obj


def set_smooth_with_sharp_edges(obj, angle_deg=42.0):
    mesh = obj.data
    for p in mesh.polygons:
        p.use_smooth = True


def add_cylinder_segment(bm, p0, p1, r0, r1, segs=6, mat_idx=0, cap_ends=True):
    """Add a tapered cylinder between p0 and p1 in bmesh."""
    v0 = Vector(p0)
    v1 = Vector(p1)
    axis = v1 - v0
    length = axis.length
    if length < 1e-5:
        return
    z_dir = axis.normalized()
    up = Vector((0, 0, 1)) if abs(z_dir.z) < 0.95 else Vector((1, 0, 0))
    x_dir = up.cross(z_dir).normalized()
    y_dir = z_dir.cross(x_dir).normalized()

    ring0 = []
    ring1 = []
    for i in range(segs):
        ang = 2.0 * math.pi * i / segs
        ca, sa = math.cos(ang), math.sin(ang)
        offset = x_dir * ca + y_dir * sa
        ring0.append(bm.verts.new(v0 + offset * r0))
        ring1.append(bm.verts.new(v1 + offset * r1))

    for i in range(segs):
        j = (i + 1) % segs
        f = bm.faces.new((ring0[i], ring0[j], ring1[j], ring1[i]))
        f.material_index = mat_idx

    if cap_ends:
        f0 = bm.faces.new(list(reversed(ring0)))
        f0.material_index = mat_idx
        f1 = bm.faces.new(ring1)
        f1.material_index = mat_idx


def add_box(bm, center, size, rot_euler=(0, 0, 0), mat_idx=0):
    """Add a box centered at center with dimensions size=(sx, sy, sz)."""
    sx, sy, sz = size[0] * 0.5, size[1] * 0.5, size[2] * 0.5
    rot = Euler(rot_euler, 'XYZ').to_matrix().to_4x4()
    trans = Matrix.Translation(Vector(center))
    xform = trans @ rot
    coords = [
        (-sx, -sy, -sz), (sx, -sy, -sz), (sx, sy, -sz), (-sx, sy, -sz),
        (-sx, -sy,  sz), (sx, -sy,  sz), (sx, sy,  sz), (-sx, sy,  sz),
    ]
    verts = [bm.verts.new(xform @ Vector(c)) for c in coords]
    faces_idx = [
        (0, 3, 2, 1), (4, 5, 6, 7),
        (0, 1, 5, 4), (2, 3, 7, 6),
        (1, 2, 6, 5), (3, 0, 4, 7),
    ]
    for fi in faces_idx:
        f = bm.faces.new([verts[k] for k in fi])
        f.material_index = mat_idx


# ---------------------------------------------------------------------------
# 1. Hull, Deck, Bulwarks, Keel, Rudder, Stern Transom
# ---------------------------------------------------------------------------
def build_hull(mats, parent):
    """
    Lofted wooden brig hull (~20.5m deck length, ~6.4m beam, ~2.8m freeboard).
    Material slots:
      0: hull_white   (below waterline)
      1: hull_black   (lower topsides & wales)
      2: hull_ochre   (upper bulwark stripe)
      3: deck_wood    (main deck & quarterdeck)
      4: dark_wood    (cap rail, keel, rudder, transom trim)
      5: hull_blue    (thin accent stripe)
    """
    mesh = bpy.data.meshes.new("Hull_Mesh")
    obj = bpy.data.objects.new("Hull", mesh)
    link_obj(obj, parent)
    for key in ["hull_white", "hull_black", "hull_ochre", "deck_wood", "dark_wood", "hull_blue"]:
        obj.data.materials.append(mats[key])

    bm = bmesh.new()

    # Longitudinal stations from stern (y = -10.2) to bow (y = +10.4)
    # Each station: (y, half_beam, keel_z, wl_z, black_top_z, ochre_top_z, rail_z)
    stations = [
        (-10.2, 2.05, -1.65, 0.25, 1.35, 2.25, 2.85),  # Transom stern
        ( -8.5, 2.55, -2.30, 0.15, 1.22, 2.08, 2.65),
        ( -6.0, 2.95, -2.65, 0.05, 1.08, 1.92, 2.45),
        ( -3.0, 3.20, -2.75, 0.00, 0.96, 1.78, 2.28),  # Amidships
        (  0.0, 3.22, -2.75, 0.00, 0.94, 1.75, 2.25),
        (  3.2, 3.05, -2.65, 0.05, 1.00, 1.82, 2.34),
        (  6.2, 2.50, -2.35, 0.12, 1.12, 1.95, 2.48),
        (  8.4, 1.55, -1.80, 0.22, 1.28, 2.12, 2.66),
        (  9.8, 0.55, -0.95, 0.35, 1.48, 2.28, 2.82),
        ( 10.5, 0.06,  0.10, 0.50, 1.65, 2.42, 2.95),  # Bow stem
    ]

    # Cross-section profile points from keel up starboard side, then across deck, down port side
    # For each station, build symmetric ring of 13 verts:
    #   0: keel centerline
    #   1: stbd bilge (white)
    #   2: stbd waterline (white -> black)
    #   3: stbd lower topside (black -> ochre)
    #   4: stbd upper bulwark (ochre -> dark rail)
    #   5: stbd outer rail top
    #   6: stbd inner rail / deck edge
    #   7: port inner rail / deck edge
    #   8: port outer rail top
    #   9: port upper bulwark
    #  10: port lower topside
    #  11: port waterline
    #  12: port bilge
    rings = []
    for (y, hb, kz, wz, bz, oz, rz) in stations:
        deck_z = oz - 0.15
        # Tumblehome: upper rail slightly narrower than max beam
        hb_bilge = hb * 0.72
        hb_wl = hb * 0.96
        hb_black = hb * 1.00
        hb_ochre = hb * 0.97
        hb_rail = hb * 0.94
        hb_inner = max(0.02, hb_rail - 0.16)

        pts = [
            (0.0,       y, kz),                          # 0 keel
            (hb_bilge,  y, kz * 0.45 + wz * 0.55),       # 1 stbd bilge
            (hb_wl,     y, wz),                          # 2 stbd wl
            (hb_black,  y, bz),                          # 3 stbd black top
            (hb_ochre,  y, oz),                          # 4 stbd ochre top
            (hb_rail,   y, rz),                          # 5 stbd rail
            (hb_inner,  y, deck_z),                      # 6 stbd deck
            (-hb_inner, y, deck_z),                      # 7 port deck
            (-hb_rail,  y, rz),                          # 8 port rail
            (-hb_ochre, y, oz),                          # 9 port ochre top
            (-hb_black, y, bz),                          # 10 port black top
            (-hb_wl,    y, wz),                          # 11 port wl
            (-hb_bilge, y, kz * 0.45 + wz * 0.55),       # 12 port bilge
        ]
        rings.append([bm.verts.new(p) for p in pts])

    # Face material index by ring edge index
    # (0->1 white, 1->2 white, 2->3 black, 3->4 ochre, 4->5 dark_wood, 5->6 dark_wood,
    #  6->7 deck_wood, 7->8 dark_wood, 8->9 dark_wood, 9->10 ochre, 10->11 black, 11->12 white, 12->0 white)
    edge_mats = [0, 0, 1, 2, 4, 4, 3, 4, 4, 2, 1, 0, 0]
    n_pts = 13

    for s in range(len(rings) - 1):
        r0 = rings[s]
        r1 = rings[s + 1]
        for i in range(n_pts):
            j = (i + 1) % n_pts
            f = bm.faces.new((r0[i], r0[j], r1[j], r1[i]))
            f.material_index = edge_mats[i]

    # Cap stern transom (ring 0)
    f_stern = bm.faces.new(list(reversed(rings[0])))
    f_stern.material_index = 4  # dark wood transom

    # Cap bow stem (last ring)
    f_bow = bm.faces.new(rings[-1])
    f_bow.material_index = 4

    # Keel timber & rudder
    add_box(bm, (0.0, -0.5, -2.85), (0.28, 17.0, 0.55), mat_idx=0)
    add_box(bm, (0.0, -9.8, -1.65), (0.18, 1.35, 2.20), mat_idx=4)  # Rudder

    # Raised quarterdeck & stern taffrail trim
    add_box(bm, (0.0, -7.8, 2.25), (4.6, 4.4, 0.35), mat_idx=3)
    # Stern ochre nameplate / windows accent
    add_box(bm, (0.0, -10.26, 2.05), (3.2, 0.10, 0.45), mat_idx=2)

    # Deck details: main hatch, fore hatch, skylight, capstan, ship's wheel box
    add_box(bm, (0.0, 1.2, 1.80), (1.7, 2.1, 0.42), mat_idx=4)     # Main hatch
    add_box(bm, (0.0, 5.2, 1.95), (1.2, 1.3, 0.35), mat_idx=4)     # Fore hatch
    add_box(bm, (0.0, -6.5, 2.55), (1.3, 1.6, 0.35), mat_idx=4)    # Quarterdeck skylight
    add_cylinder_segment(bm, (0.0, -8.5, 2.42), (0.0, -8.5, 3.35), 0.16, 0.14, segs=6, mat_idx=4)  # Binnacle/wheel post
    # Ship's wheel (simple octagon ring)
    add_cylinder_segment(bm, (0.0, -8.35, 3.15), (0.0, -8.25, 3.15), 0.52, 0.52, segs=8, mat_idx=4)

    # Small deck cannons / carronades (3 per side)
    for cy in [-2.8, 0.6, 3.8]:
        for side in (-1, 1):
            add_cylinder_segment(
                bm,
                (side * 2.15, cy, 1.98),
                (side * 3.15, cy, 2.02),
                0.14, 0.09, segs=6, mat_idx=1
            )

    # Shroud channels (chains ledges on port & starboard hull sides)
    for cy in [3.8, -3.6]:
        for side in (-1, 1):
            add_box(bm, (side * 3.08, cy, 1.85), (0.38, 2.2, 0.12), mat_idx=4)

    # Bow trailboards / cutwater knee under bowsprit
    add_box(bm, (0.0, 10.65, 2.25), (0.28, 1.6, 0.95), rot_euler=(math.radians(28), 0, 0), mat_idx=2)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    # Assign planar top-down UVs to deck faces (planks run fore-aft along Y -> V)
    uv_layer = bm.loops.layers.uv.new("UVMap")
    for f in bm.faces:
        for loop in f.loops:
            co = loop.vert.co
            if f.material_index == 3:  # deck_wood
                # ~3.2m across = 12 planks (~26cm plank width), ~6m per V tile
                loop[uv_layer].uv = (co.x / 3.2 + 0.5, co.y / 6.0)
            else:
                loop[uv_layer].uv = (co.y / 10.0, co.z / 4.0)

    bm.to_mesh(mesh)
    bm.free()
    set_smooth_with_sharp_edges(obj)
    return obj


# ---------------------------------------------------------------------------
# 2. Masts, Yards, Bowsprit, Fighting Tops, Boom & Gaff
# ---------------------------------------------------------------------------
def build_spars(mats, parent):
    mesh = bpy.data.meshes.new("Spars_Mesh")
    obj = bpy.data.objects.new("Spars", mesh)
    link_obj(obj, parent)
    for key in ["spar_wood", "dark_wood", "hull_black"]:
        obj.data.materials.append(mats[key])

    bm = bmesh.new()

    # --- Bowsprit & Jibboom ---
    # Starts at bow deck (y=8.2, z=2.35) and angles up to (y=19.8, z=7.0)
    bow_base = Vector((0.0, 8.2, 2.35))
    bow_mid  = Vector((0.0, 14.5, 4.85))
    bow_tip  = Vector((0.0, 19.6, 6.85))
    add_cylinder_segment(bm, bow_base, bow_mid, 0.24, 0.18, segs=6, mat_idx=0)
    add_cylinder_segment(bm, bow_mid,  bow_tip, 0.16, 0.09, segs=6, mat_idx=0)
    # Dolphin striker (martingale boom pointing down from bowsprit cap)
    add_cylinder_segment(bm, bow_mid, (0.0, 14.2, 2.35), 0.07, 0.04, segs=5, mat_idx=1)

    # --- Foremast (y = +4.2, slight aft rake) ---
    fore_y = 4.2
    fore_base = Vector((0.0, fore_y, 1.6))
    fore_top  = Vector((0.0, fore_y - 0.45, 11.8))
    fore_tgal = Vector((0.0, fore_y - 0.85, 18.8))
    fore_truck = Vector((0.0, fore_y - 1.15, 24.2))
    add_cylinder_segment(bm, fore_base, fore_top,   0.26, 0.19, segs=6, mat_idx=0)
    add_cylinder_segment(bm, fore_top,  fore_tgal,  0.17, 0.12, segs=6, mat_idx=0)
    add_cylinder_segment(bm, fore_tgal, fore_truck, 0.10, 0.05, segs=6, mat_idx=0)
    # Foretop platform (fighting top)
    add_box(bm, (0.0, fore_y - 0.45, 11.6), (2.5, 1.7, 0.18), mat_idx=1)
    # Fore crosstrees
    add_box(bm, (0.0, fore_y - 0.85, 18.6), (1.7, 0.35, 0.10), mat_idx=1)

    # --- Mainmast (y = -3.2, taller, slight aft rake) ---
    main_y = -3.2
    main_base  = Vector((0.0, main_y, 1.6))
    main_top   = Vector((0.0, main_y - 0.55, 13.0))
    main_tgal  = Vector((0.0, main_y - 1.00, 20.5))
    main_truck = Vector((0.0, main_y - 1.35, 26.2))
    add_cylinder_segment(bm, main_base, main_top,   0.28, 0.20, segs=6, mat_idx=0)
    add_cylinder_segment(bm, main_top,  main_tgal,  0.18, 0.13, segs=6, mat_idx=0)
    add_cylinder_segment(bm, main_tgal, main_truck, 0.11, 0.05, segs=6, mat_idx=0)
    # Maintop platform
    add_box(bm, (0.0, main_y - 0.55, 12.8), (2.7, 1.8, 0.18), mat_idx=1)
    # Main crosstrees
    add_box(bm, (0.0, main_y - 1.00, 20.3), (1.8, 0.35, 0.10), mat_idx=1)

    # --- Yards (placed slightly forward of each mast) ---
    # Store yard geometry for sail attachment
    yards = {
        # Foremast yards: (y, z, half_width)
        "fore_course": (fore_y + 0.25, 10.6, 5.4),
        "fore_top":    (fore_y - 0.18, 17.5, 4.3),
        "fore_tgal":   (fore_y - 0.62, 22.3, 3.0),
        # Mainmast yards:
        "main_course": (main_y + 0.25, 11.6, 5.8),
        "main_top":    (main_y - 0.25, 19.0, 4.6),
        "main_tgal":   (main_y - 0.72, 24.0, 3.2),
    }
    for name, (yy, zz, hw) in yards.items():
        r_mid = 0.14 if "course" in name else (0.11 if "top" in name else 0.08)
        r_end = r_mid * 0.45
        add_cylinder_segment(bm, (-hw, yy, zz), (0.0, yy, zz), r_end, r_mid, segs=6, mat_idx=2)
        add_cylinder_segment(bm, (0.0, yy, zz), (hw,  yy, zz), r_mid, r_end, segs=6, mat_idx=2)

    # --- Spanker Boom & Gaff (aft of mainmast) ---
    boom_start = Vector((0.0, main_y - 0.25, 3.8))
    boom_end   = Vector((0.0, -12.6, 4.3))
    add_cylinder_segment(bm, boom_start, boom_end, 0.13, 0.09, segs=6, mat_idx=0)

    gaff_start = Vector((0.0, main_y - 0.50, 10.6))
    gaff_end   = Vector((0.0, -10.8, 14.8))
    add_cylinder_segment(bm, gaff_start, gaff_end, 0.11, 0.07, segs=6, mat_idx=0)

    bm.to_mesh(mesh)
    bm.free()
    set_smooth_with_sharp_edges(obj)

    rig_anchors = {
        "bow_base": bow_base, "bow_mid": bow_mid, "bow_tip": bow_tip,
        "fore_top": fore_top, "fore_tgal": fore_tgal, "fore_truck": fore_truck,
        "main_top": main_top, "main_tgal": main_tgal, "main_truck": main_truck,
        "yards": yards,
        "boom_start": boom_start, "boom_end": boom_end,
        "gaff_start": gaff_start, "gaff_end": gaff_end,
        "fore_y": fore_y, "main_y": main_y,
    }
    return obj, rig_anchors


# ---------------------------------------------------------------------------
# 3. Standing Rigging (Low-poly Shrouds & Stays)
# ---------------------------------------------------------------------------
def build_rigging(mats, parent, anchors):
    mesh = bpy.data.meshes.new("Rigging_Mesh")
    obj = bpy.data.objects.new("Rigging", mesh)
    link_obj(obj, parent)
    obj.data.materials.append(mats["rigging"])

    bm = bmesh.new()
    rope_r = 0.028

    # Shrouds (3 per side on foremast and mainmast)
    for mast_y, top_pt in [(anchors["fore_y"], anchors["fore_top"]), (anchors["main_y"], anchors["main_top"])]:
        for side in (-1, 1):
            for dy in (-0.8, 0.0, 0.8):
                p0 = Vector((side * 2.95, mast_y + dy - 0.4, 2.35))
                p1 = Vector((side * 0.95, top_pt.y + dy * 0.25, top_pt.z - 0.1))
                add_cylinder_segment(bm, p0, p1, rope_r, rope_r * 0.8, segs=3, mat_idx=0, cap_ends=False)
            # Topmast shrouds
            tgal_pt = anchors["fore_tgal"] if mast_y > 0 else anchors["main_tgal"]
            add_cylinder_segment(
                bm,
                Vector((side * 1.15, top_pt.y, top_pt.z)),
                Vector((side * 0.65, tgal_pt.y, tgal_pt.z)),
                rope_r * 0.8, rope_r * 0.7, segs=3, mat_idx=0, cap_ends=False
            )

    # Fore stays (jib stays)
    stays = [
        (anchors["fore_top"],   anchors["bow_base"] + Vector((0, 2.5, 1.0))),
        (anchors["fore_tgal"],  anchors["bow_mid"]),
        (anchors["fore_truck"], anchors["bow_tip"]),
        # Main stays between masts
        (anchors["main_top"],   Vector((0.0, anchors["fore_y"] + 0.1, 3.0))),
        (anchors["main_tgal"],  anchors["fore_top"]),
        (anchors["main_truck"], anchors["fore_tgal"]),
        # Backstays to stern quarters
        (anchors["main_tgal"],  Vector((-2.4, -9.2, 2.6))),
        (anchors["main_tgal"],  Vector(( 2.4, -9.2, 2.6))),
        (anchors["fore_tgal"],  Vector((-2.9,  1.2, 2.3))),
        (anchors["fore_tgal"],  Vector(( 2.9,  1.2, 2.3))),
        # Bobstay (bow stem to bowsprit)
        (Vector((0.0, 9.9, 0.6)), anchors["bow_mid"]),
        (Vector((0.0, 14.2, 2.35)), anchors["bow_tip"]),
    ]
    for p0, p1 in stays:
        add_cylinder_segment(bm, p0, p1, rope_r, rope_r, segs=3, mat_idx=0, cap_ends=False)

    bm.to_mesh(mesh)
    bm.free()
    return obj


# ---------------------------------------------------------------------------
# 4. Animatable Billowing Sails (Shape Keys: Basis, Billow, Flutter)
# ---------------------------------------------------------------------------
def build_sails(mats, parent, anchors):
    """
    Build all 9 sails into one clean mesh with Shape Keys:
      - Basis: neutral / gently slack sails
      - Billow: full wind-filled parabolic belly
      - Flutter: subtle secondary wind ripple
    """
    mesh = bpy.data.meshes.new("Sails_Mesh")
    obj = bpy.data.objects.new("Sails", mesh)
    link_obj(obj, parent)
    obj.data.materials.append(mats["sail_canvas"])

    # We'll accumulate vertices, UVs, faces, and per-vertex displacements for Billow & Flutter
    verts_basis = []
    verts_billow = []
    verts_flutter = []
    verts_uv = []
    faces = []

    def add_square_sail(y_top, z_top, hw_top, y_bot, z_bot, hw_bot, billow_amt,
                        nx=5, nz=4, roach_z=0.45, phase=0.0):
        """Add a subdivided trapezoidal square sail that billows forward (+Y)."""
        base_idx = len(verts_basis)
        for iz in range(nz + 1):
            v = iz / nz  # 0 = head (pinned to yard), 1 = foot
            for ix in range(nx + 1):
                u = ix / nx  # 0 = port, 1 = starboard
                s = (u - 0.5) * 2.0  # -1..1
                hw = hw_top * (1.0 - v) + hw_bot * v
                x = s * hw
                y = y_top * (1.0 - v) + y_bot * v
                # Slight upward arch (roach) at the center of the foot
                arch = roach_z * (1.0 - s * s) * (v ** 1.5)
                z = z_top * (1.0 - v) + z_bot * v + arch

                # Basis: tiny natural sag forward
                basis_puff = billow_amt * 0.18 * math.sin(math.pi * u) * math.sin(math.pi * v * 0.85)
                verts_basis.append(Vector((x, y + basis_puff, z)))
                verts_uv.append((u, 1.0 - v))  # v=1 at head, v=0 at foot

                # Billow: full wind belly! Pinned at top (v=0), slightly constrained at clews (v=1, u=0/1)
                u_bell = math.sin(math.pi * u) ** 0.85
                v_bell = math.sin(math.pi * v) * 0.85 + 0.28 * (v ** 1.2)
                # Keep bottom corners (clews) pulled slightly forward & up
                clew_factor = 0.22 * (v ** 1.4) * (1.0 - u_bell)
                dy_billow = billow_amt * (u_bell * v_bell + clew_factor)
                dz_billow = billow_amt * 0.16 * u_bell * (v ** 1.3)
                verts_billow.append(Vector((x * (1.0 - 0.03 * v_bell), y + dy_billow, z + dz_billow)))

                # Flutter: gentle wave ripple along the leech/foot
                rip = 0.18 * billow_amt * math.sin(u * math.pi * 2.5 + phase) * math.sin(v * math.pi)
                verts_flutter.append(Vector((x, y + basis_puff + rip, z)))

        for iz in range(nz):
            for ix in range(nx):
                i00 = base_idx + iz * (nx + 1) + ix
                i10 = i00 + 1
                i01 = i00 + (nx + 1)
                i11 = i01 + 1
                # Wind faces so normals point forward (+Y) toward sun/camera
                faces.append((i00, i01, i11, i10))

    def add_triangular_sail(p_head, p_tack, p_clew, billow_amt, n=4, leeward_x=1.0, phase=0.0):
        """
        Add a triangular jib / staysail with clean quad/tri grid.
        p_head: top corner on mast
        p_tack: forward corner on bowsprit
        p_clew: aft lower corner (sheet)
        Billows to leeward (+X * leeward_x) and slightly forward.
        """
        base_idx = len(verts_basis)
        row_starts = []
        for i in range(n + 1):
            row_starts.append(len(verts_basis))
            t = i / n  # 0 at head, 1 along foot (tack -> clew)
            for j in range(i + 1):
                s = (j / i) if i > 0 else 0.0  # 0 along luff (head->tack), 1 along leech (head->clew)
                # Barycentric interpolation
                w_head = 1.0 - t
                w_tack = t * (1.0 - s)
                w_clew = t * s
                p = p_head * w_head + p_tack * w_tack + p_clew * w_clew

                # Belly weight: 0 at luff (s=0) and head (t=0), max in middle of sail
                bell = math.sin(math.pi * t) * math.sin(math.pi * s) * 1.15
                clew_ease = 0.15 * (t ** 1.2) * (s ** 1.2)
                # Basis
                bx = leeward_x * billow_amt * 0.18 * bell
                verts_basis.append(p + Vector((bx, 0.0, 0.0)))
                verts_uv.append((0.5 + (s - 0.5) * t, 1.0 - t))
                # Billow
                dx = leeward_x * billow_amt * (bell + clew_ease)
                dy = billow_amt * 0.22 * bell
                verts_billow.append(p + Vector((dx, dy, 0.0)))
                # Flutter
                rip = leeward_x * 0.22 * billow_amt * math.sin(t * math.pi * 2.5 + phase) * s
                verts_flutter.append(p + Vector((bx + rip, 0.0, 0.0)))

        for i in range(n):
            r0 = row_starts[i]
            r1 = row_starts[i + 1]
            for j in range(i + 1):
                # Upward triangle (normal facing +X starboard)
                faces.append((r0 + j, r1 + j + 1, r1 + j))
                if j < i:
                    # Downward triangle
                    faces.append((r0 + j, r0 + j + 1, r1 + j + 1))

    def add_spanker(gaff_s, gaff_e, boom_s, boom_e, billow_amt, nu=4, nv=4, leeward_x=1.0, phase=1.2):
        """Trapezoidal fore-and-aft spanker sail between gaff and boom."""
        base_idx = len(verts_basis)
        for iv in range(nv + 1):
            v = iv / nv  # 0 = gaff (top), 1 = boom (bottom)
            for iu in range(nu + 1):
                u = iu / nu  # 0 = luff (mast), 1 = leech (aft)
                top_p = gaff_s.lerp(gaff_e, u)
                bot_p = boom_s.lerp(boom_e, u)
                p = top_p.lerp(bot_p, v)

                bell = math.sin(math.pi * u) * math.sin(math.pi * v)
                bx = leeward_x * billow_amt * 0.16 * bell
                verts_basis.append(p + Vector((bx, 0.0, 0.0)))
                verts_uv.append((u, 1.0 - v))

                dx = leeward_x * billow_amt * (bell * 1.05 + 0.12 * u * math.sin(math.pi * v))
                verts_billow.append(p + Vector((dx, 0.0, 0.0)))

                rip = leeward_x * 0.20 * billow_amt * math.sin(v * math.pi * 2.5 + phase) * u
                verts_flutter.append(p + Vector((bx + rip, 0.0, 0.0)))

        for iv in range(nv):
            for iu in range(nu):
                i00 = base_idx + iv * (nu + 1) + iu
                i10 = i00 + 1
                i01 = i00 + (nu + 1)
                i11 = i01 + 1
                faces.append((i00, i01, i11, i10))

    yards = anchors["yards"]

    # --- 3 Foremast Square Sails ---
    fy_c, fz_c, fhw_c = yards["fore_course"]
    fy_t, fz_t, fhw_t = yards["fore_top"]
    fy_g, fz_g, fhw_g = yards["fore_tgal"]

    add_square_sail(fy_c, fz_c - 0.15, fhw_c * 0.94, fy_c + 0.35, 4.4, fhw_c * 0.98,
                    billow_amt=2.45, nx=8, nz=6, roach_z=0.75, phase=0.0)
    add_square_sail(fy_t, fz_t - 0.12, fhw_t * 0.94, fy_c + 0.10, fz_c + 0.35, fhw_c * 0.90,
                    billow_amt=2.05, nx=8, nz=6, roach_z=0.45, phase=0.6)
    add_square_sail(fy_g, fz_g - 0.10, fhw_g * 0.94, fy_t + 0.08, fz_t + 0.30, fhw_t * 0.88,
                    billow_amt=1.45, nx=6, nz=5, roach_z=0.30, phase=1.2)

    # --- 3 Mainmast Square Sails ---
    my_c, mz_c, mhw_c = yards["main_course"]
    my_t, mz_t, mhw_t = yards["main_top"]
    my_g, mz_g, mhw_g = yards["main_tgal"]

    add_square_sail(my_c, mz_c - 0.15, mhw_c * 0.92, my_c + 0.35, 5.2, mhw_c * 0.95,
                    billow_amt=2.55, nx=8, nz=6, roach_z=0.85, phase=0.3)
    add_square_sail(my_t, mz_t - 0.12, mhw_t * 0.94, my_c + 0.10, mz_c + 0.35, mhw_c * 0.90,
                    billow_amt=2.15, nx=8, nz=6, roach_z=0.45, phase=0.9)
    add_square_sail(my_g, mz_g - 0.10, mhw_g * 0.94, my_t + 0.08, mz_t + 0.30, mhw_t * 0.88,
                    billow_amt=1.50, nx=6, nz=5, roach_z=0.30, phase=1.5)

    # --- 2 Jibs / Headsails ---
    # Flying Jib (outer)
    add_triangular_sail(
        p_head=anchors["fore_tgal"] + Vector((0, 0.4, -0.4)),
        p_tack=anchors["bow_tip"] + Vector((0, -0.3, -0.05)),
        p_clew=Vector((1.2, 11.4, 5.6)),
        billow_amt=1.65, n=6, leeward_x=1.0, phase=0.4
    )
    # Inner Jib / Fore Staysail
    add_triangular_sail(
        p_head=anchors["fore_top"] + Vector((0, 0.4, 1.4)),
        p_tack=anchors["bow_mid"] + Vector((0, -0.1, 0.0)),
        p_clew=Vector((0.9, 8.8, 4.6)),
        billow_amt=1.35, n=6, leeward_x=1.0, phase=1.0
    )

    # --- Spanker (aft gaff sail) ---
    add_spanker(
        anchors["gaff_start"] + Vector((0, -0.1, -0.15)),
        anchors["gaff_end"]   + Vector((0, 0.2, -0.15)),
        anchors["boom_start"] + Vector((0, -0.1, 0.15)),
        anchors["boom_end"]   + Vector((0, 0.4, 0.15)),
        billow_amt=1.75, nu=6, nv=6, leeward_x=1.0, phase=1.4
    )

    # Create mesh data
    mesh.from_pydata([tuple(v) for v in verts_basis], [], faces)
    uv_layer = mesh.uv_layers.new(name="UVMap")
    for poly in mesh.polygons:
        for loop_idx in poly.loop_indices:
            v_idx = mesh.loops[loop_idx].vertex_index
            uv_layer.data[loop_idx].uv = verts_uv[v_idx]
    mesh.update()
    set_smooth_with_sharp_edges(obj)

    # Add Shape Keys: Basis, Billow, Flutter
    sk_basis = obj.shape_key_add(name="Basis", from_mix=False)
    sk_billow = obj.shape_key_add(name="Billow", from_mix=False)
    sk_flutter = obj.shape_key_add(name="Flutter", from_mix=False)

    for i, co in enumerate(verts_billow):
        sk_billow.data[i].co = co
    for i, co in enumerate(verts_flutter):
        sk_flutter.data[i].co = co

    # Default pose: 75% billow so the static resting model looks great in-engine too
    sk_billow.value = 0.75
    sk_flutter.value = 0.0

    # Keyframe a clean 120-frame (4 sec @ 30fps) looping billow + flutter animation
    bpy.context.scene.frame_start = 1
    bpy.context.scene.frame_end = 120
    bpy.context.scene.render.fps = 30

    billow_keys = [
        (1,   0.35),
        (35,  0.95),
        (65,  0.75),
        (95,  1.00),
        (120, 0.35),
    ]
    for frame, val in billow_keys:
        sk_billow.value = val
        sk_billow.keyframe_insert(data_path="value", frame=frame)

    flutter_keys = [
        (1,   0.0),
        (30,  0.6),
        (60,  -0.5),
        (90,  0.5),
        (120, 0.0),
    ]
    for frame, val in flutter_keys:
        sk_flutter.value = val
        sk_flutter.keyframe_insert(data_path="value", frame=frame)

    if mesh.shape_keys and mesh.shape_keys.animation_data and mesh.shape_keys.animation_data.action:
        mesh.shape_keys.animation_data.action.name = "SailBillow"

    return obj


# ---------------------------------------------------------------------------
# 5. Flags (Washington State green flag, US Ensign, Foremast Pennant)
# ---------------------------------------------------------------------------
def build_flags(mats, parent, anchors):
    mesh = bpy.data.meshes.new("Flags_Mesh")
    obj = bpy.data.objects.new("Flags", mesh)
    link_obj(obj, parent)
    obj.data.materials.append(mats["flag_wa"])
    obj.data.materials.append(mats["flag_us"])
    obj.data.materials.append(mats["flag_pennant"])

    bm = bmesh.new()

    def add_flag(origin, length, height, mat_idx, segs=3):
        prev_top = None
        prev_bot = None
        for i in range(segs + 1):
            t = i / segs
            y = origin.y - t * length
            x = math.sin(t * math.pi * 1.5) * 0.22 * t
            vt = bm.verts.new((origin.x + x, y, origin.z))
            vb = bm.verts.new((origin.x + x, y, origin.z - height))
            if prev_top is not None:
                f = bm.faces.new((prev_top, vt, vb, prev_bot))
                f.material_index = mat_idx
            prev_top, prev_bot = vt, vb

    # WA State green flag at mainmast truck
    add_flag(anchors["main_truck"] + Vector((0, 0, -0.1)), 2.2, 1.3, mat_idx=0)
    # US ensign at spanker gaff peak
    add_flag(anchors["gaff_end"] + Vector((0, -0.1, -0.1)), 2.4, 1.35, mat_idx=1)
    # Foremast flag
    add_flag(anchors["fore_truck"] + Vector((0, 0, -0.1)), 1.9, 1.1, mat_idx=2)

    bm.to_mesh(mesh)
    bm.free()
    set_smooth_with_sharp_edges(obj)
    return obj


# ---------------------------------------------------------------------------
# Triangle Count & Export
# ---------------------------------------------------------------------------
def count_tris(root):
    total = 0
    breakdown = []
    for obj in bpy.context.scene.objects:
        if obj.type == "MESH":
            tris = sum(max(0, len(p.vertices) - 2) for p in obj.data.polygons)
            total += tris
            breakdown.append((obj.name, tris))
    return total, breakdown


def export_assets():
    os.makedirs(os.path.dirname(BLEND_OUT), exist_ok=True)
    os.makedirs(os.path.dirname(GLB_OUT), exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=BLEND_OUT)
    bpy.ops.export_scene.gltf(
        filepath=GLB_OUT,
        export_format='GLB',
        export_yup=True,
        export_apply=False,
        export_animations=True,
        export_morph=True,
        export_morph_normal=True,
        export_materials='EXPORT',
    )


# ---------------------------------------------------------------------------
# Preview Renders
# ---------------------------------------------------------------------------
def render_previews(sails_obj):
    scene = bpy.context.scene
    # Use Workbench / EEVEE for fast clean preview
    for eng in ["BLENDER_EEVEE_NEXT", "BLENDER_EEVEE", "CYCLES"]:
        try:
            scene.render.engine = eng
            break
        except TypeError:
            continue

    scene.render.resolution_x = 960
    scene.render.resolution_y = 640
    scene.render.image_settings.file_format = 'PNG'

    # Sky background (rich Puget Sound blue for clear sail contrast)
    world = bpy.data.worlds.new("PreviewWorld")
    scene.world = world
    bg = next(n for n in world.node_tree.nodes if n.type == "BACKGROUND")
    bg.inputs["Color"].default_value = (0.14, 0.28, 0.46, 1.0)
    bg.inputs["Strength"].default_value = 0.7

    # Sun light (angled to sculpt the billowing sails)
    sun_data = bpy.data.lights.new("Sun", type='SUN')
    sun_data.energy = 4.2
    sun_obj = bpy.data.objects.new("Sun", sun_data)
    bpy.context.collection.objects.link(sun_obj)
    sun_obj.rotation_euler = (math.radians(52), math.radians(18), math.radians(-55))

    # Camera
    cam_data = bpy.data.cameras.new("PreviewCam")
    cam_data.lens = 35
    cam_obj = bpy.data.objects.new("PreviewCam", cam_data)
    bpy.context.collection.objects.link(cam_obj)
    scene.camera = cam_obj

    def aim_camera(loc, target):
        cam_obj.location = Vector(loc)
        direction = Vector(target) - cam_obj.location
        cam_obj.rotation_euler = direction.to_track_quat('-Z', 'Y').to_euler()

    os.makedirs(PREVIEW_DIR, exist_ok=True)

    # 1. Three-quarter bow view with full billow (frame 95)
    scene.frame_set(95)
    aim_camera((32.0, 30.0, 14.5), (0.0, 2.5, 11.5))
    scene.render.filepath = os.path.join(PREVIEW_DIR, "lady_washington_billow.png")
    bpy.ops.render.render(write_still=True)

    # 2. Close-up of deck painted wood & billowing canvas sails
    scene.frame_set(95)
    aim_camera((13.0, 11.5, 9.5), (0.0, 0.5, 3.8))
    scene.render.filepath = os.path.join(PREVIEW_DIR, "lady_washington_closeup.png")
    bpy.ops.render.render(write_still=True)

    # Clean up preview camera/light/world before saving? (We already exported before rendering!)


def main():
    clear_scene()
    mats = create_materials()

    root = bpy.data.objects.new("LadyWashington", None)
    link_obj(root)

    build_hull(mats, root)
    _, anchors = build_spars(mats, root)
    build_rigging(mats, root, anchors)
    sails_obj = build_sails(mats, root, anchors)
    build_flags(mats, root, anchors)

    total_tris, breakdown = count_tris(root)
    print("=== Lady Washington Mesh Summary ===")
    for name, tris in breakdown:
        print(f"  {name:16s}: {tris:5d} tris")
    print(f"  {'TOTAL':16s}: {total_tris:5d} tris")

    # Export clean scene (no preview cam/lights)
    export_assets()
    print(f"Saved: {BLEND_OUT}")
    print(f"Exported: {GLB_OUT}")

    # Render previews
    render_previews(sails_obj)
    print(f"Previews rendered to: {PREVIEW_DIR}")


if __name__ == "__main__":
    main()
