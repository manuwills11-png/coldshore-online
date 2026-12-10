# Prints the axis-aligned bounds of each root node in a .glb (metres), so the layout script can place things on the ground.
import struct, json, sys, numpy as np
def load(p):
    b = open(p, 'rb').read(); l = struct.unpack('<I', b[12:16])[0]; return json.loads(b[20:20 + l])
def mat(n):
    if 'matrix' in n: return np.array(n['matrix']).reshape(4, 4).T
    t = np.eye(4); s = np.eye(4); r = np.eye(4)
    if 'translation' in n: t[:3, 3] = n['translation']
    if 'scale' in n: s = np.diag(list(n['scale']) + [1])
    if 'rotation' in n:
        x, y, z, w = n['rotation']
        r[:3, :3] = [[1-2*(y*y+z*z), 2*(x*y-z*w), 2*(x*z+y*w)], [2*(x*y+z*w), 1-2*(x*x+z*z), 2*(y*z-x*w)], [2*(x*z-y*w), 2*(y*z+x*w), 1-2*(x*x+y*y)]]
    return t @ r @ s
def bounds(j, idx, M, lo, hi):
    n = j['nodes'][idx]; M = M @ mat(n)
    if 'mesh' in n:
        for p in j['meshes'][n['mesh']]['primitives']:
            a = j['accessors'][p['attributes']['POSITION']]
            for cx in (a['min'][0], a['max'][0]):
                for cy in (a['min'][1], a['max'][1]):
                    for cz in (a['min'][2], a['max'][2]):
                        v = M @ np.array([cx, cy, cz, 1.0]); lo[:] = np.minimum(lo, v[:3]); hi[:] = np.maximum(hi, v[:3])
    for c in n.get('children', []): bounds(j, c, M, lo, hi)
def root_bounds(p):
    j = load(p); out = {}
    for i in j['scenes'][0]['nodes']:
        lo = np.full(3, 1e9); hi = np.full(3, -1e9); bounds(j, i, np.eye(4), lo, hi)
        out[j['nodes'][i].get('name')] = [round(float(x), 2) for x in list(lo) + list(hi)]
    return out
if __name__ == '__main__':
    for p in sys.argv[1:]:
        for k, v in root_bounds(p).items(): print(p.split('/')[-1], k, v)
