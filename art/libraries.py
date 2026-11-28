"""Run with Blender in background mode to rebuild the coastal library kit and preview.

Usage:
    /Applications/Blender.app/Contents/MacOS/Blender -b -P art/libraries.py
"""
from math import atan2, cos, pi
from pathlib import Path

import bpy
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets/models/libraries"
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
sage = paint("Coastal sage", "8fa98f", 0.66)
forest = paint("Pine green", "2e5745", 0.56)
harbor_teal = paint("Faded harbor blue", "3d6d78", 0.66)
deep_blue = paint("Harbor navy", "1d3a57", 0.54)
slate = paint("Weathered slate", "46555e", 0.72)
zinc = paint("Galvanized roof", "8f9ea0", 0.45, 0.35)
terracotta = paint("Warm terracotta", "c45b42", 0.60)
brick = paint("Coastal brick", "a65341", 0.78)
sand = paint("Limestone", "d8c7a8", 0.74)
wood = paint("Oiled cedar", "a66e44", 0.72)
oak = paint("Warm oak", "7a4d2e", 0.64)
timber = paint("Weathered piling", "6e5744", 0.82)
brass = paint("Marine brass", "d9a845", 0.32, 0.75)
copper = paint("Patina copper", "5d9387", 0.42, 0.45)
dark = paint("Charcoal iron", "2f3d44", 0.48, 0.35)
glass = paint("Coastal glazing", "6ea5ad", 0.18, 0.15)
warm_interior = paint("Reading lamp glow", "f2d79c", 0.75)
foliage = paint("Coastal shrub", "4b7a52", 0.78)
flower = paint("Geranium red", "df5648", 0.65)
book_mats = [
    paint("Book crimson", "b53f3a", 0.70),
    paint("Book ochre", "d49b38", 0.70),
    paint("Book navy", "2c4d70", 0.70),
    paint("Book forest", "3c6e4e", 0.70),
    paint("Book plum", "784863", 0.70),
]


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


def window_unit(x, y, z, w, h, frame_mat=white, shutter_mat=None, flowerbox=False, books=False):
    """Multi-pane coastal window facing -Y, optionally showing cozy bookshelves inside."""
    box("Window frame", (x, y, z), (w, 0.14, h), frame_mat)
    if books:
        box("Window warm backing", (x, y - 0.03, z), (w - 0.16, 0.04, h - 0.16), warm_interior)
        # 2 little shelves of colorful books visible inside
        for row in range(2):
            sz = z - h * 0.22 + row * (h * 0.38)
            box("Shelf plank", (x, y - 0.055, sz - 0.10), (w - 0.20, 0.06, 0.04), oak)
            n_books = max(4, int((w - 0.28) / 0.16))
            bw = (w - 0.28) / n_books
            for i in range(n_books):
                bx = x - (w - 0.28) / 2.0 + (i + 0.5) * bw
                bh = 0.18 + ((i * 3 + row) % 3) * 0.04
                box("Book spine", (bx, y - 0.06, sz - 0.08 + bh / 2.0), (bw * 0.82, 0.04, bh), book_mats[(i + row * 2) % len(book_mats)])
    else:
        box("Window glass", (x, y - 0.05, z), (w - 0.16, 0.06, h - 0.16), glass)
    # Mullions
    box("Mullion V", (x, y - 0.085, z), (0.06, 0.04, h - 0.12), frame_mat)
    box("Mullion H", (x, y - 0.085, z), (w - 0.12, 0.04, 0.06), frame_mat)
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


def door_unit(x, y, z_bottom, w=1.18, h=2.25, door_mat=oak, frame_mat=white, double=False):
    box("Door frame", (x, y, z_bottom + h / 2.0), (w + 0.20, 0.16, h + 0.10), frame_mat)
    box("Door panel", (x, y - 0.04, z_bottom + h / 2.0), (w, 0.08, h), door_mat)
    if double:
        box("Door seam", (x, y - 0.085, z_bottom + h / 2.0), (0.04, 0.02, h - 0.04), frame_mat)
        for side in (-1, 1):
            box("Door window", (x + side * w * 0.24, y - 0.075, z_bottom + h * 0.68), (w * 0.34, 0.04, h * 0.36), warm_interior)
            box("Door handle", (x + side * 0.10, y - 0.11, z_bottom + 1.05), (0.04, 0.08, 0.22), brass)
    else:
        box("Door window", (x, y - 0.075, z_bottom + h * 0.68), (w * 0.62, 0.04, h * 0.36), warm_interior)
        box("Door handle", (x + w * 0.36, y - 0.11, z_bottom + 1.02), (0.05, 0.08, 0.16), brass)


def lantern(x, y, z):
    box("Lantern bracket", (x, y - 0.08, z + 0.10), (0.05, 0.16, 0.05), dark)
    box("Lantern body", (x, y - 0.14, z), (0.14, 0.14, 0.24), brass)
    box("Lantern cap", (x, y - 0.14, z + 0.15), (0.18, 0.18, 0.07), dark)


def book_return_box(x, y, z=0.0, mat=forest):
    """Curbside library book-return drop box."""
    box("Return plinth", (x, y, z + 0.06), (0.58, 0.56, 0.12), dark)
    box("Return body", (x, y, z + 0.58), (0.54, 0.50, 0.92), mat)
    box("Return hood", (x, y + 0.02, z + 1.12), (0.58, 0.56, 0.18), mat, rot=(-0.22, 0.0, 0.0))
    box("Return slot", (x, y - 0.26, z + 0.92), (0.38, 0.06, 0.10), brass)
    box("Return label", (x, y - 0.26, z + 0.72), (0.36, 0.02, 0.14), cream)


def reading_bench(x, y, z=0.0):
    """Wooden slatted coastal reading bench facing -Y."""
    for sx in (-0.68, 0.68):
        box("Bench leg F", (x + sx, y - 0.18, z + 0.22), (0.07, 0.07, 0.44), dark)
        box("Bench leg B", (x + sx, y + 0.18, z + 0.44), (0.07, 0.07, 0.88), dark)
        box("Bench arm", (x + sx, y, z + 0.56), (0.08, 0.42, 0.06), dark)
    box("Bench seat", (x, y - 0.02, z + 0.44), (1.52, 0.42, 0.07), wood)
    box("Bench back 1", (x, y + 0.17, z + 0.66), (1.52, 0.06, 0.14), wood)
    box("Bench back 2", (x, y + 0.17, z + 0.84), (1.52, 0.06, 0.14), wood)


def little_free_library(x, y, z=0.0, body_mat=terracotta, roof_mat=slate):
    """Adorable miniature Little Free Library book-exchange box on a timber post."""
    box("LFL post", (x, y, z + 0.55), (0.12, 0.12, 1.10), timber)
    box("LFL shelf", (x, y, z + 1.12), (0.62, 0.46, 0.06), white)
    box("LFL box", (x, y, z + 1.40), (0.56, 0.40, 0.50), body_mat)
    box("LFL door frame", (x, y - 0.21, z + 1.40), (0.44, 0.04, 0.40), white)
    box("LFL interior", (x, y - 0.20, z + 1.40), (0.34, 0.03, 0.30), warm_interior)
    for i in range(4):
        box("LFL book", (x - 0.11 + i * 0.075, y - 0.215, z + 1.36), (0.055, 0.03, 0.18), book_mats[i % len(book_mats)])
    gable_prism("LFL gable", (x, y, z + 1.65), 0.58, 0.42, 0.22, body_mat)
    gable_roof("LFL", x, y, z + 1.65, 0.58, 0.42, 0.22, roof_mat, trim_mat=white, overhang_x=0.10, overhang_y=0.10)


# ---------------------------------------------------------------------------
# Variant 1: Harbor Library Cottage (cozy sage & cream village cottage)
# ---------------------------------------------------------------------------
def harbor_library_cottage():
    w, d, h = 8.8, 6.4, 3.25
    base_h = 0.42
    box("Cottage plinth", (0, 0, base_h / 2), (w + 0.32, d + 0.32, base_h), sand)
    box("Porch deck", (0, -d / 2 - 0.85, base_h / 2), (3.4, 1.7, base_h), wood)
    for i in range(2):
        box("Porch step", (0, -d / 2 - 1.82 - i * 0.30, base_h - 0.14 - i * 0.18), (2.2, 0.32, 0.16), wood)

    # Main cottage walls
    box("Cottage walls", (0, 0, base_h + h / 2), (w, d, h), sage)
    for sx in (-1, 1):
        for sy in (-1, 1):
            box("Corner board", (sx * (w / 2 + 0.02), sy * (d / 2 + 0.02), base_h + h / 2), (0.18, 0.18, h), white)

    # Steep cozy gable roof (ridge along X)
    rise = 2.35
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

    # Side triangular gables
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
        o.data.materials.append(sage)

    # Cozy reading-room brick chimney on left
    box("Chimney shaft", (-3.1, 1.2, base_h + h + 1.65), (0.82, 0.82, 2.4), brick)
    box("Chimney cap", (-3.1, 1.2, base_h + h + 2.88), (0.98, 0.98, 0.14), sand)

    # Front gabled entry porch
    for px in (-1.45, 1.45):
        box("Porch post", (px, -d / 2 - 1.50, base_h + 1.28), (0.16, 0.16, 2.56), white)
    box("Porch beam", (0, -d / 2 - 1.50, base_h + 2.56), (3.25, 0.20, 0.22), white)
    gable_prism("Porch gable", (0, -d / 2 - 0.85, base_h + 2.66), 3.3, 1.75, 1.15, cream)
    gable_roof("Porch", 0, -d / 2 - 0.85, base_h + 2.66, 3.3, 1.75, 1.15, slate, trim_mat=white, overhang_x=0.25, overhang_y=0.25)

    # Signboard on front porch gable
    box("Cottage sign plate", (0, -d / 2 - 1.74, base_h + 2.64), (3.45, 0.12, 0.56), forest)
    sign("HARBOR LIBRARY", 0, -d / 2 - 1.82, base_h + 2.64, 0.34, cream)

    # Front door, lanterns, and bookshelf windows with shutters & flowerboxes
    door_unit(0, -d / 2 - 0.02, base_h, w=1.18, h=2.22, door_mat=oak, frame_mat=white)
    lantern(-0.85, -d / 2 - 0.02, base_h + 1.88)
    lantern(0.85, -d / 2 - 0.02, base_h + 1.88)
    window_unit(-2.75, -d / 2 - 0.02, base_h + 1.60, 1.55, 1.45, white, forest, flowerbox=True, books=True)
    window_unit(2.75, -d / 2 - 0.02, base_h + 1.60, 1.55, 1.45, white, forest, flowerbox=True, books=True)

    # Props: reading bench on right, book return box on left
    reading_bench(2.75, -d / 2 - 0.95, 0.0)
    book_return_box(-2.45, -d / 2 - 1.05, 0.0, mat=forest)


# ---------------------------------------------------------------------------
# Variant 2: Tidewater Pier Library (waterside cedar & teal loft on pilings)
# ---------------------------------------------------------------------------
def tidewater_pier_library():
    w, d, h = 6.8, 5.2, 3.15
    deck_z = 0.85
    for px in (-3.5, -1.2, 1.2, 3.5):
        for py in (-3.3, -1.1, 1.1, 2.5):
            cyl("Wharf piling", (px, py, deck_z / 2.0), 0.14, deck_z + 0.06, timber, verts=10)
    box("Wharf deck", (0, -0.4, deck_z), (7.7, 6.5, 0.18), wood)
    for i in range(4):
        box("Wharf step", (-1.8, -3.78 - i * 0.28, deck_z - 0.18 - i * 0.19), (1.9, 0.30, 0.12), wood)

    # Main timber & harbor-teal body
    box("Pier walls", (0, 0.25, deck_z + 0.09 + h / 2.0), (w, d, h), harbor_teal)
    box("Cedar wainscot", (0, 0.25, deck_z + 0.09 + 0.55), (w + 0.08, d + 0.08, 1.10), wood)
    for sx in (-1, 1):
        for sy in (-1, 1):
            box("Pier corner", (sx * (w / 2 + 0.03), 0.25 + sy * (d / 2 + 0.03), deck_z + 0.09 + h / 2.0), (0.16, 0.16, h), cream)

    # Pitched standing-seam roof (ridge along Y)
    gable_prism("Pier gable", (0, 0.25, deck_z + 0.09 + h), w, d, 1.85, harbor_teal)
    gable_roof("Pier", 0, 0.25, deck_z + 0.09 + h, w, d, 1.85, zinc, trim_mat=white, overhang_x=0.40, overhang_y=0.45)

    # Cute round loft window in the front gable
    cyl("Loft window frame", (0, -d / 2 + 0.20, deck_z + h + 0.95), 0.52, 0.16, cream, verts=16, rot=(pi / 2, 0.0, 0.0))
    cyl("Loft window glass", (0, -d / 2 + 0.17, deck_z + h + 0.95), 0.42, 0.12, warm_interior, verts=16, rot=(pi / 2, 0.0, 0.0))

    # Door on left, wide bay reading window with striped awning on right
    door_unit(-1.85, -2.37, deck_z + 0.09, w=1.12, h=2.18, door_mat=terracotta, frame_mat=cream)
    window_unit(1.15, -2.37, deck_z + 1.55, 2.55, 1.45, cream, books=True)
    # Striped canvas awning over the reading window
    for i in range(7):
        sx = 1.15 - 1.2 + i * 0.40
        mat = cream if i % 2 else terracotta
        box("Awning stripe", (sx, -2.85, deck_z + 2.55), (0.40, 1.05, 0.09), mat, rot=(0.28, 0.0, 0.0))

    # Signboard
    box("Pier sign plate", (0, -2.44, deck_z + 3.25), (4.2, 0.12, 0.56), cream)
    sign("TIDEWATER LIBRARY", 0, -2.52, deck_z + 3.25, 0.34, deep_blue)

    # Reading bench on deck + Little Free Library at the foot of the steps!
    reading_bench(1.35, -3.05, deck_z + 0.09)
    little_free_library(-3.15, -3.55, 0.0, body_mat=terracotta, roof_mat=slate)


# ---------------------------------------------------------------------------
# Variant 3: Cove Carnegie Library (classic brick & limestone civic library)
# ---------------------------------------------------------------------------
def cove_carnegie_library():
    w, d, h = 12.2, 8.4, 4.35
    base_h = 0.56
    box("Hall plinth", (0, 0, base_h / 2), (w + 0.4, d + 0.4, base_h), sand)
    for i in range(3):
        box("Civic step", (0, -d / 2 - 1.35 - i * 0.34, base_h - 0.10 - i * 0.18), (4.6 + i * 0.3, 0.36, 0.18), sand)
    box("Portico landing", (0, -d / 2 - 0.68, base_h / 2), (4.8, 1.36, base_h), sand)

    # Brick body + limestone cornice & quoins
    box("Hall brick body", (0, 0, base_h + h / 2), (w, d, h), brick)
    box("Hall cornice", (0, 0, base_h + h + 0.14), (w + 0.45, d + 0.45, 0.28), sand)
    for sx in (-1, 1):
        for sy in (-1, 1):
            for k in range(5):
                box("Limestone quoin", (sx * (w / 2 + 0.03), sy * (d / 2 + 0.03), base_h + 0.42 + k * 0.86), (0.34, 0.34, 0.44), sand)

    # Hipped slate roof
    roof_obj = cone("Hall hip roof", (0, 0, base_h + h + 1.15), 8.0, 4.2, 1.80, slate, verts=4, rot=(0.0, 0.0, pi / 4))
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=False)
    roof_obj.scale = (1.14, 0.80, 1.0)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)

    # Copper-domed octagonal reading-room skylight lantern on roof
    cz = base_h + h + 2.02
    cyl("Lantern base", (0, 0, cz + 0.35), 1.45, 0.70, sand, verts=8)
    cyl("Lantern glass", (0, 0, cz + 1.05), 1.25, 0.75, warm_interior, verts=8)
    cone("Lantern dome", (0, 0, cz + 1.85), 1.42, 0.18, 0.92, copper, verts=8)
    cyl("Lantern finial", (0, 0, cz + 2.48), 0.06, 0.36, brass, verts=8)

    # Front classical portico with columns & pediment
    for px in (-2.0, -0.95, 0.95, 2.0):
        cyl("Portico column", (px, -d / 2 - 1.12, base_h + 1.72), 0.16, 3.44, sand, verts=12)
    box("Portico entablature", (0, -d / 2 - 0.68, base_h + 3.64), (4.9, 1.55, 0.54), sand)
    gable_prism("Portico pediment", (0, -d / 2 - 0.68, base_h + 3.91), 5.0, 1.55, 0.92, sand)
    gable_roof("Portico", 0, -d / 2 - 0.68, base_h + 3.91, 5.0, 1.55, 0.92, slate, trim_mat=sand, overhang_x=0.22, overhang_y=0.22)

    # Double oak doors + tall bookshelf windows
    door_unit(0, -d / 2 - 0.02, base_h, w=1.65, h=2.55, door_mat=oak, frame_mat=sand, double=True)
    lantern(-1.2, -d / 2 - 0.02, base_h + 2.1)
    lantern(1.2, -d / 2 - 0.02, base_h + 2.1)
    for wx in (-4.25, 4.25):
        window_unit(wx, -d / 2 - 0.02, base_h + 2.15, 2.05, 2.25, white, books=True)

    # Frieze sign
    box("Civic sign plate", (0, -d / 2 - 1.48, base_h + 3.64), (4.3, 0.08, 0.44), deep_blue)
    sign("COVE LIBRARY", 0, -d / 2 - 1.54, base_h + 3.64, 0.38, cream)

    # Book return bin & reading bench out front
    book_return_box(-3.55, -d / 2 - 1.55, 0.0, mat=deep_blue)
    reading_bench(3.85, -d / 2 - 1.55, 0.0)


# ---------------------------------------------------------------------------
# Variant 4: Island Cedar Pavilion Library (PNW clerestory timber pavilion)
# ---------------------------------------------------------------------------
def island_cedar_library():
    w, d, h = 10.2, 7.0, 3.45
    base_h = 0.38
    # Stone plinth & wide timber veranda
    box("Pavilion plinth", (0, -0.45, base_h / 2), (w + 1.0, d + 2.1, base_h), sand)
    box("Veranda deck", (0, -d / 2 - 0.65, base_h + 0.05), (w + 0.6, 1.6, 0.12), wood)

    # Warm cedar lower walls + buttercream upper clerestory band
    box("Pavilion main walls", (0, 0, base_h + h / 2), (w, d, h), wood)
    box("Clerestory band", (0, 0.35, base_h + h + 0.55), (w - 0.6, d - 0.9, 1.10), cream)
    # Clerestory windows across front of raised roof
    for wx in (-3.3, -1.1, 1.1, 3.3):
        box("Clerestory frame", (wx, -d / 2 + 0.80, base_h + h + 0.58), (1.85, 0.14, 0.72), white)
        box("Clerestory glass", (wx, -d / 2 + 0.74, base_h + h + 0.58), (1.68, 0.06, 0.56), warm_interior)

    # Sweeping PNW shed roofs (high front clerestory roof + lower veranda canopy)
    box("Upper shed roof", (0, 0.30, base_h + h + 1.25), (w + 1.1, d + 0.9, 0.18), slate, rot=(0.16, 0.0, 0.0))
    box("Veranda canopy", (0, -d / 2 - 0.75, base_h + 2.95), (w + 1.0, 2.1, 0.14), copper, rot=(0.12, 0.0, 0.0))
    for px in (-4.6, -1.6, 1.6, 4.6):
        box("Timber post", (px, -d / 2 - 1.32, base_h + 1.48), (0.18, 0.18, 2.84), oak)

    # Signboard mounted on veranda fascia
    box("Pavilion sign plate", (0, -d / 2 - 1.76, base_h + 3.05), (4.4, 0.14, 0.62), forest)
    sign("ISLAND LIBRARY", 0, -d / 2 - 1.85, base_h + 3.05, 0.40, cream)

    # Center double doors + wide bookshelf picture windows
    door_unit(0, -d / 2 - 0.02, base_h + 0.10, w=1.45, h=2.30, door_mat=forest, frame_mat=white, double=True)
    window_unit(-3.15, -d / 2 - 0.02, base_h + 1.55, 2.45, 1.70, white, books=True)
    window_unit(3.15, -d / 2 - 0.02, base_h + 1.55, 2.45, 1.70, white, books=True)

    # Props: Little Free Library + reading bench + book return
    little_free_library(-4.85, -d / 2 - 1.55, 0.0, body_mat=harbor_teal, roof_mat=copper)
    reading_bench(3.15, -d / 2 - 0.85, base_h + 0.11)
    book_return_box(4.85, -d / 2 - 1.45, 0.0, mat=terracotta)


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
        ("harbor_library_cottage", harbor_library_cottage, (-22.0, -4.0)),
        ("tidewater_pier_library", tidewater_pier_library, (-9.0, -1.5)),
        ("cove_carnegie_library", cove_carnegie_library, (5.5, 1.0)),
        ("island_cedar_library", island_cedar_library, (21.5, 3.5)),
    ]
    for item in variants:
        export_model(*item)
    preview("libraries", Vector((0.5, 0.0, 2.2)), Vector((24.0, -70.0, 34.0)), 62.0, 720)
