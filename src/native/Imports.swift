import AppKit
import UniformTypeIdentifiers

enum AssetKind: String, CaseIterable {
    case model, music
    var limit: Int { self == .model ? 30 : 24 }
    var formats: [String] { self == .model ? ["glb"] : ["mp3", "m4a", "wav"] }
}

struct LocalAsset: Codable {
    let name: String
    let ext: String
    let bytes: Data
    static func read(_ url: URL, kind: AssetKind) throws -> LocalAsset {
        let ext = url.pathExtension.lowercased()
        guard kind.formats.contains(ext) else { throw ImportIssue.format }
        let info = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard info.isRegularFile == true else { throw ImportIssue.format }
        guard let size = info.fileSize, size > 0, size <= kind.limit * 1024 * 1024 else { throw ImportIssue.size }
        let bytes = try Data(contentsOf: url)
        guard bytes.count == size else { throw ImportIssue.size }
        return LocalAsset(name: url.lastPathComponent, ext: ext, bytes: bytes)
    }
}
enum ImportIssue: Error { case size, format, save }

@MainActor
extension AppDelegate {
    func chooseFiles() { chooseFiles(musicOnly: false) }

    func chooseFiles(musicOnly: Bool) {
        guard !busy, started else { return }
        let picker = NSOpenPanel()
        let kinds = musicOnly ? [AssetKind.music] : AssetKind.allCases
        picker.allowedContentTypes = kinds.flatMap { $0.formats }.compactMap { UTType(filenameExtension: $0) }
        picker.allowsMultipleSelection = !musicOnly
        picker.canChooseDirectories = false
        picker.prompt = text(.load)
        picker.message = text(musicOnly ? .musicHint : .chooseHint)
        importing = true
        popover.performClose(nil)
        NSApp.activate(ignoringOtherApps: true)
        picker.begin { [weak self] result in
            guard let self else { return }
            let selected = picker.urls
            Task { @MainActor in
                self.importing = false
                if result == .OK { await self.loadSelection(selected) }
                self.refreshControls()
                if !self.popover.isShown { self.toggleControls() }
                if musicOnly { self.showSettings(true) }
            }
        }
    }

    func loadSelection(_ files: [URL]) async {
        guard started, !busy, !files.isEmpty else { return }
        importing = true
        defer { importing = false; refreshControls() }
        var models: [URL] = []
        var music: URL?
        for url in files {
            let ext = url.pathExtension.lowercased()
            if AssetKind.model.formats.contains(ext) { models.append(url) }
            else if AssetKind.music.formats.contains(ext) {
                guard music == nil else { importMessages = [.duplicate]; return }
                music = url
            } else { importMessages = [.fileType]; return }
        }

        importMessages = []
        var last: InstalledPet?
        for url in models {
            do {
                let file = try await Task.detached { try LocalAsset.read(url, kind: .model) }.value
                last = try await addPet(file, activate: url == models.last)
            } catch {
                await discardPreview()
                report(error, kind: .model, file: url, batch: files.count > 1)
            }
        }
        // If the last file failed, still select the last successful import.
        if let last, selectedID != last.id { await activate(last) }
        if let music {
            do {
                let file = try await Task.detached { try LocalAsset.read(music, kind: .music) }.value
                let track = try score.decode(file.bytes)
                do { try await Task.detached { [library] in try library.saveMusic(file) }.value }
                catch { throw ImportIssue.save }
                score.use(track)
                musicName = file.name
            } catch { report(error, kind: .music, file: music, batch: files.count > 1) }
        }
    }

    private func report(_ error: Error, kind: AssetKind, file: URL, batch: Bool) {
        let note: Phrase
        if let issue = error as? ImportIssue, issue == .size { note = .size(kind.limit) }
        else if let issue = error as? ImportIssue, issue == .save { note = .saveFailed }
        else if case MetalAssetError.external = error { note = .embedded }
        else { note = kind == .model ? .invalidModel : .invalidTrack }
        if batch {
            let name = file.lastPathComponent
            importMessages.append(Phrase("\(name) · \(note.zh)", "\(name) · \(note.en)"))
        } else { importMessages.append(note) }
    }

    private func prepare(_ bytes: Data, preview: Bool) async throws -> (Data?,Bool) {
        let model=try await Task.detached { try MetalAsset.model(bytes) }.value
        let thumbnail=preview ? try stage.portrait(model) : nil
        stagedModel=model
        return (thumbnail,model.animated)
    }

    private func discardPreview() async { stagedModel=nil }

    private func apply(_ pet: InstalledPet) async throws {
        guard let model=stagedModel else { throw ImportIssue.format }
        defer { stagedModel=nil }
        let anchor=BeamAnchor.load(from:effectFolder,id:pet.id)
        try stage.load(model,restricted:true,fullTexture:fullTexture,preservePose:false)
        stage.rotate(pet.turn)
        hasBeam=stage.attachBeam(joint:anchor?.joint,origin:anchor?.origin)
        score.setPack(nil)
        sceneSpec=nil
        endDetection()
        pack = nil
        UserDefaults.standard.removeObject(forKey:"selectedPack")
        selectedID = pet.id
        UserDefaults.standard.set(pet.id, forKey: "selectedPet")
        restorePetSettings()
    }

    private func addPet(_ file: LocalAsset, activate: Bool, turn: Int = 0) async throws -> InstalledPet {
        guard file.ext == "glb", file.bytes.count <= AssetKind.model.limit * 1024 * 1024 else { throw ImportIssue.format }
        let id = await Task.detached { InstalledPet.identifier(for: file.bytes) }.value
        if let pet = pets.first(where: { $0.id == id }) {
            // An identical file can also repair a damaged or missing local copy.
            do { try await Task.detached { [library] in try library.repair(pet, bytes: file.bytes) }.value }
            catch { throw ImportIssue.save }
            if activate && pet.id != selectedID {
                _ = try await prepare(file.bytes, preview: false)
                try await apply(pet)
            }
            return pet
        }

        let (thumbnail,animated) = try await prepare(file.bytes, preview:true)
        guard let data=thumbnail, NSImage(data:data) != nil else { throw ImportIssue.format }
        let pet = InstalledPet(id: id, name: file.name, thumbnail: data, animated: animated, added: Date(), turn: turn)
        do { try await Task.detached { [library] in try library.add(pet, bytes: file.bytes) }.value }
        catch { throw ImportIssue.save }
        pets.append(pet)
        if activate { try await apply(pet) } else { await discardPreview() }
        return pet
    }

    @discardableResult
    private func activate(_ pet: InstalledPet) async -> Bool {
        do {
            let bytes = try await Task.detached { [library] in
                let file = try LocalAsset.read(library.model(pet), kind: .model)
                guard InstalledPet.identifier(for: file.bytes) == pet.id else { throw ImportIssue.format }
                return file.bytes
            }.value
            _ = try await prepare(bytes, preview: false)
            try await apply(pet)
            return true
        } catch {
            await discardPreview()
            importMessages = [.missingModel]
            return false
        }
    }

    func selectPet(_ id: String) async {
        guard started, !busy, selectedID != id, let pet = pets.first(where: { $0.id == id }) else { return }
        importing = true
        refreshControls()
        importMessages = []
        await activate(pet)
        importing = false
        refreshControls()
    }

    func restoreLibrary() async {
        importing = true
        defer { importing = false; refreshControls() }
        let defaults = UserDefaults.standard
        do {
            pets = try await Task.detached { [library] in try library.list() }.value
            // v0.3 stored the sole model and its turn separately. Keep the old
            // data until the new copy and its rendered thumbnail are durable.
            if FileManager.default.fileExists(atPath: library.legacyModel.path) {
                let old = try await readAsset(library.legacyModel)
                _ = try await addPet(old, activate: true, turn: defaults.integer(forKey: "turn"))
                try FileManager.default.removeItem(at: library.legacyModel)
                defaults.removeObject(forKey: "turn")
            }
        } catch {
            await discardPreview()
            importMessages = [.missingModel]
        }
        scanPacks()
        if let key=defaults.string(forKey:"selectedPack") {
            if defaults.object(forKey:"wallpaper." + key) == nil {
                defaults.set(defaults.bool(forKey:"wallpaperMode"),forKey:"wallpaper." + key)
            }
            await activatePack(key)
        }
        defaults.removeObject(forKey:"wallpaperMode")
        if !hasModel {
            let id = defaults.string(forKey: "selectedPet")
            let ordered = pets.filter { $0.id == id } + pets.filter { $0.id != id }
            for pet in ordered { if await activate(pet) { break } }
        }
        if FileManager.default.fileExists(atPath: library.music.path) {
            do {
                let file = try await readAsset(library.music)
                guard AssetKind.music.formats.contains(file.ext), file.bytes.count <= AssetKind.music.limit * 1024 * 1024
                else { throw ImportIssue.format }
                score.use(try score.decode(file.bytes))
                musicName = file.name
            } catch { importMessages.append(.missingMusic) }
        }
    }

    private func readAsset(_ url: URL) async throws -> LocalAsset {
        try await Task.detached { try PropertyListDecoder().decode(LocalAsset.self, from: Data(contentsOf: url)) }.value
    }

    func rotateModel() {
        guard !busy, let index = pets.firstIndex(where: { $0.id == selectedID }) else { return }
        var pet = pets[index]
        pet.turn = (pet.turn + 1) % 4
        do {
            try library.update(pet)
            pets[index] = pet
            stage.rotate(pet.turn)
            importMessages = []
        } catch { importMessages = [.saveFailed] }
        refreshControls()
    }

    func removePet(_ id: String) async {
        guard started, !busy, let index = pets.firstIndex(where: { $0.id == id }) else { return }
        importing = true
        defer { importing = false; refreshControls() }
        do { try library.remove(pets[index]) }
        catch { importMessages = [.removeFailed]; return }
        pets.remove(at: index)
        importMessages = []
        guard selectedID == id else { return }
        endDetection()
        selectedID = nil
        hasBeam = false
        UserDefaults.standard.removeObject(forKey: "selectedPet")
        for pet in pets[index...] + pets[..<index] { if await activate(pet) { return } }
        paused = false
        manuallyHidden = false
        stage.clear()
        updatePetVisibility()
    }

    func removeMusic() {
        guard !busy else { return }
        do {
            if FileManager.default.fileExists(atPath: library.music.path) { try FileManager.default.removeItem(at: library.music) }
            score.use(nil)
            musicName = nil
            importMessages = []
        } catch { importMessages = [.removeFailed] }
        refreshControls()
    }
}
