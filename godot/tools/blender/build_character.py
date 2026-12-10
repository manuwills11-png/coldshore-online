# Builds a story character with MPFB (MakeHuman CC0 assets) and exports a game-ready GLB:
#   python3 -I build_character.py -- <spec.json> <out.glb> <old_character.glb for animations>
# spec: {"name","macros":{gender,age,muscle,weight,height,proportions,caucasian,african,asian},
#        "targets":{"nose/nose-volume-incr": 0.3, ...}, "skin", "eyes", "eyebrows", "eyelashes", "hair", "clothes":[...]}
import bpy, sys, os, json, math, shutil, importlib, glob
from mathutils import Matrix, Quaternion, Vector
a = sys.argv[sys.argv.index('--') + 1:]
spec = json.load(open(a[0])); OUT = a[1]; OLD = a[2] if len(a) > 2 else None
FACEUNITS = '/tmp/mpfbuser/data/targets/faceunits'

addons = bpy.utils.user_resource('SCRIPTS', path="addons", create=True)
sys.path.append(addons); bpy.utils.refresh_script_paths()
bpy.ops.preferences.addon_enable(module='mpfb')
def imp(mod, key): return getattr(importlib.import_module('mpfb.' + mod), key)
HumanService = imp('services.humanservice', 'HumanService'); TargetService = imp('services.targetservice', 'TargetService')
AssetService = imp('services.assetservice', 'AssetService'); HumanObjectProperties = imp('entities.objectproperties', 'HumanObjectProperties')
ExportService = imp('services.exportservice', 'ExportService'); ObjectService = imp('services.objectservice', 'ObjectService')
LocationService = imp('services.locationservice', 'LocationService')

for o in list(bpy.data.objects): bpy.data.objects.remove(o, do_unlink=True)

# ---- 1. body
body = HumanService.create_human()
for k, v in spec.get('macros', {}).items(): HumanObjectProperties.set_value(k, v, entity_reference=body)
TargetService.reapply_macro_details(body)
troot = LocationService.get_mpfb_data('targets')
for t, w in spec.get('targets', {}).items():
    TargetService.load_target(body, os.path.join(troot, t + '.target.gz'), weight=w)
HumanService.set_character_skin(AssetService.find_asset_absolute_path(spec['skin'] + '.mhmat', asset_subdir='skins'), body, skin_type='GAMEENGINE')
HumanService.add_builtin_rig(body, 'game_engine')
rig = body.parent
parts = [('eyes', 'low-poly.mhclo', 'Eyes'), ('eyebrows', spec.get('eyebrows', 'eyebrow001') + '.mhclo', 'Eyebrows'),
         ('eyelashes', spec.get('eyelashes', 'eyelashes01') + '.mhclo', 'Eyelashes'), ('teeth', 'teeth_base.mhclo', 'Teeth'),
         ('tongue', 'tongue01.mhclo', 'Tongue')]
if spec.get('hair'): parts.append(('hair', spec['hair'] + '.mhclo', 'Hair'))
for c in spec.get('clothes', []): parts.append(('clothes', c + '.mhclo', 'Clothes'))
for sub, fn, kind in parts:
    p = AssetService.find_asset_absolute_path(fn, asset_subdir=sub)
    if p is None: print('MISSING', sub, fn); continue
    HumanService.add_mhclo_asset(p, body, asset_type=kind, material_type='GAMEENGINE')
if spec.get('eye_color'):
    em = AssetService.find_asset_absolute_path(spec['eye_color'] + '.mhmat', asset_subdir='eyes/materials')
    eyes = [o for o in rig.children if 'eye' in o.name.lower() and 'brow' not in o.name.lower() and 'lash' not in o.name.lower()]
    if em and eyes:
        try: imp('services.materialservice', 'MaterialService').create_and_assign_material_from_mhmat if False else None
        except Exception: pass
print('BUILT objects', [o.name for o in rig.children])

# ---- 2. bake: copy for export, apply subdivision/masks (clothes hide the body under them), drop helper geometry
root = ExportService.create_character_copy(body, name_suffix='_x')
xbody = ObjectService.find_object_of_type_amongst_nearest_relatives(root, 'Basemesh')
ExportService.bake_modifiers_remove_helpers(xbody, bake_masks=True, bake_subdiv=False, remove_helpers=True, also_proxy=True)
for o in list(bpy.data.objects):
    if o.name.endswith('_x') or o == root or (o.parent == root): continue
    bpy.data.objects.remove(o, do_unlink=True)
rig = root if root.type == 'ARMATURE' else next(o for o in bpy.data.objects if o.type == 'ARMATURE')
meshes = [o for o in bpy.data.objects if o.type == 'MESH']
body = xbody
print('EXPORT SET', rig.name, [m.name for m in meshes])

def collapse_shape_keys(o):
    # freeze the modelling targets into the mesh so only face shapes remain as morphs
    if not o.data.shape_keys: return
    bpy.context.view_layer.objects.active = o; o.select_set(True)
    o.shape_key_add(name='__mix', from_mix=True)
    kb = o.data.shape_keys.key_blocks
    co = [0.0] * (len(o.data.vertices) * 3); kb['__mix'].data.foreach_get('co', co)
    o.shape_key_clear(); o.data.vertices.foreach_set('co', co); o.data.update()
for m in meshes: collapse_shape_keys(m)

# heavy accessories (the boots are 30k triangles) are decimated; nothing that deforms with the face is touched
for m in meshes:
    if len(m.data.polygons) > 9000 and m != body and not m.data.shape_keys:
        bpy.ops.object.select_all(action='DESELECT'); m.select_set(True); bpy.context.view_layer.objects.active = m
        d = m.modifiers.new('dec', 'DECIMATE'); d.ratio = 6000 / len(m.data.polygons); bpy.ops.object.modifier_apply(modifier='dec')
        print('DECIMATED', m.name, len(m.data.polygons))

# ---- 3. ARKit face shapes on the body, carried over to lashes/brows/teeth/tongue/eyes with a surface deform bind
fu = sorted(glob.glob(os.path.join(FACEUNITS, '*.target')))
body.shape_key_add(name='Basis', from_mix=False)
for f in fu:
    TargetService.load_target(body, f, weight=0.0, name=os.path.basename(f)[:-7])
names = [os.path.basename(f)[:-7] for f in fu]
print('FACE SHAPES', len(names))
followers = [m for m in meshes if m != body and any(k in m.name.lower() for k in ('lash', 'brow', 'teeth', 'tongue'))]
for m in followers:
    bpy.ops.object.select_all(action='DESELECT'); m.select_set(True); bpy.context.view_layer.objects.active = m
    sd = m.modifiers.new('sd', 'SURFACE_DEFORM'); sd.target = body
    bpy.ops.object.surfacedeform_bind(modifier='sd')
    m.shape_key_add(name='Basis', from_mix=False)
    for n in names:
        for kb in body.data.shape_keys.key_blocks: kb.value = 0.0
        body.data.shape_keys.key_blocks[n].value = 1.0
        bpy.context.view_layer.update()
        bpy.ops.object.modifier_apply_as_shapekey(modifier='sd', keep_modifier=True)
        m.data.shape_keys.key_blocks[-1].name = n
    m.modifiers.remove(m.modifiers['sd'])
for kb in body.data.shape_keys.key_blocks: kb.value = 0.0

# ---- 4. animations: retarget the old rig's clips onto the game_engine skeleton (rotation deltas in armature space)
MAP = {'Hips': 'pelvis', 'Spine': 'spine_01', 'Chest': 'spine_03', 'Neck': 'neck_01', 'Head': 'head',
       'Shoulder.L': 'clavicle_l', 'UpperArm.L': 'upperarm_l', 'LowerArm.L': 'lowerarm_l', 'Hand.L': 'hand_l',
       'Shoulder.R': 'clavicle_r', 'UpperArm.R': 'upperarm_r', 'LowerArm.R': 'lowerarm_r', 'Hand.R': 'hand_r',
       'UpperLeg.L': 'thigh_l', 'LowerLeg.L': 'calf_l', 'Foot.L': 'foot_l', 'UpperLeg.R': 'thigh_r', 'LowerLeg.R': 'calf_r', 'Foot.R': 'foot_r'}
CURL = {'index': 0.22, 'middle': 0.28, 'ring': 0.34, 'pinky': 0.4, 'thumb': 0.12}
if OLD:
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=OLD)
    new_objs = set(bpy.data.objects) - before
    src = next(o for o in new_objs if o.type == 'ARMATURE')
    src.matrix_world = Matrix.Identity(4); rig.matrix_world = Matrix.Identity(4)
    bpy.context.view_layer.update()
    def height(arm, head, foot):
        return (arm.data.bones[head].head_local - arm.data.bones[foot].head_local).length
    ratio = height(rig, 'head', 'foot_l') / max(height(src, 'Head', 'Foot.L'), 1e-4)
    order = [b.name for b in rig.data.bones]          # parents come before children
    inv = {v: k for k, v in MAP.items()}
    acts = [ac for ac in bpy.data.actions if any(fc.data_path.startswith('pose.bones') for fc in ac.fcurves)] if hasattr(bpy.data.actions[0], 'fcurves') else list(bpy.data.actions)
    src_actions = list(bpy.data.actions)
    for ac in src_actions: ac.name = 'SRC_' + ac.name
    print('SOURCE ACTIONS', [x.name for x in src_actions], 'ratio', round(ratio, 3))
    rig.animation_data_create(); src.animation_data_create()
    for t in src.animation_data.nla_tracks: t.mute = True
    for pb in rig.pose.bones: pb.rotation_mode = 'QUATERNION'
    made = []
    for act in src_actions:
        clip = act.name[4:] if act.name.startswith('SRC_') else act.name
        clip = {k.lower(): k for k in ['Idle', 'Walk', 'Run', 'Aim', 'Fire', 'Talk', 'Sit', 'Wave', 'HitReact', 'Down', 'Heal']}.get(clip.lower().split('.')[0], None)
        if clip is None or clip in made: continue
        src.animation_data.action = act
        try:
            slot = act.slots[0] if hasattr(act, 'slots') and len(act.slots) else None
            if slot: src.animation_data.action_slot = slot
        except Exception: pass
        f0, f1 = int(act.frame_range[0]), int(act.frame_range[1])
        if clip == 'Walk':
            for ff in (f0, f0 + 7):
                bpy.context.scene.frame_set(ff); print('DBG', ff, src.animation_data.action.name, src.animation_data.action_slot, [round(x, 3) for x in src.pose.bones['UpperLeg.L'].matrix.to_euler()], flush=True)
        rig.animation_data.action = None
        samples = {}                                   # bone -> [(frame, quat, loc)]
        for f in range(f0, f1 + 1):
            bpy.context.scene.frame_set(f)
            for pb in rig.pose.bones: pb.rotation_quaternion = (1, 0, 0, 0); pb.location = (0, 0, 0)
            bpy.context.view_layer.update()
            for bn in order:
                pb = rig.pose.bones[bn]
                if bn in inv and inv[bn] in src.pose.bones:
                    sp = src.pose.bones[inv[bn]]
                    d = sp.matrix.to_quaternion() @ sp.bone.matrix_local.to_quaternion().inverted()
                    rot = d @ pb.bone.matrix_local.to_quaternion()
                    loc = pb.matrix.to_translation()
                    if bn == 'pelvis':
                        loc = pb.bone.matrix_local.to_translation() + (sp.matrix.to_translation() - sp.bone.matrix_local.to_translation()) * ratio
                    pb.matrix = Matrix.LocRotScale(loc, rot, Vector((1, 1, 1)))
                    bpy.context.view_layer.update()
                    samples.setdefault(bn, []).append((f, pb.rotation_quaternion.copy(), pb.location.copy()))
                else:
                    fam = next((k for k in CURL if bn.startswith(k)), None)
                    if fam:
                        q = Quaternion((1, 0, 0), CURL[fam] * (0.6 if bn.endswith(('01_l', '01_r')) else 1.0))
                        pb.rotation_quaternion = q; bpy.context.view_layer.update()
                        samples.setdefault(bn, []).append((f, q, Vector((0, 0, 0))))
        new = bpy.data.actions.new(clip); rig.animation_data.action = new
        for bn, rows in samples.items():
            pb = rig.pose.bones[bn]
            prev = None
            for (f, q, l) in rows:
                if prev is not None and prev.dot(q) < 0: q = -q           # keep quaternions on one hemisphere
                prev = q
                pb.rotation_quaternion = q; pb.keyframe_insert('rotation_quaternion', frame=f)
                if bn == 'pelvis': pb.location = l; pb.keyframe_insert('location', frame=f)
        if clip == 'Walk':
            th = samples.get('thigh_l', [])
            print('DBGS', len(th), [tuple(round(x, 3) for x in r[1]) for r in th[:3]], flush=True)
            try:
                fcs = new.layers[0].strips[0].channelbags[0].fcurves if hasattr(new, 'layers') and len(new.layers) else new.fcurves
            except Exception: fcs = []
            for fc in fcs:
                if 'thigh_l' in fc.data_path: print('DBGF', fc.data_path, fc.array_index, len(fc.keyframe_points), round(min(k.co[1] for k in fc.keyframe_points), 3), round(max(k.co[1] for k in fc.keyframe_points), 3), flush=True)
        rig.animation_data.action = None
        new.use_fake_user = True; made.append(clip)
        print('RETARGETED', clip, f1 - f0 + 1, 'frames', flush=True)
    for o in new_objs: bpy.data.objects.remove(o, do_unlink=True)
    for act in src_actions:
        if act.name not in made: bpy.data.actions.remove(act)
    rig.animation_data.action = None
    for ac in list(bpy.data.actions):
        if ac.name not in made: bpy.data.actions.remove(ac)
    for clip in made:
        act = bpy.data.actions[clip]
        tr = rig.animation_data.nla_tracks.new(); tr.name = clip
        st = tr.strips.new(clip, int(act.frame_range[0]), act); st.name = clip
        try:
            if len(act.slots): st.action_slot = act.slots[0]
        except Exception as e: print('slot', e)
        print('STRIP', clip, st.action_slot if hasattr(st, 'action_slot') else '-', [s_.identifier for s_ in act.slots])

# ---- 5. export
rig.name = 'Armature'; body.name = 'Body_' + spec['name']
bpy.ops.object.select_all(action='DESELECT')
for o in bpy.data.objects: o.select_set(o == rig or o.parent == rig)
bpy.ops.export_scene.gltf(filepath=OUT, export_format='GLB', use_selection=True, export_image_format='AUTO',
                          export_animations=True, export_animation_mode='NLA_TRACKS', export_force_sampling=True, export_morph=True, export_morph_normal=False,
                          export_skins=True, export_yup=True, export_apply=False)
print('EXPORTED', OUT, os.path.getsize(OUT))
