import AppKit
import UniformTypeIdentifiers

enum PetAction: String, Hashable {
    case pause, hide, flip, aim, entrance, peck
}

struct CharacterPack {
    let actions: Set<PetAction>
    let key: String
    let name: String
    let scene: String
    let backdrop: String
    let driver: String
    let hasTrack: Bool
    let eyeSummon: Bool
    var bird: Bool { driver == "avian" }
    var lake: Bool { scene == "lake" }
    var title: Phrase {
        switch key {
        case "@cat": return Phrase("橘猫","Ginger cat")
        case "@bird": return Phrase("翠鸟","Kingfisher")
        default: return Phrase(name,name)
        }
    }
    var wallpaper: Phrase {
        if lake { return Phrase(backdrop,"Lake") }
        if key == "@bird" { return Phrase("晨雾山林","Misty grove") }
        return Phrase(backdrop,backdrop)
    }
}

extension PetLibrary {
    var packs: URL { folder.appendingPathComponent("Packs",isDirectory:true) }
    static let packExtensions = ["zip", "qiiwu", "coory"]
    func listPacks() throws -> [URL] {
        let fm=FileManager.default
        try fm.createDirectory(at:packs,withIntermediateDirectories:true)
        return try fm.contentsOfDirectory(at:packs,includingPropertiesForKeys:nil,options:.skipsHiddenFiles)
            .filter { Self.packExtensions.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }
    static func readPack(_ url:URL) throws -> Data {
        let info=try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true else { throw ImportIssue.format }
        let limit=50*1024*1024
        guard let size=info.fileSize, size>0, size<=limit else { throw ImportIssue.size }
        let handle=try FileHandle(forReadingFrom:url)
        defer { try? handle.close() }
        guard let data=try handle.read(upToCount:limit+1),data.count==size else { throw ImportIssue.format }
        return data
    }
}

extension AppDelegate {
    func packURL(for key:String) -> URL? {
        if let pet=BundledPet(rawValue:key) { return pet.archive }
        return packFiles.first { $0.lastPathComponent == key }
    }

    @MainActor func previewBuiltins() {
        // Load only the portraits at startup. Decode the selected skin on demand.
        for pet in BundledPet.allCases {
            guard pet.archive != nil,
                  let file=Bundle.main.url(forResource:pet.resource,withExtension:"png"),
                  let portrait=NSImage(contentsOf:file) else {
                importMessages=[.packFailed]
                continue
            }
            packIcons[pet.rawValue]=portrait
        }
    }

    func scanPacks() {
        do { packFiles=try library.listPacks() }
        catch { importMessages=[.packFailed] }
    }
    func pickPack() {
        guard started,!busy else { return }
        let picker=NSOpenPanel()
        picker.allowedContentTypes=PetLibrary.packExtensions.compactMap { UTType(filenameExtension:$0) }
        picker.message=text(Phrase("选择 ZIP 角色包，无需解压。也支持旧版 .qiiwu 和 .coory 文件。",
                                   "Choose a ZIP pet pack without unzipping it. Legacy .qiiwu and .coory files also work."))
        importing=true
        popover.performClose(nil)
        NSApp.activate(ignoringOtherApps:true)
        picker.begin { [weak self] result in
            Task { @MainActor in
                guard let self else { return }
                self.importing=false
                if result == .OK, let url=picker.url { await self.choosePack(url.lastPathComponent,external:url) }
                if !self.popover.isShown { self.toggleControls() }
            }
        }
    }

    @MainActor func choosePack(_ key:String,external:URL?=nil) async {
        guard started,!busy else { return }
        importing=true
        refreshControls()
        defer { importing=false;scanPacks();refreshControls() }
        await activatePack(key,external:external)
    }

    @MainActor func activatePack(_ requested:String,external:URL?=nil) async {
        var staged:URL?
        do {
            var key=requested
            let bundled=BundledPet(rawValue:key) != nil
            var source=external ?? packURL(for:key)
            if let file=external {
                guard !bundled,PetLibrary.packExtensions.contains(file.pathExtension.lowercased()),!key.hasPrefix(".") else { throw ImportIssue.format }
                let bytes=try await Task.detached { try PetLibrary.readPack(file) }.value
                let existing=packFiles.first { FileManager.default.contentsEqual(atPath:file.path,andPath:$0.path) }
                if let existing { key=existing.lastPathComponent }
                else {
                    let base=file.deletingPathExtension().lastPathComponent
                    var dest=library.packs.appendingPathComponent(file.lastPathComponent)
                    var n=2
                    while FileManager.default.fileExists(atPath:dest.path){
                        dest=library.packs.appendingPathComponent("\(base) \(n).zip")
                        n+=1
                    }
                    try bytes.write(to:dest,options:.withoutOverwriting)
                    staged=dest
                    key=dest.lastPathComponent
                }
                source=library.packs.appendingPathComponent(key)
            }
            guard let url=source else { throw ImportIssue.format }
            let selected=key
            let payload=try await Task.detached {
                try autoreleasepool { try PackPayload(key:selected,url:url) }
            }.value
            let profile=try SoundProfile(payload)
            let portrait = bundled && packIcons[key] != nil ? nil : try stage.portrait(payload.asset)
            try stage.load(payload.asset,restricted:payload.info.driver != "six-leg" || notchPreference(key),
                           fullTexture:fullTexture,preservePose:false,shield:payload.shield)
            endDetection()
            score.setPack(profile)
            sceneSpec=payload.grove
            showHits=payload.hits;showReach=payload.reach
            pack=payload.info
            if !supportsWallpaper { UserDefaults.standard.removeObject(forKey:"wallpaper."+key) }
            selectedID=nil
            if let portrait { packIcons[key]=NSImage(data:portrait) }
            hasBeam=actions.contains(.aim)
            importMessages=[]
            loadIssue=nil
            UserDefaults.standard.set(key,forKey:"selectedPack")
            restorePetSettings()
        } catch {
            if let staged { try? FileManager.default.removeItem(at:staged) }
            importMessages=[.packFailed]
        }
    }
}
