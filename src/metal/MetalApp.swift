import AppKit
import MetalKit
import UniformTypeIdentifiers

struct MetalChoice: Equatable {
    let id: String
    let name: String
    let url: URL
    var bundled: Bool { id == "@cat" || id == "@bird" }
}

// The preview has its own identity. The existing app's library is read-only.
@MainActor
final class MetalPetApp: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let menu = NSMenu()
    private var item: NSStatusItem!
    private(set) var pet: DesktopPet!
    private(set) var entries: [MetalChoice] = []
    private(set) var current: MetalChoice?
    private var errorMessage: String?
    private(set) var loading = false
    var fullTexture:Bool { prefs.bool(forKey:"originalTexture") }
    private let prefs = UserDefaults.standard
    private let original = UserDefaults.standard.persistentDomain(forName:"app.qiiwu.pet") ?? [:]
    private var language:InterfaceLanguage {
        let raw = prefs.string(forKey:InterfaceLanguage.preferenceKey) ?? (original[InterfaceLanguage.preferenceKey] as? String)
        return raw.flatMap(InterfaceLanguage.init(rawValue:)) ?? .system
    }
    private func text(_ phrase:Phrase) -> String { phrase.text(language) }
    private func local(_ zh:String,_ en:String) -> String { text(Phrase(zh,en)) }
    private var packFolder: URL {
        FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
            .appendingPathComponent("app.qiiwu.pet/Packs",isDirectory:true)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        item=NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        if let button=item.button {
            button.title=" Metal"
            button.font=NSFont.systemFont(ofSize:12,weight:.medium)
            button.image=NSImage(systemSymbolName:"cube.transparent",accessibilityDescription:"Qiiwu Metal")
            button.imagePosition = .imageLeading
            button.toolTip="Qiiwu Metal"
        }
        menu.delegate=self
        menu.autoenablesItems=false
        item.menu=menu
        do {
            guard let device=MTLCreateSystemDefaultDevice() else { throw PoseError.invalidRig }
            pet=try DesktopPet(device:device)
        } catch {
            let warning=NSAlert()
            warning.messageText=local("无法启动 Metal 渲染器","Metal is unavailable")
            warning.informativeText=local("请使用支持 Metal 的 Mac。","Use a Mac that supports Metal.")
            warning.runModal()
            NSApp.terminate(nil)
            return
        }
        reloadEntries()
        #if METAL_CHECK
        Task { @MainActor in await runChecks() }
        #else
        let id=prefs.string(forKey:"selection") ?? (original["selectedPack"] as? String)
        if let choice=entries.first(where:{ $0.id == id }) ?? entries.first {
            select(choice)
        } else { openPack() }
        #endif
    }

    func reloadEntries() {
        var list=[MetalChoice]()
        #if METAL_CHECK
        let files=ProcessInfo.processInfo.environment["QIIWU_TEST_PACK"].map { [URL(fileURLWithPath:$0)] } ?? []
        #else
        let files=(try? FileManager.default.contentsOfDirectory(at:packFolder,includingPropertiesForKeys:nil,
                   options:.skipsHiddenFiles)) ?? []
        #endif
        for url in files.sorted(by:{ $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }) {
            guard ["zip","qiiwu","coory"].contains(url.pathExtension.lowercased()),
                  let name=try? MetalAsset.packName(url) else { continue }
            list.append(MetalChoice(id:url.lastPathComponent,name:name,url:url))
        }
        for (id,resource,title) in [("@cat","Ginger",Phrase.catTitle),("@bird","Kingfisher",Phrase.birdTitle)] {
            if let file=Bundle.main.url(forResource:resource,withExtension:"glb") {
                list.append(MetalChoice(id:id,name:text(title),url:file))
            }
        }
        if let c=current,!list.contains(where:{ $0.url == c.url }) { list.insert(c,at:0) }
        entries=list
    }

    private func restricted(_ choice:MetalChoice) -> Bool {
        let key="notchOnly."+choice.id
        return prefs.object(forKey:key) as? Bool ?? original[key] as? Bool ?? choice.bundled
    }

    func select(_ choice:MetalChoice, originalTexture:Bool?=nil) {
        let keepPose=choice.url == current?.url
        let quality=originalTexture ?? fullTexture
        guard !loading, !keepPose || quality != fullTexture else { return }
        loading=true
        errorMessage=nil
        item.button?.title=" …"
        Task { @MainActor in
            defer { loading=false; item.button?.title=" Metal" }
            do {
                let asset=try await Task.detached(priority:.userInitiated) {
                    try autoreleasepool { try MetalAsset.load(choice.url) }
                }.value
                try autoreleasepool {
                    try pet.load(asset,restricted:restricted(choice),fullTexture:quality,preservePose:keepPose)
                }
                current=choice
                item.button?.toolTip="Qiiwu Metal"
                if !keepPose && pet.canUseLake && prefs.bool(forKey:"lake."+choice.id) {
                    changeLake(true)
                }
                if originalTexture != nil { prefs.set(quality,forKey:"originalTexture") }
                if choice.bundled || choice.url.deletingLastPathComponent().standardizedFileURL.path == packFolder.path {
                    prefs.set(choice.id,forKey:"selection")
                }
            } catch {
                #if METAL_CHECK
                print("Model error",error)
                #endif
                errorMessage=local("角色包无法加载，请换一个兼容的六足角色包。","Could not load this model. Choose a compatible six-leg pack.")
                item.button?.toolTip=errorMessage
                if current == nil { showMenu() }
            }
        }
    }

    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool) -> Bool {
        showMenu()
        return true
    }

    private func showMenu() {
        DispatchQueue.main.async { [weak self] in self?.item.button?.performClick(nil) }
    }

    @objc private func openPack() {
        let picker=NSOpenPanel()
        picker.allowedContentTypes=[.zip]
        picker.canChooseDirectories=false
        picker.allowsMultipleSelection=false
        picker.message=local("选择六足桌宠 ZIP。试用版只读打开，不复制到角色库。","Open a six-leg ZIP without copying it into your library.")
        NSApp.activate(ignoringOtherApps:true)
        picker.begin { [weak self] response in
            guard let self, response == .OK, let url=picker.url else { return }
            guard let name=try? MetalAsset.packName(url) else {
                self.errorMessage=self.local("请选择支持六足动作的角色包。","Select a six-leg character pack.")
                self.showMenu()
                return
            }
            self.select(MetalChoice(id:"file."+url.lastPathComponent,name:name,url:url))
        }
    }

    private func add(_ title:String,_ action:Selector?=nil,icon:String?=nil,checked:Bool=false,
                     enabled:Bool=true,key:String="") {
        let entry=NSMenuItem(title:title,action:action,keyEquivalent:key)
        entry.target=self
        entry.state=checked ? .on : .off
        entry.isEnabled=enabled && action != nil
        if let icon { entry.image=NSImage(systemSymbolName:icon,accessibilityDescription:nil) }
        menu.addItem(entry)
    }

    func menuNeedsUpdate(_ menu:NSMenu) {
        reloadEntries()
        menu.removeAllItems()
        add("Qiiwu Metal  ·  "+local("日常桌宠","Desktop pets"))
        if let errorMessage { add(errorMessage) }
        if loading { add(text(.reading)) }
        menu.addItem(.separator())
        for (index,c) in entries.enumerated() {
            let title = entries.filter({ $0.name == c.name }).count > 1 ? c.url.deletingPathExtension().lastPathComponent : c.name
            add(title,#selector(switchPet(_:)),checked:c.url == current?.url,enabled:!loading)
            menu.items.last?.tag=index
            if c.bundled, let url=Bundle.main.url(forResource:c.url.deletingPathExtension().lastPathComponent,withExtension:"png"),
               let icon=NSImage(contentsOf:url) {
                icon.size=NSSize(width:24,height:24)
                menu.items.last?.image=icon
            } else {
                menu.items.last?.image=NSImage(systemSymbolName:"cube",accessibilityDescription:nil)
            }
        }
        add(local("打开角色包…","Open Pack…"),#selector(openPack),icon:"folder",enabled:!loading,key:"o")
        if current != nil {
            menu.addItem(.separator())
            if pet.canUseLake {
                add(local("湖景壁纸","Lake wallpaper"),#selector(toggleLake),icon:"water.waves",
                    checked:pet.hasLake,enabled:!loading)
            }
            add(text(.patrolRange))
            add(text(.notchOnly),#selector(nearNotch),checked:pet.notchOnly,enabled:!loading)
            add(text(.roamFreely),#selector(freeRange),checked:!pet.notchOnly,enabled:!loading)
            add(local("使用原始分辨率贴图","Full-resolution texture"),#selector(toggleQuality),checked:fullTexture,enabled:!loading)
            menu.items.last?.toolTip=local("关闭时按最大 1024 像素加载，保留原文件。","Off loads up to 1024 pixels. The source file stays unchanged.")
            if NSScreen.screens.count>1 {
                let screenMenu=NSMenu()
                for (i,screen) in NSScreen.screens.enumerated() {
                    let row=NSMenuItem(title:screen.localizedName,action:#selector(chooseDisplay(_:)),keyEquivalent:"")
                    row.tag=i;row.target=self;row.state=pet.selectedDisplay==screen ? .on : .off
                    screenMenu.addItem(row)
                }
                add(local("显示器","Display"),icon:"display")
                menu.items.last?.isEnabled=true
                menu.items.last?.submenu=screenMenu
            }
            menu.addItem(.separator())
            add(text(pet.paused ? .resume : .pause),#selector(togglePause),icon:pet.paused ? "play" : "pause",enabled:!loading && !pet.hidden)
            add(text(pet.hidden ? .show : .hide),#selector(toggleHidden),icon:pet.hidden ? "eye" : "eye.slash",enabled:!loading)
            if !pet.hasLake {
                add(text(.flip),#selector(flip),icon:"arrow.triangle.2.circlepath",enabled:!loading && !pet.hidden)
            }
        }
        menu.addItem(.separator())
        let languages=NSMenu()
        for (choice,name) in [(InterfaceLanguage.system,text(.system)),(.chinese,"简体中文"),(.english,"English")] {
            let row=NSMenuItem(title:name,action:#selector(setLanguage(_:)),keyEquivalent:"")
            row.representedObject=choice.rawValue;row.target=self
            row.state=language==choice ? .on : .off
            languages.addItem(row)
        }
        add(text(.language),icon:"globe")
        menu.items.last?.isEnabled=true
        menu.items.last?.submenu=languages
        add(text(.quit)+" Qiiwu Metal",#selector(quit),key:"q")
    }
    @objc private func switchPet(_ sender:NSMenuItem) {
        if entries.indices.contains(sender.tag) { select(entries[sender.tag]) }
    }
    @objc private func toggleLake() { changeLake(!pet.hasLake) }

    func changeLake(_ enabled:Bool) {
        guard let current,pet.canUseLake else { return }
        do {
            try pet.setLake(enabled)
            prefs.set(enabled,forKey:"lake."+current.id)
            errorMessage=nil
        } catch {
            #if METAL_CHECK
            print("Lake error",error)
            #endif
            errorMessage=local("湖景加载失败，保留桌宠。","The lake could not load. Desktop mode is still available.")
            showMenu()
        }
    }
    func changeRange(_ restricted:Bool) {
        guard let current,restricted != pet.notchOnly else { return }
        prefs.set(restricted,forKey:"notchOnly."+current.id)
        pet.setRange(restricted)
    }
    @objc func toggleQuality() {
        if let current { select(current,originalTexture:!fullTexture) }
    }
    @objc private func nearNotch() { changeRange(true) }
    @objc private func freeRange() { changeRange(false) }
    @objc private func togglePause() { pet.togglePause() }
    @objc private func toggleHidden() { pet.toggleHidden() }
    @objc private func flip() { pet.flip() }
    @objc private func chooseDisplay(_ sender:NSMenuItem) {
        if NSScreen.screens.indices.contains(sender.tag) { pet.setScreen(NSScreen.screens[sender.tag]) }
    }
    @objc private func setLanguage(_ sender:NSMenuItem) { prefs.set(sender.representedObject,forKey:InterfaceLanguage.preferenceKey) }
    @objc private func quit() { NSApp.terminate(nil) }
    func applicationWillTerminate(_ notification: Notification) { pet?.stop() }
}

@main struct MetalLauncher {
    static func main() {
        let app=NSApplication.shared
        let owner=MetalPetApp()
        app.delegate=owner
        withExtendedLifetime(owner) { app.run() }
    }
}
