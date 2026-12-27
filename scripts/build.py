"""Produce the native app using only allowlisted inputs and a local toolchain."""
from pack import pack
from build_paths import BUILD as build, DIST, LOCAL_RELEASE, ROOT as root
import os
import argparse,hashlib,json,platform,plistlib,shutil,subprocess,zipfile,wave
from pathlib import Path

def run(*args, **opts):
    subprocess.run(list(map(str,args)),cwd=root,check=True,**opts)

parser=argparse.ArgumentParser()
mode=parser.add_mutually_exclusive_group()
mode.add_argument('--test',action='store_true')
mode.add_argument('--package',action='store_true')
parser.add_argument('--rigged-pets',type=Path,metavar='DIR',help='Opt in to a local bundle with rigged models and their PNG previews')
parser.add_argument('--universal',action='store_true',help='Build a Universal 2 app for Apple silicon and Intel')
args=parser.parse_args()
if args.universal and args.test:
    parser.error('Run the test harness natively')
build.mkdir(exist_ok=True)
out=LOCAL_RELEASE if args.rigged_pets else DIST
dest=build/'check' if args.test else out
name='QiiwuCheck' if args.test else 'Qiiwu'
app=dest/(name+'.app')
if app.exists():shutil.rmtree(app)
contents=app/'Contents'
res=contents/'Resources'
binary=contents/'MacOS'/name
res.mkdir(parents=True)
binary.parent.mkdir()
version=json.loads((root/'package.json').read_text())['version']
for path in ['LICENSE','NOTICE.md','docs/PRIVACY.md']:
    shutil.copyfile(root/path,res/Path(path).name)
lake_assets=['sierra-cove.webp','boulder_01.bin','boulder_01_diff.webp',
             'namaqualand_boulder_04.bin','namaqualand_boulder_04_diff.webp']
for name_in_bundle in lake_assets:
    shutil.copyfile(root/'assets/lake'/name_in_bundle,res/name_in_bundle)
local_assets=set()
if args.rigged_pets:
    # Only the two named pets. No recursive copying from the asset directory.
    for species,manifest in [
        ('Ginger',dict(version=1,name='橘猫',driver='cat')),
        ('Kingfisher',json.loads((root/'packs/Kingfisher/manifest.json').read_text()))
    ]:
        manifest.update(skin='qiiwu-v1',model='pet.glb')
        data=(args.rigged_pets/(species+'.glb')).read_bytes()
        doc=json.loads(data[20:20+int.from_bytes(data[12:16],'little')])
        if not doc.get('skins') or not doc.get('images') or len(data)>32*1024**2:
            raise SystemExit('Expected a textured rigged GLB for '+species)
        with zipfile.ZipFile(res/(species+'.zip'),'w',compression=zipfile.ZIP_DEFLATED) as z:
            z.writestr('manifest.json',json.dumps(manifest,ensure_ascii=False))
            z.writestr('pet.glb',data)
        shutil.copyfile(args.rigged_pets/(species+'.png'),res/(species+'.png'))
        local_assets.update([species+'.png',species+'.zip'])
    with (res/'NOTICE.md').open('a') as f:
        f.write('\nLocal build with two separately supplied models. The code license does not cover them.\n')
else:
    pack(root/'packs/Kingfisher',res/'Kingfisher.zip')
    with zipfile.ZipFile(res/'Kingfisher.zip') as bird:
        if bird.namelist()!=['manifest.json']: raise SystemExit('Unexpected bundled assets')
effects=['attack-sfx.wav','entrance-sfx.wav']
for f in effects: shutil.copyfile(root/'assets/audio'/f,res/f)
usage={
    'en': "Qiiwu uses the camera for optional eye closure and open hand detection. Frames are processed on your Mac and never saved or uploaded.",
    'zh-Hans': '启用闭眼召唤或手掌盾反后，在本机识别闭眼或张开的手掌。画面不保存、不上传。'
}
for locale, message in usage.items():
    directory=res/(locale+'.lproj')
    directory.mkdir()
    (directory/'InfoPlist.strings').write_text('"NSCameraUsageDescription" = "'+message+'";\n',encoding='utf-8')
info=dict(CFBundleDevelopmentRegion='en',CFBundleLocalizations=list(usage),CFBundleExecutable=name,CFBundleIdentifier='app.qiiwu.pet'+('.qa' if args.test else ''),
    CFBundleDisplayName=name,CFBundleName=name,CFBundlePackageType='APPL',
    CFBundleShortVersionString=version,CFBundleVersion='15',LSMinimumSystemVersion='13.0',
    NSHighResolutionCapable=True,LSUIElement=True,NSCameraUsageDescription=usage['en'])
shutil.copyfile(root/'assets/Qiiwu.icns',res/'Qiiwu.icns')
info['CFBundleIconFile']='Qiiwu'
(contents/'Info.plist').write_bytes(plistlib.dumps(info))
src=sorted((root/'src/native').glob('*.swift'))
src+=sorted(p for p in (root/'src/metal').glob('*.swift') if p.name!='MetalApp.swift')
flags=[]
if args.test:
    src.remove(root/'src/native/EyeDetector.swift')
    src.extend(sorted((root/'tests/app').glob('*.swift')))
    flags=['-D','APP_CHECK']
archs=['arm64','x86_64'] if args.universal else [platform.machine()]
slices=[]
for arch in archs:
    target=build/(name+'-'+arch) if args.universal else binary
    run('xcrun','swiftc','-whole-module-optimization',*flags,*src,('-Onone' if args.test else '-O'),'-target',arch+'-apple-macosx13.0',
        '-module-cache-path',build/'modules','-lz','-o',target)
    slices.append(target)
if args.universal:
    run('xcrun','lipo','-create',*slices,'-output',binary)
actual=subprocess.check_output(['xcrun','lipo','-archs',binary],text=True).split()
if sorted(actual)!=sorted(archs): raise SystemExit('Unexpected architectures: '+str(actual))
links=subprocess.check_output(['otool','-arch','all','-L',binary],text=True)
if 'MetalKit.framework' not in links or any(name in links for name in ['WebKit.framework','JavaScriptCore.framework']):
    raise SystemExit('Unexpected runtime engine')
run('codesign','--force','--sign','-','--options','runtime','--entitlements',root/'scripts/Qiiwu.entitlements',app)
run('codesign','--verify','--deep','--strict',app)
if args.test:
    run('node','tests/fixtures.mjs',dest)
    # This is the old sibling location relative to the isolated QA library.
    # Its pack must stay out of the gallery until it is explicitly imported.
    old_packs=dest/'Coory'/'Packs'
    old_packs.mkdir(parents=True,exist_ok=True)
    with zipfile.ZipFile(old_packs/'Manual.coory','w',compression=zipfile.ZIP_DEFLATED) as legacy:
        legacy.writestr('manifest.json',json.dumps(dict(version=1,name='Manual',driver='glb',
            model='test.glb',features=dict(actions=['pause','hide']),wallpaper=dict(type='lake',name='Lake'))))
        legacy.writestr('test.glb',(dest/'test.glb').read_bytes())
    # A second of PCM silence for the test player, never copied to the application.
    with wave.open(str(dest/'track.wav'),'wb') as sample:
        sample.setparams((1,2,22050,0,'NONE',''))
        sample.writeframes(bytes(44100))
    if (dest/'test-library').exists():shutil.rmtree(dest/'test-library')
    # Only the third synthetic pet has a local effect profile. No test audio
    # or profile is included in the bundle.
    cues=dest/'test-library/Effects/beam'
    cues.mkdir(parents=True)
    petID=hashlib.sha256((dest/'third.glb').read_bytes()).hexdigest()
    (cues/'models.json').write_text(json.dumps({petID:dict(joint='Pivot',origin=[.3,0,0])}))
    for filename,seconds in [('attack',5.55),('entrance',14)]:
        with wave.open(str(cues/(filename+'.wav')),'wb') as sample:
            sample.setparams((1,2,22050,0,'NONE',''))
            sample.writeframes(bytes(2*round(22050*seconds)))
    if shutil.which('ffmpeg'):
        for ext in ['mp3','m4a']:
            run('ffmpeg','-loglevel','error','-y','-i',dest/'track.wav',dest/('track.'+ext))
    # Check which optional assets the external QA pack actually declares.
    test_env = os.environ.copy()
    if test_pack := test_env.get('QIIWU_TEST_PACK'):
        with zipfile.ZipFile(test_pack) as z:
            if z.getinfo('manifest.json').file_size > 65536:
                raise SystemExit('Test manifest is too large')
            manifest = json.loads(z.read('manifest.json'))
            test_env['QIIWU_EXPECT_PACK_CUES'] = '1' if 'cues' in manifest else '0'
            test_env['QIIWU_EXPECT_SHIELD_MODEL'] = '1' if str(manifest.get('shield','')).endswith('.glb') else '0'
    sessions = [('zh-Hans-CN',['--initial-language-test']),('zh-Hans-CN',['--relaunch']),('en-US',['--removed']),('en-US',['--migration']),('en-US',['--packs']),('zh-Hans-CN',['--pack-restore']),('en-US',['--camera-check'])]
    if test_pack:
        sessions.append(('en-US',['--stunts']))
        key=Path(test_pack).name
        sessions.append(('en-US',['--cold-lake','-selectedPack',key,'-wallpaper.'+key,'YES']))
    for locale,opts in sessions:
        run(binary,'-AppleLanguages','("'+locale+'")','-wallpaperMode','NO','-muted','NO',*opts,timeout=120,env=test_env)
else:
    expected={*local_assets,*effects,'Kingfisher.zip','Qiiwu.icns','LICENSE','NOTICE.md','PRIVACY.md',*lake_assets}
    expected.update(lang+'.lproj/InfoPlist.strings' for lang in usage)
    if {f.relative_to(res).as_posix() for f in res.rglob('*') if f.is_file()}!=expected:
        raise SystemExit('Unexpected files in application resources')
    for f in contents.rglob('*'):
        if not f.is_file():continue
        blob=f.read_bytes()
        if any(s in blob for s in (b'/Users/',b'/private/var/',b'WKWebView',b'window.petControl',b'test-library')):
            raise SystemExit('Unexpected local data or diagnostics in '+f.name)
if args.package:
    archive=dest/(name+('-local-' if args.rigged_pets else '-')+version+'-'+('universal' if args.universal else platform.machine())+'-adhoc.zip')
    with zipfile.ZipFile(archive,'w',compression=zipfile.ZIP_DEFLATED) as z:
        for p in sorted(app.rglob('*')):
            if p.is_file():z.write(p,p.relative_to(dest))
    print(archive,hashlib.sha256(archive.read_bytes()).hexdigest())
print(app)
