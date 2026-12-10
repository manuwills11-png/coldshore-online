# High-to-low bake for game assets: python3 -I bake_asset.py -- <in.blend> <out.glb> <json opts>
# opts: keep_cols / drop_cols / drop_names (substrings), faces (low-poly target), tex (bake size), height (target metres, optional),
#       metal (0..1), up ("Z"), rough_bake (bool)
import bpy, bmesh, sys, json, math, mathutils, os
a = sys.argv[sys.argv.index('--') + 1:]
src, out, opt = a[0], a[1], json.loads(a[2])
bpy.ops.wm.open_mainfile(filepath=src, load_ui=False, use_scripts=False)
sc = bpy.context.scene

def drop(o):
    bpy.data.objects.remove(o, do_unlink=True)

# 0. optional material overrides: {"mat": [image_name or "", [r,g,b], tex_scale]} -> base colour = tint x box-projected image
for mname, (iname, tint, tsc) in opt.get('recolor', {}).items():
    m = bpy.data.materials.get(mname)
    if not m: continue
    m.use_nodes = True; nt0 = m.node_tree
    outn = next((n for n in nt0.nodes if n.type == 'OUTPUT_MATERIAL' and n.is_active_output), None) or next((n for n in nt0.nodes if n.type == 'OUTPUT_MATERIAL'), None)
    p = None
    if outn and outn.inputs['Surface'].links:
        fn = outn.inputs['Surface'].links[0].from_node
        p = fn if fn.type == 'BSDF_PRINCIPLED' else None
    if p is None:
        for l in list(nt0.links):
            if outn and l.to_node == outn and l.to_socket.name == 'Surface': nt0.links.remove(l)
        p = nt0.nodes.new('ShaderNodeBsdfPrincipled'); outn = next(n for n in nt0.nodes if n.type == 'OUTPUT_MATERIAL'); nt0.links.new(p.outputs[0], outn.inputs['Surface'])
    for l in list(nt0.links):
        if l.to_node == p and l.to_socket.name == 'Base Color': nt0.links.remove(l)
    if iname and iname in bpy.data.images:
        tc = nt0.nodes.new('ShaderNodeTexCoord'); mp = nt0.nodes.new('ShaderNodeMapping'); mp.inputs['Scale'].default_value = (tsc, tsc, tsc)
        im = nt0.nodes.new('ShaderNodeTexImage'); im.image = bpy.data.images[iname]; im.projection = 'BOX'; im.projection_blend = 0.3
        mix = nt0.nodes.new('ShaderNodeMix'); mix.data_type = 'RGBA'; mix.blend_type = 'MULTIPLY'; mix.inputs['Factor'].default_value = 1.0
        mix.inputs[7].default_value = (*tint, 1.0)
        nt0.links.new(tc.outputs['Object'], mp.inputs['Vector']); nt0.links.new(mp.outputs['Vector'], im.inputs['Vector'])
        nt0.links.new(im.outputs['Color'], mix.inputs[6]); nt0.links.new(mix.outputs[2], p.inputs['Base Color'])
    else:
        p.inputs['Base Color'].default_value = (*tint, 1.0)
    p.inputs['Metallic'].default_value = 0.0
    for l in list(nt0.links):
        if l.to_node == p and l.to_socket.name == 'Normal' and opt.get('flat_recolor', True): nt0.links.remove(l)

# 1. pick the objects that make up the model
keep_cols = opt.get('keep_cols'); drop_cols = opt.get('drop_cols', []); drop_names = opt.get('drop_names', []); keep_names = opt.get('keep_names')
for o in list(bpy.data.objects):
    cols = [c.name for c in o.users_collection]
    bad = o.type not in ('MESH', 'CURVE', 'FONT', 'SURFACE', 'META')
    if keep_cols and not any(c in keep_cols for c in cols): bad = True
    if any(c in drop_cols for c in cols): bad = True
    if any(s.lower() in o.name.lower() for s in drop_names): bad = True
    if keep_names and not any(s.lower() in o.name.lower() for s in keep_names): bad = True
    if o.type == 'MESH' and len(o.data.polygons) == 0: bad = True
    if bad and o.type in ('MESH', 'CURVE', 'FONT', 'SURFACE', 'META'): drop(o)
for o in list(sc.objects):
    if o.type in ('MESH', 'CURVE', 'FONT', 'SURFACE', 'META'):
        o.hide_set(False); o.hide_viewport = False; o.hide_render = False
for c in bpy.data.collections: c.hide_viewport = False; c.hide_render = False
for lc in bpy.context.view_layer.layer_collection.children: lc.exclude = False

# 2. realise everything (modifiers, curves, instancing) into plain meshes and join them into HIGH
bpy.ops.object.select_all(action='DESELECT')
objs = [o for o in sc.objects if o.type in ('MESH', 'CURVE', 'FONT', 'SURFACE', 'META')]
for o in objs: o.select_set(True)
bpy.context.view_layer.objects.active = objs[0]
bpy.ops.object.convert(target='MESH')
objs = [o for o in sc.objects if o.type == 'MESH']
for o in objs:
    o.parent = None if False else o.parent
bpy.ops.object.select_all(action='DESELECT')
for o in objs: o.select_set(True)
bpy.context.view_layer.objects.active = objs[0]
bpy.ops.object.parent_clear(type='CLEAR_KEEP_TRANSFORM')
bpy.ops.object.join()
high = bpy.context.view_layer.objects.active; high.name = 'HIGH'
bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
if opt.get('drop_mats'):
    bm = bmesh.new(); bm.from_mesh(high.data)
    bad = {i for i, m in enumerate(high.data.materials) if m and m.name in opt['drop_mats']}
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.material_index in bad], context='FACES')
    bm.to_mesh(high.data); bm.free()
# give every material slot a node tree so the bake has something to read
for m in high.data.materials:
    if m and not m.use_nodes: m.use_nodes = True

# 3. normalise: optional height in metres, base on the ground, centred
import numpy as np
co = np.empty(len(high.data.vertices) * 3, dtype=np.float64); high.data.vertices.foreach_get('co', co); co = co.reshape(-1, 3)
lo, hi = np.percentile(co, 0.0, axis=0), np.percentile(co, 100.0, axis=0)
mn = mathutils.Vector(lo.tolist()); mx = mathutils.Vector(hi.tolist())
s = opt['height'] / (mx.z - mn.z) if opt.get('height') else opt.get('scale', 1.0)
high.data.transform(mathutils.Matrix.Translation(-mathutils.Vector(((mn.x + mx.x) / 2, (mn.y + mx.y) / 2, mn.z + opt.get('sink', 0.0) * (mx.z - mn.z)))))
high.data.transform(mathutils.Matrix.Scale(s, 4))
high.location = (0, 0, 0)
print('HIGH faces', len(high.data.polygons), 'size', tuple(round((mx[i] - mn[i]) * s, 2) for i in range(3)))

if opt.get('nobake'):
    for im in bpy.data.images:
        if im.size[0] > opt.get('tex', 1024): im.scale(opt.get('tex', 1024), max(1, int(im.size[1] * opt.get('tex', 1024) / im.size[0])))
    for o in list(sc.objects):
        if o != high: drop(o)
    high.name = opt.get('name', 'Model')
    bpy.ops.object.select_all(action='DESELECT'); high.select_set(True); bpy.context.view_layer.objects.active = high
    bpy.ops.object.shade_smooth()
    try: bpy.ops.object.shade_auto_smooth(angle=math.radians(35))
    except Exception: pass
    bpy.ops.export_scene.gltf(filepath=out, export_format='GLB', export_image_format='JPEG', export_jpeg_quality=88, export_apply=True, export_yup=True)
    print('EXPORTED', out, os.path.getsize(out)); sys.exit(0)

# 4. LOW: copy, weld, decimate to the face budget, fresh UVs
low = high.copy(); low.data = high.data.copy(); low.name = 'LOW'; sc.collection.objects.link(low)
bpy.ops.object.select_all(action='DESELECT'); low.select_set(True); bpy.context.view_layer.objects.active = low
bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.select_all(action='SELECT')
bpy.ops.mesh.remove_doubles(threshold=opt.get('weld', 0.002) * max(1.0, s))
bpy.ops.object.mode_set(mode='OBJECT')
target = opt.get('faces', 8000)
if len(low.data.polygons) > target:
    if opt.get('planar', 0):
        d = low.modifiers.new('dp', 'DECIMATE'); d.decimate_type = 'DISSOLVE'; d.angle_limit = math.radians(opt['planar']); bpy.ops.object.modifier_apply(modifier='dp')
    if len(low.data.polygons) > target:
        d = low.modifiers.new('dc', 'DECIMATE'); d.ratio = target / len(low.data.polygons); d.use_collapse_triangulate = True
        bpy.ops.object.modifier_apply(modifier='dc')
if opt.get('footprint'):
    # drop loose bits whose centre lies outside the main hull's footprint (stray clips, shackles, guide objects)
    import numpy as np
    bm = bmesh.new(); bm.from_mesh(low.data); bm.faces.ensure_lookup_table()
    seen = set(); islands = []
    for f in bm.faces:
        if f.index in seen: continue
        stack = [f]; isl = []; seen.add(f.index)
        while stack:
            g = stack.pop(); isl.append(g)
            for e in g.edges:
                for h in e.link_faces:
                    if h.index not in seen: seen.add(h.index); stack.append(h)
        islands.append(isl)
    big = max(islands, key=lambda i: sum(f.calc_area() for f in i))
    pts = np.array([v.co[:] for f in big for v in f.verts]); lo = pts.min(0) - opt['footprint']; hi = pts.max(0) + opt['footprint']
    kill = []
    for isl in islands:
        c = np.array([v.co[:] for f in isl for v in f.verts]).mean(0)
        if c[0] < lo[0] or c[0] > hi[0] or c[1] < lo[1] or c[1] > hi[1]: kill.extend(isl)
    bmesh.ops.delete(bm, geom=kill, context='FACES'); bm.to_mesh(low.data); bm.free()
    print('footprint dropped faces', len(kill))
print('LOW faces', len(low.data.polygons))
while low.data.uv_layers: low.data.uv_layers.remove(low.data.uv_layers[0])
low.data.uv_layers.new(name='UVMap')
bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.select_all(action='SELECT')
bpy.ops.uv.smart_project(angle_limit=math.radians(60), island_margin=0.004, area_weight=0.0, scale_to_bounds=False)
bpy.ops.uv.pack_islands(margin=0.003, rotate=True)
bpy.ops.object.mode_set(mode='OBJECT')
bpy.ops.object.shade_smooth()
try: bpy.ops.object.shade_auto_smooth(angle=math.radians(40))
except Exception: pass

# 5. bake HIGH -> LOW
T = opt.get('tex', 2048)
sc.render.engine = 'CYCLES'; sc.cycles.device = 'CPU'; sc.cycles.samples = opt.get('samples', 4)
sc.render.bake.use_selected_to_active = True
size = max(mx[i] - mn[i] for i in range(3)) * s
sc.render.bake.cage_extrusion = opt.get('cage', 0.012) * size; sc.render.bake.max_ray_distance = opt.get('ray', 0.03) * size
sc.render.bake.margin = 6
lmat = bpy.data.materials.new('baked'); lmat.use_nodes = True; low.data.materials.clear(); low.data.materials.append(lmat)
nt = lmat.node_tree; bsdf = nt.nodes['Principled BSDF']
imgs = {}
def bake(kind, colorspace):
    img = bpy.data.images.new(f'{kind}', T, T, alpha=False, float_buffer=False); img.colorspace_settings.name = colorspace
    n = nt.nodes.new('ShaderNodeTexImage'); n.image = img
    for x in nt.nodes: x.select = False
    n.select = True; nt.nodes.active = n
    bpy.ops.object.select_all(action='DESELECT'); high.select_set(True); low.select_set(True); bpy.context.view_layer.objects.active = low
    kw = {}
    if kind == 'DIFFUSE': sc.render.bake.use_pass_direct = False; sc.render.bake.use_pass_indirect = False; sc.render.bake.use_pass_color = True
    bpy.ops.object.bake(type=kind)
    imgs[kind] = (img, n)
    print('baked', kind, flush=True)
bake('DIFFUSE', 'sRGB')
bake('NORMAL', 'Non-Color')
if opt.get('rough_bake', True): bake('ROUGHNESS', 'Non-Color')
img, n = imgs['DIFFUSE']; nt.links.new(n.outputs['Color'], bsdf.inputs['Base Color'])
img, n = imgs['NORMAL']; nm = nt.nodes.new('ShaderNodeNormalMap'); nt.links.new(n.outputs['Color'], nm.inputs['Color']); nt.links.new(nm.outputs['Normal'], bsdf.inputs['Normal'])
if 'ROUGHNESS' in imgs: img, n = imgs['ROUGHNESS']; nt.links.new(n.outputs['Color'], bsdf.inputs['Roughness'])
else: bsdf.inputs['Roughness'].default_value = opt.get('rough', 0.7)
bsdf.inputs['Metallic'].default_value = opt.get('metal', 0.0)

# 6. export LOW alone; images go into the GLB as JPEG
drop(high)
for o in list(sc.objects):
    if o != low: drop(o)
low.name = opt.get('name', 'Model')
for k, (img, n) in imgs.items():
    img.file_format = 'JPEG'; p = f'/tmp/bake_{os.getpid()}_{k}.jpg'; img.filepath_raw = p; img.save(); img.filepath = p
bpy.ops.export_scene.gltf(filepath=out, export_format='GLB', use_selection=False, export_image_format='JPEG', export_jpeg_quality=88,
                          export_apply=True, export_yup=True)
print('EXPORTED', out, os.path.getsize(out))
