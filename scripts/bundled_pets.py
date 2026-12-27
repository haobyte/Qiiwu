"""Shared resource rules for the application, preview and release verification."""
import hashlib
import json
import shutil
import zipfile

from build_paths import ROOT
from pack import pack

# Review replacements explicitly. A different GLB must not silently ship under
# a built-in name, even if it is also a valid skinned model.
PETS = {
    'Ginger': ('cat', 'e724c7e1156c60766342e669c73d4f743198bcc0cf85976e081e9c280f0d045d'),
    'Kingfisher': ('avian', '886827765c1c8a0b35c2c09363e3a85b05055f9a8c4c528ba3b35f8d045813ad'),
}
PET_FILES = {name + ext for name in PETS for ext in ('.zip', '.png')}


def verify_pets(resources):
    for name, (driver, digest) in PETS.items():
        source = ROOT / 'packs' / name
        with zipfile.ZipFile(resources / (name + '.zip')) as bundle:
            if bundle.namelist() != ['manifest.json', 'pet.glb']:
                raise ValueError(f'Unexpected files in {name}')
            manifest = bundle.read('manifest.json')
            data = json.loads(manifest)
            if (manifest != (source / 'manifest.json').read_bytes() or
                    data.get('driver') != driver or data.get('skin') != 'qiiwu-v1' or
                    data.get('model') != 'pet.glb'):
                raise ValueError(f'Unexpected manifest for {name}')
            model = bundle.read('pet.glb')
            if (hashlib.sha256(model).hexdigest() != digest or
                    model != (source / 'pet.glb').read_bytes()):
                raise ValueError(f'Unexpected model for {name}')
        preview = (resources / (name + '.png')).read_bytes()
        if not preview.startswith(b'\x89PNG\r\n\x1a\n') or preview != (source / 'preview.png').read_bytes():
            raise ValueError(f'Unexpected preview for {name}')


def build_pets(resources):
    for name in PETS:
        source = ROOT / 'packs' / name
        preview = source / 'preview.png'
        if source.is_symlink() or preview.is_symlink() or not preview.is_file():
            raise ValueError(f'Expected a local pack and preview for {name}')
        pack(source, resources / (name + '.zip'))
        shutil.copyfile(preview, resources / (name + '.png'))
    verify_pets(resources)
