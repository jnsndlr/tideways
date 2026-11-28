"""Run with Blender in background mode to rebuild the coastal post office kit and preview.

Usage:
    /Applications/Blender.app/Contents/MacOS/Blender -b -P art/post_offices.py
"""
from math import atan2, cos, pi, sin
from pathlib import Path

import bpy
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets/models/post_offices"
OUT.mkdir(parents=True, exist_ok=True)

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.unit_settings.system = "METRIC"


def paint(name, hex_rgb, roughness=0.68, metallic=0.0):
    mat = bpy.data.materials.new(name)
    rgb = [int(hex_rgb[i:i + 2], 16) / 255.0 for i in (0, 2, 4)]
    linear = [((v + 0.055) / 1.055) ** 2.4 if v > 0.04045 else v / 12.92 for v in rgb]
    mat.diffuse_color = (*linear, 1.0)
    mat.use_nodes = True
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (*linear, 1.0)
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metallic
    return mat


# Shared Tideways coastal palette
cream = paint("Buttercream paint", "fff0cc", 0.62)
white = paint("Salt white trim", "f4f1e6", 0.58)
blue = paint("Postal marine blue", "29527a", 0.55)
deep_blue = paint("Harbor navy", "1d3a57", 0.52)
slate = paint("Weathered slate", "46555e", 0.72)
zinc = paint("Galvanized roof", "8f9ea0", 0.45, 0.35)
mint = paint("Seafoam clapboard", "9db8a0", 0.65)
harbor_teal = paint("Faded harbor blue", "3d6d78", 0.68)
red = paint("Signal persimmon", "d15238", 0.55)
brick = paint("Coastal brick", "a65341", 0.78)
sand = paint("Limestone", "d8c7a8", 0.74)
wood = paint("Oiled cedar", "a66e44", 0.74)
timber = paint("Weathered piling", "6e5744", 0.82)
brass = paint("Marine brass", "d9a845", 0.32, 0.75)
dark = paint("Charcoal iron", "2f3d44", 0.48, 0.35)
glass = paint("Coastal glazing", "6ea5ad", 0.18, 0.15)
kraft = paint("Parcel kraft", "c79b65", 0.80)
foliage = paint("Coastal shrub", "4b7a52", 0.78)
flower = paint("Geranium red", "df5648", 0.65)


def box(name, loc, size, mat, rot=(0.0, 0.0, 0.0)):
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=loc, rotation=rot)
    obj = bpy.context.object
    obj.name = name
    obj.dimensions = size
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    obj.data.materials.append(mat)
    return obj


def cyl(name, loc, radius, depth, mat, verts=16, rot=(0.0, 0.0, 0.0)):
    bpy.ops.mesh.primitive_cylinder_add(
        vertices=verts, radius=radius, depth=depth, location=loc, rotation=rot
    )
    obj = bpy.context.object
    obj.name = name
    obj.data.materials.append(mat)
    return obj


def cone(name, loc, r1, r2, depth, mat, verts=4, rot=(0.0, 0.0, 0.0)):
    bpy.ops.mesh.primitive_cone_add(
        vertices=verts, radius1=r1, radius2=r2, depth=depth, location=loc, rotation=rot
    )
    obj = bpy.context.object
    obj.name = name
    obj.data.materials.append(mat)
    return obj


def gable_prism(name, center, width, depth, height, mat):
    """Triangular prism gable wall spanning X=width, Y=depth, Z=height (bottom at center.z)."""
    cx, cy, cz = center
    hw, hd = width / 2.0, depth / 2.0
    verts = [
        (cx - hw, cy - hd, cz),
        (cx + hw, cy - hd, cz),
        (cx, cy - hd, cz + height),
        (cx - hw, cy + hd, cz),
        (cx + hw, cy + hd, cz),
        (cx, cy + hd, cz + height),
    ]
    faces = [
        (0, 1, 2),
        (5, 4, 3),
        (0, 3, 4, 1),
        (1, 4, 5, 2),
        (2, 5, 3, 0),
    ]
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    scene.collection.objects.link(obj)
    obj.data.materials.append(mat)
    return obj


def gable_roof(prefix, cx, cy, z_eave, width, depth, rise, mat, trim_mat=white, overhang_x=0.35, overhang_y=0.35):
    """Pitched gable roof with ridge along Y."""
    half_w = width / 2.0 + overhang_x
    pitch = atan2(rise, width / 2.0)
    slope_len = half_w / cos(pitch)
    z_mid = z_eave + (rise - overhang_x * (rise / (width / 2.0))) / 2.0 + rise / 2.0
    # Compute exact midpoint along each slope from ridge to eave tip
    eave_z = z_eave - overhang_x * (rise / (width / 2.0))
    ridge_z = z_eave + rise
    mid_z = (eave_z + ridge_z) / 2.0
    mid_x = half_w / 2.0
    for side in (-1, 1):
        box(
            f"{prefix} roof slope",
            (cx + side * mid_x, cy, mid_z),
            (slope_len, depth + 2 * overhang_y, 0.14),
            mat,
            rot=(0.0, side * pitch, 0.0),
        )
    box(f"{prefix} ridge cap", (cx, cy, ridge_z + 0.07), (0.24, depth + 2 * overhang_y + 0.04, 0.14), trim_mat)


def sign(label, x, y, z, size, mat, rot=(pi / 2, 0.0, 0.0)):
    bpy.ops.object.text_add(location=(x, y, z), rotation=rot)
    obj = bpy.context.object
    obj.data.body = label
    obj.data.size = size
    obj.data.extrude = 0.03
    obj.data.align_x = "CENTER"
    obj.data.align_y = "CENTER"
    obj.data.materials.append(mat)
    bpy.ops.object.convert(target="MESH")
    obj.name = f"Sign {label}"
    return obj


def mailbox(x, y, z=0.0, yaw=0.0):
    """Classic coastal blue drop-off mailbox with arched hood."""
    # Four legs
    for dx in (-0.20, 0.20):
        for dy in (-0.18, 0.18):
            box("Mailbox leg", (x + dx, y + dy, z + 0.15), (0.06, 0.06, 0.30), deep_blue)
    # Main body
    box("Mailbox body", (x, y, z + 0.62), (0.48, 0.44, 0.68), blue)
    # Rounded top barrel
    cyl("Mailbox hood", (x, y, z + 0.96), 0.24, 0.44, blue, verts=14, rot=(pi / 2, 0.0, 0.0))
    # Mail chute lip
    box("Mailbox chute", (x, y - 0.24, z + 0.92), (0.34, 0.10, 0.14), deep_blue)
    # White postal stripe
    box("Mailbox stripe", (x, y - 0.225, z + 0.68), (0.49, 0.02, 0.07), white)


def flagpole(x, y, z=0.0, height=5.8):
    cyl("Flagpole base", (x, y, z + 0.14), 0.16, 0.28, sand, verts=10)
    cyl("Flagpole mast", (x, y, z + height / 2.0), 0.045, height, white, verts=10)
    cyl("Flagpole finial", (x, y, z + height + 0.06), 0.08, 0.12, brass, verts=10)
    # Two-tone coastal postal pennant/flag
    box("Flag upper", (x + 0.56, y, z + height - 0.34), (1.08, 0.03, 0.32), blue)
    box("Flag lower", (x + 0.56, y, z + height - 0.64), (1.08, 0.03, 0.28), red)
    box("Flag stripe", (x + 0.56, y, z + height - 0.49), (1.08, 0.035, 0.06), white)


def window_unit(x, y, z, w, h, frame_mat=white, shutter_mat=None, flowerbox=False):
    """Multi-pane coastal window facing -Y."""
    box("Window frame", (x, y, z), (w, 0.14, h), frame_mat)
    box("Window glass", (x, y - 0.05, z), (w - 0.16, 0.06, h - 0.16), glass)
    # Mullions
    box("Mullion V", (x, y - 0.08, z), (0.06, 0.04, h - 0.12), frame_mat)
    box("Mullion H", (x, y - 0.08, z), (w - 0.12, 0.04, 0.06), frame_mat)
    box("Window sill", (x, y - 0.08, z - h / 2.0 - 0.04), (w + 0.16, 0.20, 0.08), frame_mat)
    if shutter_mat:
        sw = w * 0.34
        for side in (-1, 1):
            box("Shutter", (x + side * (w / 2.0 + sw / 2.0 + 0.03), y - 0.05, z), (sw, 0.06, h - 0.04), shutter_mat)
    if flowerbox:
        box("Flowerbox", (x, y - 0.18, z - h / 2.0 - 0.18), (w + 0.04, 0.24, 0.22), wood)
        for dx in (-w * 0.3, 0.0, w * 0.3):
            bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=1, radius=0.14, location=(x + dx, y - 0.20, z - h / 2.0 - 0.03))
            bpy.context.object.name = "Box foliage"
            bpy.context.object.data.materials.append(foliage)
            bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=1, radius=0.07, location=(x + dx, y - 0.24, z - h / 2.0 + 0.05))
            bpy.context.object.name = "Box bloom"
            bpy.context.object.data.materials.append(flower)


def door_unit(x, y, z_bottom, w=1.15, h=2.25, door_mat=red, frame_mat=white, double=False):
    box("Door frame", (x, y, z_bottom + h / 2.0), (w + 0.20, 0.16, h + 0.10), frame_mat)
    box("Door panel", (x, y - 0.04, z_bottom + h / 2.0), (w, 0.08, h), door_mat)
    if double:
        box("Door seam", (x, y - 0.085, z_bottom + h / 2.0), (0.04, 0.02, h - 0.04), frame_mat)
        for side in (-1, 1):
            box("Door window", (x + side * w * 0.24, y - 0.075, z_bottom + h * 0.68), (w * 0.34, 0.04, h * 0.36), glass)
            box("Door handle", (x + side * 0.10, y - 0.11, z_bottom + 1.05), (0.04, 0.08, 0.22), brass)
    else:
        box("Door window", (x, y - 0.075, z_bottom + h * 0.68), (w * 0.62, 0.04, h * 0.36), glass)
        box("Door handle", (x + w * 0.36, y - 0.11, z_bottom + 1.02), (0.05, 0.08, 0.16), brass)


def lantern(x, y, z):
    box("Lantern bracket", (x, y - 0.08, z + 0.10), (0.05, 0.16, 0.05), dark)
    box("Lantern body", (x, y - 0.14, z), (0.14, 0.14, 0.24), brass)
    box("Lantern cap", (x, y - 0.14, z + 0.15), (0.18, 0.18, 0.07), dark)


def parcel_stack(x, y, z):
    box("Parcel large", (x, y, z + 0.24), (0.58, 0.46, 0.48), kraft)
    box("Parcel medium", (x + 0.06, y - 0.03, z + 0.64), (0.42, 0.36, 0.32), kraft, rot=(0.0, 0.0, 0.18))
    box("Parcel tape", (x, y, z + 0.485), (0.59, 0.08, 0.015), white)
    box("Parcel small", (x - 0.52, y + 0.08, z + 0.18), (0.38, 0.34, 0.36), kraft, rot=(0.0, 0.0, -0.25))


# ---------------------------------------------------------------------------
# Variant 1: Harbor Post Cottage (classic coastal village shingle cottage)
# ---------------------------------------------------------------------------
def harbor_post_cottage():
    w, d, h = 8.4, 6.2, 3.2
    base_h = 0.42
    # Foundation & porch deck
    box("Cottage plinth", (0, 0, base_h / 2), (w + 0.3, d + 0.3, base_h), sand)
    box("Front porch deck", (0, -d / 2 - 0.95, base_h / 2), (w - 0.6, 1.9, base_h), wood)
    for i in range(2):
        box("Porch step", (0, -d / 2 - 2.02 - i * 0.32, base_h - 0.14 - i * 0.18), (2.2, 0.34, 0.16), wood)

    # Main cottage walls + gable ends
    box("Cottage walls", (0, 0, base_h + h / 2), (w, d, h), cream)
    # Corner boards
    for sx in (-1, 1):
        for sy in (-1, 1):
            box("Corner trim", (sx * (w / 2 + 0.02), sy * (d / 2 + 0.02), base_h + h / 2), (0.18, 0.18, h), white)
    # Side gables (ridge runs along X)
    # Rotate a gable_prism? Easier: build ridge along X directly using roof slopes along Y
    rise = 2.15
    pitch = atan2(rise, d / 2.0)
    over_y = 0.42
    over_x = 0.38
    half_d = d / 2.0 + over_y
    slope_len = half_d / cos(pitch)
    eave_z = base_h + h - over_y * (rise / (d / 2.0))
    ridge_z = base_h + h + rise
    mid_z = (eave_z + ridge_z) / 2.0
    mid_y = half_d / 2.0
    for sy in (-1, 1):
        box(
            "Cottage roof slope",
            (0, sy * mid_y, mid_z),
            (w + 2 * over_x, slope_len, 0.14),
            slate,
            rot=(-sy * pitch, 0.0, 0.0),
        )
    box("Cottage ridge", (0, 0, ridge_z + 0.07), (w + 2 * over_x + 0.06, 0.22, 0.14), white)

    # Side triangular gables (at x = +-w/2)
    for sx in (-1, 1):
        gx = sx * (w / 2.0 - 0.05)
        verts = [
            (gx - 0.08, -d / 2, base_h + h),
            (gx - 0.08, d / 2, base_h + h),
            (gx - 0.08, 0, ridge_z),
            (gx + 0.08, -d / 2, base_h + h),
            (gx + 0.08, d / 2, base_h + h),
            (gx + 0.08, 0, ridge_z),
        ]
        faces = [(0, 1, 2), (5, 4, 3), (0, 3, 4, 1), (1, 4, 5, 2), (2, 5, 3, 0)]
        m = bpy.data.meshes.new("Side gable")
        m.from_pydata(verts, [], faces)
        m.update()
        o = bpy.data.objects.new("Side gable", m)
        scene.collection.objects.link(o)
        o.data.materials.append(cream)

    # Cute central cupola on the ridge
    cup_z = ridge_z - 0.15
    box("Cupola base", (0, 0, cup_z + 0.42), (1.35, 1.35, 0.84), white)
    box("Cupola louvers", (0, 0, cup_z + 1.05), (1.10, 1.10, 0.56), blue)
    cone("Cupola spire", (0, 0, cup_z + 1.72), 0.92, 0.04, 0.82, slate, verts=4, rot=(0.0, 0.0, pi / 4))
    cyl("Cupola finial", (0, 0, cup_z + 2.24), 0.05, 0.30, brass, verts=8)

    # Brick chimney on right back slope
    box("Chimney shaft", (2.7, 1.3, base_h + h + 1.55), (0.78, 0.78, 2.2), brick)
    box("Chimney cap", (2.7, 1.3, base_h + h + 2.68), (0.94, 0.94, 0.14), sand)

    # Porch roof + posts + railing
    box("Porch roof", (0, -d / 2 - 1.02, base_h + 2.68), (w - 0.3, 2.15, 0.14), blue, rot=(0.14, 0.0, 0.0))
    box("Porch fascia", (0, -d / 2 - 2.05, base_h + 2.52), (w - 0.25, 0.12, 0.26), white)
    for px in (-3.6, -1.25, 1.25, 3.6):
        box("Porch post", (px, -d / 2 - 1.78, base_h + 1.26), (0.16, 0.16, 2.52), white)
    # Porch railings on left and right of entry
    for side in (-1, 1):
        box("Porch rail top", (side * 2.42, -d / 2 - 1.78, base_h + 0.86), (2.25, 0.10, 0.08), white)
        box("Porch rail bot", (side * 2.42, -d / 2 - 1.78, base_h + 0.22), (2.25, 0.10, 0.08), white)
        for k in range(5):
            bx = side * (1.52 + k * 0.45)
            box("Baluster", (bx, -d / 2 - 1.78, base_h + 0.54), (0.06, 0.06, 0.60), white)

    # Front door, windows, signboard, bulletin board
    door_unit(0, -d / 2 - 0.02, base_h, w=1.18, h=2.22, door_mat=red, frame_mat=white)
    lantern(-0.85, -d / 2 - 0.02, base_h + 1.85)
    lantern(0.85, -d / 2 - 0.02, base_h + 1.85)
    window_unit(-2.55, -d / 2 - 0.02, base_h + 1.55, 1.45, 1.35, white, blue, flowerbox=True)
    window_unit(2.55, -d / 2 - 0.02, base_h + 1.55, 1.45, 1.35, white, blue, flowerbox=True)

    # Signboard on front porch fascia
    box("Signboard", (0, -d / 2 - 2.08, base_h + 2.94), (4.6, 0.16, 0.72), blue)
    box("Signboard border", (0, -d / 2 - 2.05, base_h + 2.94), (4.74, 0.10, 0.84), white)
    sign("HARBOR POST", 0, -d / 2 - 2.18, base_h + 2.94, 0.48, cream)

    # Props: blue mailbox, flagpole, notice board
    mailbox(-2.4, -d / 2 - 2.55, 0.0)
    flagpole(4.75, -d / 2 - 1.6, 0.0, height=5.6)


# ---------------------------------------------------------------------------
# Variant 2: Pier Post Shack (tiny waterside mail station on timber pilings)
# ---------------------------------------------------------------------------
def pier_post_shack():
    w, d, h = 6.2, 4.8, 3.05
    deck_z = 0.85
    # Timber pilings & raised wharf deck
    for px in (-3.2, -1.1, 1.1, 3.2):
        for py in (-3.1, -1.0, 1.0, 2.3):
            cyl("Wharf piling", (px, py, deck_z / 2.0), 0.14, deck_z + 0.06, timber, verts=10)
    box("Wharf deck", (0, -0.4, deck_z), (7.1, 6.2, 0.18), wood)
    # Wooden steps up to deck
    for i in range(4):
        box("Wharf step", (-1.8, -3.62 - i * 0.28, deck_z - 0.18 - i * 0.19), (1.8, 0.30, 0.12), wood)

    # Shack body (weathered harbor blue siding)
    box("Shack walls", (0, 0.25, deck_z + 0.09 + h / 2.0), (w, d, h), harbor_teal)
    for sx in (-1, 1):
        for sy in (-1, 1):
            box("Shack corner", (sx * (w / 2 + 0.02), 0.25 + sy * (d / 2 + 0.02), deck_z + 0.09 + h / 2.0), (0.16, 0.16, h), cream)

    # Asymmetric pitched galvanized standing-seam roof (ridge along Y)
    gable_prism("Shack front gable", (0, 0.25, deck_z + 0.09 + h), w, d, 1.55, harbor_teal)
    gable_roof("Shack", 0, 0.25, deck_z + 0.09 + h, w, d, 1.55, zinc, trim_mat=white, overhang_x=0.38, overhang_y=0.45)

    # Walk-up service window on right, red door on left
    door_unit(-1.65, -2.17, deck_z + 0.09, w=1.08, h=2.15, door_mat=red, frame_mat=cream)
    window_unit(1.25, -2.17, deck_z + 1.58, 1.85, 1.15, cream)
    # Walk-up counter shelf
    box("Service counter", (1.25, -2.42, deck_z + 0.96), (2.05, 0.44, 0.10), wood)
    # Propped-open wooden shutter awning over service window
    box("Window awning", (1.25, -2.58, deck_z + 2.38), (2.15, 0.95, 0.10), red, rot=(0.42, 0.0, 0.0))

    # Signboard on front gable
    box("Shack signboard", (0, -2.24, deck_z + 3.45), (3.6, 0.14, 0.64), cream)
    sign("ISLAND POST", 0, -2.33, deck_z + 3.45, 0.42, deep_blue)

    # Life-ring buoy on right wall
    bpy.ops.mesh.primitive_torus_add(
        major_radius=0.36, minor_radius=0.10, major_segments=16, minor_segments=8,
        location=(w / 2 + 0.09, -0.4, deck_z + 1.65), rotation=(0.0, pi / 2, 0.0)
    )
    bpy.context.object.name = "Life ring"
    bpy.context.object.data.materials.append(red)

    # Mailbox & parcel stack on deck
    mailbox(2.85, -2.85, deck_z + 0.09)
    parcel_stack(-2.75, -2.65, deck_z + 0.09)


# ---------------------------------------------------------------------------
# Variant 3: Beacon Post Hall (brick & limestone coastal civic post office)
# ---------------------------------------------------------------------------
def beacon_post_hall():
    w, d, h = 12.6, 8.6, 4.4
    base_h = 0.56
    # Limestone plinth & grand front steps
    box("Hall plinth", (0, 0, base_h / 2), (w + 0.4, d + 0.4, base_h), sand)
    for i in range(3):
        box("Civic step", (0, -d / 2 - 1.35 - i * 0.34, base_h - 0.10 - i * 0.18), (4.6 + i * 0.3, 0.36, 0.18), sand)
    box("Portico landing", (0, -d / 2 - 0.68, base_h / 2), (4.8, 1.36, base_h), sand)

    # Brick main hall + limestone cornice & quoins
    box("Hall brick body", (0, 0, base_h + h / 2), (w, d, h), brick)
    box("Hall cornice", (0, 0, base_h + h + 0.14), (w + 0.45, d + 0.45, 0.28), sand)
    for sx in (-1, 1):
        for sy in (-1, 1):
            for k in range(5):
                box("Limestone quoin", (sx * (w / 2 + 0.03), sy * (d / 2 + 0.03), base_h + 0.42 + k * 0.88), (0.34, 0.34, 0.44), sand)

    # Hipped slate roof (4-sided frustum, apply rotation before non-uniform scale)
    roof_obj = cone("Hall hip roof", (0, 0, base_h + h + 1.18), 8.2, 4.4, 1.85, slate, verts=4, rot=(0.0, 0.0, pi / 4))
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=False)
    roof_obj.scale = (1.15, 0.80, 1.0)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)

    # Central clock cupola / lantern
    cz = base_h + h + 2.05
    box("Clock tower base", (0, 0, cz + 0.45), (2.2, 2.2, 0.90), sand)
    box("Clock tower drum", (0, 0, cz + 1.45), (1.85, 1.85, 1.15), white)
    # Round clock face on front
    cyl("Clock bezel", (0, -0.95, cz + 1.48), 0.46, 0.08, brass, verts=18, rot=(pi / 2, 0.0, 0.0))
    cyl("Clock face", (0, -0.98, cz + 1.48), 0.39, 0.04, cream, verts=18, rot=(pi / 2, 0.0, 0.0))
    box("Clock hand H", (0.08, -1.01, cz + 1.50), (0.20, 0.02, 0.04), dark, rot=(0.0, 0.35, 0.0))
    box("Clock hand M", (-0.02, -1.01, cz + 1.60), (0.04, 0.02, 0.26), dark)
    cone("Clock roof", (0, 0, cz + 2.55), 1.48, 0.05, 1.10, deep_blue, verts=4, rot=(0.0, 0.0, pi / 4))
    cyl("Clock finial", (0, 0, cz + 3.22), 0.05, 0.35, brass, verts=8)

    # Front portico with columns & pediment
    for px in (-2.0, -0.95, 0.95, 2.0):
        cyl("Portico column", (px, -d / 2 - 1.12, base_h + 1.75), 0.16, 3.50, sand, verts=12)
    box("Portico entablature", (0, -d / 2 - 0.68, base_h + 3.68), (4.9, 1.55, 0.54), sand)
    gable_prism("Portico pediment", (0, -d / 2 - 0.68, base_h + 3.95), 5.0, 1.55, 0.95, sand)
    gable_roof("Portico", 0, -d / 2 - 0.68, base_h + 3.95, 5.0, 1.55, 0.95, slate, trim_mat=sand, overhang_x=0.22, overhang_y=0.22)

    # Double doors + tall civic windows
    door_unit(0, -d / 2 - 0.02, base_h, w=1.65, h=2.55, door_mat=deep_blue, frame_mat=sand, double=True)
    lantern(-1.2, -d / 2 - 0.02, base_h + 2.1)
    lantern(1.2, -d / 2 - 0.02, base_h + 2.1)
    for wx in (-4.4, 4.4):
        window_unit(wx, -d / 2 - 0.02, base_h + 2.15, 1.85, 2.15, white)

    # Frieze sign
    box("Civic sign plate", (0, -d / 2 - 1.48, base_h + 3.68), (4.4, 0.08, 0.44), deep_blue)
    sign("COASTAL POST", 0, -d / 2 - 1.54, base_h + 3.68, 0.36, cream)

    # Twin blue mailboxes + tall civic flagpole
    mailbox(-3.4, -d / 2 - 1.65, 0.0)
    mailbox(-4.1, -d / 2 - 1.65, 0.0)
    flagpole(4.6, -d / 2 - 1.65, 0.0, height=7.2)


# ---------------------------------------------------------------------------
# Variant 4: Cove Post & Parcel (seafoam false-front post & parcel station)
# ---------------------------------------------------------------------------
def cove_post_general():
    w, d, h = 10.6, 7.6, 3.85
    base_h = 0.36
    # Base walk & main clapboard body
    box("Cove plinth", (0, -0.4, base_h / 2), (w + 1.2, d + 2.2, base_h), sand)
    box("Cove walls", (0, 0, base_h + h / 2), (w, d, h), mint)
    # Coastal false-front stepped parapet on -Y
    box("False front main", (0, -d / 2 + 0.14, base_h + h + 0.55), (w + 0.14, 0.28, 1.10), mint)
    box("False front crest", (0, -d / 2 + 0.14, base_h + h + 1.30), (6.4, 0.30, 0.52), mint)
    box("Parapet cap main", (0, -d / 2 + 0.14, base_h + h + 1.12), (w + 0.32, 0.40, 0.14), white)
    box("Parapet cap crest", (0, -d / 2 + 0.14, base_h + h + 1.58), (6.6, 0.42, 0.14), white)

    # Low-pitched roof behind parapet
    gable_roof("Cove", 0, 0.15, base_h + h - 0.05, w, d - 0.1, 1.35, zinc, trim_mat=white, overhang_x=0.30, overhang_y=0.25)

    # Front signboard on false front
    box("Cove sign panel", (0, -d / 2 - 0.04, base_h + h + 0.72), (6.0, 0.12, 0.92), red)
    sign("COVE POST & PARCEL", 0, -d / 2 - 0.12, base_h + h + 0.72, 0.46, cream)

    # Striped red & cream awning across front
    num_stripes = 13
    stripe_w = (w - 0.8) / num_stripes
    for i in range(num_stripes):
        sx = -((num_stripes - 1) / 2.0) * stripe_w + i * stripe_w
        mat = cream if i % 2 else red
        box("Awning stripe", (sx, -d / 2 - 0.72, base_h + 2.95), (stripe_w, 1.55, 0.10), mat, rot=(0.24, 0.0, 0.0))
        box("Awning valance", (sx, -d / 2 - 1.46, base_h + 2.66), (stripe_w, 0.08, 0.26), mat)

    # Center entry door, left display window, right exterior P.O. Box alcove
    door_unit(-0.4, -d / 2 - 0.02, base_h, w=1.24, h=2.30, door_mat=red, frame_mat=white)
    window_unit(-3.3, -d / 2 - 0.02, base_h + 1.45, 2.35, 1.55, white)

    # Exterior P.O. Box bank on right side of front facade
    box("PO box frame", (3.05, -d / 2 - 0.04, base_h + 1.45), (2.45, 0.18, 1.75), deep_blue)
    for r in range(4):
        for c in range(5):
            bx = 3.05 - 0.92 + c * 0.46
            bz = base_h + 0.85 + r * 0.40
            box("PO box door", (bx, -d / 2 - 0.13, bz), (0.38, 0.04, 0.32), brass)

    # Side parcel-loading porch on +X with parcels
    box("Parcel dock", (w / 2 + 0.85, 0.6, base_h + 0.14), (1.7, 3.6, 0.28), wood)
    box("Parcel canopy", (w / 2 + 0.85, 0.6, base_h + 2.75), (1.9, 3.8, 0.12), red, rot=(0.0, 0.18, 0.0))
    for py in (-0.95, 2.15):
        box("Dock post", (w / 2 + 1.58, py, base_h + 1.45), (0.14, 0.14, 2.45), white)
    parcel_stack(w / 2 + 0.85, 0.8, base_h + 0.28)

    # Blue mailbox out front
    mailbox(-4.6, -d / 2 - 1.15, 0.0)


def export_model(name, build, offset):
    before = set(scene.objects)
    build()
    parts = sorted(set(scene.objects) - before, key=lambda obj: obj.name)
    collection = bpy.data.collections.new(name)
    scene.collection.children.link(collection)
    bpy.ops.object.select_all(action="DESELECT")
    for obj in parts:
        for col in list(obj.users_collection):
            col.objects.unlink(obj)
        collection.objects.link(obj)
        obj.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    bpy.ops.object.duplicate()
    bpy.ops.object.join()
    baked = bpy.context.object
    baked.name = name
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    bpy.ops.export_scene.gltf(filepath=str(OUT / f"{name}.glb"), use_selection=True)
    bpy.data.objects.remove(baked, do_unlink=True)
    collection.instance_offset = (*offset, 0.0)
    for obj in parts:
        obj.location += Vector((*offset, 0.0))


def preview(kit, target, direction, scale, height):
    rotation = (-direction).to_track_quat("-Z", "Y")
    for area in bpy.context.screen.areas:
        if area.type == "VIEW_3D":
            view = area.spaces.active
            view.region_3d.view_location = target
            view.region_3d.view_rotation = rotation
            view.region_3d.view_distance = scale
            view.shading.color_type = "MATERIAL"
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(ROOT / "art" / f"{kit}.blend"), compress=True)
    box("Preview ground", (0, 0, -0.17), (500, 500, 0.34), paint("Coastal turf", "98a18c", 0.90))
    bpy.ops.object.camera_add(location=target + direction)
    scene.camera = bpy.context.object
    scene.camera.rotation_euler = rotation.to_euler()
    scene.camera.data.type = "ORTHO"
    scene.camera.data.ortho_scale = scale
    scene.camera.data.clip_end = 400
    scene.world = bpy.data.worlds.new("Coastal daylight")
    scene.world.color = (0.55, 0.61, 0.68)
    bpy.ops.object.light_add(type="SUN")
    bpy.context.object.rotation_euler = (0.52, -0.55, -0.3)
    bpy.context.object.data.energy = 3.2
    bpy.context.object.data.angle = 0.14
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 16
    scene.cycles.use_denoising = True
    scene.render.resolution_x = 1800
    scene.render.resolution_y = height
    scene.render.resolution_percentage = 100
    scene.render.filepath = str(ROOT / "art" / f"{kit}_preview.png")
    bpy.ops.render.render(write_still=True)


if __name__ == "__main__":
    variants = [
        ("harbor_post_cottage", harbor_post_cottage, (-22.0, -4.0)),
        ("pier_post_shack", pier_post_shack, (-9.0, -1.5)),
        ("beacon_post_hall", beacon_post_hall, (5.5, 1.0)),
        ("cove_post_general", cove_post_general, (21.5, 3.5)),
    ]
    for item in variants:
        export_model(*item)
    preview("post_offices", Vector((0.5, 0.0, 2.2)), Vector((24.0, -70.0, 34.0)), 62.0, 720)
