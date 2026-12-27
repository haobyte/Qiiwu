"""Build a pet pack ZIP with manifest.json at the root."""
import argparse, zipfile, re, json, struct
from pathlib import Path

CUE_SECONDS = {'charge': 3.82, 'parry': 4.85, 'miss': 1.52}
PCM_FORMAT = struct.pack('<HHIIHH', 1, 2, 44100, 176400, 4, 16)

def check_shield(path):
    """Match the renderer's GLB limits and require a static triangle mesh."""
    def require(valid):
        if not valid:
            raise ValueError('Expected a self-contained static triangle shield GLB within model limits')

    def index(i, items):
        require(type(i) is int and 0 <= i < len(items))
        return items[i]

    def check_extensions(obj):
        for field in ('extensionsUsed', 'extensionsRequired', 'extensions'):
            for key in obj.get(field, ()):
                require(not re.search('meshopt|draco|basisu|instancing', key, re.I))
        return obj

    data = path.read_bytes()
    try:
        magic, version, size, n, kind = struct.unpack_from('<4sIII4s', data)
        require((magic, version, size, kind) == (b'glTF', 2, len(data), b'JSON') and n % 4 == 0)
        length, kind = struct.unpack_from('<I4s', data, 20+n)
        require(kind == b'BIN\0' and length % 4 == 0 and 28+n+length == size)
        doc = json.loads(data[20:20+n].decode('utf-8'), object_hook=check_extensions)
        require(doc['asset']['version'] == '2.0' and not doc.get('animations') and not doc.get('skins'))
        require(len(doc['buffers']) == 1)
        buffer = doc['buffers'][0]
        require('uri' not in buffer and 0 <= length-buffer['byteLength'] <= 3)
        views = doc['bufferViews']
        for v in views:
            start = v.get('byteOffset', 0)
            require(v['buffer'] == 0 and 0 <= start < start+v['byteLength'] <= buffer['byteLength'])
        images = doc.get('images', [])
        require(len(images) <= 24)
        for image in images:
            require('uri' not in image and image['mimeType'] in ('image/png', 'image/jpeg', 'image/webp'))
            index(image['bufferView'], views)
        nodes, meshes, accessors = doc['nodes'], doc['meshes'], doc['accessors']
        require(0 < len(meshes) <= 512 and 0 < len(nodes) <= 2000)
        require(all('skin' not in node and not node.get('weights') for node in nodes))
        pending = list(index(doc.get('scene', 0), doc['scenes'])['nodes'])
        seen = set()
        while pending:
            i = pending.pop()
            node = index(i, nodes)
            require(i not in seen)
            seen.add(i)
            pending.extend(node.get('children', ()))
            if 'mesh' in node:
                index(node['mesh'], meshes)
        require(any('mesh' in nodes[i] for i in seen))
        require(all(type(a['count']) is int and a['count'] > 0 for a in accessors))
        require(sum(a['count'] for a in accessors) <= 8_000_000)
        total = 0
        for mesh in meshes:
            require(mesh['primitives'] and not mesh.get('weights'))
            for prim in mesh['primitives']:
                require(prim.get('mode', 4) == 4 and not prim.get('targets'))
                attrs = prim['attributes']
                require(not any(key.startswith(('JOINTS_', 'WEIGHTS_')) for key in attrs))
                elements = index(attrs['POSITION'], accessors)
                require(elements['type'] == 'VEC3')
                if 'indices' in prim:
                    elements = index(prim['indices'], accessors)
                    require(elements['type'] == 'SCALAR' and elements['componentType'] in (5121, 5123, 5125))
                require(elements['count'] % 3 == 0)
                total += elements['count']
        require(total <= 2_400_000)
    except (AttributeError, KeyError, TypeError, struct.error) as exc:
        raise ValueError('Malformed shield GLB') from exc

def check_cue(path, seconds):
    data = path.read_bytes()
    if (data[:4] != b'RIFF' or data[8:12] != b'WAVE' or
            int.from_bytes(data[4:8], 'little') != len(data)-8):
        raise ValueError('Expected a RIFF/WAVE file')
    # Metadata chunks may precede the samples. Each chunk starts on an even byte.
    pos = 12
    found_format = found_samples = False
    while pos + 8 <= len(data):
        tag, size = struct.unpack_from('<4sI', data, pos)
        pos += 8
        if tag == b'fmt ':
            if found_format or size < 16 or data[pos:pos+16] != PCM_FORMAT:
                raise ValueError('Cues require stereo 44.1 kHz PCM16')
            found_format = True
        elif tag == b'data':
            if not found_format or found_samples or size != 4 * round(44100 * seconds):
                raise ValueError(f'Expected one {seconds} s PCM data chunk')
            found_samples = True
        pos += size + (size & 1)
    if not found_samples or pos != len(data):
        raise ValueError('Missing or truncated WAV data')

def pack(folder, output=None):
    root = Path(folder).resolve()
    dest = Path(output) if output is not None else root.with_name(root.name + '.zip')
    header = root/'manifest.json'
    if header.is_symlink() or header.stat().st_size > 65536:
        raise ValueError('Expected a local manifest of at most 64 KiB')
    manifest = json.loads(header.read_text())
    if manifest['version'] != 1 or not manifest['name']:
        raise ValueError('Expected version 1 and a name')
    files = ['manifest.json']
    for name in [manifest.get('model'),manifest.get('rig'),manifest.get('music'),(manifest.get('wallpaper') or {}).get('image')]:
        if not name: continue
        if not isinstance(name,str) or not re.fullmatch(r'[A-Za-z0-9_-]+\.(glb|json|mp3|m4a|wav|jpg|png|webp)',name):
            raise ValueError('Bad asset filename')
        files.append(name)
    cues = manifest.get('cues', {})
    if 'cues' in manifest:
        if manifest.get('driver') != 'six-leg' or not isinstance(cues,dict) or cues.keys() != CUE_SECONDS.keys():
            raise ValueError('Six-leg cues require charge, parry and miss')
        for name in cues.values():
            if not isinstance(name,str) or not re.fullmatch(r'[A-Za-z0-9_-]+\.wav',name):
                raise ValueError('Expected a top-level .wav filename for each cue')
            files.append(name)
    shield = manifest.get('shield', '')
    if 'shield' in manifest:
        if manifest.get('driver') != 'six-leg' or not isinstance(shield,str) or not re.fullmatch(r'[A-Za-z0-9_-]+\.(png|webp|glb)',shield):
            raise ValueError('Six-leg shield requires a top-level .png, .webp or .glb filename')
        files.append(shield)
    if len(files) > 8 or len(set(files)) != len(files):
        raise ValueError('Expected at most eight distinct filenames')
    total = 0
    for name in files:
        path = root/name
        if path.is_symlink() or not path.is_file():
            raise ValueError('Expected a regular file for each asset')
        size = path.stat().st_size
        if name.endswith('.json') and size > 65536:
            raise ValueError('JSON exceeds 64 KiB')
        total += size
    if total > 48*1024**2:
        raise ValueError('Pack exceeds 48 MiB')
    if any((root/f).stat().st_size > 30*1024**2 for f in files if f.endswith('.glb')):
        raise ValueError('GLB exceeds 30 MiB')
    if shield.endswith('.glb'):
        if not manifest.get('model') or (root/shield).samefile(root/manifest['model']):
            raise ValueError('The shield must be separate from the character model')
        check_shield(root/shield)
    for key,name in cues.items():
        if manifest.get('music') and (root/name).samefile(root/manifest['music']):
            raise ValueError('A cue cannot reuse the music file')
        check_cue(root/name, CUE_SECONDS[key])
    with zipfile.ZipFile(dest,'w' if output is not None else 'x',compression=zipfile.ZIP_DEFLATED) as z:
        for name in files: z.write(root/name,name)
    return dest

if __name__=='__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('folder', type=Path)
    parser.add_argument('output', type=Path, nargs='?', help='Defaults to <folder>.zip alongside the folder')
    args = parser.parse_args()
    try:
        print(pack(args.folder, args.output))
    except FileExistsError as e:
        parser.error(f'{e.filename} already exists. Specify an output path to replace it.')
    except ValueError as e:
        parser.error(str(e))
