"""Build the standalone, local-only Metal desktop pet preview."""
import argparse
import hashlib
import json
import platform
import plistlib
import shutil
import subprocess
import tempfile
import zipfile
from pathlib import Path

from build_paths import BUILD, DIST, ROOT
from bundled_pets import build_pets

parser = argparse.ArgumentParser()
parser.add_argument("--check", action="store_true", help="Build the isolated desktop test target")
parser.add_argument("--package", action="store_true", help="Create a local signed ZIP as well")
args = parser.parse_args()
if args.check and args.package:
    parser.error("The check target cannot be packaged")
arch = platform.machine()
version = json.loads((ROOT / "package.json").read_text())["version"]
base = BUILD if args.check else DIST
base.mkdir(parents=True, exist_ok=True)
out = Path(tempfile.mkdtemp(dir=base, prefix="Metal-" + version + "-", suffix=".noindex"))
name = "Qiiwu Metal Check" if args.check else "Qiiwu Metal"
exe = name.replace(" ", "")
app = out / (name + ".app")
contents = app / "Contents"
resources = contents / "Resources"
binary = contents / "MacOS" / exe
resources.mkdir(parents=True)
binary.parent.mkdir()
plist = dict(CFBundleIdentifier="app.qiiwu.pet.metal" + (".qa" if args.check else ""),
             CFBundlePackageType="APPL", CFBundleDisplayName=name, CFBundleName=name,
             CFBundleShortVersionString=version, CFBundleVersion="1", CFBundleExecutable=exe,
             LSMinimumSystemVersion="13.0", NSHighResolutionCapable=True, LSUIElement=True,
             CFBundleDevelopmentRegion="en", CFBundleLocalizations=["en","zh-Hans"],
             CFBundleIconFile="Qiiwu")
(contents / "Info.plist").write_bytes(plistlib.dumps(plist))
shutil.copyfile(ROOT / "assets/Qiiwu.icns", resources / "Qiiwu.icns")
shutil.copyfile(ROOT / "LICENSE", resources / "LICENSE")
shutil.copyfile(ROOT / "NOTICE.md", resources / "NOTICE.md")
for filename in ["sierra-cove.webp","boulder_01.bin","boulder_01_diff.webp",
                 "namaqualand_boulder_04.bin","namaqualand_boulder_04_diff.webp"]:
    shutil.copyfile(ROOT / "assets/lake" / filename, resources / filename)
build_pets(resources)

sources = sorted((ROOT / "src/metal").glob("*.swift"))
sources.extend(ROOT / "src/native" / (f + ".swift") for f in [
    "NotchSurface", "PetPlacement", "FramePacing", "Language", "LakeWindow"])
flags = []
if args.check:
    sources.extend(ROOT / "tests/metal" / f for f in ["DesktopChecks.swift","LakeTiming.swift"])
    flags += ["-D", "METAL_CHECK"]
cache = BUILD / "metal-modules"
cache.mkdir(parents=True,exist_ok=True)
subprocess.run(["xcrun", "swiftc", "-O", "-whole-module-optimization", "-target",
                arch + "-apple-macosx13.0", "-module-cache-path", cache, *flags, *sources,
                "-lz", "-o", binary], check=True, cwd=ROOT)
linked = subprocess.check_output(["otool","-L",binary], text=True)
if "WebKit.framework" in linked or "MetalKit.framework" not in linked:
    raise SystemExit("Unexpected runtime frameworks")
subprocess.run(["codesign","--force","--sign","-","--options","runtime",app], check=True)
subprocess.run(["codesign","--verify","--deep","--strict",app], check=True)
if args.package:
    archive = out / f"Qiiwu-Metal-{version}-{arch}-adhoc.zip"
    with zipfile.ZipFile(archive,"w",compression=zipfile.ZIP_DEFLATED) as z:
        for path in sorted(app.rglob("*")):
            if path.is_file():
                z.write(path, path.relative_to(out))
    archive.chmod(0o600)
    print(archive,hashlib.sha256(archive.read_bytes()).hexdigest())
print(app)
