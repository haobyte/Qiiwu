"""Exercise the pack writer without any private assets."""
import json
import os
import struct
import sys
import tempfile
import unittest
import wave
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'scripts'))
from pack import pack


def silence(path, seconds):
    with wave.open(str(path), 'wb') as f:
        f.setparams((2, 2, 44100, 0, 'NONE', ''))
        f.writeframes(bytes(4 * round(seconds * 44100)))


def triangle(**fields):
    binary = struct.pack('<9f', 0, 0, 0, 1, 0, 0, 0, 1, 0)
    doc = dict(asset={'version': '2.0'}, scene=0, scenes=[{'nodes': [0]}], nodes=[{'mesh': 0}],
               buffers=[{'byteLength': len(binary)}], bufferViews=[{'buffer': 0, 'byteLength': len(binary)}],
               accessors=[dict(bufferView=0, componentType=5126, type='VEC3', count=3, min=[0,0,0], max=[1,1,0])],
               meshes=[{'primitives': [{'attributes': {'POSITION': 0}}]}])
    header = json.dumps({**doc, **fields}).encode()
    header += b' ' * (-len(header) % 4)
    return (struct.pack('<4sIII4s', b'glTF', 2, 28+len(header)+len(binary), len(header), b'JSON') +
            header + struct.pack('<I4s', len(binary), b'BIN\0') + binary)


class PackWriter(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(suffix='.noindex')
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name) / 'example'
        self.root.mkdir()
        self.manifest = self.root / 'manifest.json'
        self.base = dict(version=1, name='Test', driver='six-leg', model='pet.glb',
                         rig='rig.json', music='theme.wav', wallpaper={'type': 'lake', 'name': 'Lake'})
        self.cues = dict(charge='wind-up.wav', parry='bounce.wav', miss='impact_2.wav')
        (self.root / 'pet.glb').write_bytes(b'test')
        (self.root / 'rig.json').write_text('{}')
        silence(self.root / 'theme.wav', 1.52)
        (self.root / 'shield.png').write_bytes(b'png')
        (self.root / 'shield.webp').write_bytes(b'webp')
        for key, seconds in [('charge', 3.82), ('parry', 4.85), ('miss', 1.52)]:
            silence(self.root / self.cues[key], seconds)

    def write(self, **fields):
        self.manifest.write_text(json.dumps({**self.base, **fields}))
        return pack(self.root)

    def test_no_implicit_audio(self):
        with zipfile.ZipFile(self.write()) as z:
            self.assertEqual(set(z.namelist()), {'manifest.json', 'pet.glb', 'rig.json', 'theme.wav'})
        with self.assertRaises(FileExistsError):
            self.write()

    def test_explicit_audio(self):
        # Exercise a legal odd-sized metadata chunk with one padding byte.
        path = self.root / self.cues['parry']
        wav = path.read_bytes()
        extra = struct.pack('<4sI', b'JUNK', 1) + b'x\x00'
        path.write_bytes(b'RIFF' + struct.pack('<I', len(wav) + len(extra) - 8) + wav[8:12] + extra + wav[12:])
        with zipfile.ZipFile(self.write(cues=self.cues)) as z:
            self.assertEqual(set(z.namelist()), {'manifest.json', 'pet.glb', 'rig.json', 'theme.wav',
                                                 *self.cues.values()})
            for name in z.namelist():
                self.assertEqual(z.read(name), (self.root / name).read_bytes())

    def test_bad_references(self):
        for cues in [None, [], {}, {'miss': 'impact_2.wav'}, dict(self.cues, extra='bonus.wav'),
                     *[dict(self.cues, miss=name) for name in
                       [0, '../impact.wav', 'nested/x.wav', 'x.WAV', 'x.mp3', 'missing.wav',
                        'theme.wav', self.cues['parry']]]]:
            with self.subTest(cues=cues), self.assertRaises(ValueError):
                self.write(cues=cues)
        with self.assertRaises(ValueError):
            self.write(driver='avian', cues=self.cues)
        (self.root / 'alias.wav').symlink_to('theme.wav')
        with self.assertRaises(ValueError):
            self.write(cues=dict(self.cues, miss='alias.wav'))
        os.link(self.root / 'theme.wav', self.root / 'hardlink.wav')
        with self.assertRaises(ValueError):
            self.write(cues=dict(self.cues, miss='hardlink.wav'))
        self.assertFalse(self.root.with_suffix('.zip').exists())

    def test_invalid_wave(self):
        path = self.root / self.cues['charge']
        wav = path.read_bytes()
        for offset, patch in [(0, b'XXXX'), (20, b'\x03'), (22, b'\x01'), (24, b'\x00'),
                              (32, b'\x02'), (34, b'\x08'), (40, b'\x00')]:
            path.write_bytes(wav[:offset] + patch + wav[offset+len(patch):])
            with self.subTest(offset=offset), self.assertRaises(ValueError):
                self.write(cues=self.cues)
        path.write_bytes(wav[:-4])
        with self.assertRaises(ValueError):
            self.write(cues=self.cues)
        silence(path, 3.81)
        with self.assertRaises(ValueError):
            self.write(cues=self.cues)

    def test_pack_size_includes_audio(self):
        with (self.root / 'pet.glb').open('wb') as model:
            model.truncate(47 * 1024**2)
        with self.assertRaisesRegex(ValueError, '48 MiB'):
            self.write(cues=self.cues)

    def test_shield_image(self):
        with zipfile.ZipFile(self.write(cues=self.cues, shield='shield.png')) as z:
            self.assertEqual(set(z.namelist()), {'manifest.json', 'pet.glb', 'rig.json', 'theme.wav',
                                                 'shield.png', *self.cues.values()})
        for bad in [None, 0, 'shield.jpg', 'missing.png', '../shield.png', 'shield.PNG']:
            with self.subTest(shield=bad), self.assertRaises(ValueError):
                self.write(shield=bad)
        with self.assertRaises(ValueError):
            self.write(driver='avian', shield='shield.png')
        (self.root / 'link.png').symlink_to('shield.png')
        with self.assertRaises(ValueError):
            self.write(shield='link.png')

    def test_shield_webp(self):
        with zipfile.ZipFile(self.write(shield='shield.webp')) as z:
            self.assertEqual(z.read('shield.webp'), b'webp')

    def test_shield_model(self):
        (self.root / 'shield.glb').write_bytes(triangle())
        with zipfile.ZipFile(self.write(cues=self.cues, shield='shield.glb')) as z:
            self.assertEqual(len(z.namelist()), 8)
            self.assertEqual(z.read('shield.glb'), triangle())
            self.assertEqual(z.read('pet.glb'), b'test')

    def test_invalid_shield_reference(self):
        (self.root / 'shield.glb').write_bytes(triangle())
        for fields in [dict(shield='pet.glb'), dict(shield='shield.glb', driver='avian'),
                       dict(shield='../shield.glb'), dict(shield='missing.glb'),
                       dict(shield='shield.glb', cues=self.cues, wallpaper={'image':'shield.png'})]:
            with self.subTest(fields=fields), self.assertRaises(ValueError):
                self.write(**fields)
        with (self.root / 'shield.glb').open('wb') as model:
            model.truncate(30 * 1024**2 + 1)
        with self.assertRaisesRegex(ValueError, '30 MiB'):
            self.write(shield='shield.glb')

    def test_invalid_shield_mesh(self):
        model = self.root / 'shield.glb'
        model.write_bytes(triangle()[:-4])
        with self.assertRaises(ValueError):
            self.write(shield='shield.glb')
        primitive = dict(attributes={'POSITION': 0})
        bad = [dict(asset={'version':'1.0'}), dict(buffers=[dict(uri='mesh.bin', byteLength=36)]),
               dict(images=[dict(uri='texture.png', mimeType='image/png')]), dict(skins=[{}]),
               dict(animations=[{}]), dict(meshes=[]), dict(nodes=[{}]), dict(nodes=[dict(mesh=0)] * 2001),
               dict(scenes=[dict(nodes=[])]), dict(nodes=[dict(mesh=0, children=[0])]),
               dict(images=[{}] * 25), dict(meshes=[{}] * 513),
               dict(accessors=[dict(type='VEC3', count=2_400_003)]),
               dict(accessors=[dict(type='VEC3', count=3), dict(count=8_000_000)])]
        for name in ('EXT_meshopt_compression', 'KHR_draco_mesh_compression', 'KHR_texture_basisu', 'EXT_mesh_gpu_instancing'):
            bad.append(dict(extensionsUsed=[name]))
        for patch in (dict(targets=[{}]), dict(mode=5), dict(attributes={}), dict(indices=-1), dict(indices=0)):
            bad.append(dict(meshes=[dict(primitives=[{**primitive, **patch}])]))
        for i,fields in enumerate(bad):
            model.write_bytes(triangle(**fields))
            with self.subTest(case=i), self.assertRaises(ValueError):
                self.write(shield='shield.glb')


if __name__ == '__main__':
    unittest.main()
