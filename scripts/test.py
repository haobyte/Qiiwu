from build_paths import BUILD as out, ROOT as root
from bundled_pets import build_pets
import subprocess, sys
out.mkdir(exist_ok=True)
subprocess.run([sys.executable,'tests/pack_writer.py'],cwd=root,check=True)
for feature in ['pack','skins','performance','motion','notch-entrance','paw-patrol','notch','lake-patrol','lake-search','model','locomotion','beam','parry','shatter','ricochet','stunts','ridge-path','guardian-route','edge-entrance','patrol-curiosity','lake-stride','effect-canvas','pet-surface','lake-resources']:
    subprocess.run(['node','tests/'+feature+'.mjs'],cwd=root,check=True)
for feature,source in [('language','Language'),('eye','EyeClosureGate'),('palm','PalmGate'),('placement','PetPlacement'),('frame-pacing','FramePacing')]:
    test=out/(feature+'-test')
    subprocess.run(['xcrun','swiftc','src/native/'+source+'.swift','tests/'+feature+'/main.swift',
                    '-module-cache-path',out/'modules','-o',test],cwd=root,check=True)
    subprocess.run([test],cwd=root,check=True)

# Test the native animation, pose and import code independently of a desktop.
core=['Archive','MetalAsset','GLTF']
build_pets(out)
for group,modules in [
    ('Patrol',['Patrol','DesktopViewport']), ('Walk',['LakeWalk']),
    ('Journey',['Patrol','LakeWalk','LakeJourney']),
    ('Battle',['Patrol','LakeWalk','Battle']), ('Asset',core),
    ('Animation',core+['Motion','Patrol','LakeWalk'])]:
    exe=out/('metal-'+group.lower()+'-test')
    subprocess.run(['xcrun','swiftc','-parse-as-library',
                    *['src/metal/'+m+'.swift' for m in modules],
                    'tests/metal/'+group+'Tests.swift','-lz','-module-cache-path',out/'modules','-o',exe],
                    cwd=root,check=True)
    subprocess.run([exe],cwd=root,check=True)
