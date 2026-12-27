import AppKit
import SwiftUI

@MainActor
extension AppDelegate {
    /// Four launches share only the isolated fixture library next to the QA bundle.
    func checkLibrary(_ check:(Bool,String)throws->Void) async throws {
        let folder = Bundle.main.bundleURL.deletingLastPathComponent()
        let model = folder.appendingPathComponent("test.glb")
        let still = folder.appendingPathComponent("static.glb")
        let music = folder.appendingPathComponent("track.wav")
        func wait(_ d:Double) async throws { try await Task.sleep(nanoseconds:UInt64(d*1e9)) }
        func menu(_ name: String, dark: Bool = false) async throws {
            let host = NSHostingView(rootView: Controls(app: self)
                .background(Color(nsColor: .windowBackgroundColor)).environment(\.colorScheme, dark ? .dark : .light))
            let window = NSWindow(contentRect: NSRect(origin:.zero,size:host.fittingSize),styleMask:.borderless,backing:.buffered,defer:false)
            window.appearance = NSAppearance(named:dark ? .darkAqua : .aqua)
            window.isReleasedWhenClosed = false
            window.contentView = host
            window.layoutIfNeeded()
            try await wait(0.16)
            window.setContentSize(host.fittingSize)
            window.layoutIfNeeded()
            try await wait(0.08)
            let rep=host.bitmapImageRepForCachingDisplay(in:host.bounds)!
            host.cacheDisplay(in:host.bounds,to:rep)
            try rep.representation(using:.png,properties:[:])!.write(to:folder.appendingPathComponent(name+".png"))
            window.close()
        }
        // A standalone hosting view can look perfect while the real menu is
        // anchored partly above the screen. Check the presented content in screen coordinates.
        func checkPopover(_ label: String) async throws {
            try await wait(0.22)
            // An actual outside click can close the test panel during geometry checks.
            for _ in 0..<3 where !popover.isShown {
                toggleControls()
                try await wait(0.16)
            }
            guard popover.isShown, let view = popover.contentViewController?.view,
                  let window = view.window, let screen = item.button?.window?.screen else {
                try check(false, "Missing popover " + label)
                return
            }
            let rect = window.convertToScreen(view.convert(view.bounds, to: nil))
            print("Menu geometry",label,"content",rect,"screen",screen.visibleFrame,"window",window.frame,
                  "anchor",item.button?.window?.frame ?? .zero,"size",popover.contentSize)
            try check(screen.visibleFrame.insetBy(dx: -1, dy: -1).contains(rect)
                      && rect.width >= Controls.width && rect.height > 0, "Menu inside visible screen · " + label)
        }
        func checkShortScreen() async throws {
            let view = NSHostingView(rootView: Controls(app: self, maximumHeight: 400))
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: view.fittingSize),
                                  styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = view
            defer { window.close() }
            window.layoutIfNeeded()
            try await wait(0.2)
            func scrollingView(_ root: NSView) -> NSScrollView? {
                if let scroll = root as? NSScrollView { return scroll }
                for child in root.subviews { if let scroll = scrollingView(child) { return scroll } }
                return nil
            }
            guard let scroll = scrollingView(view), let document = scroll.documentView else {
                try check(false, "Missing scrollable overflow")
                return
            }
            try check(view.bounds.height <= 400 && document.bounds.height > 400, "Short display keeps a scrollable menu")
            document.scrollToVisible(NSRect(x: 0, y: document.bounds.maxY - 1, width: 1, height: 1))
            try await wait(0.15)
            try check(scroll.documentVisibleRect.maxY >= document.bounds.maxY - 1, "Bottom controls can scroll into view")
        }
        if CommandLine.arguments.contains("--relaunch") {
            try check(language == .english && languageInUse == .english, "Manual English persists on a Chinese system")
            toggleControls()
            try await checkPopover("restored pets in English")
            setLanguage(.system)
            try await checkPopover("live language change")
            popover.performClose(nil)
            try await checkShortScreen()
            try check(languageInUse == .chinese, "Return to system Chinese without relaunching")
            try check(pets.count == 2 && musicName != nil && activePet?.animated == true && panel.isVisible,"Both files restored after restart")
            try check(stage.kind == .generic && stagedModel == nil,"Reloaded animated model")
            try check(score.imported != nil,"Reloaded music")
            try check(activePet?.turn == 1, "Selected pet and its rotation persist")
            let active = selectedID!
            let other = pets.first { $0.id != active }!
            let previous = try Data(contentsOf: library.model(other))
            try Data("broken".utf8).write(to: library.model(other))
            await selectPet(other.id)
            try check(selectedID == active && importNote != nil && panel.isVisible, "Broken copy preserves the working pet")
            await loadSelection([still])
            try check(selectedID == other.id && (try Data(contentsOf: library.model(other))) == previous && pets.count == 2, "Reimport repairs damaged copy without duplication")
            await selectPet(active)
            await removePet(active)
            try check(selectedID == other.id && pets.count == 1 && activePet?.turn == 0, "Removal selects another installed pet")
            try check(stage.kind == .generic && activePet?.animated == false, "Fallback renders the static pet")
            removeMusic()
            try check(hasModel && score.imported == nil && panel.isVisible,"Removing music keeps model")
            await loadSelection([music])
            try check(score.imported != nil, "Music-only import")
            setEyeDetection(true)
            try check(!eyeEnabled && EyeDetector.starts==0,"GLB cannot opt into eye detection")
            await removePet(selectedID!)
            try await wait(0.3)
            try check(stage.kind == nil,"No replacement model after removal")
            try check(!hasModel && !panel.isVisible && !eyeEnabled && EyeDetector.stops==0,"Removing model hides window and stops detection")
            try check(score.imported != nil,"Independent music retained")
            removeMusic()
            try check(pets.isEmpty && musicName == nil && score.imported==nil,"Both slots cleared")
            try check(try library.list().isEmpty && !FileManager.default.fileExists(atPath:library.music.path), "App copies removed")
            try check(FileManager.default.fileExists(atPath:model.path) && FileManager.default.fileExists(atPath:music.path),"Original files unchanged")
            return
        }
        if CommandLine.arguments.contains("--migration") {
            try check(activePet?.name == "old.glb" && activePet?.turn == 3 && pets.count == 1, "Previous-version pet and rotation migrated")
            try check(!FileManager.default.fileExists(atPath: library.legacyModel.path) && (try library.list()).count == 1, "Migration committed a preview and GLB")
            rotateModel()
            rotateModel()
            let restored=try library.list()
            try check(activePet?.turn==1 && restored.count==1 && restored.first?.turn==1,
                      "Migrated orientation persists for the pack-switch session")
            return
        }
        try check(CommandLine.arguments.contains("--removed") || CommandLine.arguments.contains("--initial-language-test"),
                  "Expected a library test session")
        try await wait(0.25)
        try check(pets.isEmpty && musicName == nil && !panel.isVisible && !canPerform && score.imported==nil, "Empty start without a floating window or audio")
        for _ in 0..<40 where !popover.isShown { try await wait(0.05) }
        try check(popover.isShown || popover.contentViewController != nil,"Loading entry opens on empty start")
        try await checkPopover("no pets")
        try check(dismissal.observing,"Dismissal monitors installed")
        dismissal.localClick(in:popover.contentViewController?.view.window)
        try check(popover.isShown,"Inside clicks keep the menu open")
        dismissal.localClick(in:panel)
        try await wait(0.15)
        try check(!popover.isShown && !dismissal.observing,"Click in a different local window closes the menu")
        toggleControls()
        try await wait(0.25)
        try check(popover.isShown && dismissal.observing,"Reopen reinstalls the monitors")
        dismissal.outsideClick()
        try await wait(0.15)
        try check(!popover.isShown && !dismissal.observing,"External click handler closes and cleans up")
        toggleControls()
        showSettings(true)
        try await checkPopover("preferences")
        try await menu("preferences")
        showSettings(false)
        popover.performClose(nil)
        try check(stage.kind == nil,"No fallback mesh")
        setEyeDetection(true)
        beginShow()
        try check(!attacking && !eyeEnabled && EyeDetector.starts==0,"No model blocks camera and performance")
        if CommandLine.arguments.contains("--removed") {
            try check(language == .system && languageInUse == .english, "English system selected after relaunch")
            try await menu("en-system")
            let legacy = LocalAsset(name:"old.glb",ext:"glb",bytes:try Data(contentsOf:model))
            try PropertyListEncoder().encode(legacy).write(to:library.legacyModel)
            UserDefaults.standard.set(3,forKey:"turn")
            return
        }
        try check(language == .system && languageInUse == .chinese, "First launch follows system Chinese")
        try await menu("empty-menu")
        setLanguage(.english)
        try await menu("empty-menu-en")
        try check(text(.chooseFiles) == "Add pets and music…", "English control label")
        setLanguage(.chinese)
        try check(text(.chooseFiles) == "添加宠物和音乐…", "Switch to Chinese")
        try await menu("empty-menu-dark",dark:true)
        setWallpaper(true)
        try check(!wallpaper.isRunning && !supportsWallpaper, "No global wallpaper before selection")
        await loadSelection([music])
        try check(!hasModel && score.imported != nil && !score.playing, "Music can be loaded first without playback")
        removeMusic()
        await loadSelection([model,music,music])
        try check(!hasModel && importNote == Phrase.duplicate.zh,"Duplicate music rejected before import")
        setLanguage(.english)
        try check(importNote == Phrase.duplicate.en, "Existing error switches language")
        await choosePack("@bird")
        try check(pack?.key=="@bird" && pets.isEmpty && packFiles.isEmpty && !wallpaper.isRunning &&
                  !fullTexture && importNote==nil, "First Kingfisher selection shows only the two built-ins")
        try await menu("loaded-en",dark:true)
        setLanguage(.system)
        try await menu("loaded",dark:true)
        await loadSelection([still])
        try await wait(0.5)
        try check(hasModel && activePet?.animated == false && panel.isVisible,"Static GLB loads on desktop")
        try check(stage.kind == .generic && stagedModel == nil,"Static mesh active")
        beginShow()
        try await wait(0.6)
        try check(!attacking && actions.isEmpty && !score.playing && importNote==nil,"An unconfigured static model has no inherited controls")
        cancel()
        try await wait(0.3)
        await removePet(selectedID!)
        try await wait(0.3)
        try check(!hasModel && !panel.isVisible && !wallpaper.isRunning,"No remaining wallpaper after clearing model")
        setWallpaper(false)
        try await wait(0.35)
        try check(!panel.isVisible && !wallpaper.monitorsInstalled,"Empty pet mode hides window and removes click monitors")
        await loadSelection([still,music,model])
        try check(pets.count == 2 && pets[0].thumbnail != pets[1].thumbnail, "Two different thumbnails from a batch")
        try check(pets.allSatisfy { NSBitmapImageRep(data: $0.thumbnail)?.pixelsWide == 216 }, "Cached PNG previews")
        try check(try library.list().count == 2, "Both installed pets are on disk")
        try await wait(0.4)
        try check(hasModel && pets.count == 2 && activePet?.animated == true && score.imported != nil, "Single selection loads both tracks and models")
        try check(stage.textureWidth == 2, "Embedded colour map loaded")
        rotateModel()
        let firstID = pets[0].id, secondID = pets[1].id
        for _ in 0..<3 {
            await selectPet(firstID)
            try check(activePet?.turn == 0 && activePet?.animated == false, "Switch to static pet with original orientation")
            await selectPet(secondID)
            try check(activePet?.turn == 1 && activePet?.animated == true && musicName != nil, "Switch back restores orientation and music")
        }
        guard let originalPet=activePet else {try check(false,"Missing active model");return}
        let previous=try Data(contentsOf:library.model(originalPet))
        let previousMusic=try Data(contentsOf:library.music)
        await loadSelection([folder.appendingPathComponent("external.glb"),folder.appendingPathComponent("invalid.wav")])
        try check(importMessages.count==2 && importNote?.contains(text(.embedded))==true,
                  "An external GLB reference and an invalid track report separate errors")
        let stored=try Data(contentsOf:library.model(originalPet))
        let storedMusic=try Data(contentsOf:library.music)
        try check(stored==previous && storedMusic==previousMusic, "Bad files preserve both previous imports")
        await loadSelection([still,folder.appendingPathComponent("invalid.wav")])
        try check(activePet?.name=="static.glb" && musicName=="track.wav" && importNote != nil,"Mixed batch reports the failed file and keeps the successful one")
        await loadSelection([model])
        try check(importNote==nil && panel.isVisible && !wallpaper.isRunning && pets.count == 2 && selectedID == secondID, "Reimport selects a pet without adding a duplicate")
        for name in ["track.mp3","track.m4a"] where FileManager.default.fileExists(atPath:folder.appendingPathComponent(name).path){
            await loadSelection([folder.appendingPathComponent(name)])
            try check(musicName==name && importNote==nil,"Import "+name)
        }
        let window = panel.windowNumber
        toggleControls()
        try await checkPopover("added two pets")
        popover.performClose(nil)
        try await menu("custom-menu",dark:true)
        setLanguage(.english)
        try check(pets.count == 2 && musicName != nil && panel.isVisible, "Language preserves user files and window")
        try await menu("custom-menu-en",dark:true)
        let subfolder = folder.appendingPathComponent("another-folder")
        try FileManager.default.createDirectory(at: subfolder, withIntermediateDirectories: true)
        let third = subfolder.appendingPathComponent(model.lastPathComponent)
        try Data(contentsOf: folder.appendingPathComponent("third.glb")).write(to: third)
        let fourth = folder.appendingPathComponent("a-very-long-filename-for-the-fourth-pet.glb")
        let copy = folder.appendingPathComponent("duplicate.glb")
        try Data(contentsOf:model).write(to:copy)
        await loadSelection([copy,third,fourth,folder.appendingPathComponent("external.glb")])
        try check(pets.count == 4 && activePet?.name == fourth.lastPathComponent && importNote != nil,
                  "Renamed duplicate and invalid file leave four distinct pets")
        let thirdID = pets[2].id, fourthID = pets[3].id
        try check(pets[1].name == pets[2].name && secondID != thirdID && pets[1].thumbnail != pets[2].thumbnail,
                  "Different pets with the same file name keep independent previews")
        setEyeDetection(true)
        await selectPet(thirdID)
        try check(!eyeEnabled && panel.isVisible && activePet?.id == thirdID, "Switching pets stops detection and shows the new pet")
        try await menu("gallery-first",dark:true)
        try check(hasBeam && text(.aim) == "Aim", "Only a matching joint enables the local effect")
        beginAttack()
        try await wait(0.5)
        try check(score.effectPlayer?.isPlaying == true && !score.usingImport, "Pointer action uses its own sound")
        let locked=stage.frame?.target
        stage.seek(3.58)
        try check(stage.frame?.fired == true && (stage.frame?.beamPower ?? 0)>0,"Beam fires on the cue")
        try check(locked != nil && stage.frame?.target == locked,"Pointer position stays locked during the shot")
        cancel()
        try await wait(0.3)
        try check(!score.playing && score.effectPlayer == nil && !attacking, "Cancel clears the effect and audio")
        beginShow(fromNotch:notchMode)
        try await wait(0.5)
        try check(score.effectPlayer?.isPlaying == true && score.usingImport, "Entrance plays both music and local effects")
        cancel()
        try await wait(0.3)
        await selectPet(fourthID)
        try check(!hasBeam && !score.playing, "Switching pets restores the default pointer action")
        try await menu("gallery-second")
        await removePet(thirdID)
        try check(selectedID == fourthID && pets.count == 3, "Removing inactive pet keeps current selection")
        await selectPet(secondID)
        await removePet(fourthID)
        try check(pets.count == 2 && activePet?.turn == 1 && score.imported != nil, "Return from larger gallery")
        setEyeDetection(true)
        try check(!eyeEnabled && !supportsEyes && !supportsWallpaper && EyeDetector.starts==0,"No generic camera or global wallpaper")
        setLanguage(.english)
        await selectPet(firstID)
        try check(stage.kind == .generic && activePet?.animated == false && !wallpaper.isRunning, "Switch to plain mesh")
        await selectPet(secondID)
        try check(stage.kind == .generic && activePet?.animated == true && panel.windowNumber == window, "Switch back in same pet window")
        togglePause()
        try await wait(0.25)
        try check(stage.paused && stage.rate == 0,"Pause remains available")
        togglePause()
        try check(!wallpaper.monitorsInstalled && panel.ignoresMouseEvents && panel.frame.height<150 && panel.windowNumber==window && !panel.isOpaque && panel.isVisible,"Transparent window maintained")
        for _ in 1...2 {
            beginShow()
            try await wait(0.8)
            try check(score.playing && (score.imported?.currentTime ?? 0) > 0 && score.usingImport, "Manual entrance plays shared music")
            cancel()
            try await wait(0.3)
            try check(!score.playing && (score.imported?.currentTime ?? -1) == 0, "Cancellation silences music")
        }
        beginShow()
        try await wait(0.8)
        try check((score.imported?.currentTime ?? 0) > 0 && score.playing && score.usingImport,"Imported song during show")
        let length = score.imported!.duration
        try await wait(length)
        try check(score.playing && attacking && (score.imported?.currentTime ?? length) < length,"Short song looped without restarting the scene")
        toggleMute()
        try await wait(0.15)
        try check(score.silenced,"Mute during performance")
        toggleMute()
        setPetHidden(true)
        try await wait(0.22)
        try check(!score.playing,"Hide stops imported music")
        setPetHidden(false)
        setWallpaper(false)
        try await wait(0.42)
        try check(!wallpaper.isRunning && !eyeEnabled && loadIssue==nil, "Second round trip without renderer errors")
        try check(stage.textureWidth==2 && stagedModel==nil && !stage.hasShield && !stage.hasLake,
                  "Model switches leave only the selected texture, no staged mesh, shield or lake")
    }
}
