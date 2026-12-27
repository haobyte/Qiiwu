"""Build a public Universal 2 app. Distribution requires Developer ID and Apple notarization."""
from pathlib import Path
from tempfile import TemporaryDirectory
from build_paths import BUILD, DEVELOPMENT, DIST, ROOT
import argparse
import hashlib
import json
import os
import plistlib
import re
import shutil
import subprocess
import sys
import zipfile

ENTITLEMENTS = ROOT/'scripts/Qiiwu.entitlements'
ARCHS = {'arm64', 'x86_64'}

def run(*args, capture=False):
    return subprocess.run(args, cwd=ROOT, check=True, capture_output=capture)

def require(ok, message):
    if not ok:
        raise SystemExit(message)

def verify(app, authority):
    run('codesign', '--verify', '--all-architectures', '--strict', '--deep', app)
    exe = app/'Contents/MacOS/Qiiwu'
    archs = set(run('xcrun', 'lipo', '-archs', exe, capture=True).stdout.decode().split())
    require(archs == ARCHS, 'Expected both arm64 and x86_64')
    for arch in ARCHS:
        signature = run('codesign', '-d', '--arch', arch, '--verbose=4', app, capture=True).stderr.decode()
        require('Authority='+authority in signature and '(runtime)' in signature,
                f'Incorrect authority or hardened runtime for {arch}')
        if authority.startswith('Developer ID'):
            require('Timestamp=' in signature, 'Missing secure timestamp')
        xml = run('codesign', '-d', '--arch', arch, '--entitlements', '-', '--xml', app, capture=True).stdout
        require(plistlib.loads(xml) == {'com.apple.security.device.camera': True},
                f'Unexpected entitlements for {arch}')
    info = plistlib.loads((app/'Contents/Info.plist').read_bytes())
    require(info['CFBundleIdentifier'] == 'app.qiiwu.pet' and info['LSMinimumSystemVersion'] == '13.0',
            'Unexpected application identity or deployment target')
    libraries = run('otool','-arch','all','-L',exe,capture=True).stdout
    require(b'MetalKit.framework' in libraries and b'WebKit.framework' not in libraries and
            b'JavaScriptCore.framework' not in libraries, 'Unexpected runtime engine')
    resources = app/'Contents/Resources'
    bird = resources/'Kingfisher.zip'
    bundles = [f for f in app.rglob('*') if f.suffix.lower() in {'.zip', '.qiiwu', '.coory'}]
    require(bundles == [bird], 'Unexpected pack in public build')
    with zipfile.ZipFile(bird) as z:
        require(z.namelist() == ['manifest.json'] and
                z.read('manifest.json') == (ROOT/'packs/Kingfisher/manifest.json').read_bytes(),
                'Unexpected embedded pet data')
    for f in app.rglob('*'):
        require(not f.is_symlink() and f.suffix.lower() not in
                {'.html','.js','.mjs','.glb','.gltf','.m4a','.mp3','.coory','.blend','.p8','.p12','.pem','.key'},
                'Unexpected content in app')

def archive(app, target):
    run('ditto','-c','-k','--keepParent','--norsrc',app,target)

def notarize(submission, ticket_target, profile):
    response = run('xcrun', 'notarytool', 'submit', submission, '--keychain-profile', profile,
                   '--wait', '--output-format', 'json', capture=True)
    result = json.loads(response.stdout)
    require(result.get('status') == 'Accepted', 'Apple did not accept submission '+str(result.get('id')))
    run('xcrun', 'stapler', 'staple', ticket_target)
    run('xcrun', 'stapler', 'validate', ticket_target)

def create_disk_image(app, image):
    # Stage only the verified app and the standard Applications shortcut.
    contents = image.parent/'volume'
    contents.mkdir()
    run('ditto', '--norsrc', app, contents/'Qiiwu.app')
    (contents/'Applications').symlink_to('/Applications')
    run('hdiutil', 'create', '-volname', 'Qiiwu', '-format', 'UDZO', '-fs', 'HFS+',
        '-srcfolder', contents, image)
    run('hdiutil', 'verify', image)

def sign_disk_image(image, identity, profile):
    run('codesign', '--sign', identity, '--timestamp', '--identifier', 'app.qiiwu.pet.dmg', image)
    run('codesign', '--verify', '--strict', image)
    signature = run('codesign', '-d', '--verbose=4', image, capture=True).stderr.decode()
    require('Authority=Developer ID Application:' in signature and 'Timestamp=' in signature,
            'Missing Developer ID signature or timestamp on the disk image')
    notarize(image, image, profile)
    run('codesign', '--verify', '--strict', image)
    run('spctl', '--assess', '--type', 'open', '--context', 'context:primary-signature', '-vv', image)

def main():
    options = argparse.ArgumentParser(description=__doc__)
    options.add_argument('--identity', required=True, help='40 digit SHA-1 fingerprint from security find-identity')
    mode = options.add_mutually_exclusive_group(required=True)
    mode.add_argument('--development', action='store_true', help='Local testing only. Never submits to Apple.')
    mode.add_argument('--notary-profile', help='Keychain profile for notarytool. Submits the signed public build to Apple.')
    options.add_argument('--include-dmg', action='store_true',
                         help='Also sign and submit a disk image to Apple for separate notarization.')
    args = options.parse_args()
    if args.include_dmg and args.development:
        options.error('--include-dmg requires --notary-profile')
    identity = args.identity.upper()
    require(re.fullmatch('[0-9A-F]{40}',identity), 'Provide the certificate fingerprint, never a private key')
    label = 'Apple Development:' if args.development else 'Developer ID Application:'
    keys = run('security','find-identity','-v','-p','codesigning',capture=True).stdout.decode()
    require(any(f'{identity} "{label}' in line for line in keys.splitlines()), 'Missing valid signing identity for '+label)
    require(args.development or args.notary_profile.strip(), 'A notary profile is required')
    run('npm','audit','--audit-level=moderate')
    run('npm','test')
    run(sys.executable,'scripts/build.py','--universal')
    version = json.loads((ROOT/'package.json').read_text())['version']
    suffix = '-development' if args.development else ''
    out = DEVELOPMENT if args.development else DIST
    out.mkdir(exist_ok=True, parents=True)
    final = out/f'Qiiwu-{version}-universal{suffix}.zip'
    with TemporaryDirectory(dir=BUILD) as temp:
        stage=Path(temp)
        app=stage/'Qiiwu.app'
        run('ditto','--norsrc',DIST/'Qiiwu.app',app)
        run('codesign','--force','--sign',identity,'--options','runtime','--entitlements',ENTITLEMENTS,
            '--timestamp=none' if args.development else '--timestamp',app)
        verify(app,label)
        if not args.development:
            submission=stage/'submission.zip'
            archive(app,submission)
            notarize(submission, app, args.notary_profile)
        package=stage/final.name
        archive(app,package)
        dest=stage/'unpacked'
        run('ditto','-x','-k',package,dest)
        restored=dest/'Qiiwu.app'
        verify(restored,label)
        if not args.development:
            run('xcrun','stapler','validate',restored)
            run('spctl','--assess','--type','execute','--verbose=2',restored)
            if shutil.which('syspolicy_check'):
                run('syspolicy_check','distribution',restored)
        packages = [package]
        if args.include_dmg:
            image = package.with_suffix('.dmg')
            create_disk_image(restored, image)
            sign_disk_image(image, identity, args.notary_profile)
            packages.append(image)
        for artifact in packages:
            digest = hashlib.sha256(artifact.read_bytes()).hexdigest()
            checksum = stage/(artifact.name + '.sha256')
            checksum.write_text(f'{digest}  {artifact.name}\n')
            os.replace(artifact, out/artifact.name)
            os.replace(checksum, out/checksum.name)
            print('LOCAL TEST ONLY' if args.development else 'NOTARIZED', out/artifact.name, digest)

if __name__=='__main__':
    main()
