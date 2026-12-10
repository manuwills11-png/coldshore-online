# Builds the Harbor Union kit as real geometry with ambientCG CC0 PBR textures:
#   python3 -I harbor_kit.py -- /tmp/tex /out/dir
# pier_seg (4 m of pier), pier_end (end with ladder, cleats, lamp post), quay_seg (6 m of quay wall), quay_ladder (with ladder +
# tyre fenders), gate_panel (10.4 m chain-link sliding panel), firepit, picnic, bench. Every board/pile gets its own UV offset and
# a slight random tilt so nothing repeats; UVs are world-scale box projections.
import bpy, bmesh, sys, math, random, os, mathutils
from mathutils import Vector, Matrix
a = sys.argv[sys.argv.index('--') + 1:]
TEX, OUT = a[0], a[1]
os.makedirs(OUT, exist_ok=True)
R = random.Random(7)

def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True); _imgs.clear()

def tinted(base, tint):
    # glTF can't carry a multiply node, so tints are baked into a copy of the colour map (1k)
    from PIL import Image
    key = '%s_%d_%d_%d' % (base, *[int(t * 100) for t in tint]); dst = os.path.join(TEX, '_t_' + key + '_Color.png')
    if not os.path.exists(dst):
        im = Image.open(os.path.join(TEX, base + '_Color.png')).convert('RGB').resize((1024, 1024))
        gray = im.convert('L').convert('RGB'); im = Image.blend(im, gray, 0.55 if 'Wood' in base else 0.0)
        r, g, b = im.split(); im = Image.merge('RGB', [c.point(lambda v, k=k: min(255, int(v * k))) for c, k in zip((r, g, b), tint)]); im.save(dst)
    return '_t_' + key

_imgs = {}
def img(name, noncolor=False):
    key = (name, noncolor)
    if key not in _imgs:
        i = bpy.data.images.load(os.path.join(TEX, name)); i.colorspace_settings.name = 'Non-Color' if noncolor else 'sRGB'; _imgs[key] = i
    return _imgs[key]

def pbr(name, base, tint=(1, 1, 1), metal=0.0, rough_mul=1.0, alpha=None, nrm_strength=1.0):
    m = bpy.data.materials.new(name); m.use_nodes = True; nt = m.node_tree; p = nt.nodes['Principled BSDF']
    c = nt.nodes.new('ShaderNodeTexImage'); c.image = img(tinted(base, tint) + '_Color.png'); nt.links.new(c.outputs['Color'], p.inputs['Base Color'])
    n = nt.nodes.new('ShaderNodeTexImage'); n.image = img(base + '_Normal.png', True)
    nm = nt.nodes.new('ShaderNodeNormalMap'); nm.inputs['Strength'].default_value = nrm_strength
    nt.links.new(n.outputs['Color'], nm.inputs['Color']); nt.links.new(nm.outputs['Normal'], p.inputs['Normal'])
    r = nt.nodes.new('ShaderNodeTexImage'); r.image = img(base + '_Roughness.png', True); nt.links.new(r.outputs['Color'], p.inputs['Roughness'])
    p.inputs['Metallic'].default_value = metal
    if alpha:
        al = nt.nodes.new('ShaderNodeTexImage'); al.image = bpy.data.images.load(alpha); al.image.colorspace_settings.name = 'Non-Color'
        nt.links.new(al.outputs['Color'], p.inputs['Alpha']); m.blend_method = 'CLIP' if hasattr(m, 'blend_method') else None
        try: m.surface_render_method = 'DITHERED'
        except Exception: pass
    return m

def flat(name, col, rough=0.6, metal=0.0, emit=None):
    m = bpy.data.materials.new(name); m.use_nodes = True; p = m.node_tree.nodes['Principled BSDF']
    p.inputs['Base Color'].default_value = (*col, 1); p.inputs['Roughness'].default_value = rough; p.inputs['Metallic'].default_value = metal
    if emit:
        p.inputs['Emission Color'].default_value = (*emit, 1); p.inputs['Emission Strength'].default_value = 4.0
    return m

def box_uv(obj, scale=1.0, jitter=True):
    # world-scale box projection, with a random offset per object so boards don't repeat
    me = obj.data; bm = bmesh.new(); bm.from_mesh(me)
    uv = bm.loops.layers.uv.verify(); off = Vector((R.random() * 7, R.random() * 7)) if jitter else Vector((0, 0))
    mw = obj.matrix_world
    for f in bm.faces:
        nrm = (mw.to_3x3() @ f.normal); ax = max(range(3), key=lambda i: abs(nrm[i]))
        for l in f.loops:
            w = mw @ l.vert.co
            u, v = [(w.y, w.z), (w.x, w.z), (w.x, w.y)][ax]
            l[uv].uv = Vector((u, v)) / scale + off
    bm.to_mesh(me); bm.free()

def along_uv(obj, axis, scale=1.0):
    # planks/piles: grain runs along `axis` (0 x, 1 y, 2 z)
    me = obj.data; bm = bmesh.new(); bm.from_mesh(me); uv = bm.loops.layers.uv.verify()
    off = Vector((R.random() * 9, R.random() * 0.8)); mw = obj.matrix_world
    for f in bm.faces:
        nrm = mw.to_3x3() @ f.normal; others = [i for i in range(3) if i != axis]
        side = max(others, key=lambda i: abs(nrm[i])); across = [i for i in others if i != side][0]
        for l in f.loops:
            w = mw @ l.vert.co
            l[uv].uv = Vector((w[axis] / scale, (w[across] + w[side] * 0.5) / scale)) + off
    bm.to_mesh(me); bm.free()

def cube(name, size, loc, mat, rot=(0, 0, 0), bevel=0.0):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc, rotation=rot); o = bpy.context.object; o.name = name
    o.scale = size; bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    if bevel > 0:
        b = o.modifiers.new('b', 'BEVEL'); b.width = bevel; b.segments = 2; b.limit_method = 'ANGLE'
        bpy.ops.object.modifier_apply(modifier='b')
    o.data.materials.append(mat); return o

def cyl(name, r, h, loc, mat, axis=(0, 1, 0), verts=12, r2=None):
    # built along +Z then turned onto `axis` (this kit is authored Y-up; finish() turns it to Blender's Z-up)
    bpy.ops.mesh.primitive_cone_add(vertices=verts, radius1=r, radius2=r if r2 is None else r2, depth=h, location=(0, 0, 0))
    o = bpy.context.object; o.name = name
    o.matrix_world = Matrix.Translation(Vector(loc)) @ Vector((0, 0, 1)).rotation_difference(Vector(axis).normalized()).to_matrix().to_4x4()
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    o.data.materials.append(mat); return o

def finish(path, objs=None):
    objs = objs or [o for o in bpy.context.scene.objects if o.type == 'MESH']
    bpy.ops.object.select_all(action='DESELECT')
    for o in objs: o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    bpy.ops.object.join()
    o = bpy.context.object; o.name = os.path.splitext(os.path.basename(path))[0]
    o.data.transform(Matrix.Rotation(math.pi / 2, 4, 'X')); o.data.update()
    bpy.ops.object.shade_smooth()
    try: bpy.ops.object.shade_auto_smooth(angle=math.radians(35))
    except Exception: pass
    bpy.ops.export_scene.gltf(filepath=path, export_format='GLB', export_image_format='JPEG', export_jpeg_quality=86, export_yup=True)
    print('BUILT', path, len(o.data.polygons), os.path.getsize(path))

def mats():
    return {
        'deck': pbr('deck', 'Wood065_2K', tint=(1.3, 1.18, 1.02)),
        'pile': pbr('pile', 'Wood065_2K', tint=(0.62, 0.55, 0.47)),
        'wet': pbr('wet', 'Concrete026_4K', tint=(0.35, 0.4, 0.33), rough_mul=0.5),
        'cap': pbr('cap', 'Concrete025_4K', tint=(0.85, 0.85, 0.82)),
        'wall': pbr('wall', 'Concrete026_4K', tint=(0.7, 0.7, 0.66)),
        'steel': flat('steel', (0.36, 0.37, 0.36), 0.42, 0.85),
        'yellow': flat('yellow', (0.78, 0.58, 0.05), 0.55, 0.2),
        'iron': flat('iron', (0.06, 0.06, 0.06), 0.45, 0.9),
        'rubber': flat('rubber', (0.025, 0.025, 0.025), 0.85),
        'rope': flat('rope', (0.55, 0.47, 0.33), 0.9),
        'bulb': flat('bulb', (1, 0.9, 0.7), 0.3, 0, emit=(1.0, 0.85, 0.6)),
        'stone': pbr('stone', 'Concrete025_4K', tint=(0.48, 0.45, 0.42)),
        'char': pbr('char', 'Wood065_2K', tint=(0.18, 0.15, 0.13)),
    }

DECK = 2.85      # deck top height in game units above the base (the piers are placed at y=0 = this module's origin - 2.85)

# ---------------------------------------------------------------- pier segment: 4 m along +X, 3.6 m wide, deck top at y = 0
def pier(path, end=False):
    reset(); M = mats(); objs = []
    L = 4.0; W = 3.6
    z = -W / 2 + 0.11
    while z < W / 2 - 0.05:
        bw = R.uniform(0.17, 0.21)
        for k, (x0, x1) in enumerate([(0, L / 2 - 0.006), (L / 2 + 0.006, L)] if R.random() < 0.5 else [(0, L)]):
            t = R.uniform(0.045, 0.055)
            o = cube('plank', (x1 - x0 - 0.01, t, bw - 0.012), ((x0 + x1) / 2, -t / 2 + R.uniform(-0.006, 0.004), z), M['deck'],
                     rot=(R.uniform(-0.01, 0.01), R.uniform(-0.004, 0.004), R.uniform(-0.006, 0.006)), bevel=0.006)
            along_uv(o, 0, 1.6); objs.append(o)
        z += bw
    for zz in (-W / 2 + 0.25, 0.0, W / 2 - 0.25):       # stringers
        o = cube('stringer', (L, 0.22, 0.12), (L / 2, -0.17, zz), M['pile'], bevel=0.01); along_uv(o, 0, 1.6); objs.append(o)
    for zz in (-W / 2 + 0.05, W / 2 - 0.05):              # cap beams on the edge
        o = cube('edge', (L, 0.2, 0.1), (L / 2, -0.13, zz), M['deck'], bevel=0.01); along_uv(o, 0, 1.6); objs.append(o)
    for xx in (0.5, 2.5):
        o = cube('header', (0.18, 0.25, W + 0.1), (xx, -0.4, 0), M['pile'], bevel=0.01); along_uv(o, 2, 1.6); objs.append(o)
        for zz in (-W / 2 - 0.05, W / 2 + 0.05):          # timber piles, wet and dark below the tide line
            h = 7.5 + R.uniform(0, 0.4)
            o = cyl('pile', 0.16, h, (xx, -h / 2 + 0.25 + R.uniform(0, 0.15), zz), M['pile'], axis=(R.uniform(-0.02, 0.02), 1, R.uniform(-0.02, 0.02)), verts=12, r2=0.15)
            along_uv(o, 1, 1.2); objs.append(o)
            o = cyl('pilewet', 0.163, 1.6, (xx, -3.6, zz), M['wet'], verts=12); box_uv(o, 1.5); objs.append(o)
        # cross brace under each bent
        o = cube('brace', (0.08, 0.2, math.hypot(W, 2.0)), (xx + 0.12, -1.6, 0), M['pile'], rot=(math.atan2(2.0, W), 0, 0), bevel=0.008); along_uv(o, 2, 1.6); objs.append(o)
    for zz in (-W / 2 + 0.15, W / 2 - 0.15):              # bolts / cleat on one side
        o = cyl('bolt', 0.02, 0.02, (0.5, 0.005, zz), M['iron'], verts=6); objs.append(o)
    if R.random() < 1.0:
        o = cube('cleat', (0.38, 0.06, 0.08), (2.2, 0.09, W / 2 - 0.2), M['iron'], bevel=0.01); objs.append(o)
        o = cube('cleatb', (0.1, 0.07, 0.07), (2.2, 0.035, W / 2 - 0.2), M['iron']); objs.append(o)
    if end:
        # end bent: extra piles, a steel ladder down to the water, a lamp post, a coil of rope and a life ring post
        for zz in (-W / 2 - 0.05, W / 2 + 0.05):
            o = cyl('pile', 0.17, 8.4, (L - 0.15, -3.4, zz), M['pile'], r2=0.16); along_uv(o, 1, 1.2); objs.append(o)
            o = cyl('dolphin', 0.17, 1.0, (L - 0.15, 0.5, zz), M['pile'], r2=0.16); along_uv(o, 1, 1.2); objs.append(o)
            o = cyl('dolcap', 0.19, 0.06, (L - 0.15, 1.03, zz), M['iron']); objs.append(o)
        for side in (-0.22, 0.22):
            o = cyl('rail', 0.022, 3.6, (L + 0.12, -1.5, side), M['yellow'], verts=8); objs.append(o)
        for k in range(10):
            o = cyl('rung', 0.016, 0.44, (L + 0.12, -0.15 - k * 0.32, 0), M['yellow'], axis=(0, 0, 1), verts=6); objs.append(o)
        o = cyl('post', 0.06, 4.2, (L - 0.4, 2.1, -W / 2 + 0.3), M['steel'], verts=10); objs.append(o)
        o = cube('arm', (0.7, 0.06, 0.06), (L - 0.1, 4.15, -W / 2 + 0.3), M['steel']); objs.append(o)
        o = cube('shade', (0.36, 0.12, 0.26), (L + 0.2, 4.08, -W / 2 + 0.3), M['iron'], bevel=0.02); objs.append(o)
        o = cube('bulb', (0.26, 0.03, 0.18), (L + 0.2, 4.0, -W / 2 + 0.3), M['bulb']); objs.append(o)
        bpy.ops.mesh.primitive_torus_add(major_radius=0.32, minor_radius=0.06, location=(1.2, 0.07, W / 2 - 0.55), rotation=(-math.pi / 2, 0, 0), major_segments=20, minor_segments=8)
        o = bpy.context.object; o.data.materials.append(M['rope']); objs.append(o)
        bpy.ops.mesh.primitive_torus_add(major_radius=0.22, minor_radius=0.05, location=(1.2, 0.17, W / 2 - 0.55), rotation=(-math.pi / 2, 0, 0), major_segments=20, minor_segments=8)
        o = bpy.context.object; o.data.materials.append(M['rope']); objs.append(o)
    finish(path, objs)

# ---------------------------------------------------------------- quay wall segment: 6 m along Z, face at x = 0 looking +X, top at y = 0
def quay(path, ladder=False):
    reset(); M = mats(); objs = []
    L = 6.0
    o = cube('cap', (1.3, 0.45, L - 0.02), (-0.55, -0.225, 0), M['cap'], bevel=0.035); box_uv(o, 2.0); objs.append(o)
    o = cube('face', (1.0, 9.5, L), (-0.55, -0.45 - 4.75, 0), M['wall']); box_uv(o, 2.4); objs.append(o)
    o = cube('tide', (1.02, 2.2, L), (-0.54, -3.3, 0), M['wet']); box_uv(o, 2.4); objs.append(o)
    o = cube('joint', (1.04, 9.0, 0.03), (-0.54, -4.8, L / 2 - 0.01), M['iron']); objs.append(o)
    for zz in (-1.6, 1.6):                                 # bollards on the cap
        o = cyl('bollard', 0.16, 0.5, (-0.6, 0.25, zz + R.uniform(-0.2, 0.2)), M['iron'], verts=14, r2=0.13); objs.append(o)
        o = cyl('bolltop', 0.21, 0.06, (-0.6, 0.52, zz), M['iron'], verts=14); objs.append(o)
    if ladder:
        for side in (-0.22, 0.22):
            o = cyl('rail', 0.022, 3.4, (0.08, -1.6, side), M['yellow'], verts=8); objs.append(o)
            o = cyl('railtop', 0.022, 1.0, (0.08, 0.5, side), M['yellow'], verts=8); objs.append(o)
        for k in range(10):
            o = cyl('rung', 0.016, 0.44, (0.08, 0.0 - k * 0.32, 0), M['yellow'], axis=(0, 0, 1), verts=6); objs.append(o)
        for zz in (-2.2, 2.2):                             # tyre fenders on chains
            bpy.ops.mesh.primitive_torus_add(major_radius=0.36, minor_radius=0.14, location=(0.16, -1.25, zz), rotation=(0, math.pi / 2, 0), major_segments=18, minor_segments=8)
            o = bpy.context.object; o.data.materials.append(M['rubber']); objs.append(o)
            o = cyl('chain', 0.015, 0.9, (0.1, -0.5, zz), M['iron'], verts=6); objs.append(o)
    finish(path, objs)

# ---------------------------------------------------------------- chain-link sliding gate panel: 10.4 m along Z, 3.2 m tall, origin at bottom centre
def chainlink_png(p):
    from PIL import Image, ImageDraw
    S = 512; im = Image.new('L', (S, S), 0); d = ImageDraw.Draw(im); n = 8; step = S / n
    for i in range(-n, 2 * n):
        d.line([(i * step, 0), (i * step + S, S)], fill=255, width=7); d.line([(i * step, S), (i * step + S, 0)], fill=255, width=7)
    im.save(p)

def gate(path):
    reset(); M = mats(); objs = []
    al = os.path.join(OUT, '_chainlink_a.png'); chainlink_png(al)
    mesh = bpy.data.materials.new('mesh'); mesh.use_nodes = True; nt = mesh.node_tree; p = nt.nodes['Principled BSDF']
    p.inputs['Base Color'].default_value = (0.42, 0.43, 0.42, 1); p.inputs['Metallic'].default_value = 0.85; p.inputs['Roughness'].default_value = 0.45
    ai = nt.nodes.new('ShaderNodeTexImage'); ai.image = bpy.data.images.load(al); ai.image.colorspace_settings.name = 'Non-Color'
    nt.links.new(ai.outputs['Color'], p.inputs['Alpha'])
    try: mesh.surface_render_method = 'DITHERED'
    except Exception: pass
    L, H = 10.4, 3.2
    def tube(a_, b_, r=0.045):
        a_ = Vector(a_); b_ = Vector(b_); d_ = b_ - a_
        o = cyl('tube', r, d_.length, (a_ + b_) / 2, M['steel'], axis=d_, verts=10); objs.append(o); return o
    tube((0, 0.15, -L / 2), (0, 0.15, L / 2), 0.05); tube((0, H, -L / 2), (0, H, L / 2), 0.05)
    tube((0, H / 2, -L / 2), (0, H / 2, L / 2), 0.035)
    for zz in (-L / 2, -L / 6, L / 6, L / 2): tube((0, 0.15, zz), (0, H, zz), 0.05)
    tube((0, 0.15, -L / 2), (0, H, -L / 6), 0.03); tube((0, 0.15, L / 6), (0, H, L / 2), 0.03)
    bpy.ops.mesh.primitive_plane_add(size=1, location=(0, H / 2 + 0.07, 0), rotation=(0, math.pi / 2, 0)); o = bpy.context.object
    o.scale = (L, H - 0.1, 1); bpy.ops.object.transform_apply(scale=True, rotation=True)
    me = o.data; uvl = me.uv_layers.active
    for poly in me.polygons:
        for li in poly.loop_indices:
            v = me.vertices[me.loops[li].vertex_index].co; uvl.data[li].uv = (v.y / 0.45, v.z / 0.45)
    o.data.materials.append(mesh); objs.append(o)
    for zz in [i * 0.6 - L / 2 + 0.3 for i in range(int(L / 0.6))]:   # barbed wire arms and strands
        tube((0, H, zz), (0.0, H + 0.45, zz + 0.0), 0.012)
    for k in range(3): tube((0, H + 0.15 + k * 0.14, -L / 2), (0, H + 0.15 + k * 0.14, L / 2), 0.006)
    for zz in (-L / 2 + 0.6, L / 2 - 0.6):
        o = cyl('roller', 0.12, 0.1, (0, 0.12, zz), M['iron'], axis=(1, 0, 0), verts=14); objs.append(o)
    o = cube('sign', (0.02, 0.6, 0.9), (0.06, 1.8, 0.0), flat('signred', (0.55, 0.06, 0.04), 0.6), bevel=0.005); objs.append(o)
    finish(path, objs)

# ---------------------------------------------------------------- fire pit: ring of stones round a bed of charred logs and ash
def firepit(path):
    reset(); M = mats(); objs = []
    for i in range(14):
        a_ = i / 14 * math.tau + R.uniform(-0.08, 0.08); r = 0.95
        bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=3, radius=0.24, location=(math.cos(a_) * r, 0.1, math.sin(a_) * r)); o = bpy.context.object
        o.scale = (R.uniform(0.9, 1.4), R.uniform(0.6, 0.9), R.uniform(0.9, 1.2)); o.rotation_euler = (R.random(), R.random(), R.random())
        d = o.modifiers.new('d', 'DISPLACE'); t = bpy.data.textures.new('n%d' % i, 'VORONOI'); t.noise_scale = 0.35; d.texture = t; d.strength = 0.08
        bpy.ops.object.modifier_apply(modifier='d'); bpy.ops.object.transform_apply(scale=True, rotation=True)
        o.data.materials.append(M['stone']); box_uv(o, 0.8); objs.append(o)
    bpy.ops.mesh.primitive_cylinder_add(vertices=24, radius=0.8, depth=0.06, location=(0, 0.03, 0), rotation=(-math.pi / 2, 0, 0)); o = bpy.context.object
    o.data.materials.append(M['char']); box_uv(o, 0.8); objs.append(o)
    for i in range(5):
        a_ = i / 5 * math.tau + 0.4
        o = cyl('log', 0.08, 1.1, (math.cos(a_) * 0.2, 0.3, math.sin(a_) * 0.2), M['char'], axis=(-math.cos(a_) * 0.55, 0.85, -math.sin(a_) * 0.55), verts=9)
        along_uv(o, 1, 0.8); objs.append(o)
    finish(path, objs)

# ---------------------------------------------------------------- picnic table and bench: weathered boards on a bolted frame
def picnic(path, bench_only=False):
    reset(); M = mats(); objs = []
    L = 1.9
    if not bench_only:
        for k in range(5):
            o = cube('top', (L, 0.04, 0.14), (0, 0.76, -0.32 + k * 0.16), M['deck'], rot=(0, R.uniform(-0.01, 0.01), 0), bevel=0.006); along_uv(o, 0, 1.2); objs.append(o)
    for s in ((-0.7, 0.7) if not bench_only else (0,)):
        for k in range(2):
            o = cube('seat', (L, 0.04, 0.14), (0, 0.45, s + (k - 0.5) * 0.15), M['deck'], bevel=0.006); along_uv(o, 0, 1.2); objs.append(o)
    for xx in (-L / 2 + 0.2, L / 2 - 0.2):
        if not bench_only:
            for sz in (-1, 1):
                o = cube('leg', (0.09, 1.0, 0.06), (xx, 0.38, sz * 0.38), M['deck'], rot=(sz * 0.62, 0, 0), bevel=0.005); along_uv(o, 1, 1.2); objs.append(o)
            o = cube('cross', (0.09, 0.06, 1.55), (xx, 0.4, 0), M['deck'], bevel=0.005); along_uv(o, 2, 1.2); objs.append(o)
            o = cube('topx', (0.09, 0.05, 0.75), (xx, 0.72, 0), M['deck'], bevel=0.005); along_uv(o, 2, 1.2); objs.append(o)
        else:
            for sz in (-1, 1):
                o = cube('leg', (0.08, 0.45, 0.06), (xx, 0.22, sz * 0.12), M['deck'], bevel=0.005); along_uv(o, 1, 1.2); objs.append(o)
            o = cube('cross', (0.08, 0.05, 0.36), (xx, 0.4, 0), M['deck'], bevel=0.005); along_uv(o, 2, 1.2); objs.append(o)
    finish(path, objs)

def wall_uv(obj, scale=1.0):
    # corrugated sheets: u runs along the wall, v up it, so the ridges stand vertical; roofs run their ridges down the slope
    me = obj.data; bm = bmesh.new(); bm.from_mesh(me); uv = bm.loops.layers.uv.verify(); mw = obj.matrix_world
    for f in bm.faces:
        nrm = mw.to_3x3() @ f.normal
        for l in f.loops:
            w = mw @ l.vert.co
            if abs(nrm.y) > 0.5: u, v = w.x, w.z
            elif abs(nrm.x) > abs(nrm.z): u, v = w.z, w.y
            else: u, v = w.x, w.y
            l[uv].uv = (u / scale, v / scale)
    bm.to_mesh(me); bm.free()

def pbr_named(name, base, metal=0.5):
    m = bpy.data.materials.new(name); m.use_nodes = True; nt = m.node_tree; p = nt.nodes['Principled BSDF']
    c = nt.nodes.new('ShaderNodeTexImage'); c.image = img(base + '_Color.png'); nt.links.new(c.outputs['Color'], p.inputs['Base Color'])
    n = nt.nodes.new('ShaderNodeTexImage'); n.image = img(base + '_Normal.png', True); nm = nt.nodes.new('ShaderNodeNormalMap')
    nt.links.new(n.outputs['Color'], nm.inputs['Color']); nt.links.new(nm.outputs['Normal'], p.inputs['Normal'])
    r = nt.nodes.new('ShaderNodeTexImage'); r.image = img(base + '_Roughness.png', True); nt.links.new(r.outputs['Color'], p.inputs['Roughness'])
    p.inputs['Metallic'].default_value = metal; return m

def warehouse(path, W=16.0, D=10.0, H=5.5, ridge=1.8, skin='CorrGreen', sign=True):
    # a corrugated-steel shed on a concrete plinth: front (-Z) has a roller door, a personnel door and two windows
    reset(); M = mats(); objs = []
    sk = pbr_named('skin', skin, 0.2); rf = pbr_named('roof', 'CorrGrey', 0.25); door = pbr_named('door', 'CorrGrey', 0.2)
    trim = flat('trim', (0.12, 0.13, 0.13), 0.5, 0.7); glass = flat('glass', (0.05, 0.06, 0.07), 0.08, 0.2); frame = flat('frame', (0.75, 0.75, 0.72), 0.5, 0.3)
    white = flat('paint', (0.85, 0.84, 0.8), 0.6)
    o = cube('plinth', (W + 0.3, 0.3, D + 0.3), (0, 0.15, 0), M['cap']); box_uv(o, 2.0); objs.append(o)
    t = 0.12
    for zz, w in ((-D / 2, W), (D / 2, W)):
        o = cube('wallz', (w, H, t), (0, 0.3 + H / 2, zz), sk); wall_uv(o, 1.0); objs.append(o)
    for xx in (-W / 2, W / 2):
        o = cube('wallx', (t, H, D), (xx, 0.3 + H / 2, 0), sk); wall_uv(o, 1.0); objs.append(o)
        # gable ends: a triangle of sheeting up to the ridge
        bm = bmesh.new(); vs = [bm.verts.new(v) for v in ((xx, 0.3 + H, -D / 2), (xx, 0.3 + H, D / 2), (xx, 0.3 + H + ridge, 0))]
        bm.faces.new(vs); me = bpy.data.meshes.new('gable'); bm.to_mesh(me); g = bpy.data.objects.new('gable', me); bpy.context.collection.objects.link(g)
        sol = g.modifiers.new('s', 'SOLIDIFY'); sol.thickness = t; bpy.context.view_layer.objects.active = g; bpy.ops.object.modifier_apply(modifier='s')
        g.data.materials.append(sk); wall_uv(g, 1.0); objs.append(g)
    slope = math.atan2(ridge, D / 2); rl = math.hypot(ridge, D / 2) + 0.35
    for sz in (-1, 1):
        o = cube('roof', (W + 0.5, 0.08, rl), (0, 0.3 + H + ridge / 2 + 0.06, sz * (D / 4 + 0.08)), rf, rot=(sz * slope, 0, 0)); wall_uv(o, 1.0); objs.append(o)
        o = cyl('gutter', 0.07, W + 0.5, (0, 0.3 + H - 0.05, sz * (D / 2 + 0.3)), trim, axis=(1, 0, 0), verts=8); objs.append(o)
    o = cube('ridgecap', (W + 0.5, 0.12, 0.4), (0, 0.3 + H + ridge + 0.08, 0), trim); objs.append(o)
    for xx in (-W / 2, W / 2):
        for zz in (-D / 2, D / 2):
            o = cube('corner', (0.16, H, 0.16), (xx, 0.3 + H / 2, zz), trim); objs.append(o)
            o = cyl('downpipe', 0.05, H, (xx + (0.2 if xx > 0 else -0.2), 0.3 + H / 2, zz + (0.3 if zz > 0 else -0.3)), trim, verts=8); objs.append(o)
    # front: roller door, personnel door, windows
    fz = -D / 2 - t / 2 - 0.02
    o = cube('roller', (4.2, 4.0, 0.06), (-W / 4, 0.3 + 2.0, fz), door); bm_uv = wall_uv(o, 1.0)
    # roller door ridges run across: rotate its UVs a quarter turn
    me = o.data
    for l in me.uv_layers.active.data: l.uv = (l.uv[1], l.uv[0])
    objs.append(o)
    o = cube('rollbox', (4.5, 0.45, 0.45), (-W / 4, 0.3 + 4.25, fz - 0.15), trim); objs.append(o)
    for xx in (-W / 4 - 2.2, -W / 4 + 2.2):
        o = cube('guide', (0.12, 4.0, 0.12), (xx, 0.3 + 2.0, fz - 0.03), trim); objs.append(o)
    o = cube('mandoor', (1.0, 2.1, 0.06), (W / 4 - 1.5, 0.3 + 1.05, fz), flat('greenpaint', (0.12, 0.22, 0.16), 0.55, 0.4)); objs.append(o)
    o = cube('mandoorframe', (1.16, 2.2, 0.05), (W / 4 - 1.5, 0.3 + 1.1, fz + 0.01), frame); objs.append(o)
    o = cyl('handle', 0.02, 0.15, (W / 4 - 1.15, 0.3 + 1.05, fz - 0.06), trim, axis=(1, 0, 0), verts=6); objs.append(o)
    for xx in (W / 4 + 0.6, W / 4 + 2.6):
        o = cube('winframe', (1.5, 1.1, 0.05), (xx, 0.3 + 2.4, fz + 0.005), frame); objs.append(o)
        o = cube('glass', (1.36, 0.96, 0.06), (xx, 0.3 + 2.4, fz - 0.005), glass); objs.append(o)
        o = cube('mullion', (0.05, 0.96, 0.07), (xx, 0.3 + 2.4, fz - 0.01), frame); objs.append(o)
    o = cube('lamp', (0.35, 0.18, 0.25), (W / 4 - 1.5, 0.3 + 2.6, fz - 0.15), trim); objs.append(o)
    o = cube('lampg', (0.3, 0.04, 0.2), (W / 4 - 1.5, 0.3 + 2.5, fz - 0.15), M['bulb']); objs.append(o)
    if sign:
        o = cube('signboard', (7.0, 0.9, 0.08), (0, 0.3 + H + 0.9 + 0.0, fz - 0.05), flat('signbg', (0.08, 0.16, 0.24), 0.6)); objs.append(o)
        bpy.ops.object.text_add(location=(0, 0.3 + H + 0.62, fz - 0.1), rotation=(0, math.pi, 0))
        tx = bpy.context.object; tx.data.body = 'HARBOR UNION  LOCAL 9'; tx.data.size = 0.55; tx.data.extrude = 0.015; tx.data.align_x = 'CENTER'
        tx.rotation_euler = (0, math.pi, 0)
        bpy.ops.object.convert(target='MESH'); tx.data.materials.append(white); objs.append(tx)
    finish(path, objs)

def tent(path, L=3.4, W=2.7, H=2.1):
    # canvas ridge tent: two sagging roof sheets and gable ends, ridge pole and uprights, open door flap, guy ropes to pegs
    reset(); M = mats(); objs = []
    cv = pbr_named('canvas', 'Canvas', 0.0); pole = flat('pole', (0.3, 0.24, 0.16), 0.7); peg = flat('peg', (0.15, 0.15, 0.15), 0.5, 0.8)
    wall = 0.55
    for sz in (-1, 1):
        bpy.ops.mesh.primitive_grid_add(x_subdivisions=16, y_subdivisions=8, size=1); o = bpy.context.object
        me = o.data
        for v in me.vertices:
            u = v.co.x + 0.5; t = v.co.y + 0.5            # u along length, t from ridge (0) to eave (1)
            sag = 0.07 * math.sin(u * math.pi) * math.sin(t * math.pi) + 0.02 * math.sin(u * math.pi * 4) * t
            v.co = Vector(((u - 0.5) * L, H - (H - wall) * t - sag, sz * (W / 2) * t))
        o.data.update(); o.data.materials.append(cv); wall_uv(o, 1.5); objs.append(o)
        o = cube('side', (L, wall, 0.02), (0, wall / 2, sz * W / 2), cv); wall_uv(o, 1.5); objs.append(o)
    for sx in (-1, 1):
        bm = bmesh.new()
        pts = [(sx * L / 2, 0, -W / 2), (sx * L / 2, wall, -W / 2), (sx * L / 2, H, 0), (sx * L / 2, wall, W / 2), (sx * L / 2, 0, W / 2)]
        if sx > 0:   # door: leave the middle open and fold a flap back
            pts = [(sx * L / 2, 0, -W / 2), (sx * L / 2, wall, -W / 2), (sx * L / 2, H, 0), (sx * L / 2, 0, -0.35)]
        vs = [bm.verts.new(p_) for p_ in pts]; bm.faces.new(vs); me = bpy.data.meshes.new('end'); bm.to_mesh(me)
        g = bpy.data.objects.new('end', me); bpy.context.collection.objects.link(g); g.data.materials.append(cv); wall_uv(g, 1.5); objs.append(g)
    bm = bmesh.new(); vs = [bm.verts.new(p_) for p_ in [(L / 2, 0, 0.35), (L / 2 + 0.55, 0.1, 0.75), (L / 2 + 0.3, 1.7, 0.25), (L / 2, H - 0.15, 0.04)]]
    bm.faces.new(vs); me = bpy.data.meshes.new('flap'); bm.to_mesh(me); g = bpy.data.objects.new('flap', me); bpy.context.collection.objects.link(g)
    g.data.materials.append(cv); wall_uv(g, 1.5); objs.append(g)
    o = cyl('ridge', 0.03, L + 0.3, (0, H + 0.02, 0), pole, axis=(1, 0, 0), verts=8); objs.append(o)
    for sx in (-1, 1):
        o = cyl('upright', 0.03, H + 0.15, (sx * (L / 2 + 0.05), (H + 0.15) / 2, 0), pole, verts=8); objs.append(o)
        o = cyl('guy', 0.006, math.hypot(1.1, H + 0.15), (sx * (L / 2 + 0.6), (H + 0.15) / 2, 0), M['rope'], axis=(sx * 1.1, -(H + 0.15), 0), verts=4); objs.append(o)
        o = cyl('peg', 0.02, 0.25, (sx * (L / 2 + 1.15), 0.05, 0), peg, verts=6); objs.append(o)
        for sz in (-1, 1):
            o = cyl('guy', 0.005, math.hypot(0.7, wall), (sx * (L / 2 - 0.3), wall / 2, sz * (W / 2 + 0.35)), M['rope'], axis=(0, -wall, sz * 0.7), verts=4); objs.append(o)
            o = cyl('peg', 0.018, 0.2, (sx * (L / 2 - 0.3), 0.04, sz * (W / 2 + 0.7)), peg, verts=6); objs.append(o)
    finish(path, objs)

pier(os.path.join(OUT, 'pier_seg.glb'))
pier(os.path.join(OUT, 'pier_end.glb'), end=True)
quay(os.path.join(OUT, 'quay_seg.glb'))
quay(os.path.join(OUT, 'quay_ladder.glb'), ladder=True)
gate(os.path.join(OUT, 'gate_panel.glb'))
firepit(os.path.join(OUT, 'firepit.glb'))
picnic(os.path.join(OUT, 'picnic.glb'))
picnic(os.path.join(OUT, 'bench.glb'), bench_only=True)
warehouse(os.path.join(OUT, 'union_hall.glb'))
tent(os.path.join(OUT, 'tent.glb'))
warehouse(os.path.join(OUT, 'store_shed.glb'), W=12.0, D=10.0, H=4.6, ridge=1.4, skin='CorrRed', sign=False)
