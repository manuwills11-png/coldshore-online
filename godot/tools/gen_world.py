# Generates the phase-1 slice of Calder County: a 1 km square around Greywater.
#   terrain/height.bin   float32 1024x1024, metres, 1 m per pixel, x east / z south, centred on 0,0
#   terrain/control.bin  uint32 1024x1024 Terrain3D control map (texture ids, blend, autoshader bit)
#   terrain/layout.json  roads, houses, props, trees, cars, zombie spawns, player start
# Heights come from FastNoiseLite (the PDF's repo 9) through pyfastnoiselite.
import json, math, os, random, sys
import numpy as np
from pyfastnoiselite.pyfastnoiselite import FastNoiseLite, NoiseType, FractalType

N = 1024; HALF = N // 2; TOWN_H = 8.0; SEA = 0.0
OUT = os.path.join(os.path.dirname(__file__), '..', 'terrain')
os.makedirs(OUT, exist_ok=True)
rng = random.Random(1983)

def noise(seed, freq, octaves=5, kind=NoiseType.NoiseType_OpenSimplex2, frac=FractalType.FractalType_FBm):
    n = FastNoiseLite(seed); n.noise_type = kind; n.fractal_type = frac; n.fractal_octaves = octaves; n.frequency = freq
    return n

xs = np.arange(N, dtype=np.float32) - HALF
X, Z = np.meshgrid(xs, xs)                      # X[z, x]
coords = np.array([X.ravel(), Z.ravel()], dtype=np.float32)
def field(n): return n.gen_from_coords(coords).reshape(N, N)

hills = field(noise(11, .0024, 5))                           # -1..1 rolling hills
ridge = field(noise(12, .0035, 3)) * .5 + .5
detail = field(noise(13, .025, 3))
warp = field(noise(14, .01, 2))

def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)

dist_town = np.sqrt((X * .9) ** 2 + (Z * 1.25) ** 2)
far = smooth(170, 420, dist_town + warp * 40)
h = TOWN_H + (hills * .5 + .5) * 30 * far + ridge ** 2 * 18 * far ** 2 + detail * (.3 + 1.2 * far)

# Coast to the east: beach, then sea floor.
coast_x = 300 + warp * 35
c = smooth(coast_x - 60, coast_x + 80, X)
h = h * (1 - c) + (-9.0) * c

# Roads (polylines in metres). Main street runs west-east through town to the harbour; a cross street runs north-south.
ROADS = [
    {'name': 'Main St', 'w': 9.0, 'pts': [[-512, 6], [-380, -10], [-260, 0], [-120, 0], [0, 0], [140, 0], [250, 4], [300, 8]]},
    {'name': 'Hollow Rd', 'w': 7.0, 'pts': [[0, -300], [0, -150], [0, 0], [0, 150], [-20, 260], [-90, 512]]},
    {'name': 'Bay Ln', 'w': 6.0, 'pts': [[140, 0], [150, 90], [190, 160]]},
    {'name': 'Mill Rd', 'w': 6.0, 'pts': [[-120, 0], [-130, -110], [-170, -200]]},
]

def seg_dist(px, pz, a, b):
    ax, az = a; bx, bz = b; dx, dz = bx - ax, bz - az; L2 = dx * dx + dz * dz
    t = np.clip(((px - ax) * dx + (pz - az) * dz) / L2, 0, 1)
    return np.sqrt((px - ax - t * dx) ** 2 + (pz - az - t * dz) ** 2), t

def hsample(x, z):
    i = int(np.clip(round(z + HALF), 0, N - 1)); j = int(np.clip(round(x + HALF), 0, N - 1)); return float(h[i, j])

road_mask = np.zeros((N, N), np.float32); road_core = np.zeros((N, N), bool)
for r in ROADS:
    pts = r['pts']
    # Road height: terrain smoothed along the road so it can climb hills without kinks.
    dense = []
    for a, b in zip(pts, pts[1:]):
        L = math.dist(a, b); n = max(2, int(L / 4))
        for k in range(n): t = k / n; dense.append([a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t])
    dense.append(pts[-1])
    hs = np.array([hsample(x, z) for x, z in dense])
    k = 9; pad = np.pad(hs, k, mode='edge'); hs = np.convolve(pad, np.ones(2 * k + 1) / (2 * k + 1), 'same')[k:-k]
    hs = np.maximum(hs, 1.2)
    r['dense'] = [[round(x, 2), round(float(y), 3), round(z, 2)] for (x, z), y in zip(dense, hs)]
    for (a, ha), (b, hb) in zip(zip(dense, hs), zip(dense[1:], hs[1:])):
        x0, x1 = min(a[0], b[0]) - 30, max(a[0], b[0]) + 30; z0, z1 = min(a[1], b[1]) - 30, max(a[1], b[1]) + 30
        j0, j1 = int(max(0, x0 + HALF)), int(min(N, x1 + HALF)); i0, i1 = int(max(0, z0 + HALF)), int(min(N, z1 + HALF))
        if j0 >= j1 or i0 >= i1: continue
        px = X[i0:i1, j0:j1]; pz = Z[i0:i1, j0:j1]
        d, t = seg_dist(px, pz, a, b); rh = ha + (hb - ha) * t
        w = r['w'] / 2; m = 1 - smooth(w + 1.0, w + 14, d)          # shoulders blend into the land
        sub = h[i0:i1, j0:j1]; old = road_mask[i0:i1, j0:j1]
        upd = m > old
        sub[upd] = (sub * (1 - m) + (rh - .08) * m)[upd]
        road_mask[i0:i1, j0:j1] = np.maximum(old, m)
        road_core[i0:i1, j0:j1] |= d < w + .6

# ----- layout: houses along the streets, a checkpoint, cars, props, trees, zombies
layout = {'roads': [{'name': r['name'], 'w': r['w'], 'pts': r['dense']} for r in ROADS], 'items': [], 'zombies': [], 'pads': []}
occupied = []
def free(x, z, r):
    for ox, oz, orad in occupied:
        if (x - ox) ** 2 + (z - oz) ** 2 < (r + orad) ** 2: return False
    for rd in ROADS:
        for a, b in zip(rd['pts'], rd['pts'][1:]):
            d, _ = seg_dist(np.array([x]), np.array([z]), a, b)
            if d[0] < rd['w'] / 2 + r + 1.5: return False
    return True
def flatten_pad(x, z, hw, hd, rot, y=None):
    # Level the ground under a building so it doesn't float or sink.
    y = hsample(x, z) if y is None else y
    R = max(hw, hd) + 6
    i0, i1 = int(max(0, z - R + HALF)), int(min(N, z + R + HALF)); j0, j1 = int(max(0, x - R + HALF)), int(min(N, x + R + HALF))
    px = X[i0:i1, j0:j1] - x; pz = Z[i0:i1, j0:j1] - z
    c, s = math.cos(rot), math.sin(rot); lx = px * c - pz * s; lz = px * s + pz * c
    dd = np.maximum(np.abs(lx) - hw, 0) ** 2 + np.maximum(np.abs(lz) - hd, 0) ** 2
    m = 1 - smooth(0.0, 5.0, np.sqrt(dd))
    sub = h[i0:i1, j0:j1]; sub[:] = sub * (1 - m) + y * m
    layout['pads'].append([round(x, 2), round(z, 2), hw, hd, round(rot, 4)])
    return y
def add(kind, src, x, z, rot=0.0, coll='box', y=None, extra=None):
    it = {'kind': kind, 'src': src, 'p': [round(x, 2), round(y if y is not None else hsample(x, z), 3), round(z, 2)], 'r': round(rot, 4), 'c': coll}
    if extra: it.update(extra)
    layout['items'].append(it); return it

HOUSES = {'FH_h1': (6.2, 4.1), 'FH_h2': (4.4, 4.2), 'FH_h3': (4.4, 3.2), 'FH_h4': (3.5, 3.8), 'FH_h5': (3.2, 3.6), 'FH_h6': (3.0, 3.4)}
# The Hartwell house: the one house you can walk through, by the crossroads.
vx, vz = 34.0, -36.0
y = flatten_pad(vx + -5.8, vz + -7.3, 19, 19, 0.0); add('house', 'vic:VIC_house', vx, vz, 0.0, 'trimesh', y)
occupied.append((vx - 5.8, vz - 7.3, 22))
for rd in ROADS[:2]:
    pts = rd['pts']
    for a, b in zip(pts, pts[1:]):
        L = math.dist(a, b); dx, dz = (b[0] - a[0]) / L, (b[1] - a[1]) / L; nx, nz = -dz, dx
        s = 10.0
        while s < L - 10:
            for side in (-1, 1):
                if rng.random() < .22: continue
                name = rng.choice(list(HOUSES)); hw, hd = HOUSES[name]
                off = rd['w'] / 2 + 6 + hd + rng.uniform(0, 3)
                x = a[0] + dx * s + nx * off * side; z = a[1] + dz * s + nz * off * side
                if abs(x) > 260 or abs(z) > 230: continue
                if not free(x, z, max(hw, hd) + 1.5): continue
                rot = math.atan2(-nx * side, -nz * side)      # front faces the street
                y = flatten_pad(x, z, hw + 1, hd + 1, -rot)
                add('house', 'kit3:' + name, x, z, rot, 'box', y)
                occupied.append((x, z, max(hw, hd) + 1))
                # a few yard things
                if rng.random() < .5:
                    px_, pz_ = x - nx * side * (hd + 2.5) + dx * rng.uniform(-hw, hw), z - nz * side * (hd + 2.5) + dz * rng.uniform(-hw, hw)
                    add('prop', rng.choice(['kit:Bin', 'kit:Mailbox', 'props:HP_bags', 'kit2:HK_barrel', 'props:HP_tires']), px_, pz_, rng.uniform(0, 6.28), 'box')
            s += rng.uniform(17, 24)

# Checkpoint Bravo on Main St, west of town.
cx = -250
for k in range(-3, 4):
    if k == 0: continue
    add('prop', 'kit3:MK_hesco', cx, k * 1.9 + (0 if abs(k) > 1 else 0) + (6 if k > 0 else -6), 0, 'box')
for k in (-1, 1): add('prop', 'kit3:MK_barrier_w', cx + 6, k * 2.2, 0, 'box')
add('prop', 'kit3:MK_flood', cx - 10, -14, .4, 'box'); add('prop', 'kit3:MK_flood', cx - 10, 14, -.4, 'box')
add('prop', 'kit3:MK_gen', cx - 14, -10, 0, 'box')
for k in range(3): add('prop', 'props:HP_tent', cx - 30 - k * 15, -26, 0, 'box', extra={'scale': .55})
for k in range(4): add('prop', 'kit3:MK_sandbags', cx - 4, -10 - k * 2.4, 1.57, 'box')
occupied.append((cx - 25, -20, 30))

# Abandoned cars on the streets, some crashed at angles.
CARS = ['car:Car', 'car:Car_hatch', 'car:Car_suv', 'car:Car_van', 'car:Car_pickup', 'car:Car_police', 'car:Car_ambulance', 'veh_gls:Car_gls', 'veh_s10:Car_s10']
for rd in ROADS:
    for x, y, z in rd['dense'][::7]:
        if abs(x) > 300 or abs(z) > 300 or rng.random() > .3: continue
        a = rng.uniform(0, 6.28); off = rng.uniform(-rd['w'] / 3, rd['w'] / 3)
        add('car', rng.choice(CARS), x + off, z + rng.uniform(-2, 2), a, 'box', extra={'tint': rng.random()})
# Physics props (Jolt): crates and barrels you can knock around; red barrels explode.
for k in range(46):
    for _ in range(30):
        x, z = rng.uniform(-200, 200), rng.uniform(-160, 160)
        if free(x, z, 1.2): break
    kind = rng.random()
    if kind < .38: add('rigid', 'kit2:HK_barrel', x, z, rng.uniform(0, 6), 'rigid', extra={'explosive': rng.random() < .45, 'mass': 60})
    elif kind < .7: add('rigid', 'kit3:MK_case', x, z, rng.uniform(0, 6), 'rigid', extra={'mass': 25})
    else: add('rigid', 'kit3:MK_ammo', x, z, rng.uniform(0, 6), 'rigid', extra={'mass': 12, 'loot': 'ammo'})
# Street furniture.
for rd in ROADS[:2]:
    for x, y, z in rd['dense'][::10]:
        if abs(x) > 240 or abs(z) > 220: continue
        side = rng.choice((-1, 1))
        add('prop', 'props:HP_lampm', x, z + side * (rd['w'] / 2 + 1.2), 0 if side > 0 else 3.14, 'box', extra={'light': rng.random() < .25})
# Trees: forest outside town, by noise, never on roads or pads.
fn = noise(21, .012, 3)
TREES = ['trees:Pine', 'trees:PineS', 'trees:Oak', 'trees:Dead', 'trees2:Broad1', 'trees2:Broad2', 'trees2:Broad3', 'trees2:Broad4', 'trees2:Broad5', 'trees2:Broad6']
trees = []
for _ in range(9000):
    x, z = rng.uniform(-500, 300), rng.uniform(-500, 500)
    hv = hsample(x, z)
    if hv < 2.5: continue
    d = math.hypot(x * .9, z * 1.25)
    dens = fn.get_noise(x, z) * .5 + .5
    if d < 150 and rng.random() > .08: continue
    if rng.random() > dens * (1.2 if d > 220 else .45): continue
    i = int(np.clip(z + HALF, 0, N - 1)); j = int(np.clip(x + HALF, 0, N - 1))
    if road_mask[i, j] > .05: continue
    if not free(x, z, 2.5): continue
    src = rng.choice(TREES[:4] if hv > 30 else TREES)
    trees.append([src, round(x, 2), round(hv, 2), round(z, 2), round(rng.uniform(0, 6.28), 3), round(rng.uniform(.8, 1.25), 2)])
layout['trees'] = trees
for _ in range(1600):
    x, z = rng.uniform(-480, 290), rng.uniform(-480, 480)
    if hsample(x, z) < 2 or not free(x, z, 1): continue
    i = int(np.clip(z + HALF, 0, N - 1)); j = int(np.clip(x + HALF, 0, N - 1))
    if road_mask[i, j] > .05: continue
    trees.append([rng.choice(['trees:Bush', 'trees2:Shrub1', 'trees2:Shrub2', 'trees2:Shrub3']), round(x, 2), round(hsample(x, z), 2), round(z, 2), round(rng.uniform(0, 6.28), 3), round(rng.uniform(.6, 1.1), 2)])
# Zombies: groups in town and on the roads in.
for _ in range(70):
    gx, gz = rng.uniform(-230, 230), rng.uniform(-190, 190)
    for k in range(rng.randint(1, 4)):
        x, z = gx + rng.uniform(-6, 6), gz + rng.uniform(-6, 6)
        if free(x, z, .6): layout['zombies'].append([round(x, 2), round(hsample(x, z) + .1, 2), round(z, 2), rng.choice(['ZA', 'ZB', 'ZC', 'ZD'])])
layout['player'] = [-236.0, hsample(-236, 0) + 1.0, 0.0, -math.pi / 2]
layout['town_h'] = TOWN_H

# ----- control map: autoshader everywhere (grass, rock on slopes), painted road shoulders, town dirt, beach sand
def enc(base, over=0, blend=0, auto=False):
    return (base << 27) | (over << 22) | (blend << 14) | (1 if auto else 0)
ctrl = np.full((N, N), enc(0, 2, 0, True), np.uint32)
town = 1 - smooth(120, 240, dist_town + warp * 30)
dirtn = field(noise(31, .03, 3)) * .5 + .5
bl = np.clip(dirtn * town * 1.6 - .2, 0, 1)
m = town > .05
ctrl[m] = ((0 << 27) | (1 << 22) | ((bl[m] * 255).astype(np.uint32) << 14))
shoulder = (road_mask > .35) & ~road_core
b2 = np.clip((road_mask - .35) / .65, 0, 1)
ctrl[shoulder] = ((1 << 27) | (3 << 22) | ((b2[shoulder] * 200).astype(np.uint32) << 14))
ctrl[road_core] = enc(4, 1, 30)
sand = (h < 3.2) & (X > 150)
bs = np.clip((3.2 - h) / 2.2, 0, 1)
ctrl[sand] = ((0 << 27) | (5 << 22) | ((bs[sand] * 255).astype(np.uint32) << 14))
ctrl[(h < 1.0) & (X > 150)] = enc(5)

# mask.bin: one byte per metre for the Godot side (grass and scatter skip these): 0 ground, 1 road, 2 building pad, 3 beach/sea
mask = np.zeros((N, N), np.uint8)
mask[road_mask > .3] = 1
for x, z, hw, hd, rot in layout['pads']:
    R = max(hw, hd) + 1
    i0, i1 = int(max(0, z - R + HALF)), int(min(N, z + R + HALF)); j0, j1 = int(max(0, x - R + HALF)), int(min(N, x + R + HALF))
    px = X[i0:i1, j0:j1] - x; pz = Z[i0:i1, j0:j1] - z; c, s_ = math.cos(rot), math.sin(rot)
    lx = px * c - pz * s_; lz = px * s_ + pz * c
    sub = mask[i0:i1, j0:j1]; sub[(np.abs(lx) < hw + .5) & (np.abs(lz) < hd + .5)] = 2
mask[h < 2.5] = 3
mask.tofile(os.path.join(OUT, 'mask.bin'))
h.astype(np.float32).tofile(os.path.join(OUT, 'height.bin'))
ctrl.tofile(os.path.join(OUT, 'control.bin'))
json.dump(layout, open(os.path.join(OUT, 'layout.json'), 'w'), separators=(',', ':'))
print('height', float(h.min()), float(h.max()), 'items', len(layout['items']), 'trees', len(trees), 'zombies', len(layout['zombies']))
