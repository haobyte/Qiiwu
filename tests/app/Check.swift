import AppKit
import SwiftUI
import MetalKit

@MainActor extension AppDelegate {
    private func checkTextureChanges(_ source:URL,check:(Bool,String)throws->Void) async throws {
        let key=source.lastPathComponent
        let copy=library.packs.appendingPathComponent(key)
        let original=try Data(contentsOf:source)
        await choosePack(key,external:source)
        try check(pack?.key==key && FileManager.default.contentsEqual(atPath:copy.path,andPath:source.path),
                  "Manual Coory import installs a copy of the selected archive")
        let prior=fullTexture
        togglePause()
        let position=panel.frame
        await switchTextureQuality()
        try check(fullTexture != prior && stage.paused && paused && stage.rate==0 &&
                  panel.isVisible && panel.frame==position && !busy,
                  "Changing texture quality keeps the desktop pet paused in place")
        togglePause()
        setPetHidden(true)
        await switchTextureQuality()
        try check(fullTexture==prior && manuallyHidden && stage.hidden && !panel.isVisible && stage.rate==0,
                  "Changing texture quality does not reveal a hidden desktop pet")
        setPetHidden(false)
        setWallpaper(true)
        guard let lake=stage.lake else { throw PoseError.invalidRig }
        togglePause()
        do {
            // Damage only the isolated installed copy, never the imported source.
            try Data("invalid".utf8).write(to:copy,options:.atomic)
            defer { try? original.write(to:copy,options:.atomic) }
            await switchTextureQuality()
            try check(!importMessages.isEmpty && !busy && fullTexture==prior && stage.textureWidth==2 &&
                      pack?.key==key && paused && stage.paused && stage.lake === lake && wallpaper.isRunning,
                      "A failed texture reload keeps the previous quality, pet and lake")
        }
        await switchTextureQuality()
        try check(importMessages.isEmpty && fullTexture != prior && stage.lake === lake && paused && stage.paused,
                  "Retrying a texture change leaves the lake active and clears the error")
        togglePause()
        setWallpaper(false)
        if fullTexture { await switchTextureQuality() }
        try check(!fullTexture && !paused && !manuallyHidden && panel.isVisible && !wallpaper.isRunning,
                  "Desktop controls and default texture restored")
    }

    func snapshot(_ name:String) throws {
        guard let frame=stage.snapshot() else {
            throw NSError(domain:"MetalSnapshot",code:1,userInfo:[NSLocalizedDescriptionKey:"Missing render for "+name])
        }
        let file=Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent(name+".png")
        try NSBitmapImageRep(cgImage:frame).representation(using:.png,properties:[:])!.write(to:file)
    }

    func checkApp() async {
        let folder=Bundle.main.bundleURL.deletingLastPathComponent()
        let args=CommandLine.arguments
        func check(_ pass:Bool,_ label:String)throws {
            guard pass else { throw NSError(domain:"Qiiwu",code:1,userInfo:[NSLocalizedDescriptionKey:label]) }
            print("✓",label);fflush(stdout)
        }
        do {
            try check(panel.title=="Qiiwu" && item.button?.toolTip=="Qiiwu","Qiiwu status item")
            try check(started && !eyeEnabled && !palmEnabled && EyeDetector.starts==0,"No camera on launch")
            try check(panel.ignoresMouseEvents && panel.contentView is MTKView,"Click-through Metal surface")
            try check(packIcons["@cat"] != nil && packIcons["@bird"] != nil,"Both built-in portraits")
            let paths=Bundle.main.paths(forResourcesOfType:nil,inDirectory:nil)
            try check(!paths.contains{["html","js","mjs"].contains(($0 as NSString).pathExtension)},"No web resources")
            let legacy=folder.appendingPathComponent("Coory/Packs/Manual.coory")
            if args.contains("--initial-language-test") {
                try check(FileManager.default.fileExists(atPath:legacy.path) && packFiles.isEmpty &&
                          pack == nil && UserDefaults.standard.string(forKey:"selectedPack") == nil,
                          "First launch ignores the sibling Coory library and leaves its archive intact")
            }
            if args.contains("--camera-check") {
                try await checkCameraLifecycle(check:check)
            } else if args.contains("--stunts") {
                try await checkStunts(check:check)
            } else if args.contains("--cold-lake") {
                try check(wallpaper.isRunning && stage.hasLake && notchOnly && stage.statusPose?.zone=="notch",
                          "Cold start remembers the six-leg wallpaper and restricted patrol")
                try snapshot("cold-lake-notch")
                setNotchOnly(false)
                try check(stage.lake?.wader != nil && !notchOnly,"Return to the lake channel")
                try snapshot("cold-lake")
            } else if args.contains("--pack-restore") {
                try check(pack?.bird==true && wallpaper.isRunning && stage.grove != nil && pets.count==1,"Restored gallery and grove")
                await choosePack("Lake.zip")
                try check(pack?.lake==true && pack?.key=="Lake.zip","Reopen installed native ZIP")
                if let path=ProcessInfo.processInfo.environment["QIIWU_TEST_PACK"] {
                    let key=URL(fileURLWithPath:path).lastPathComponent
                    await choosePack(key)
                    try check(pack?.key==key && pack?.hasTrack==true && stage.kind == .guardian,"Restore packed model and music")
                    let archive=try MetalArchive(URL(fileURLWithPath:path))
                    let manifest=try JSONSerialization.jsonObject(with:archive.read("manifest.json",limit:65536)) as? [String:Any]
                    try check(stage.hasShield == (manifest?["shield"] != nil),"Shield restored from installed ZIP")
                }
                await selectPet(pets[0].id)
                try check(pack==nil && !wallpaper.isRunning && activePet?.turn==1,"Restored gallery rotation")
                await removePet(pets[0].id)
            } else if args.contains("--packs") {
                popover.performClose(nil)
                if !muted { toggleMute() }
                func checkSkin(_ pet:BundledPet) async throws {
                    try check(pack?.key==pet.rawValue && pack?.driver==pet.driver && !fullTexture && stage.textureWidth==1024,
                              pet.resource+" uses its downsampled skin")
                    await switchTextureQuality()
                    try check(fullTexture && stage.textureWidth==4096 && importNote==nil,
                              pet.resource+" loads the full-resolution atlas")
                    await switchTextureQuality()
                    try check(!fullTexture && stage.textureWidth==1024 && pack?.key==pet.rawValue,
                              pet.resource+" restores the daily texture and selection")
                }
                await choosePack("@cat")
                try check(stage.kind == .cat && actions.isEmpty && !supportsEyes && !supportsWallpaper,"Cat has no unrelated actions")
                try await checkSkin(.cat)
                try snapshot("cat-notch")
                await choosePack("@bird")
                try check(pack?.bird==true && actions==[.peck] && !supportsEyes && !supportsPatrolRange,"Kingfisher controls")
                try await checkSkin(.bird)
                setWallpaper(true)
                try check(stage.grove != nil && wallpaper.monitorsInstalled,"Grove wallpaper click handling")
                try snapshot("grove")
                stage.grove?.click(CGPoint(x:0.74,y:0.58))
                try check(stage.grove?.destination==1,"Click selects the nearest new perch")
                queueShow()
                try check(attacking && stage.active && !panel.isOpaque,"Bird crosses the foreground")
                stage.seek(1.56)
                try snapshot("bird-flight")
                for (i,t) in [3.15,3.92,5.12].enumerated() {
                    stage.seek(t+0.01)
                    guard let f=stage.frame else { throw PoseError.invalidRig }
                    try check(f.peckIndex==i+1 && hypot(f.eye.x-f.target.x,f.eye.y-f.target.y)<1.5,"Beak arrives at the Apple mark")
                }
                stage.seek(5.51)
                try snapshot("cracks")
                stage.seek(8)
                try check(!attacking && panel.isOpaque && panel.level==LakeWindow.level,"Bird returns to its perch")
                setWallpaper(false)
                try check(panel.isVisible && !panel.isOpaque && !wallpaper.monitorsInstalled && stage.rate>0,
                          "Leaving the grove reveals the desktop bird")
                setWallpaper(true)
                try await checkTextureChanges(legacy,check:check)
                let zip=folder.appendingPathComponent("Lake.zip")
                await choosePack(zip.lastPathComponent,external:zip)
                try check(pack?.lake==true && stage.kind == .generic && !wallpaper.isRunning,"GLB lake pack")
                setWallpaper(true)
                try check(stage.hasLake && !supportsEyes && panel.frame==panel.screen?.frame,"Generic lake without camera")
                try check(stage.lake?.click(CGPoint(x:0.5,y:0.18))==true,"Water hit test")
                setWallpaper(false)
                try check(panel.isVisible && !panel.isOpaque && !wallpaper.monitorsInstalled && stage.rate>0,
                          "Leaving the lake reveals the desktop pet")
                let other=folder.appendingPathComponent("Lake.coory")
                try? FileManager.default.removeItem(at:other)
                try FileManager.default.copyItem(at:zip,to:other)
                let count=packFiles.count
                await choosePack(other.lastPathComponent,external:other)
                try check(packFiles.count==count && pack?.key==zip.lastPathComponent,"Legacy archive deduplicated")
                let bad=folder.appendingPathComponent("bad.zip")
                try Data("invalid".utf8).write(to:bad)
                await choosePack("bad.zip",external:bad)
                try check(!importMessages.isEmpty && packFiles.count==count && pack?.key=="Lake.zip","Bad pack leaves previous model intact")
                if let path=ProcessInfo.processInfo.environment["QIIWU_TEST_PACK"] {
                    let url=URL(fileURLWithPath:path)
                    await choosePack(url.lastPathComponent,external:url)
                    try check(stage.kind == .guardian && supportsEyes && hasShow && hasBeam,"External six-leg pack")
                    try check(score.packCues == (ProcessInfo.processInfo.environment["QIIWU_EXPECT_PACK_CUES"]=="1"),"Archive combat cue validation")
                    setWallpaper(true)
                    setNotchOnly(true)
                    let dailyWidth=stage.textureWidth
                    let hadShield=stage.hasShield, hadCues=score.packCues
                    togglePause()
                    await switchTextureQuality()
                    try check(fullTexture && stage.textureWidth>=dailyWidth && paused && stage.paused &&
                              notchOnly && stage.notchOnly && stage.hasLake && stage.statusPose?.zone=="notch",
                              "Full texture preserves the paused six-leg notch patrol on the lake")
                    togglePause()
                    setPetHidden(true)
                    await switchTextureQuality()
                    try check(!fullTexture && stage.textureWidth==dailyWidth && dailyWidth<=1024 &&
                              manuallyHidden && stage.hidden && notchOnly && stage.notchOnly && stage.hasLake &&
                              stage.hasShield==hadShield && score.packCues==hadCues,
                              "Daily texture restores the atlas while keeping range, hidden state, shield and cues")
                    setPetHidden(false)
                    setNotchOnly(false)
                    setEyeDetection(true)
                    EyeDetector.last?.onState?(.init(message:.calibrating,running:true,failed:false))
                    try check(eyeEnabled && eyeRunning,"Simulated eye summoning armed")
                    EyeDetector.last?.onClosed?()
                    try check(attacking && cinematic,"Eye closure starts a Metal show")
                    cancel()
                    setWallpaper(false)
                    try check(!eyeEnabled && !eyeRunning && !wallpaper.isRunning,"Switch mode stops camera")
                }
                await choosePack("@bird")
                try check(wallpaper.isRunning && stage.grove != nil && !stage.hasShield && !score.packCues,"Restored grove releases shield and cues")
            } else {
                try await checkLibrary(check)
            }
            NSApp.terminate(nil)
        } catch {
            print("QA FAILED",error); fflush(stdout);exit(1)
        }
    }
}
