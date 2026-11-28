"""Build with blender -b -P art/northwest_shop_kit.py. Units are metres."""
from pathlib import Path
import math
import random
import sys
import bpy
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
from coastal_shops import (ROOT, box, rod, window, gable, brick_skin, flat_roof,
                           retail_bay, striped_awning, parts, painted, mats)

OUT = ROOT / 'assets/models/northwest_shop_kit'
OUT.mkdir(exist_ok=True)
FRONT = -3
AWNING = 3.15
SIGN_HEIGHT = 4.30
WIDTHS = [7.4, 8.2, 7.8, 7.6, 8.6]
BASES = ['cedar_chandlery', 'brick_exchange', 'spruce_loft', 'kiln_block', 'fog_shingle_market']
AWNINGS = ['sailcloth_stripe', 'standing_seam', 'barrel_canvas', 'timber_brackets', 'glazed_marquee']


def shakes(w, h, colors):
    rng = random.Random(353)
    verts, faces, tones = [], [], []
    for side, (span, depth) in enumerate([(w,6), (6,w), (w,6), (6,w)]):
        for row in range(math.ceil((h-.25)/.31)):
            x = -span/2
            while x < span/2:
                end = min(x + rng.uniform(.30,.52), span/2)
                if end-x > .012:
                    z = .25+row*.31
                    start = len(verts)
                    lip = z+rng.uniform(-.025,.025)
                    for u,v,out in [(x,lip,.044),(end-.009,lip,.044),
                                    (end-.009,min(z+.33,h),.014),(x,min(z+.33,h),.014)]:
                        xy = [(u,-depth/2-out),(depth/2+out,u),(-u,depth/2+out),(-depth/2-out,-u)][side]
                        verts.append((*xy,v))
                    faces.append(tuple(range(start,start+4)))
                    tones.append(rng.choices(range(3), weights=(7,2,1))[0])
                x = end
    mesh = bpy.data.meshes.new('Split shakes')
    mesh.from_pydata(verts, [], faces)
    obj = bpy.data.objects.new('Split shakes', mesh)
    bpy.context.collection.objects.link(obj)
    painted(obj, colors[0])
    for color in colors[1:]:
        mesh.materials.append(mats[color])
    for face, tone in zip(mesh.polygons, tones):
        face.material_index = tone


def sign_board():
    box(0,-3.08,SIGN_HEIGHT,3.1,.17,.99,'Cream')
    box(0,-3.18,SIGN_HEIGHT,2.94,.08,.84,'DeepTeal')


def base(i):
    w = WIDTHS[i]
    h = [4.95,7.05,6.85,5.15,4.95][i]
    brick = i in (1,3)
    box(0,0,h/2,w,6,h,'Mortar' if brick else 'Pile')
    box(0,0,.14,w+.12,6.12,.28,'Oyster')
    if brick:
        brick_skin(w,6,h-.17)
    else:
        shakes(w,h,[('Cedar','Dock','Honey'),(),('Seafoam','Mint','Patina'),(),('Oyster','Cream','Pearl')][i])
    for x in [-w/2,w/2]:
        for y in [-3,3]:
            box(x,y,h/2,.18,.18,h,'Cream' if not brick else 'Kiln')
    for x in [-1,1]:
        retail_bay(x*(w/4+.30),-3.09,w*.43-.30)
    retail_bay(0,-3.09,1.45,True)
    for y in [-1.45,1.45]:
        for side in [-1,1]:
            start = len(parts)
            window(w/2+.05,y,1.95,1.55,1.65,True)
            for obj in parts[start:]:
                obj.location.x *= side
    for x in [-w*.25,w*.25]:
        start = len(parts)
        window(x,-3.05,2,1.5,1.55)
        for obj in parts[start:]:
            obj.location.y *= -1
    if i in (1,2):
        for x in [-w*.32,0,w*.32]:
            window(x,-3.09,5.87,1.42,1.48)
            box(x,-3.14,6.68,1.74,.24,.13,'Cream')
    sign_board()
    if i in (0,2):
        gable(w,6,h,2.12 if i==0 else 1.50,'Slate','Cedar' if i==0 else 'Patina',True)
        for level in range(4):
            box(0,-3.065,h+.39+level*.12,1.16-level*.19,.13,.065,'Ink')
    elif i==4:
        # Rear-high shed roof behind a timber false front.
        rise=1.15
        roof=box(0,0,h+rise/2,w+.46,6.52,.20,'Patina')
        roof.rotation_euler.x=math.atan(rise/6)
        for side in [-1,1]:
            face=[(-3,h),(3,h),(3,h+rise)]
            mesh=bpy.data.meshes.new('Rake')
            mesh.from_pydata([(side*w/2,y,z) for y,z in face],[],[(0,1,2) if side==1 else (2,1,0)])
            obj=bpy.data.objects.new('Rake',mesh)
            bpy.context.collection.objects.link(obj)
            painted(obj,'Oyster')
        box(0,3,h+rise/2,w,.1,rise,'Oyster')
        box(0,-3,h+.3,w+.18,.32,.75,'Cedar')
        box(0,-3,h+.70,w+.38,.46,.12,'Cream')
    else:
        flat_roof(0,0,h,w,6)
        bottom = h
        for width,top in ([(w, .58),(w*.70,.92),(w*.42,1.22)] if i==3 else [(w,.53)]):
            box(0,-2.97,(bottom+h+top)/2,width,.32,h+top-bottom,'Clay')
            box(0,-2.97,h+top,width+.13,.45,.12,'Cream')
            bottom = h+top+.06
        if i==1:
            for j in range(13):
                box((j-6)*w/14,-3.16,h-.18,.23,.27,.27,'Cream')


def cover(i):
    w=6.65
    if i==0:
        striped_awning(w,0,0,'Vermilion')
    elif i==2:
        for j in range(15):
            x = (j-7)*w/15
            for k in range(6):
                a,b=[k*math.pi/12,(k+1)*math.pi/12]
                rod((x,-1.22*math.sin(a),.23-.74*(1-math.cos(a))),
                    (x,-1.22*math.sin(b),.23-.74*(1-math.cos(b))),w/15,'Seafoam' if j%2==0 else 'Ivory',.065)
    else:
        panel=box(0,-.71,-.05,w,1.48,.11,['','Patina','','Slate','Reflection'][i])
        panel.rotation_euler.x=.18
        for j in range(-4,5):
            rod((j*.76,0,.13),(j*.76,-1.44,-.13),.047,'Zinc' if i!=3 else 'Honey')
        box(0,-1.43,-.20,w+.1,.13,.18,'Cedar' if i==3 else 'Ink')
    for x in (-2.88,2.88):
        if i==4:
            rod((x,-.02,.63),(x,-1.36,-.15),.045,'Ink')
        else:
            rod((x,0,-.66),(x,-1.14,-.16),.12 if i==3 else .055,'Cedar' if i==3 else 'Ink')


def export(name, build, position):
    parts.clear()
    build()
    bpy.ops.object.select_all(action='DESELECT')
    for obj in parts:
        obj.select_set(True)
    bpy.context.view_layer.objects.active=parts[0]
    bpy.ops.object.join()
    obj=bpy.context.object
    bpy.ops.object.transform_apply(location=True,rotation=True,scale=True)
    obj.name=name
    bpy.ops.export_scene.gltf(filepath=str(OUT/(name+'.glb')),use_selection=True)
    obj.location=position
    return obj


scene=bpy.context.scene
specialty = '--specialty' in sys.argv
study = 'northwest_specialty_shops' if specialty else 'northwest_shop_kit'
if specialty:
    from specialty_storefronts import cinema, cinema_marquee, arcade, arcade_visor, pottery, studio_canopy
    lineup = [(cinema, cinema_marquee, 'port_light'), (arcade, arcade_visor, 'orbit'),
              (pottery, studio_canopy, 'mudlark')]
    for i, (shell, awning, artwork) in enumerate(lineup):
        x = (i-1)*10.3
        def signed_shell():
            shell()
            sign_board()
        export(shell.__name__, signed_shell, (x,0,0))
        export(awning.__name__, awning, (x,FRONT-.12,AWNING))
        # Display-only artwork. Exported shells have the same blank plaque as the kit.
        bpy.ops.mesh.primitive_plane_add(size=1,location=(x,-3.225,SIGN_HEIGHT),
                                         rotation=(math.pi/2,0,0))
        face=bpy.context.object
        face.scale=(2.94,.84,1)
        material=bpy.data.materials.new(artwork)
        material.use_nodes=True
        tex=material.node_tree.nodes.new('ShaderNodeTexImage')
        tex.image=bpy.data.images.load(str(ROOT/'assets/textures/northwest_shop_signs'/f'{artwork}.png'))
        tex.image.pack()
        material.node_tree.links.new(tex.outputs['Color'],material.node_tree.nodes.get('Principled BSDF').inputs['Base Color'])
        face.data.materials.append(material)
else:
    for i in range(5):
        x=(i-2)*9.5
        export(BASES[i],lambda:base(i),(x,0,0))
        export(AWNINGS[i],lambda:cover(i),(x,FRONT-.12,AWNING))

box(0,0,-.22,220,220,.4,'Oyster')
bpy.ops.object.camera_add(location=(14,-67,25))
cam=bpy.context.object
target=Vector((0,-.35,3.55))
cam.rotation_euler=(target-cam.location).to_track_quat('-Z','Y').to_euler()
cam.data.type='ORTHO'
cam.data.ortho_scale=32 if specialty else 49
scene.camera=cam
scene.render.engine='CYCLES'
scene.cycles.samples=10
scene.cycles.use_denoising=True
scene.world=bpy.data.worlds.new('Marine overcast')
scene.world.color=(.65,.65,.65)
bpy.ops.object.light_add(type='AREA',location=(-13,-22,32))
light=bpy.context.object
light.rotation_euler=(target-light.location).to_track_quat('-Z','Y').to_euler()
light.data.energy=18500
light.data.shape='DISK'
light.data.size=14
scene.render.resolution_x,scene.render.resolution_y= (2000,780) if specialty else (2000,590)
scene.render.resolution_percentage=100
scene.render.filepath=str(ROOT/'art'/f'{study}_preview.png')
bpy.context.preferences.filepaths.save_version=0
bpy.ops.wm.save_as_mainfile(filepath=str(ROOT/'art'/f'{study}.blend'))
bpy.ops.render.render(write_still=True)
