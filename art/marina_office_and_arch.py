"""Build marina_office, dock_ramp_archway, and finger_ramp_archway.

Run with:
  /Applications/Blender.app/Contents/MacOS/Blender -b -P art/marina_office_and_arch.py
"""
from pathlib import Path
import math
import random
import sys
import bpy
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
from pier_wood import BOARD_COLORS, TIMBER_COLOR, grain

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets/models/dock_kit"
OUT.mkdir(parents=True, exist_ok=True)

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
wood_rng = random.Random(719)


def material(name, color, metal=0.0, rough=0.72, emission=None, emission_strength=0.0):
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = (*color, 1.0)
    mat.use_nodes = True
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (*color, 1.0)
    bsdf.inputs["Metallic"].default_value = metal
    bsdf.inputs["Roughness"].default_value = rough
    if emission is not None and "Emission Color" in bsdf.inputs:
        bsdf.inputs["Emission Color"].default_value = (*emission, 1.0)
        bsdf.inputs["Emission Strength"].default_value = emission_strength
    return mat


# Palette matched to dock_kit.py, boathouses.py, and pier_restaurants
fir = material("Salt-worn fir", TIMBER_COLOR, rough=0.82)
boards = [material(f"Weathered fir {i}", rgb, rough=0.82) for i, rgb in enumerate(BOARD_COLORS)]
cedar_blue = material("Faded harbour blue", (0.15, 0.28, 0.31), rough=0.72)
navy = material("Marine blue", (0.045, 0.125, 0.20), rough=0.62)
cream = material("Linen paint", (0.80, 0.77, 0.66), rough=0.68)
zinc = material("Galvanized sheet", (0.48, 0.56, 0.59), metal=0.35, rough=0.52)
flashing = material("Folded zinc trim", (0.72, 0.75, 0.72), metal=0.40, rough=0.48)
iron = material("Dark iron", (0.08, 0.10, 0.11), metal=0.50, rough=0.55)
brass = material("Weathered brass", (0.72, 0.54, 0.20), metal=0.65, rough=0.38)
glass = material("Office glass", (0.07, 0.15, 0.19), metal=0.25, rough=0.18)
warm_bulb = material(
    "Warm lamp glass",
    (1.0, 0.85, 0.52),
    rough=0.25,
    emission=(1.0, 0.78, 0.38),
    emission_strength=3.2,
)
red_ring = material("Life ring red", (0.68, 0.12, 0.10), rough=0.58)
ochre = material("Ochre accent", (0.80, 0.46, 0.10), rough=0.65)
chalk = material("Notice board slate", (0.07, 0.09, 0.10), rough=0.85)
paper = material("Pinned chart", (0.88, 0.85, 0.75), rough=0.85)
rope = material("Manila line", (0.54, 0.38, 0.18), rough=0.90)


def box(name, center, size, mat, rot=(0.0, 0.0, 0.0), bevel=0.0):
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=center)
    obj = bpy.context.object
    obj.name = name
    obj.dimensions = size
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    if bevel > 0.0:
        mod = obj.modifiers.new("Bevel", "BEVEL")
        mod.width = bevel
        mod.segments = 1
        bpy.ops.object.modifier_apply(modifier=mod.name)
    obj.rotation_euler = rot
    obj.data.materials.append(mat)
    if mat == fir or mat in boards:
        grain(obj, wood_rng)
    return obj


def beam(name, a, b, width, depth, mat):
    va, vb = Vector(a), Vector(b)
    span = vb - va
    obj = box(name, (va + vb) / 2, (width, depth, span.length), mat)
    obj.rotation_euler = span.to_track_quat("Z", "Y").to_euler()
    return obj


def cyl(name, center, radius, depth, mat, sides=12, rot=(0.0, 0.0, 0.0)):
    bpy.ops.mesh.primitive_cylinder_add(
        vertices=sides, radius=radius, depth=depth, location=center
    )
    obj = bpy.context.object
    obj.name = name
    obj.rotation_euler = rot
    obj.data.materials.append(mat)
    return obj


def add_lantern(prefix, pos, wall_dir=(0, -1, 0), hanging=False):
    """Add a maritime caged lantern / bulkhead lamp."""
    x, y, z = pos
    wx, wy, wz = wall_dir
    if hanging:
        # Hanging chain/rod from above
        cyl(f"{prefix}_stem", (x, y, z + 0.16), 0.018, 0.24, iron, 8)
    else:
        # Wall bracket arm
        box(f"{prefix}_plate", (x - wx * 0.08, y - wy * 0.08, z + 0.06), (0.09, 0.04, 0.14), iron)
        beam(f"{prefix}_arm", (x - wx * 0.08, y - wy * 0.08, z + 0.08), (x, y, z + 0.08), 0.03, 0.03, iron)
    # Lantern cap, warm glass globe, and bottom base
    cyl(f"{prefix}_cap", (x, y, z + 0.055), 0.095, 0.04, iron, 8)
    cyl(f"{prefix}_globe", (x, y, z - 0.04), 0.062, 0.15, warm_bulb, 8)
    cyl(f"{prefix}_base", (x, y, z - 0.125), 0.072, 0.03, iron, 8)


def add_life_ring(prefix, center, rot=(math.pi / 2, 0.0, 0.0), radius=0.30, tube=0.068):
    """Low-poly red-and-white maritime life ring with 4 white bands."""
    bpy.ops.mesh.primitive_torus_add(
        major_segments=16,
        minor_segments=8,
        major_radius=radius,
        minor_radius=tube,
        location=center,
        rotation=rot,
    )
    ring = bpy.context.object
    ring.name = f"{prefix}_ring"
    ring.data.materials.append(red_ring)
    ring.data.materials.append(cream)
    # Color 4 cardinal bands white
    for poly in ring.data.polygons:
        c = poly.center
        ang = math.atan2(c.y, c.x)
        # 4 bands at 0, 90, 180, 270 degrees
        if any(abs(math.atan2(math.sin(ang - a), math.cos(ang - a))) < 0.22 for a in (0, math.pi/2, math.pi, -math.pi/2)):
            poly.material_index = 1
    return ring


def add_window(prefix, center, width, height, normal="Y", panes_x=2, panes_z=2):
    """Framed multi-pane coastal window with cream trim and dark glass."""
    cx, cy, cz = center
    depth = 0.10
    frame_t = 0.075
    mull_t = 0.042
    if normal == "Y":
        box(f"{prefix}_glass", (cx, cy, cz), (width - 0.06, 0.03, height - 0.06), glass)
        box(f"{prefix}_top", (cx, cy, cz + height / 2), (width + 0.08, depth, frame_t), cream)
        box(f"{prefix}_bot", (cx, cy, cz - height / 2), (width + 0.12, depth + 0.05, frame_t + 0.015), cream)
        for s in (-1, 1):
            box(f"{prefix}_side_{s}", (cx + s * width / 2, cy, cz), (frame_t, depth, height), cream)
        for i in range(1, panes_x):
            mx = cx - width / 2 + i * (width / panes_x)
            box(f"{prefix}_mx_{i}", (mx, cy, cz), (mull_t, 0.06, height - 0.06), cream)
        for j in range(1, panes_z):
            mz = cz - height / 2 + j * (height / panes_z)
            box(f"{prefix}_mz_{j}", (cx, cy, mz), (width - 0.06, 0.06, mull_t), cream)
    else:
        box(f"{prefix}_glass", (cx, cy, cz), (0.03, width - 0.06, height - 0.06), glass)
        box(f"{prefix}_top", (cx, cy, cz + height / 2), (depth, width + 0.08, frame_t), cream)
        box(f"{prefix}_bot", (cx, cy, cz - height / 2), (depth + 0.05, width + 0.12, frame_t + 0.015), cream)
        for s in (-1, 1):
            box(f"{prefix}_side_{s}", (cx, cy + s * width / 2, cz), (depth, frame_t, height), cream)
        for i in range(1, panes_x):
            my = cy - width / 2 + i * (width / panes_x)
            box(f"{prefix}_my_{i}", (cx, my, cz), (0.06, mull_t, height - 0.06), cream)
        for j in range(1, panes_z):
            mz = cz - height / 2 + j * (height / panes_z)
            box(f"{prefix}_mz_{j}", (cx, cy, mz), (0.06, width - 0.06, mull_t), cream)


finished = set()


def finish_asset(name, preview_offset):
    bpy.ops.object.select_all(action="DESELECT")
    parts = [o for o in scene.objects if o.name not in finished]
    for o in parts:
        o.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    bpy.ops.object.join()
    obj = bpy.context.object
    scene.cursor.location = (0.0, 0.0, 0.0)
    bpy.ops.object.origin_set(type="ORIGIN_CURSOR")
    obj.name = name
    out_path = OUT / f"{name}.glb"
    bpy.ops.export_scene.gltf(filepath=str(out_path), use_selection=True)
    finished.add(name)
    obj.location = preview_offset
    print(f"Exported {out_path} ({len(obj.data.polygons)} polys)")
    return obj


# =============================================================================
# 1. MARINA OFFICE (Harbormaster Building)
# =============================================================================
def build_marina_office():
    """Coastal marina office with covered front porch, cupola, check-in window, and notice board.

    Origin at center of footprint on ground/deck level (Z = 0).
    Front porch faces -Y.
    """
    deck_z = 0.18
    # --- Timber Foundation & Porch Deck ---
    # Perimeter skirt/foundation beams
    box("Foundation", (0.0, -0.1, deck_z / 2), (7.50, 6.30, deck_z), fir)
    # Planks across the front porch (-3.25 to -1.25) and cabin floor
    num_planks = 28
    for i in range(num_planks):
        py = -3.15 + (i + 0.5) * (6.25 / num_planks)
        box(
            f"Deck_plank_{i}",
            (0.0, py, deck_z + 0.03),
            (7.60, 0.21, 0.06),
            boards[(i * 5 + i // 3) % len(boards)],
        )
    # Front entry step centered on the door/opening
    box("Entry_step", (-0.85, -3.45, 0.075), (1.70, 0.42, 0.15), boards[1])

    floor_z = deck_z + 0.06  # 0.24 m

    # --- Main Cabin Walls (X: -3.4..3.4, Y: -1.35..2.95) ---
    cw, cd = 6.80, 4.30
    cy = 0.80  # center Y of cabin
    wall_h = 3.05
    eave_z = floor_z + wall_h  # 3.29 m
    ridge_z = eave_z + 1.65    # 4.94 m

    # Solid core wall behind lap siding
    box("Cabin_core", (0.0, cy, floor_z + wall_h / 2), (cw - 0.08, cd - 0.08, wall_h), cedar_blue)

    # Horizontal lap siding courses around all 4 sides
    courses = 15
    course_h = wall_h / courses
    for r in range(courses):
        cz = floor_z + (r + 0.5) * course_h
        bump = 0.012 * (r % 2)
        box(f"Siding_front_{r}", (0.0, cy - cd / 2 - bump, cz), (cw + 0.02, 0.05, course_h * 0.94), cedar_blue)
        box(f"Siding_back_{r}", (0.0, cy + cd / 2 + bump, cz), (cw + 0.02, 0.05, course_h * 0.94), cedar_blue)
        box(f"Siding_left_{r}", (-cw / 2 - bump, cy, cz), (0.05, cd + 0.02, course_h * 0.94), cedar_blue)
        box(f"Siding_right_{r}", (cw / 2 + bump, cy, cz), (0.05, cd + 0.02, course_h * 0.94), cedar_blue)

    # Cream corner trim boards & water table
    for sx in (-1, 1):
        for sy in (-1, 1):
            box(
                f"Corner_trim_{sx}_{sy}",
                (sx * (cw / 2 + 0.02), cy + sy * (cd / 2 + 0.02), floor_z + wall_h / 2),
                (0.16, 0.16, wall_h + 0.06),
                cream,
            )
    # Eave fascia band around cabin
    box("Eave_band_front", (0.0, cy - cd / 2 - 0.04, eave_z - 0.06), (cw + 0.16, 0.08, 0.14), cream)
    box("Eave_band_back", (0.0, cy + cd / 2 + 0.04, eave_z - 0.06), (cw + 0.16, 0.08, 0.14), cream)

    # --- Gable End Triangles (Left & Right at X = ±cw/2) ---
    # Build gable infill as stepped horizontal boards tucked cleanly under the roof pan
    gable_steps = 8
    for s in range(gable_steps):
        frac = (s + 0.5) / gable_steps
        gz = eave_z + frac * (ridge_z - eave_z - 0.08)
        span_y = max(0.20, (cd - 0.18) * (1.0 - frac))
        for sx in (-1, 1):
            box(
                f"Gable_fill_{sx}_{s}",
                (sx * (cw / 2 - 0.04), cy, gz),
                (0.08, span_y, (ridge_z - eave_z) / gable_steps),
                cedar_blue,
            )
    # Gable attic vents (decorative louvered squares)
    for sx in (-1, 1):
        box(f"Gable_vent_frame_{sx}", (sx * (cw / 2 + 0.03), cy, eave_z + 0.72), (0.08, 0.62, 0.52), cream)
        box(f"Gable_vent_inner_{sx}", (sx * (cw / 2 + 0.05), cy, eave_z + 0.72), (0.06, 0.48, 0.38), navy)

    # --- Main Standing-Seam Gable Roof (covers cabin + extends over front porch!) ---
    # Ridge runs along X, slopes toward -Y (front porch) and +Y (back)
    roof_len_x = 7.75
    front_eave_y = -3.35
    back_eave_y = 3.25
    ridge_y = cy  # 0.80
    # Back slope: from ridge_y (0.80) to back_eave_y (3.25) -> run = 2.45
    # Front slope: from ridge_y (0.80) to front_eave_y (-3.35) -> run = 4.15 (gentle porch sweep!)
    # Actually a clean symmetric main gable + lower-pitched porch shed roof looks super authentic!
    main_run = 2.55
    pitch = math.atan2(ridge_z - eave_z, main_run)
    slope_len = math.hypot(main_run, ridge_z - eave_z)

    for sy in (-1, 1):
        # Main roof pan
        mid_y = ridge_y + sy * (main_run / 2)
        mid_z = (ridge_z + eave_z) / 2
        pan = box(
            f"Roof_pan_{sy}",
            (0.0, mid_y, mid_z),
            (roof_len_x, slope_len, 0.08),
            zinc,
            rot=(-sy * pitch, 0.0, 0.0),
        )
        # Raised standing seams along X
        seam_count = 17
        for i in range(seam_count):
            sx = -roof_len_x / 2 + 0.12 + i * ((roof_len_x - 0.24) / (seam_count - 1))
            beam(
                f"Roof_seam_{sy}_{i}",
                (sx, ridge_y, ridge_z + 0.05),
                (sx, ridge_y + sy * main_run, eave_z + 0.05),
                0.035,
                0.045,
                flashing,
            )
        # Drip flashing at eave
        box(
            f"Drip_flashing_{sy}",
            (0.0, ridge_y + sy * (main_run + 0.02), eave_z - 0.03),
            (roof_len_x + 0.04, 0.07, 0.11),
            flashing,
        )
        # Cream bargeboards at gable ends
        for ex in (-1, 1):
            beam(
                f"Bargeboard_{sy}_{ex}",
                (ex * (roof_len_x / 2), ridge_y, ridge_z + 0.02),
                (ex * (roof_len_x / 2), ridge_y + sy * main_run, eave_z + 0.02),
                0.07,
                0.18,
                cream,
            )

    # Ridge cap flashing
    box("Ridge_cap", (0.0, ridge_y, ridge_z + 0.06), (roof_len_x + 0.06, 0.20, 0.08), flashing)

    # --- Covered Front Porch Shed Roof (extends from front cabin wall to porch posts) ---
    porch_top_y = cy - cd / 2 + 0.05  # -1.30
    porch_bot_y = -3.38
    porch_top_z = eave_z - 0.05       # 3.24
    porch_bot_z = 2.66
    porch_run = porch_top_y - porch_bot_y
    porch_drop = porch_top_z - porch_bot_z
    porch_pitch = math.atan2(porch_drop, porch_run)
    porch_slope = math.hypot(porch_run, porch_drop)

    box(
        "Porch_roof_pan",
        (0.0, (porch_top_y + porch_bot_y) / 2, (porch_top_z + porch_bot_z) / 2),
        (roof_len_x, porch_slope, 0.07),
        zinc,
        rot=(porch_pitch, 0.0, 0.0),
    )
    for i in range(17):
        sx = -roof_len_x / 2 + 0.12 + i * ((roof_len_x - 0.24) / 16)
        beam(
            f"Porch_seam_{i}",
            (sx, porch_top_y, porch_top_z + 0.045),
            (sx, porch_bot_y, porch_bot_z + 0.045),
            0.032,
            0.04,
            flashing,
        )
    box("Porch_fascia", (0.0, porch_bot_y - 0.02, porch_bot_z - 0.05), (roof_len_x + 0.04, 0.07, 0.16), cream)

    # --- Harbormaster Cupola on Ridge ---
    cup_w = 1.65
    cup_base_z = ridge_z - 0.35
    cup_eave_z = ridge_z + 1.05
    cup_peak_z = cup_eave_z + 0.72
    # Base box
    box("Cupola_base", (0.0, ridge_y, cup_base_z + 0.35), (cup_w, cup_w, 0.70), cream)
    # Corner posts & window band
    for sx in (-1, 1):
        for sy in (-1, 1):
            box(
                f"Cupola_post_{sx}_{sy}",
                (sx * (cup_w / 2 - 0.06), ridge_y + sy * (cup_w / 2 - 0.06), cup_base_z + 1.02),
                (0.12, 0.12, 0.72),
                cream,
            )
    box("Cupola_glass", (0.0, ridge_y, cup_base_z + 1.02), (cup_w - 0.16, cup_w - 0.16, 0.62), glass)
    # Cupola mullions
    for sx in (-1, 1):
        box(f"Cupola_mull_x_{sx}", (sx * (cup_w / 2 - 0.04), ridge_y, cup_base_z + 1.02), (0.06, 0.06, 0.64), cream)
        box(f"Cupola_mull_y_{sx}", (0.0, ridge_y + sx * (cup_w / 2 - 0.04), cup_base_z + 1.02), (0.06, 0.06, 0.64), cream)
    box("Cupola_cornice", (0.0, ridge_y, cup_eave_z), (cup_w + 0.26, cup_w + 0.26, 0.10), cream)
    # Pyramidal cupola roof (4-sided cone)
    bpy.ops.mesh.primitive_cone_add(
        vertices=4,
        radius1=(cup_w + 0.32) * 0.72,
        depth=cup_peak_z - cup_eave_z,
        location=(0.0, ridge_y, (cup_eave_z + cup_peak_z) / 2 + 0.03),
        rotation=(0.0, 0.0, math.pi / 4),
    )
    cup_roof = bpy.context.object
    cup_roof.name = "Cupola_roof"
    cup_roof.data.materials.append(zinc)
    # Brass finial / weathervane spire
    cyl("Cupola_spire", (0.0, ridge_y, cup_peak_z + 0.28), 0.025, 0.56, brass, 8)
    bpy.ops.mesh.primitive_uv_sphere_add(
        segments=8, ring_count=6, radius=0.075, location=(0.0, ridge_y, cup_peak_z + 0.14)
    )
    bpy.context.object.name = "Cupola_orb"
    bpy.context.object.data.materials.append(brass)
    box("Weathervane_arrow", (0.0, ridge_y, cup_peak_z + 0.44), (0.58, 0.025, 0.08), brass)

    # --- Porch Posts, Header Beam, Knee Braces, & Railings ---
    porch_y = -3.12
    post_xs = (-3.55, -1.75, 0.05, 3.55)
    post_h = porch_bot_z - floor_z
    box("Porch_header", (0.0, porch_y, porch_bot_z - 0.12), (7.36, 0.18, 0.20), fir)
    for idx, px in enumerate(post_xs):
        box(f"Porch_post_{idx}", (px, porch_y, floor_z + post_h / 2 - 0.06), (0.16, 0.16, post_h - 0.10), fir)
        box(f"Porch_shoe_{idx}", (px, porch_y, floor_z + 0.09), (0.20, 0.20, 0.18), iron)
        # Knee braces along X
        if px > -3.5:
            beam(f"Porch_brace_L_{idx}", (px, porch_y, porch_bot_z - 0.62), (px - 0.48, porch_y, porch_bot_z - 0.16), 0.09, 0.10, fir)
        if px < 3.5:
            beam(f"Porch_brace_R_{idx}", (px, porch_y, porch_bot_z - 0.62), (px + 0.48, porch_y, porch_bot_z - 0.16), 0.09, 0.10, fir)

    # Porch railings (leave entry opening between -1.75 and 0.05!)
    rail_z_top = floor_z + 0.92
    rail_z_bot = floor_z + 0.14
    for seg_name, x0, x1 in [("Rail_left", -3.55, -1.75), ("Rail_right", 0.05, 3.55)]:
        cx_r = (x0 + x1) / 2
        w_r = x1 - x0
        box(f"{seg_name}_top", (cx_r, porch_y, rail_z_top), (w_r, 0.11, 0.065), fir)
        box(f"{seg_name}_bot", (cx_r, porch_y, rail_z_bot), (w_r, 0.08, 0.055), fir)
        n_bal = max(3, int(w_r / 0.24))
        for b in range(1, n_bal):
            bx = x0 + b * (w_r / n_bal)
            box(f"{seg_name}_bal_{b}", (bx, porch_y, (rail_z_top + rail_z_bot) / 2), (0.045, 0.045, rail_z_top - rail_z_bot), fir)

    # Side porch railings (from front corner posts back to cabin wall)
    for sx in (-1, 1):
        rx = sx * 3.55
        ry0, ry1 = porch_y, cy - cd / 2
        box(f"Side_rail_top_{sx}", (rx, (ry0 + ry1) / 2, rail_z_top), (0.11, ry1 - ry0, 0.065), fir)
        box(f"Side_rail_bot_{sx}", (rx, (ry0 + ry1) / 2, rail_z_bot), (0.08, ry1 - ry0, 0.055), fir)
        for b in range(1, 7):
            by = ry0 + b * ((ry1 - ry0) / 7)
            box(f"Side_rail_bal_{sx}_{b}", (rx, by, (rail_z_top + rail_z_bot) / 2), (0.045, 0.045, rail_z_top - rail_z_bot), fir)

    # --- Overhead Marina Office Signboard on Porch Fascia ---
    sign_y = porch_y - 0.14
    sign_z = porch_bot_z + 0.18
    box("Office_sign_frame", (0.0, sign_y, sign_z), (3.45, 0.10, 0.56), cream, bevel=0.015)
    box("Office_sign_face", (0.0, sign_y - 0.03, sign_z), (3.24, 0.06, 0.40), navy)
    # Decorative gold/ochre pinstripe bars to suggest lettering & maritime emblem
    box("Office_sign_bar_top", (0.0, sign_y - 0.065, sign_z + 0.12), (2.85, 0.02, 0.025), ochre)
    box("Office_sign_bar_bot", (0.0, sign_y - 0.065, sign_z - 0.12), (2.85, 0.02, 0.025), ochre)
    box("Office_sign_emblem", (0.0, sign_y - 0.065, sign_z), (1.95, 0.025, 0.11), cream)

    # --- Front Facade Details (Y = cy - cd/2 = -1.35) ---
    front_y = cy - cd / 2 - 0.04
    # Entry door at X = -0.85 (3-piece cream casing around marine-blue leaf)
    door_x = -0.85
    door_w, door_h = 1.06, 2.18
    box("Door_lintel", (door_x, front_y - 0.02, floor_z + door_h + 0.05), (door_w + 0.22, 0.12, 0.10), cream)
    for sx in (-1, 1):
        box(f"Door_jamb_{sx}", (door_x + sx * (door_w / 2 + 0.055), front_y - 0.02, floor_z + door_h / 2), (0.11, 0.12, door_h), cream)
    box("Door_leaf", (door_x, front_y - 0.02, floor_z + door_h / 2), (door_w, 0.07, door_h), navy)
    box("Door_glass", (door_x, front_y - 0.05, floor_z + 1.52), (0.64, 0.04, 0.78), glass)
    box("Door_mull_v", (door_x, front_y - 0.06, floor_z + 1.52), (0.04, 0.04, 0.78), cream)
    box("Door_mull_h", (door_x, front_y - 0.06, floor_z + 1.52), (0.64, 0.04, 0.04), cream)
    box("Door_handle", (door_x + 0.38, front_y - 0.07, floor_z + 0.98), (0.04, 0.08, 0.16), brass)

    # Check-in / Harbormaster Service Window at X = +1.55 with exterior counter shelf
    add_window("Checkin_win", (1.55, front_y, floor_z + 1.56), 2.15, 1.18, normal="Y", panes_x=3, panes_z=2)
    box("Service_counter", (1.55, front_y - 0.18, floor_z + 0.94), (2.32, 0.36, 0.07), fir)
    for idx, sx in enumerate((-0.85, 0.85)):
        beam(
            f"Counter_corbel_{idx}",
            (1.55 + sx, front_y - 0.02, floor_z + 0.62),
            (1.55 + sx, front_y - 0.28, floor_z + 0.92),
            0.07,
            0.07,
            fir,
        )

    # Framed Marina Notice Board & Tide Chart at X = -2.45
    nb_x, nb_z = -2.45, floor_z + 1.52
    box("Notice_frame", (nb_x, front_y - 0.03, nb_z), (1.18, 0.08, 0.92), fir)
    box("Notice_board", (nb_x, front_y - 0.06, nb_z), (1.02, 0.04, 0.76), chalk)
    # Pinned tide charts / notices
    for px, pz, pw, ph, mat_p in [
        (-0.28, 0.14, 0.30, 0.26, paper),
        (0.14, 0.16, 0.34, 0.22, paper),
        (-0.22, -0.16, 0.26, 0.22, ochre),
        (0.22, -0.14, 0.28, 0.24, paper),
    ]:
        box("Pinned_note", (nb_x + px, front_y - 0.085, nb_z + pz), (pw, 0.015, ph), mat_p)

    # Warm porch bulkhead lamps flanking the door and check-in window
    add_lantern("Porch_lamp_L", (door_x - 0.76, front_y - 0.12, floor_z + 2.02), wall_dir=(0, -1, 0))
    add_lantern("Porch_lamp_R", (door_x + 0.76, front_y - 0.12, floor_z + 2.02), wall_dir=(0, -1, 0))

    # Red-and-white life ring hung on the front-right porch railing!
    add_life_ring("Office_lifering", (2.65, porch_y - 0.11, floor_z + 0.56))

    # --- Side & Back Windows ---
    for sx in (-1, 1):
        wx = sx * (cw / 2 + 0.04)
        add_window(f"Side_win_1_{sx}", (wx, cy - 0.85, floor_z + 1.58), 1.35, 1.15, normal="X", panes_x=2, panes_z=2)
        add_window(f"Side_win_2_{sx}", (wx, cy + 0.95, floor_z + 1.58), 1.35, 1.15, normal="X", panes_x=2, panes_z=2)

    back_y = cy + cd / 2 + 0.04
    add_window("Back_win_L", (-1.65, back_y, floor_z + 1.58), 1.55, 1.15, normal="Y", panes_x=2, panes_z=2)
    add_window("Back_win_R", (1.65, back_y, floor_z + 1.58), 1.55, 1.15, normal="Y", panes_x=2, panes_z=2)

    # Small wooden porch bench on the left side
    bench_x, bench_y = -2.55, -2.62
    box("Bench_seat", (bench_x, bench_y, floor_z + 0.44), (1.25, 0.42, 0.06), boards[0])
    box("Bench_back", (bench_x, bench_y - 0.18, floor_z + 0.74), (1.25, 0.05, 0.30), boards[2])
    for idx, sx in enumerate((-0.50, 0.50)):
        box(f"Bench_leg_{idx}", (bench_x + sx, bench_y, floor_z + 0.22), (0.07, 0.36, 0.44), fir)


# =============================================================================
# 2. DOCK RAMP ARCHWAY (Main 4m & Finger 2m)
# =============================================================================
def build_ramp_archway(name, ramp_width, clear_h, preview_offset):
    """Coastal timber archway with arched beam, standing-seam canopy, sign, and lanterns.

    Origin at center of threshold on deck level (Z = 0).
    Straddles a ramp running along +Y.
    """
    half_span = ramp_width / 2 + 0.16  # sits just outside the ramp handrails
    post_w = 0.22 if ramp_width >= 3.5 else 0.17
    post_h = clear_h + 0.55
    arch_rise = 0.55 if ramp_width >= 3.5 else 0.38
    roof_eave_z = post_h + 0.08
    roof_ridge_z = roof_eave_z + (0.72 if ramp_width >= 3.5 else 0.54)
    roof_depth = 1.25 if ramp_width >= 3.5 else 1.00
    roof_width = half_span * 2 + 0.95

    # --- Heavy Timber Posts (paired double-posts on 4m arch for grandeur) ---
    for sx in (-1, 1):
        px = sx * half_span
        if ramp_width >= 3.5:
            for j, sy in enumerate((-0.24, 0.24)):
                box(f"Arch_post_{sx}_{j}", (px, sy, post_h / 2), (post_w, post_w, post_h), fir)
                box(f"Arch_shoe_{sx}_{j}", (px, sy, 0.11), (post_w + 0.05, post_w + 0.05, 0.22), iron)
            # Horizontal timber spacers between the paired posts
            for j, sz in enumerate((0.75, 1.85, post_h - 0.35)):
                box(f"Post_spacer_{sx}_{j}", (px, 0.0, sz), (post_w * 0.72, 0.34, 0.14), fir)
            # Decorative base plinth wrapping the pair
            box(f"Post_plinth_{sx}", (px, 0.0, 0.14), (post_w + 0.14, 0.80, 0.28), fir, bevel=0.015)
        else:
            box(f"Arch_post_{sx}", (px, 0.0, post_h / 2), (post_w, post_w, post_h), fir)
            box(f"Arch_shoe_{sx}", (px, 0.0, 0.10), (post_w + 0.05, post_w + 0.05, 0.20), iron)
            box(f"Post_plinth_{sx}", (px, 0.0, 0.14), (post_w + 0.12, post_w + 0.12, 0.28), fir, bevel=0.015)

        # Curved/angled knee braces into the overhead tie beam
        brace_span = 0.78 if ramp_width >= 3.5 else 0.52
        beam(
            f"Arch_brace_{sx}",
            (px, 0.0, clear_h - 0.42),
            (px - sx * brace_span, 0.0, clear_h + 0.26),
            0.12,
            0.14,
            fir,
        )

    # --- Overhead Tie Beam & Segmented Timber Arch ---
    box("Arch_top_beam", (0.0, 0.0, post_h - 0.08), (half_span * 2 + 0.42, 0.24, 0.20), fir)

    # Segmented curved lower arch chord
    segs = 8
    for i in range(segs):
        t0 = i / segs
        t1 = (i + 1) / segs
        x0 = -half_span + t0 * (2 * half_span)
        x1 = -half_span + t1 * (2 * half_span)
        # Parabolic arch curve peaking at center
        z0 = clear_h + arch_rise * (1.0 - (2 * t0 - 1.0) ** 2)
        z1 = clear_h + arch_rise * (1.0 - (2 * t1 - 1.0) ** 2)
        beam(f"Arch_rib_{i}", (x0, 0.0, z0), (x1, 0.0, z1), 0.15, 0.18, fir)

    # --- Suspended Maritime Signboard ---
    sign_w = ramp_width * 0.62
    sign_h = 0.52 if ramp_width >= 3.5 else 0.42
    sign_z = clear_h + arch_rise * 0.55 - 0.18
    box("Arch_sign_frame", (0.0, 0.0, sign_z), (sign_w + 0.14, 0.10, sign_h + 0.12), cream, bevel=0.012)
    box("Arch_sign_panel", (0.0, 0.0, sign_z), (sign_w, 0.12, sign_h), navy)
    # Ochre nautical trim stripes & center plaque on both front and back faces
    for sy in (-1, 1):
        box(f"Arch_sign_top_{sy}", (0.0, sy * 0.065, sign_z + sign_h * 0.30), (sign_w * 0.86, 0.015, 0.025), ochre)
        box(f"Arch_sign_bot_{sy}", (0.0, sy * 0.065, sign_z - sign_h * 0.30), (sign_w * 0.86, 0.015, 0.025), ochre)
        box(f"Arch_sign_text_{sy}", (0.0, sy * 0.065, sign_z), (sign_w * 0.64, 0.02, 0.10), cream)
    # Iron hanging straps from top beam to sign
    for idx, sx in enumerate((-sign_w * 0.36, sign_w * 0.36)):
        beam(f"Sign_strap_{idx}", (sx, 0.0, sign_z + sign_h / 2), (sx, 0.0, post_h - 0.08), 0.035, 0.035, iron)

    # --- Standing-Seam Gable Canopy Roof ---
    run_y = roof_depth / 2
    pitch = math.atan2(roof_ridge_z - roof_eave_z, run_y)
    slope_len = math.hypot(run_y, roof_ridge_z - roof_eave_z)

    for sy in (-1, 1):
        box(
            f"Arch_roof_pan_{sy}",
            (0.0, sy * run_y / 2, (roof_eave_z + roof_ridge_z) / 2),
            (roof_width, slope_len, 0.065),
            zinc,
            rot=(-sy * pitch, 0.0, 0.0),
        )
        n_seams = 11 if ramp_width >= 3.5 else 7
        for i in range(n_seams):
            sx = -roof_width / 2 + 0.10 + i * ((roof_width - 0.20) / (n_seams - 1))
            beam(
                f"Arch_seam_{sy}_{i}",
                (sx, 0.0, roof_ridge_z + 0.04),
                (sx, sy * run_y, roof_eave_z + 0.04),
                0.03,
                0.035,
                flashing,
            )
        box(
            f"Arch_drip_{sy}",
            (0.0, sy * (run_y + 0.02), roof_eave_z - 0.025),
            (roof_width + 0.04, 0.06, 0.09),
            flashing,
        )
        for ex in (-1, 1):
            beam(
                f"Arch_barge_{sy}_{ex}",
                (ex * (roof_width / 2), 0.0, roof_ridge_z + 0.015),
                (ex * (roof_width / 2), sy * run_y, roof_eave_z + 0.015),
                0.06,
                0.15,
                cream,
            )
    box("Arch_ridge_cap", (0.0, 0.0, roof_ridge_z + 0.05), (roof_width + 0.06, 0.18, 0.07), flashing)

    # --- Warm Marine Lanterns & Nautical Accents ---
    for sx in (-1, 1):
        lx = sx * (half_span - 0.16)
        add_lantern(f"Arch_lamp_{sx}", (lx, -0.34, clear_h - 0.12), wall_dir=(0, -1, 0), hanging=True)

    # Life ring mounted on the right post facing the approach (-Y)
    add_life_ring(
        "Arch_lifering",
        (half_span, -0.38 if ramp_width >= 3.5 else -0.18, 1.55),
        radius=0.28,
        tube=0.062,
    )

    return finish_asset(name, preview_offset)


# Build and export all three assets
build_marina_office()
office_obj = finish_asset("marina_office", (-5.0, 0.0, 0.0))

main_arch_obj = build_ramp_archway("dock_ramp_archway", ramp_width=4.0, clear_h=3.15, preview_offset=(3.2, -0.5, 0.0))
finger_arch_obj = build_ramp_archway("finger_ramp_archway", ramp_width=2.0, clear_h=2.75, preview_offset=(8.4, -0.5, 0.0))

# Save the .blend file
bpy.ops.object.select_all(action="DESELECT")
bpy.context.preferences.filepaths.save_version = 0
bpy.ops.wm.save_as_mainfile(filepath=str(ROOT / "art/marina_office_and_arch.blend"))


# =============================================================================
# 3. RENDER STUDIO PREVIEW (water plane + sunlight + 3/4 camera)
# =============================================================================
water = material("Preview water", (0.14, 0.36, 0.42), rough=0.35)
bpy.ops.mesh.primitive_plane_add(size=80.0, location=(2.0, 0.0, -0.02))
bpy.context.object.name = "Preview_water"
bpy.context.object.data.materials.append(water)

# World lighting
world = bpy.data.worlds.new("PreviewWorld")
scene.world = world
world.use_nodes = True
bg = next(n for n in world.node_tree.nodes if n.type == "BACKGROUND")
bg.inputs["Color"].default_value = (0.42, 0.56, 0.66, 1.0)
bg.inputs["Strength"].default_value = 0.85

# Sun key light
sun_data = bpy.data.lights.new("Sun", type="SUN")
sun_data.energy = 3.2
sun_data.angle = math.radians(3.0)
sun_obj = bpy.data.objects.new("Sun", sun_data)
scene.collection.objects.link(sun_obj)
sun_obj.rotation_euler = (math.radians(48), math.radians(15), math.radians(-38))

# Camera framing all three assets from 3/4 front-left
cam_data = bpy.data.cameras.new("Camera")
cam_data.lens = 45.0
cam_obj = bpy.data.objects.new("Camera", cam_data)
scene.collection.objects.link(cam_obj)
scene.camera = cam_obj

cam_pos = Vector((-0.2, -25.5, 9.2))
target = Vector((0.8, 0.0, 2.6))
cam_obj.location = cam_pos
cam_obj.rotation_euler = (target - cam_pos).to_track_quat("-Z", "Y").to_euler()

# Render settings
try:
    scene.render.engine = "BLENDER_EEVEE_NEXT"
except TypeError:
    scene.render.engine = "BLENDER_EEVEE"

scene.render.resolution_x = 1600
scene.render.resolution_y = 900
scene.render.filepath = str(ROOT / "art/marina_office_and_arch_preview.png")
bpy.ops.render.render(write_still=True)
print("Rendered preview to", scene.render.filepath)
