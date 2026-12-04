"""Run with Blender in background mode to rebuild the caution icon shown over a ferry.

A chunky, rounded red triangle round a white face with a red exclamation mark,
low poly. About 1 m across; the game scales it. Its origin is the centre of the
triangle so it rocks and bobs about its middle.

Usage:
    /Applications/Blender.app/Contents/MacOS/Blender -b -P art/warning_icon.py
"""
from math import cos, pi, sin
from pathlib import Path

import bpy
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets/models/warning_icon.glb"
PREVIEW = ROOT / "art/warning_icon_preview.png"

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene


def paint(name, hex_rgb, roughness=0.35, emit=0.0):
	mat = bpy.data.materials.new(name)
	rgb = [int(hex_rgb[i:i + 2], 16) / 255.0 for i in (0, 2, 4)]
	lin = [((v + 0.055) / 1.055) ** 2.4 if v > 0.04045 else v / 12.92 for v in rgb]
	mat.diffuse_color = (*lin, 1.0)
	mat.use_nodes = True
	b = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
	b.inputs["Base Color"].default_value = (*lin, 1.0)
	b.inputs["Roughness"].default_value = roughness
	if emit > 0.0:
		b.inputs["Emission Color"].default_value = (*lin, 1.0)
		b.inputs["Emission Strength"].default_value = emit
	return mat


red = paint("Caution red", "f0384f", 0.3, 0.25)
white = paint("Caution white", "fbf7f2", 0.5, 0.15)

# Rounded triangle centreline in the XZ plane (Y is depth), point up.
R = 0.5          # circumradius of the corner centres
CORNER = 0.11    # corner rounding radius
TUBE = 0.085     # tube radius of the frame
corners = [Vector((R * cos(a), 0.0, R * sin(a))) for a in (pi / 2, pi / 2 + 2 * pi / 3, pi / 2 + 4 * pi / 3)]
pts = []
for i, c in enumerate(corners):
	prev = corners[i - 1]
	nxt = corners[(i + 1) % 3]
	a0 = (c - prev).normalized()
	a1 = (nxt - c).normalized()
	# Arc around the corner from the incoming edge normal to the outgoing one.
	n0 = Vector((a0.z, 0.0, -a0.x))
	n1 = Vector((a1.z, 0.0, -a1.x))
	centre = c - (n0 + n1).normalized() * 0.0
	ang0 = Vector((n0.x, n0.z)).angle_signed(Vector((1, 0)))
	ang1 = Vector((n1.x, n1.z)).angle_signed(Vector((1, 0)))
	if ang1 < ang0:
		ang1 += 2 * pi
	for k in range(4):
		t = ang0 + (ang1 - ang0) * k / 3
		pts.append(centre + Vector((cos(t), 0.0, sin(t))) * CORNER)

curve = bpy.data.curves.new("frame", "CURVE")
curve.dimensions = "3D"
curve.bevel_depth = TUBE
curve.bevel_resolution = 1
sp = curve.splines.new("POLY")
sp.points.add(len(pts) - 1)
for p, v in zip(sp.points, pts):
	p.co = (v.x, v.y, v.z, 1.0)
sp.use_cyclic_u = True
frame = bpy.data.objects.new("CautionFrame", curve)
scene.collection.objects.link(frame)
frame.data.materials.append(red)

# The white face inside the frame, a thin slab.
face_r = R + CORNER * 0.2
fv = [(face_r * cos(a), 0.0, face_r * sin(a)) for a in (pi / 2, pi / 2 + 2 * pi / 3, pi / 2 + 4 * pi / 3)]
me = bpy.data.meshes.new("face")
me.from_pydata(fv, [], [(0, 1, 2)])
face = bpy.data.objects.new("CautionFace", me)
scene.collection.objects.link(face)
face.data.materials.append(white)
mod = face.modifiers.new("thick", "SOLIDIFY")
mod.thickness = 0.04
mod.offset = 0.0

# The exclamation mark: a tapered bar and a dot, standing proud of both faces.
bpy.ops.mesh.primitive_cylinder_add(vertices=8, radius=0.08, depth=0.1, location=(0, 0, 0.08))
bar = bpy.context.object
bar.name = "CautionBar"
bar.scale = (1.0, 1.0, 2.4)
bpy.ops.object.transform_apply(scale=True)
# Taper the bottom.
for v in bar.data.vertices:
	if v.co.z < 0.0:
		v.co.x *= 0.6
		v.co.y *= 0.6
bar.data.materials.append(red)
bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=1, radius=0.085, location=(0, 0, -0.19))
dot = bpy.context.object
dot.name = "CautionDot"
dot.data.materials.append(red)

for o in (frame, face, bar, dot):
	o.select_set(True)
bpy.context.view_layer.objects.active = frame
bpy.ops.object.convert(target="MESH")
bpy.ops.object.join()
icon = bpy.context.object
icon.name = "CautionIcon"
bpy.ops.object.shade_smooth()
bpy.ops.export_scene.gltf(filepath=str(OUT), export_format="GLB", use_selection=True, export_apply=True)
print("tris:", sum(len(p.vertices) - 2 for p in icon.data.polygons))

# Preview.
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
scene.collection.objects.link(cam)
cam.location = (0.9, -2.4, 0.5)
cam.rotation_euler = (Vector((0, 0, 0)) - cam.location).to_track_quat("-Z", "Y").to_euler()
scene.camera = cam
sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
sun.data.energy = 3.0
sun.rotation_euler = (0.8, 0.2, 0.6)
scene.collection.objects.link(sun)
world = bpy.data.worlds.new("w")
world.color = (0.5, 0.55, 0.6)
scene.world = world
scene.render.engine = "BLENDER_EEVEE_NEXT" if "BLENDER_EEVEE_NEXT" in {e.identifier for e in bpy.types.RenderSettings.bl_rna.properties["engine"].enum_items} else "BLENDER_EEVEE"
scene.render.resolution_x = 512
scene.render.resolution_y = 512
scene.render.filepath = str(PREVIEW)
bpy.ops.render.render(write_still=True)
