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
        "hull_white":      make_material("Hull_White",       (0.89, 0.90, 0.89), roughness=0.50),
        "hull_black":      make_material("Hull_Black",       (0.04, 0.045, 0.055), roughness=0.52),
        "hull_ochre":      make_material("Hull_Brown_Ochre", (0.48, 0.28, 0.13), roughness=0.56),
        "hull_gold":       make_material("Hull_Gold_Trim",   (0.92, 0.72, 0.06), roughness=0.42),
        "hull_blue":       make_material("Hull_Blue",        (0.07, 0.31, 0.49), roughness=0.48),
        "hull_red":        make_material("Hull_Red_Trim",    (0.58, 0.11, 0.10), roughness=0.52),
        "deck_wood":       make_textured_material(
            "Deck_Painted_Wood", deck_albedo, deck_normal,
            roughness=0.72, normal_strength=0.70, double_sided=False
        ),
        "dark_wood":       make_material("Dark_Wood",        (0.15, 0.10, 0.06), roughness=0.68),
        "spar_wood":       make_material("Spar_Wood",        (0.48, 0.21, 0.07), roughness=0.48),
        "sail_canvas":     make_textured_material(
            "Sail_Canvas", sail_albedo, sail_normal,
            roughness=0.88, normal_strength=0.60, double_sided=True
        ),
        "rigging":         make_material("Rigging_Rope",     (0.14, 0.12, 0.10), roughness=0.90),
        "iron_chain":      make_material("Iron_Chain",       (0.14, 0.15, 0.17), roughness=0.45, metallic=0.85),
        "window_glass":    make_material("Window_Glass",     (0.04, 0.06, 0.08), roughness=0.12, metallic=0.2),
        "fig_skin":        make_material("Figurehead_Skin",  (0.86, 0.75, 0.67), roughness=0.52),
        "fig_bodice":      make_material("Figurehead_Bodice",(0.55, 0.10, 0.11), roughness=0.48),
        "fig_cloak":       make_material("Figurehead_Cloak", (0.08, 0.36, 0.19), roughness=0.55),
        "brass":           make_material("Brass",            (0.78, 0.60, 0.20), roughness=0.32, metallic=0.85),
        "flag_wa":         make_material("Flag_WA_Green",    (0.04, 0.42, 0.18), roughness=0.80, double_sided=True),
        "flag_us":         make_material("Flag_US_Red",      (0.68, 0.10, 0.12), roughness=0.80, double_sided=True),
        "flag_pennant":    make_material("Flag_Pennant",     (0.85, 0.85, 0.82), roughness=0.80, double_sided=True),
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


def add_catenary(bm, p0, p1, sag, segs=6, r=0.032, mat_idx=0):
    """Add a drooping chain/rope curve between p0 and p1."""
    v0, v1 = Vector(p0), Vector(p1)
    pts = []
    for i in range(segs + 1):
        t = i / segs
        p = v0.lerp(v1, t)
        p.z -= sag * 4.0 * t * (1.0 - t)
        pts.append(p)
    for i in range(segs):
        add_cylinder_segment(bm, pts[i], pts[i + 1], r, r, segs=4, mat_idx=mat_idx, cap_ends=False)


def add_deadeye(bm, center, radius=0.11, thickness=0.07, axis='Y', mat_idx=4):
    """Add a low-poly wooden deadeye disc."""
    c = Vector(center)
    if axis == 'Y':
        p0 = c - Vector((0, thickness * 0.5, 0))
        p1 = c + Vector((0, thickness * 0.5, 0))
    else:
        p0 = c - Vector((thickness * 0.5, 0, 0))
        p1 = c + Vector((thickness * 0.5, 0, 0))
    add_cylinder_segment(bm, p0, p1, radius, radius, segs=6, mat_idx=mat_idx, cap_ends=True)


# ---------------------------------------------------------------------------
# 1. Hull, Deck, Bulwarks, Bow/Figurehead, Stern Transom, Keel & Rudder
# ---------------------------------------------------------------------------
def build_hull(mats, parent):
    """
    Detailed low-mid poly wooden brig hull (~20.5m deck length, ~6.4m beam).
    Material slots:
      0: hull_white   (below waterline, cutwater stem, rudderpost)
      1: hull_black   (lower wale, channels, shutters, catheads)
      2: hull_ochre   (warm weathered brown-ochre main topside)
      3: deck_wood    (painted wood planked main deck & quarterdeck)
      4: dark_wood    (inner bulwark, hatches, wheel, cloak)
      5: hull_blue    (slate-blue bow bulwark, headrails, stern panels)
      6: hull_gold    (bright yellow-gold sheer rails, scroll trim, lettering)
      7: hull_red     (crimson-red arched stern taffrail)
      8: iron_chain   (anchors, chainplates, rudder preventer chains)
      9: window_glass (stern cabin windows)
     10: fig_skin     (Lady Washington figurehead face/neck)
     11: fig_bodice   (Lady Washington figurehead gold bodice)
    """
    mesh = bpy.data.meshes.new("Hull_Mesh")
    obj = bpy.data.objects.new("Hull", mesh)
    link_obj(obj, parent)
    mat_keys = [
        "hull_white", "hull_black", "hull_ochre", "deck_wood", "dark_wood",
        "hull_blue", "hull_gold", "hull_red", "iron_chain", "window_glass",
        "fig_skin", "fig_bodice", "fig_cloak", "spar_wood"
    ]
    for key in mat_keys:
        obj.data.materials.append(mats[key])

    bm = bmesh.new()

    # Longitudinal stations from stern (y = -10.2) to bow (y = +10.5)
    # (y, half_beam, keel_z, wl_z, black_top_z, ochre_top_z, rail_z)
    stations = [
        (-10.2, 2.08, -1.60, 0.35, 1.25, 2.15, 2.85),  # Transom stern
        ( -8.5, 2.58, -2.30, 0.20, 1.15, 2.00, 2.65),
        ( -6.0, 2.98, -2.65, 0.08, 1.04, 1.88, 2.46),
        ( -3.0, 3.20, -2.75, 0.00, 0.94, 1.76, 2.30),  # Amidships
        (  0.0, 3.22, -2.75, 0.00, 0.92, 1.74, 2.26),
        (  3.2, 3.05, -2.65, 0.05, 0.98, 1.80, 2.36),
        (  6.2, 2.52, -2.35, 0.14, 1.10, 1.94, 2.52),
        (  8.4, 1.60, -1.80, 0.24, 1.26, 2.12, 2.70),
        (  9.8, 0.62, -0.95, 0.38, 1.46, 2.30, 2.88),
        ( 10.5, 0.10,  0.15, 0.55, 1.62, 2.44, 3.00),  # Bow stem
    ]

    # Symmetric ring of 17 verts so we have crisp gold sheer molding & blue upper bulwark band:
    # 0 keel, 1 stbd bilge, 2 stbd wl, 3 stbd black top, 4 stbd gold stripe top,
    # 5 stbd brown topside top, 6 stbd blue bulwark top, 7 stbd gold rail top, 8 stbd deck edge,
    # 9 port deck edge, 10 port gold rail, 11 port blue top, 12 port brown top,
    # 13 port gold stripe, 14 port black top, 15 port wl, 16 port bilge
    rings = []
    for s_idx, (y, hb, kz, wz, bz, oz, rz) in enumerate(stations):
        deck_z = oz - 0.14
        gold1_z = bz + 0.13
        blue_top_z = rz - 0.13
        hb_bilge = hb * 0.72
        hb_wl    = hb * 0.96
        hb_black = hb * 1.00
        hb_gold1 = hb * 1.01  # slight proud molding
        hb_ochre = hb * 0.98
        hb_blue  = hb * 0.95
        hb_rail  = hb * 0.96

        # At the stern transom (station 0), match the exact tumblehome curve of the
        # crimson arched taffrail so the side gunwales join the transom with zero gap!
        if s_idx == 0:
            def _stern_arch_x(z_val):
                s_val = max(0.0, min(0.95, (z_val - 1.25) / 1.92))
                return 2.02 * math.sqrt(max(0.05, 1.0 - s_val * s_val))
            hb_gold1 = _stern_arch_x(gold1_z)
            hb_ochre = _stern_arch_x(oz)
            hb_blue  = _stern_arch_x(blue_top_z)
            hb_rail  = _stern_arch_x(rz)

        hb_inner = max(0.03, hb_rail - 0.18)

        pts = [
            (0.0,       y, kz),
            (hb_bilge,  y, kz * 0.45 + wz * 0.55),
            (hb_wl,     y, wz),
            (hb_black,  y, bz),
            (hb_gold1,  y, gold1_z),
            (hb_ochre,  y, oz),
            (hb_blue,   y, blue_top_z),
            (hb_rail,   y, rz),
            (hb_inner,  y, deck_z),
            (-hb_inner, y, deck_z),
            (-hb_rail,  y, rz),
            (-hb_blue,  y, blue_top_z),
            (-hb_ochre, y, oz),
            (-hb_gold1, y, gold1_z),
            (-hb_black, y, bz),
            (-hb_wl,    y, wz),
            (-hb_bilge, y, kz * 0.45 + wz * 0.55),
        ]
        rings.append([bm.verts.new(p) for p in pts])

    # Materials per ring edge:
    # 0->1 white, 1->2 white, 2->3 black, 3->4 gold, 4->5 brown-ochre, 5->6 blue, 6->7 gold rail,
    # 7->8 dark inner bulwark, 8->9 deck, 9->10 dark inner, 10->11 gold rail, 11->12 blue,
    # 12->13 brown-ochre, 13->14 gold, 14->15 black, 15->16 white, 16->0 white
    edge_mats = [0, 0, 1, 6, 2, 5, 6, 4, 3, 4, 6, 5, 2, 6, 1, 0, 0]
    n_pts = 17

    for s in range(len(rings) - 1):
        r0 = rings[s]
        r1 = rings[s + 1]
        for i in range(n_pts):
            j = (i + 1) % n_pts
            f = bm.faces.new((r0[i], r0[j], r1[j], r1[i]))
            f.material_index = edge_mats[i]

    # Cap stern transom (ring 0) in white (lower counter is white in Photo 4) & bow stem in white
    f_stern = bm.faces.new(list(reversed(rings[0])))
    f_stern.material_index = 0
    f_bow = bm.faces.new(rings[-1])
    f_bow.material_index = 0

    # --- Keel & White Rudderpost + Rudder ---
    add_box(bm, (0.0, -0.5, -2.85), (0.28, 17.2, 0.55), mat_idx=0)
    add_box(bm, (0.0, -10.15, -1.25), (0.24, 1.15, 2.65), mat_idx=0)  # White rudder & post
    # Twin catenary iron rudder preventer chains (Photo 4)
    for side in (-1, 1):
        add_catenary(bm, (side * 0.14, -10.35, -0.20), (side * 1.35, -10.32, 0.45),
                     sag=0.55, segs=6, r=0.024, mat_idx=8)

    # --- Detailed Stern Transom (Photo 4) ---
    # Lower gold molding & slate-blue lower nameboard band
    add_box(bm, (0.0, -10.32, 1.12), (4.02, 0.14, 0.10), mat_idx=6)
    add_box(bm, (0.0, -10.30, 1.35), (3.95, 0.14, 0.38), mat_idx=5)
    # "GRAYS HARBOR WA" dark plaque with gold border
    add_box(bm, (0.0, -10.36, 1.36), (1.75, 0.08, 0.24), mat_idx=1)
    add_box(bm, (0.0, -10.35, 1.36), (1.83, 0.06, 0.29), mat_idx=6)
    # Tan/ochre middle window band
    add_box(bm, (0.0, -10.30, 1.85), (3.85, 0.14, 0.62), mat_idx=2)
    # 4 White-framed stern cabin windows with dark shutters & propped-open hinged covers!
    for wx in (-1.22, -0.44, 0.44, 1.22):
        add_box(bm, (wx, -10.37, 1.85), (0.52, 0.08, 0.50), mat_idx=0)
        add_box(bm, (wx, -10.40, 1.85), (0.40, 0.06, 0.38), mat_idx=9)
        add_box(bm, (wx, -10.42, 1.85), (0.42, 0.03, 0.04), mat_idx=0)
        add_box(bm, (wx, -10.42, 1.85), (0.04, 0.03, 0.40), mat_idx=0)
        add_box(bm, (wx - 0.32, -10.37, 1.85), (0.14, 0.07, 0.50), mat_idx=1)
        add_box(bm, (wx + 0.32, -10.37, 1.85), (0.14, 0.07, 0.50), mat_idx=1)
        add_box(bm, (wx, -10.56, 2.22), (0.52, 0.42, 0.05), rot_euler=(math.radians(-38), 0, 0), mat_idx=1)

    # Upper arched slate-blue transom panel (fits cleanly inside the crimson arch!)
    arch_segs = 12
    arch_center = bm.verts.new((0.0, -10.31, 2.15))
    arch_ring_inner = []
    arch_ring_outer = []
    arch_ring_inner_f = []
    arch_ring_outer_f = []
    for i in range(arch_segs + 1):
        t = i / arch_segs
        ang = math.pi * (1.0 - t)  # left (pi) -> top (pi/2) -> right (0)
        ca, sa = math.cos(ang), math.sin(ang)
        ix, iz = ca * 1.88, 1.25 + sa * 1.78
        ox, oz = ca * 2.14, 1.25 + sa * 2.04
        arch_ring_inner.append(bm.verts.new((ix, -10.33, iz)))
        arch_ring_outer.append(bm.verts.new((ox, -10.33, oz)))
        arch_ring_inner_f.append(bm.verts.new((ix, -10.14, iz)))
        arch_ring_outer_f.append(bm.verts.new((ox, -10.14, oz)))

    # Fill arched slate-blue backdrop inside the crimson frame
    for i in range(arch_segs):
        if i >= 2 and i <= arch_segs - 3:
            f_bg = bm.faces.new((arch_center, arch_ring_inner[i], arch_ring_inner[i + 1]))
            f_bg.material_index = 5
        # Smooth continuous crimson-red arch band (front, back, outer rim, inner rim)
        f1 = bm.faces.new((arch_ring_inner[i], arch_ring_outer[i], arch_ring_outer[i + 1], arch_ring_inner[i + 1]))
        f2 = bm.faces.new((arch_ring_outer[i], arch_ring_outer_f[i], arch_ring_outer_f[i + 1], arch_ring_outer[i + 1]))
        f3 = bm.faces.new((arch_ring_inner_f[i], arch_ring_inner[i], arch_ring_inner[i + 1], arch_ring_inner_f[i + 1]))
        f4 = bm.faces.new((arch_ring_outer_f[i], arch_ring_inner_f[i], arch_ring_inner_f[i + 1], arch_ring_outer_f[i + 1]))
        for ff in (f1, f2, f3, f4):
            ff.material_index = 7
        # Outer gold molding trim along the arch
        p0 = Vector((math.cos(math.pi * (1.0 - i / arch_segs)) * 2.16, -10.35, 1.25 + math.sin(math.pi * (1.0 - i / arch_segs)) * 2.06))
        p1 = Vector((math.cos(math.pi * (1.0 - (i + 1) / arch_segs)) * 2.16, -10.35, 1.25 + math.sin(math.pi * (1.0 - (i + 1) / arch_segs)) * 2.06))
        add_cylinder_segment(bm, p0, p1, 0.045, 0.045, segs=4, mat_idx=6, cap_ends=False)

    # 2-tier "LADY WASHINGTON" nameboard plaques inside the upper blue arch
    add_box(bm, (0.0, -10.36, 2.38), (1.72, 0.08, 0.24), mat_idx=1)  # "WASHINGTON"
    add_box(bm, (0.0, -10.36, 2.68), (1.02, 0.08, 0.22), mat_idx=1)  # "LADY"
    add_box(bm, (0.0, -10.35, 2.38), (1.79, 0.06, 0.28), mat_idx=6)
    add_box(bm, (0.0, -10.35, 2.68), (1.09, 0.06, 0.26), mat_idx=6)

    # --- Detailed Bow, Solid Sweeping Cutwater, 4 Cheek/Headrails & Lady Washington Figurehead ---
    # 1. Solid continuous white cutwater + solid black knee-of-the-head web (zero floating gap!)
    # Sweeping curve from stem forefoot up to the figurehead pedestal:
    cw_outer = [
        ( 9.80, -0.85, 0.18),
        (10.55,  0.10, 0.17),
        (11.20,  0.85, 0.16),
        (11.75,  1.65, 0.15),
        (12.08,  2.28, 0.15),
        (12.20,  2.72, 0.16),
    ]
    cw_mid = [  # boundary between crisp white cutwater edge and black knee panel
        ( 9.55, -0.55, 0.28),
        (10.15,  0.30, 0.26),
        (10.75,  1.05, 0.24),
        (11.30,  1.78, 0.21),
        (11.72,  2.35, 0.18),
        (11.95,  2.70, 0.16),
    ]
    cw_inner = [  # tucked firmly into the bow hull so there is zero gap
        ( 9.20, -0.30, 0.50),
        ( 9.65,  0.45, 0.45),
        ( 9.95,  1.15, 0.42),
        (10.15,  1.85, 0.36),
        (10.25,  2.38, 0.30),
        (10.45,  2.70, 0.22),
    ]

    def add_cutwater_strip(prof_a, prof_b, mat_idx):
        """Loft a solid symmetric tapered slab between two longitudinal curves."""
        rings_cw = []
        for (ya, za, wa), (yb, zb, wb) in zip(prof_a, prof_b):
            rings_cw.append([
                bm.verts.new(( wa, ya, za)),
                bm.verts.new(( wb, yb, zb)),
                bm.verts.new((-wb, yb, zb)),
                bm.verts.new((-wa, ya, za)),
            ])
        for i in range(len(rings_cw) - 1):
            r0, r1 = rings_cw[i], rings_cw[i + 1]
            for k in range(4):
                kn = (k + 1) % 4
                f = bm.faces.new((r0[k], r0[kn], r1[kn], r1[k]))
                f.material_index = mat_idx
        f_top = bm.faces.new(rings_cw[-1])
        f_top.material_index = mat_idx
        f_bot = bm.faces.new(list(reversed(rings_cw[0])))
        f_bot.material_index = mat_idx

    add_cutwater_strip(cw_outer, cw_mid, mat_idx=0)   # Crisp white sweeping cutwater leading edge
    add_cutwater_strip(cw_mid, cw_inner, mat_idx=1)   # Solid black knee-of-the-head cheek web

    # Carved bright yellow volute scrolls on port & starboard cheeks right under figurehead
    for side in (-1, 1):
        add_cylinder_segment(
            bm, (side * 0.12, 12.02, 2.58), (side * 0.23, 12.02, 2.58),
            0.14, 0.11, segs=8, mat_idx=6
        )
        add_cylinder_segment(
            bm, (side * 0.14, 11.92, 2.40), (side * 0.21, 11.92, 2.40),
            0.09, 0.07, segs=6, mat_idx=6
        )

    # 2. Sculpted Lady Washington Figurehead Bust (emerald green cloak, crimson bodice, smooth face & hair)
    fh_base = Vector((0.0, 12.14, 2.72))

    def add_sculpted_loft(profiles, segs=12, mat_idx=10):
        """Loft elliptical rings: profiles = [(center_vec, rx, ry), ...]."""
        loft_rings = []
        for c, rx, ry in profiles:
            ring = []
            for k in range(segs):
                a = 2.0 * math.pi * k / segs
                ring.append(bm.verts.new(c + Vector((math.cos(a) * rx, math.sin(a) * ry, 0.0))))
            loft_rings.append(ring)
        for r_i in range(len(loft_rings) - 1):
            r0, r1 = loft_rings[r_i], loft_rings[r_i + 1]
            for k in range(segs):
                kn = (k + 1) % segs
                f = bm.faces.new((r0[k], r0[kn], r1[kn], r1[k]))
                f.material_index = mat_idx
        f_bot = bm.faces.new(list(reversed(loft_rings[0])))
        f_bot.material_index = mat_idx
        f_top = bm.faces.new(loft_rings[-1])
        f_top.material_index = mat_idx

    # Emerald-green lower pedestal wrap & draped cloak framing her shoulders (mat_idx=12)
    add_sculpted_loft([
        (fh_base + Vector((0, 0.00, -0.02)), 0.20, 0.15),
        (fh_base + Vector((0, 0.02,  0.14)), 0.21, 0.16),
        (fh_base + Vector((0, 0.01,  0.34)), 0.24, 0.16),
        (fh_base + Vector((0, -0.04, 0.44)), 0.22, 0.12),
    ], segs=10, mat_idx=12)
    for side in (-1, 1):
        # Draped emerald cloak shoulders sloping naturally down from neck to upper arm
        add_cylinder_segment(
            bm,
            fh_base + Vector((side * 0.21, 0.02, 0.10)),
            fh_base + Vector((side * 0.22, 0.04, 0.41)),
            0.078, 0.082, segs=6, mat_idx=12
        )

    # Deep crimson sweetheart bodice (mat_idx=11) with curved bust profile
    add_sculpted_loft([
        (fh_base + Vector((0, 0.08, 0.06)), 0.14, 0.11),
        (fh_base + Vector((0, 0.12, 0.20)), 0.17, 0.15),
        (fh_base + Vector((0, 0.16, 0.30)), 0.19, 0.17),
        (fh_base + Vector((0, 0.13, 0.38)), 0.17, 0.13),
    ], segs=10, mat_idx=11)
    # White/gold bodice top trim + oval cameo brooch at bust center
    add_cylinder_segment(
        bm, fh_base + Vector((0, 0.14, 0.365)), fh_base + Vector((0, 0.14, 0.395)),
        0.18, 0.18, segs=10, mat_idx=0
    )
    add_cylinder_segment(
        bm, fh_base + Vector((0, 0.29, 0.30)), fh_base + Vector((0, 0.335, 0.30)),
        0.040, 0.034, segs=6, mat_idx=0
    )

    # Graceful pale ivory-peach chest, slender neck, and sculpted face/head (mat_idx=10)
    add_sculpted_loft([
        (fh_base + Vector((0, 0.11, 0.38)), 0.18, 0.13),   # upper chest / collarbone
        (fh_base + Vector((0, 0.11, 0.48)), 0.076, 0.074), # neck base
        (fh_base + Vector((0, 0.12, 0.58)), 0.068, 0.068), # upper neck
        (fh_base + Vector((0, 0.17, 0.65)), 0.092, 0.122), # chin / jaw
        (fh_base + Vector((0, 0.18, 0.74)), 0.115, 0.145), # cheeks / lips
        (fh_base + Vector((0, 0.17, 0.83)), 0.114, 0.138), # brow / eyes
        (fh_base + Vector((0, 0.15, 0.90)), 0.102, 0.120), # forehead
        (fh_base + Vector((0, 0.12, 0.95)), 0.058, 0.068), # crown
    ], segs=12, mat_idx=10)
    # Sculpted nose bridge
    add_box(bm, fh_base + Vector((0, 0.318, 0.77)), (0.030, 0.048, 0.068), rot_euler=(math.radians(-16), 0, 0), mat_idx=10)

    # Flowing dark wavy hair framing the back & sides of head (tucked cleanly behind cheek profile)
    add_sculpted_loft([
        (fh_base + Vector((0, -0.01, 0.44)), 0.20, 0.09),
        (fh_base + Vector((0,  0.00, 0.64)), 0.16, 0.10),
        (fh_base + Vector((0,  0.04, 0.82)), 0.14, 0.12),
        (fh_base + Vector((0,  0.08, 0.93)), 0.12, 0.12),
        (fh_base + Vector((0,  0.08, 0.98)), 0.07, 0.08),
    ], segs=8, mat_idx=1)
    for side in (-1, 1):
        # Soft cascading side curls sweeping behind the cheek down onto the emerald cloak
        add_cylinder_segment(
            bm, fh_base + Vector((side * 0.105, 0.06, 0.87)),
            fh_base + Vector((side * 0.135, 0.05, 0.65)), 0.048, 0.054, segs=5, mat_idx=1
        )
        add_cylinder_segment(
            bm, fh_base + Vector((side * 0.135, 0.05, 0.65)),
            fh_base + Vector((side * 0.165, 0.04, 0.43)), 0.054, 0.058, segs=5, mat_idx=1
        )

    # 3. Heavy Vertical Black Gammoning Rope Wrap (lashing bowsprit down to black cutwater!)
    for dy_g in (-0.14, -0.05, 0.04, 0.13):
        add_cylinder_segment(
            bm,
            Vector((0.0, 11.15 + dy_g, 3.45)),
            Vector((0.0, 11.05 + dy_g, 2.02)),
            0.065, 0.055, segs=4, mat_idx=1, cap_ends=False
        )

    # 4. Twin Dark Wooden Knightheads flanking bowsprit base + Yellow Timberhead posts
    for side in (-1, 1):
        add_box(bm, (side * 0.44, 9.55, 3.12), (0.24, 0.28, 1.05), mat_idx=1)
        # Bright yellow vertical timberhead post where the upper headrail hooks up
        add_box(bm, (side * 1.48, 8.82, 2.98), (0.14, 0.16, 0.72), mat_idx=6)

    # 5. All 4 Parallel Sweeping Blue-with-Yellow-Edge Cheek & Headrails (optimized low-mid poly!)
    def add_blue_gold_rail(pts, side, r_blue=0.058, r_gold=0.025):
        for i in range(len(pts) - 1):
            is_end = (i == 0 or i == len(pts) - 2)
            add_cylinder_segment(bm, pts[i], pts[i + 1], r_blue, r_blue, segs=4, mat_idx=5, cap_ends=is_end)
            add_cylinder_segment(
                bm,
                pts[i]     + Vector((side * 0.025, 0,  0.048)),
                pts[i + 1] + Vector((side * 0.025, 0,  0.048)),
                r_gold, r_gold, segs=3, mat_idx=6, cap_ends=False
            )
            add_cylinder_segment(
                bm,
                pts[i]     + Vector((side * 0.025, 0, -0.048)),
                pts[i + 1] + Vector((side * 0.025, 0, -0.048)),
                r_gold * 0.8, r_gold * 0.8, segs=3, mat_idx=6, cap_ends=False
            )

    for side in (-1, 1):
        # Rail 1 (Bottom cheek rail hugging the top of the white cutwater curve)
        cheek_low = [
            Vector((side * 1.48,  8.55, 1.02)),
            Vector((side * 1.02,  9.65, 1.15)),
            Vector((side * 0.56, 10.65, 1.42)),
            Vector((side * 0.26, 11.45, 1.92)),
            Vector((side * 0.19, 11.95, 2.48)),
        ]
        # Rail 2 (Upper cheek rail across the black knee)
        cheek_high = [
            Vector((side * 1.52,  8.65, 1.52)),
            Vector((side * 1.05,  9.70, 1.62)),
            Vector((side * 0.56, 10.75, 1.88)),
            Vector((side * 0.24, 11.55, 2.28)),
            Vector((side * 0.19, 11.98, 2.66)),
        ]
        # Rail 3 (Lower headrail with iconic aft U/J-hook curving up to the cathead!)
        head_low = [
            Vector((side * 1.52,  8.50, 2.74)),
            Vector((side * 1.50,  8.68, 2.18)),
            Vector((side * 1.25,  9.35, 2.08)),
            Vector((side * 0.78, 10.40, 2.24)),
            Vector((side * 0.36, 11.35, 2.52)),
            Vector((side * 0.22, 11.98, 2.82)),
        ]
        # Rail 4 (Upper headrail curving cleanly up to the yellow timberhead post!)
        head_high = [
            Vector((side * 1.48,  8.82, 2.98)),
            Vector((side * 1.38,  9.12, 2.56)),
            Vector((side * 1.05,  9.85, 2.54)),
            Vector((side * 0.62, 10.75, 2.68)),
            Vector((side * 0.24, 11.95, 2.98)),
        ]
        add_blue_gold_rail(cheek_low,  side, r_blue=0.052, r_gold=0.022)
        add_blue_gold_rail(cheek_high, side, r_blue=0.052, r_gold=0.022)
        add_blue_gold_rail(head_low,   side, r_blue=0.058, r_gold=0.025)
        add_blue_gold_rail(head_high,  side, r_blue=0.060, r_gold=0.026)

        # 3 Diagonal yellow head-timbers bracing the open head-rail frame
        for p_lo, p_hi in [
            (head_low[2], head_high[2]),
            (head_low[3], head_high[3]),
            (head_low[4], head_high[3].lerp(head_high[4], 0.6)),
        ]:
            add_cylinder_segment(bm, p_lo, p_hi, 0.042, 0.042, segs=4, mat_idx=6)

        # Short varnished Bumpkin spar with metal collar projecting under lower headrail (middle-right of photo)
        bk_in  = Vector((side * 1.25, 9.15, 2.22))
        bk_out = Vector((side * 2.15, 9.55, 1.92))
        add_cylinder_segment(bm, bk_in, bk_out, 0.055, 0.045, segs=6, mat_idx=13)
        add_cylinder_segment(bm, bk_in.lerp(bk_out, 0.45), bk_in.lerp(bk_out, 0.62), 0.060, 0.060, segs=6, mat_idx=8)

        # Heavy black wooden Cathead projecting out port & starboard + chunky wooden cat-block beneath!
        cat_in  = Vector((side * 1.52, 8.32, 2.84))
        cat_out = Vector((side * 2.45, 8.82, 2.96))
        add_cylinder_segment(bm, cat_in, cat_out, 0.16, 0.15, segs=4, mat_idx=1)
        # Multi-sheave wooden cat-block hanging right under the cathead tip
        add_box(bm, (side * 2.25, 8.70, 2.58), (0.22, 0.26, 0.34), mat_idx=13)

        # Stowed black iron Anchor & graceful catenary Anchor Chain sweeping across bow sides
        ank_top = Vector((side * 2.22, 8.45, 2.55))
        ank_bot = Vector((side * 2.15, 8.35, 1.48))
        add_cylinder_segment(bm, ank_top, ank_bot, 0.045, 0.055, segs=5, mat_idx=8)
        add_cylinder_segment(bm, ank_top + Vector((0, -0.36, -0.08)), ank_top + Vector((0, 0.36, -0.08)),
                             0.05, 0.05, segs=4, mat_idx=4)
        add_cylinder_segment(bm, ank_bot, ank_bot + Vector((0, -0.40, 0.30)), 0.045, 0.02, segs=4, mat_idx=8)
        add_cylinder_segment(bm, ank_bot, ank_bot + Vector((0,  0.40, 0.30)), 0.045, 0.02, segs=4, mat_idx=8)
        add_catenary(bm, (side * 1.15, 9.85, 1.65), (side * 2.25, 8.65, 2.58),
                     sag=0.62, segs=6, r=0.026, mat_idx=8)

    # --- Raised Quarterdeck, Deck Details, Hatches & Wheel ---
    add_box(bm, (0.0, -7.8, 2.25), (3.75, 4.4, 0.35), mat_idx=3)
    add_box(bm, (0.0, 1.2, 1.80), (1.7, 2.1, 0.42), mat_idx=4)     # Main hatch
    add_box(bm, (0.0, 5.2, 1.95), (1.2, 1.3, 0.35), mat_idx=4)     # Fore hatch
    add_box(bm, (0.0, -6.5, 2.55), (1.3, 1.6, 0.35), mat_idx=4)    # Quarterdeck skylight
    # Companionway / binnacle & ship's wheel with spokes
    add_cylinder_segment(bm, (0.0, -8.5, 2.42), (0.0, -8.5, 3.35), 0.16, 0.14, segs=6, mat_idx=4)
    add_cylinder_segment(bm, (0.0, -8.35, 3.15), (0.0, -8.25, 3.15), 0.52, 0.52, segs=8, mat_idx=4)
    # Capstan on foredeck
    add_cylinder_segment(bm, (0.0, 7.2, 1.92), (0.0, 7.2, 2.65), 0.28, 0.24, segs=8, mat_idx=4)

    # Small deck cannons / carronades (3 per side)
    for cy in [-2.8, 0.6, 3.8]:
        for side in (-1, 1):
            add_cylinder_segment(
                bm,
                (side * 2.15, cy, 1.98),
                (side * 3.15, cy, 2.02),
                0.14, 0.09, segs=6, mat_idx=1
            )

    # --- Prominent Black Shroud Channels, Deadeyes & Iron Chainplates (Photo 1) ---
    for mast_cy in [3.8, -3.6]:
        for side in (-1, 1):
            # Heavy black channel ledge projecting from hull
            add_box(bm, (side * 3.14, mast_cy, 1.92), (0.48, 2.75, 0.14), mat_idx=1)
            # 4 Deadeyes & Iron Chainplate straps bolted down the hull side
            for dy in (-1.05, -0.35, 0.35, 1.05):
                # Lower deadeye seated on channel
                add_deadeye(bm, (side * 3.28, mast_cy + dy, 2.08), radius=0.11, thickness=0.07, axis='X', mat_idx=4)
                # Upper deadeye at bottom of shroud
                add_deadeye(bm, (side * 3.22, mast_cy + dy, 2.65), radius=0.10, thickness=0.07, axis='X', mat_idx=4)
                # Iron chainplate strap bolted down across brown & black hull
                add_cylinder_segment(
                    bm,
                    (side * 3.24, mast_cy + dy, 1.95),
                    (side * 3.15, mast_cy + dy - 0.12, 0.72),
                    0.026, 0.026, segs=4, mat_idx=8
                )

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    # Assign planar top-down UVs to deck faces (planks run fore-aft along Y -> V)
    uv_layer = bm.loops.layers.uv.new("UVMap")
    for f in bm.faces:
        for loop in f.loops:
            co = loop.vert.co
            if f.material_index == 3:  # deck_wood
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

    # --- Bowsprit & Jibboom (Detailed, matching reference photo!) ---
    # Heavy warm-varnished bowsprit angling up from bow deck directly behind figurehead
    bow_base = Vector((0.0, 8.4, 2.55))
    bow_mid  = Vector((0.0, 14.6, 5.15))
    bow_tip  = Vector((0.0, 19.6, 7.10))
    add_cylinder_segment(bm, bow_base, bow_mid, 0.28, 0.21, segs=10, mat_idx=0)
    # Jibboom rides visibly ON TOP of the bowsprit (black-banded heel seen in top-left of photo!)
    jib_heel = Vector((0.0, 11.4, 4.18))
    add_cylinder_segment(bm, jib_heel, bow_tip + Vector((0, 0, 0.14)), 0.16, 0.09, segs=8, mat_idx=0)
    add_cylinder_segment(bm, jib_heel, jib_heel + Vector((0, 1.45, 0.60)), 0.17, 0.17, segs=8, mat_idx=2)
    # Bowsprit gammoning collars & iron hoop bands
    for t_gam in (0.42, 0.48, 0.76):
        gp = bow_base.lerp(bow_mid, t_gam)
        rad = 0.265 if t_gam < 0.55 else 0.23
        add_cylinder_segment(bm, gp, gp + Vector((0, 0.22, 0.09)), rad, rad, segs=10, mat_idx=2)
    # Bowsprit cap & cheek bees flanking the cap
    add_box(bm, bow_mid + Vector((0, 0.0, 0.14)), (0.38, 0.32, 0.58), mat_idx=2)
    for side in (-1, 1):
        add_box(bm, bow_mid + Vector((side * 0.26, -0.35, 0.02)), (0.12, 0.85, 0.16),
                rot_euler=(math.radians(22), 0, 0), mat_idx=1)
    # Dolphin striker (martingale boom pointing down from bowsprit cap)
    add_cylinder_segment(bm, bow_mid, (0.0, 14.2, 2.55), 0.08, 0.045, segs=6, mat_idx=1)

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
# 3. Standing & Running Rigging (Shrouds, Ratlines, Bobstays, Deadeyes, Lifts)
# ---------------------------------------------------------------------------
def build_rigging(mats, parent, anchors):
    mesh = bpy.data.meshes.new("Rigging_Mesh")
    obj = bpy.data.objects.new("Rigging", mesh)
    link_obj(obj, parent)
    obj.data.materials.append(mats["rigging"])
    obj.data.materials.append(mats["dark_wood"])

    bm = bmesh.new()
    rope_r = 0.028

    # 4 Lower Shrouds per side per mast + horizontal Ratlines + Topmast Shrouds
    for mast_y, mast_cy, top_pt in [
        (anchors["fore_y"],  3.8, anchors["fore_top"]),
        (anchors["main_y"], -3.6, anchors["main_top"]),
    ]:
        tgal_pt = anchors["fore_tgal"] if mast_y > 0 else anchors["main_tgal"]
        for side in (-1, 1):
            shroud_lines = []
            for dy in (-1.05, -0.35, 0.35, 1.05):
                # Lanyards between lower & upper deadeye
                add_cylinder_segment(
                    bm,
                    Vector((side * 3.26, mast_cy + dy, 2.12)),
                    Vector((side * 3.22, mast_cy + dy, 2.62)),
                    0.018, 0.018, segs=3, mat_idx=0, cap_ends=False
                )
                p0 = Vector((side * 3.22, mast_cy + dy, 2.68))
                p1 = Vector((side * 0.92, top_pt.y + dy * 0.24, top_pt.z - 0.12))
                shroud_lines.append((p0, p1))
                add_cylinder_segment(bm, p0, p1, rope_r, rope_r * 0.8, segs=3, mat_idx=0, cap_ends=False)

            # Horizontal ratline rungs climbing the lower shrouds (9 rungs per side)
            for k in range(1, 10):
                t = k / 10.0
                r_aft = shroud_lines[0][0].lerp(shroud_lines[0][1], t)
                r_fwd = shroud_lines[-1][0].lerp(shroud_lines[-1][1], t)
                add_cylinder_segment(bm, r_aft, r_fwd, 0.013, 0.013, segs=3, mat_idx=0, cap_ends=False)

            # Topmast shrouds (2 per side)
            for dy in (-0.32, 0.32):
                add_cylinder_segment(
                    bm,
                    Vector((side * 1.18, top_pt.y + dy, top_pt.z)),
                    Vector((side * 0.62, tgal_pt.y + dy * 0.4, tgal_pt.z)),
                    rope_r * 0.78, rope_r * 0.68, segs=3, mat_idx=0, cap_ends=False
                )

    # Fore stays, main stays, backstays, double bobstays & bowsprit shrouds
    stays = [
        (anchors["fore_top"],   anchors["bow_base"] + Vector((0, 2.5, 1.0))),
        (anchors["fore_tgal"],  anchors["bow_mid"]),
        (anchors["fore_truck"], anchors["bow_tip"]),
        # Main stays between masts
        (anchors["main_top"],   Vector((0.0, anchors["fore_y"] + 0.1, 3.0))),
        (anchors["main_tgal"],  anchors["fore_top"]),
        (anchors["main_truck"], anchors["fore_tgal"]),
        # Backstays to stern quarters
        (anchors["main_tgal"],  Vector((-2.45, -9.1, 2.6))),
        (anchors["main_tgal"],  Vector(( 2.45, -9.1, 2.6))),
        (anchors["fore_tgal"],  Vector((-2.95,  1.2, 2.3))),
        (anchors["fore_tgal"],  Vector(( 2.95,  1.2, 2.3))),
        # Double Bobstays (curved cutwater to bowsprit, Photos 3 & 5)
        (Vector((0.0, 11.45, 1.45)), anchors["bow_mid"] + Vector((0, -0.5, -0.2))),
        (Vector((0.0, 11.78, 1.95)), anchors["bow_mid"] + Vector((0,  0.1,  0.0))),
        # Martingale stays
        (Vector((0.0, 14.2, 2.35)), anchors["bow_tip"]),
        (Vector((0.0, 11.3, 1.45)), Vector((0.0, 14.2, 2.35))),
        # Bowsprit shrouds (port & starboard)
        (Vector((-1.35, 9.2, 2.05)), anchors["bow_mid"]),
        (Vector(( 1.35, 9.2, 2.05)), anchors["bow_mid"]),
        # Spanker gaff peak & throat halyards
        (anchors["main_tgal"], anchors["gaff_end"]),
        (anchors["main_top"],  anchors["gaff_start"].lerp(anchors["gaff_end"], 0.5)),
    ]
    for p0, p1 in stays:
        add_cylinder_segment(bm, p0, p1, rope_r, rope_r, segs=3, mat_idx=0, cap_ends=False)

    # Chunky wooden hearts/deadeyes along the bobstays & bowsprit rigging (Photos 2, 3, 5)
    for bp in [
        Vector((0.0, 12.75, 3.05)),
        Vector((0.0, 13.45, 3.65)),
        Vector((0.0, 11.95, 3.70)),
        Vector((0.0, 13.05, 4.10)),
    ]:
        add_deadeye(bm, bp, radius=0.14, thickness=0.09, axis='X', mat_idx=1)

    # Bowsprit & Jibboom footropes (catenary ropes with stirrups on port & starboard)
    for side in (-1, 1):
        add_catenary(
            bm,
            anchors["bow_base"] + Vector((side * 0.35, 2.2, 0.65)),
            anchors["bow_mid"]  + Vector((side * 0.25, -0.2, -0.25)),
            sag=0.55, segs=4, r=0.015, mat_idx=0
        )
        add_catenary(
            bm,
            anchors["bow_mid"] + Vector((side * 0.22, 0.2, -0.15)),
            anchors["bow_tip"] + Vector((side * 0.12, -0.3, -0.25)),
            sag=0.50, segs=4, r=0.014, mat_idx=0
        )

    # Yard Lifts (mastheads down to port & starboard yardarms)
    yards = anchors["yards"]
    lift_pairs = [
        ("fore_course", anchors["fore_top"]),
        ("fore_top",    anchors["fore_tgal"]),
        ("fore_tgal",   anchors["fore_truck"]),
        ("main_course", anchors["main_top"]),
        ("main_top",    anchors["main_tgal"]),
        ("main_tgal",   anchors["main_truck"]),
    ]
    for y_key, mast_pt in lift_pairs:
        yy, zz, hw = yards[y_key]
        for side in (-1, 1):
            add_cylinder_segment(
                bm, mast_pt, Vector((side * hw * 0.94, yy, zz)),
                0.016, 0.016, segs=3, mat_idx=0, cap_ends=False
            )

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

    # We'll accumulate vertices, UVs, faces, and per-vertex displacements for Billow, Flutter, and Furl
    verts_basis = []
    verts_billow = []
    verts_flutter = []
    verts_furl = []
    verts_uv = []
    faces = []

    def add_square_sail(y_top, z_top, hw_top, y_bot, z_bot, hw_bot, billow_amt,
                        nx=5, nz=4, roach_z=0.45, phase=0.0):
        """Add a subdivided trapezoidal square sail that billows forward (+Y) and furls up to the yard."""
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

                # Furl: roll canvas up into a neat bunched bundle tucked under the top yard
                furl_x = s * hw_top * 0.96
                # Bundle thicker in the middle (bunt), tapered toward yardarms
                bundle_r = (0.14 + 0.14 * math.sin(math.pi * u)) * (0.85 + 0.15 * math.sin(u * math.pi * 6.0))
                theta = v * math.pi * 1.35  # wrap around underside of yard
                furl_y = y_top + math.sin(theta) * bundle_r
                furl_z = z_top - (1.0 - math.cos(theta)) * bundle_r * 0.65 - 0.05
                verts_furl.append(Vector((furl_x, furl_y, furl_z)))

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
        Billows to leeward (+X * leeward_x) and furls down onto the bowsprit near p_tack.
        """
        base_idx = len(verts_basis)
        row_starts = []
        # Furled bundle rests along the bowsprit just aft of p_tack
        furl_end = p_tack.lerp(p_clew, 0.28)
        furl_end = Vector((0.0, furl_end.y, p_tack.z - 0.45))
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
                # Furl: haul down into a compact bundle lashed along the bowsprit
                spine = p_tack.lerp(furl_end, 1.0 - t * (1.0 - s * 0.6))
                r_furl = 0.16 * math.sin(math.pi * min(1.0, max(0.05, t)))
                ang = s * math.pi * 1.4
                verts_furl.append(spine + Vector((math.sin(ang) * r_furl, 0.0, math.cos(ang) * r_furl * 0.7)))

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
        """Trapezoidal fore-and-aft spanker sail between gaff and boom; furls down onto the boom."""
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

                # Furl: drop & gather neatly into a furled bundle resting on top of the spanker boom
                bundle_r = (0.14 + 0.12 * math.sin(math.pi * u)) * (0.88 + 0.12 * math.sin(u * math.pi * 5.0))
                ang = (1.0 - v) * math.pi * 1.2
                verts_furl.append(bot_p + Vector((math.sin(ang) * bundle_r * 0.85, 0.0, (1.0 - math.cos(ang)) * bundle_r * 0.7 + 0.06)))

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

    # Add Shape Keys: Basis, Billow, Flutter, Furl
    sk_basis = obj.shape_key_add(name="Basis", from_mix=False)
    sk_billow = obj.shape_key_add(name="Billow", from_mix=False)
    sk_flutter = obj.shape_key_add(name="Flutter", from_mix=False)
    sk_furl = obj.shape_key_add(name="Furl", from_mix=False)

    for i, co in enumerate(verts_billow):
        sk_billow.data[i].co = co
    for i, co in enumerate(verts_flutter):
        sk_flutter.data[i].co = co
    for i, co in enumerate(verts_furl):
        sk_furl.data[i].co = co

    bpy.context.scene.frame_start = 1
    bpy.context.scene.frame_end = 120
    bpy.context.scene.render.fps = 30

    sk_id = mesh.shape_keys
    sk_id.animation_data_create()

    def build_sk_action(action_name, keyframes):
        """Create a shape-key action and push it onto its own NLA track for multi-clip glTF export."""
        act = bpy.data.actions.new(name=action_name)
        sk_id.animation_data.action = act
        for frame, billow_v, flutter_v, furl_v in keyframes:
            sk_billow.value = billow_v
            sk_flutter.value = flutter_v
            sk_furl.value = furl_v
            sk_billow.keyframe_insert(data_path="value", frame=frame)
            sk_flutter.keyframe_insert(data_path="value", frame=frame)
            sk_furl.keyframe_insert(data_path="value", frame=frame)
        track = sk_id.animation_data.nla_tracks.new()
        track.name = action_name
        strip = track.strips.new(action_name, int(keyframes[0][0]), act)
        strip.name = action_name
        sk_id.animation_data.action = None
        return act

    # 1. Looping wind billow animation (4.0s @ 30fps)
    build_sk_action("SailBillow", [
        (1,   0.35,  0.00, 0.00),
        (30,  0.90,  0.60, 0.00),
        (60,  0.70, -0.50, 0.00),
        (90,  1.00,  0.50, 0.00),
        (120, 0.35,  0.00, 0.00),
    ])

    # 2. Furl sails: spill wind, luff briefly, then haul tightly onto yards/bowsprit/boom (3.0s @ 30fps)
    build_sk_action("SailFurl", [
        (1,   0.75,  0.00, 0.00),
        (20,  0.05,  0.35, 0.12),
        (45,  0.00, -0.15, 0.55),
        (75,  0.00,  0.05, 0.92),
        (90,  0.00,  0.00, 1.00),
    ])

    # 3. Unfurl sails: drop from yards/bowsprit/boom, flutter open, then catch the wind (3.0s @ 30fps)
    build_sk_action("SailUnfurl", [
        (1,   0.00,  0.00, 1.00),
        (20,  0.00,  0.10, 0.72),
        (55,  0.10,  0.40, 0.15),
        (70,  0.35, -0.15, 0.00),
        (90,  0.75,  0.00, 0.00),
    ])

    # Set default resting pose in viewport (75% billow, unfurled)
    sk_billow.value = 0.75
    sk_flutter.value = 0.0
    sk_furl.value = 0.0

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
        export_animation_mode='NLA_TRACKS',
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

    # Sun light (angled to brightly illuminate bow, starboard & sails)
    sun_data = bpy.data.lights.new("Sun", type='SUN')
    sun_data.energy = 4.2
    sun_obj = bpy.data.objects.new("Sun", sun_data)
    bpy.context.collection.objects.link(sun_obj)
    sun_obj.rotation_euler = (math.radians(45), math.radians(-20), math.radians(-135))

    # Add gentle fill sun from aft so stern transom is well lit too
    fill_data = bpy.data.lights.new("FillSun", type='SUN')
    fill_data.energy = 1.8
    fill_obj = bpy.data.objects.new("FillSun", fill_data)
    bpy.context.collection.objects.link(fill_obj)
    fill_obj.rotation_euler = (math.radians(55), math.radians(15), math.radians(35))

    # Camera
    cam_data = bpy.data.cameras.new("PreviewCam")
    cam_data.lens = 38
    cam_obj = bpy.data.objects.new("PreviewCam", cam_data)
    bpy.context.collection.objects.link(cam_obj)
    scene.camera = cam_obj

    def aim_camera(loc, target):
        cam_obj.location = Vector(loc)
        direction = Vector(target) - cam_obj.location
        cam_obj.rotation_euler = direction.to_track_quat('-Z', 'Y').to_euler()

    os.makedirs(PREVIEW_DIR, exist_ok=True)

    sk = sails_obj.data.shape_keys
    for tr in sk.animation_data.nla_tracks:
        tr.mute = True

    # 1. Full ship billowing
    sk.key_blocks["Billow"].value = 0.85
    sk.key_blocks["Flutter"].value = 0.0
    sk.key_blocks["Furl"].value = 0.0
    aim_camera((32.0, 30.0, 14.5), (0.0, 2.5, 11.5))
    scene.render.filepath = os.path.join(PREVIEW_DIR, "lady_washington_detailed_full.png")
    bpy.ops.render.render(write_still=True)

    # 2. Bow, Figurehead, Headrails & Bowsprit close-up (matching user's port-side reference angle!)
    aim_camera((-6.2, 11.4, 3.0), (0.0, 10.6, 2.5))
    scene.render.filepath = os.path.join(PREVIEW_DIR, "lady_washington_bow_closeup.png")
    bpy.ops.render.render(write_still=True)

    # 3. Stern Transom close-up (arched red/gold frame, 4 windows, rudder chains)
    aim_camera((-2.2, -16.8, 2.4), (0.0, -10.2, 1.7))
    scene.render.filepath = os.path.join(PREVIEW_DIR, "lady_washington_stern_closeup.png")
    bpy.ops.render.render(write_still=True)

    # 4. Midship Channels, Deadeyes, Chainplates & Ratlines close-up
    sk.key_blocks["Furl"].value = 1.0
    aim_camera((11.5, 1.0, 4.2), (2.2, 0.2, 3.2))
    scene.render.filepath = os.path.join(PREVIEW_DIR, "lady_washington_rigging_closeup.png")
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
