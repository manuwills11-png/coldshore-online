# Re-encodes every embedded image in a .glb as a plain baseline JPEG (or PNG when it has alpha).
# The web-game converter wrote some JPEGs that Godot's libjpeg-turbo loader rejects, which left models untextured.
import io, json, struct, sys
from PIL import Image

def fix(path):
    b = open(path, 'rb').read()
    jl = struct.unpack('<I', b[12:16])[0]; j = json.loads(b[20:20 + jl])
    bin0 = 20 + jl + 8; binlen = struct.unpack('<I', b[20 + jl:24 + jl])[0]; blob = b[bin0:bin0 + binlen]
    img_views = {}
    for im in j.get('images', []):
        if 'bufferView' not in im: continue
        bv = j['bufferViews'][im['bufferView']]; o = bv.get('byteOffset', 0)
        raw = blob[o:o + bv['byteLength']]
        pic = Image.open(io.BytesIO(raw)); pic.load()
        out = io.BytesIO()
        if pic.mode in ('RGBA', 'LA', 'P') and ('A' in pic.getbands() or 'transparency' in pic.info):
            pic.convert('RGBA').save(out, 'PNG', optimize=True); im['mimeType'] = 'image/png'
        else:
            pic.convert('RGB').save(out, 'JPEG', quality=90, progressive=False, optimize=True); im['mimeType'] = 'image/jpeg'
        img_views[im['bufferView']] = out.getvalue()
    new = bytearray()
    for i, bv in enumerate(j['bufferViews']):
        o = bv.get('byteOffset', 0)
        data = img_views.get(i, blob[o:o + bv['byteLength']])
        while len(new) % 4: new.append(0)
        bv['byteOffset'] = len(new); bv['byteLength'] = len(data); new += data
    while len(new) % 4: new.append(0)
    j['buffers'][0]['byteLength'] = len(new)
    js = json.dumps(j, separators=(',', ':')).encode()
    while len(js) % 4: js += b' '
    total = 12 + 8 + len(js) + 8 + len(new)
    with open(path, 'wb') as f:
        f.write(struct.pack('<4sII', b'glTF', 2, total))
        f.write(struct.pack('<I4s', len(js), b'JSON')); f.write(js)
        f.write(struct.pack('<I4s', len(new), b'BIN\x00')); f.write(new)
    return len(img_views)

if __name__ == '__main__':
    for p in sys.argv[1:]: print(p, fix(p), 'images re-encoded')
