# Copies a GLB with its base-colour texture hue-shifted / re-saturated: recolor_glb.py in.glb out.glb hue_deg sat_mul val_mul
import io, json, struct, sys
from PIL import Image
import numpy as np
src, dst, hue, sat, val = sys.argv[1], sys.argv[2], float(sys.argv[3]), float(sys.argv[4]), float(sys.argv[5])
b = open(src, 'rb').read(); jl = struct.unpack('<I', b[12:16])[0]; j = json.loads(b[20:20 + jl])
bl = struct.unpack('<I', b[20 + jl:24 + jl])[0]; blob = bytearray(b[28 + jl:28 + jl + bl])
base_tex = j['materials'][0]['pbrMetallicRoughness']['baseColorTexture']['index']; img_i = j['textures'][base_tex]['source']
bv = j['bufferViews'][j['images'][img_i]['bufferView']]; o = bv.get('byteOffset', 0)
im = Image.open(io.BytesIO(bytes(blob[o:o + bv['byteLength']]))).convert('RGB')
hsv = np.array(im.convert('HSV')).astype(np.float32)
# only the paint moves: pixels whose hue is near the source paint colour (blue, ~215 deg); rust and stencils stay as they are
h = hsv[..., 0] / 255 * 360; d = np.minimum(np.abs(h - 215), 360 - np.abs(h - 215)); w = np.clip(1 - (d - 25) / 20, 0, 1) * np.clip(hsv[..., 1] / 60, 0, 1)
hsv[..., 0] = np.where(w > 0.5, (hsv[..., 0] + hue / 360 * 255) % 255, hsv[..., 0])
hsv[..., 1] = hsv[..., 1] * (1 - w) + np.clip(hsv[..., 1] * sat, 0, 255) * w; hsv[..., 2] = hsv[..., 2] * (1 - w) + np.clip(hsv[..., 2] * val, 0, 255) * w
out = io.BytesIO(); Image.fromarray(hsv.astype(np.uint8), 'HSV').convert('RGB').save(out, 'JPEG', quality=88); new = out.getvalue()
# rebuild the binary chunk with the new image at the end
start = len(blob); blob += new
while len(blob) % 4: blob += b'\0'
j['bufferViews'].append({'buffer': 0, 'byteOffset': start, 'byteLength': len(new)})
j['images'][img_i] = {'bufferView': len(j['bufferViews']) - 1, 'mimeType': 'image/jpeg'}
j['buffers'][0]['byteLength'] = len(blob)
js = json.dumps(j).encode()
while len(js) % 4: js += b' '
outb = struct.pack('<III', 0x46546C67, 2, 12 + 8 + len(js) + 8 + len(blob)) + struct.pack('<II', len(js), 0x4E4F534A) + js + struct.pack('<II', len(blob), 0x004E4942) + bytes(blob)
open(dst, 'wb').write(outb); print('wrote', dst)
