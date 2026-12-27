import Foundation

enum InterfaceLanguage: String, CaseIterable {
    case system, chinese = "zh-Hans", english = "en"

    static let preferenceKey = "interfaceLanguage"

    init(defaults: UserDefaults = .standard) {
        self = Self(rawValue: defaults.string(forKey: Self.preferenceKey) ?? "") ?? .system
    }

    func resolved(preferences: [String] = Locale.preferredLanguages) -> InterfaceLanguage {
        guard self == .system else { return self }
        for id in preferences {
            let language = id.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first
            switch language {
            case "zh", "cmn", "yue": return .chinese
            case "en": return .english
            default: continue
            }
        }
        return .english
    }

    func save(to defaults: UserDefaults = .standard) {
        if self == .system { defaults.removeObject(forKey: Self.preferenceKey) }
        else { defaults.set(rawValue, forKey: Self.preferenceKey) }
    }
}

// Keep both translations of live state so changing languages also updates
// messages that arrived earlier, including those from the camera worker.
struct Phrase: Equatable, Sendable {
    let zh, en: String
    init(_ zh: String, _ en: String) { self.zh = zh; self.en = en }
    func text(_ language: InterfaceLanguage) -> String {
        language.resolved() == .chinese ? zh : en
    }

    static let language = Phrase("语言", "Language")
    static let system = Phrase("跟随系统", "System")
    static let loading = Phrase("正在加载…", "Loading…")
    static let hidden = Phrase("桌宠已隐藏", "Pet hidden")
    static let reading = Phrase("正在读取本地文件…", "Reading local files…")
    static let entering = Phrase("正在登场", "Making an entrance")
    static let pointing = Phrase("正在点亮鼠标", "Lighting up the pointer")
    static let listening = Phrase("等待闭眼召唤", "Waiting for you to close your eyes")
    static let paused = Phrase("已暂停", "Paused")
    static let lakePatrol = Phrase("正在湖边巡游", "Exploring the lake")
    static let edgePatrol = Phrase("正在沿屏幕边缘巡游", "Patrolling the screen edges")
    static let notchPatrol = Phrase("正在刘海两侧活动", "Playing by the notch")
    static let underNotch = Phrase("正在刘海下沿活动", "Playing under the notch")
    static let topCenterPatrol = Phrase("正在屏幕顶部中央活动", "Playing at the top center of the screen")
    static let topPatrol = Phrase("正在屏幕顶部活动", "Playing at the top of the screen")
    static let quit = Phrase("退出", "Quit")
    static let lakeHint = Phrase("点击桌面上的湖水，激起波纹。", "Click the water to make ripples.")
    static let pets = Phrase("我的宠物", "My pets")
    static let revealPet = Phrase("定位当前宠物", "Show current pet")
    static let selectMusic = Phrase("选择…", "Choose…")
    static let previous = Phrase("上一页", "Previous page")
    static let next = Phrase("下一页", "Next page")
    static let add = Phrase("添加…", "Add…")
    static let animated = Phrase("动画模型", "Animated model")
    static let still = Phrase("静态模型", "Static model")
    static let musicHint = Phrase("可选 · MP3、M4A 或 WAV，最大 24 MB", "Optional · MP3, M4A or WAV · Up to 24 MB")
    static let rotate = Phrase("旋转 90°", "Rotate 90°")
    static let rotateModel = Phrase("旋转模型", "Rotate model")
    static let remove = Phrase("移除", "Remove")
    static let removeModel = Phrase("移除这只宠物", "Remove this pet")
    static let removeMusic = Phrase("移除登场音乐", "Remove entrance music")
    static let removeHint = Phrase("仅删除应用内副本，保留原文件", "Remove the app’s copy and keep the original file")
    static let chooseFiles = Phrase("添加宠物和音乐…", "Add pets and music…")
    static let resume = Phrase("继续", "Resume")
    static let pause = Phrase("暂停", "Pause")
    static let keepVisible = Phrase("常驻", "Stay")
    static let show = Phrase("显示", "Show")
    static let hide = Phrase("隐藏", "Hide")
    static let unmute = Phrase("取消静音", "Unmute")
    static let mute = Phrase("静音", "Mute")
    static let flip = Phrase("翻跟头", "Flip")
    static let tracking = Phrase("正在追踪鼠标", "Tracking the pointer")
    static let aim = Phrase("瞄准鼠标", "Aim")
    static let aimHint = Phrase("一秒后瞄准鼠标位置", "Track the pointer after one second")
    static let ping = Phrase("点亮鼠标", "Glow")
    static let pingHint = Phrase("一秒后点亮鼠标位置", "Light up the pointer after one second")
    static let stop = Phrase("停止演出", "Stop show")
    static let lakeEntrance = Phrase("踏水登场", "Enter from the lake")
    static let edgeEntrance = Phrase("沿边登场", "Enter from the edge")
    static let notchEntrance = Phrase("刘海登场", "Enter from the notch")
    static let entrance = Phrase("登场演出", "Make an entrance")
    static let palm = Phrase("手掌盾反", "Palm parry")
    static let palmHint = Phrase("张掌保持到开炮。指尖左倾、右倾或竖掌下移可改变反射方向。开炮前向前推掌可触发慢动作。没挡住会出现短暂碎屏特效。", "Hold your palm up until the shot. Tilt your fingers left or right, or lower your hand to redirect. Push just before firing for slow motion. A miss briefly simulates cracked glass.")
    static let palmPrivacy = Phrase("登场时才打开摄像头，开炮或取消后关闭，最长 13 秒。画面不保存、不上传。", "The camera starts at entrance and stops at firing or cancellation, within 13 seconds. Frames stay on this Mac and are never saved.")
    static let palmReady = Phrase("正在识别手掌", "Watching for an open hand")
    static let palmError = Phrase("暂时无法识别手掌", "Hand tracking unavailable")
    static let eye = Phrase("闭眼检测", "Eye closure detection")
    static let recalibrate = Phrase("重新校准", "Recalibrate")
    static let eyeOn = Phrase("Qiiwu · 闭眼检测已开启", "Qiiwu · Eye closure detection is on")
    static let eyeActive = Phrase("等待时隐藏桌宠，闭眼约半秒即可召唤。", "Your pet stays hidden until you close your eyes for half a second.")
    static let eyePrivacy = Phrase("闭眼半秒，召唤桌宠登场。\n摄像头画面只在本机处理，不保存、不上传。", "Close your eyes for half a second to summon your pet. Camera frames stay on your Mac and are never saved or uploaded.")

    static let allowCamera = Phrase("请允许摄像头访问", "Allow camera access to continue.")
    static let settings = Phrase("请在「系统设置 → 隐私与安全性 → 摄像头」中允许 Qiiwu 访问，再打开开关。", "Allow Qiiwu in System Settings → Privacy & Security → Camera, then turn the feature on again.")
    static let cameraSettings = Phrase("打开摄像头设置", "Open Camera Settings")
    static let cameraRestricted = Phrase("系统限制了摄像头访问，请检查屏幕使用时间或设备管理设置。", "Camera access is restricted. Check Screen Time or device management settings.")
    static let cameraRelaunch = Phrase("Qiiwu 已被移动或替换。请退出，再从新位置打开。", "Qiiwu was moved or replaced. Quit and reopen it from its new location.")
    static let palmTimeout = Phrase("登场超时，已停止手掌检测。", "The entrance timed out. Hand detection has stopped.")
    static let calibrating = Phrase("请睁眼看镜头约 2 秒，完成校准", "Look at the camera with your eyes open for 2 seconds.")
    static let noCamera = Phrase("没有找到摄像头", "No camera found.")
    static let cameraBusy = Phrase("摄像头暂不可用", "Camera temporarily unavailable.")
    static let cameraFailed = Phrase("摄像头不可用，检测已关闭。请检查设备后重试。", "Camera unavailable. Detection stopped. Check the camera and try again.")
    static let suspended = Phrase("演出中，暂缓检测", "Detection paused during the show.")
    static let faceCamera = Phrase("请正对镜头，让双眼可见", "Face the camera so both eyes are visible.")
    static let armed = Phrase("检测中 · 闭眼约半秒触发", "Ready. Close your eyes for half a second.")
    static let retryCalibration = Phrase("请睁眼看镜头，重新校准", "Look at the camera with your eyes open to recalibrate.")
    static let summoned = Phrase("检测到闭眼，桌宠出场", "Eyes closed. Here comes your pet!")
    static let cooling = Phrase("冷却中，睁眼后再次检测", "Cooling down. Open your eyes to reset.")
    static let closed = Phrase("闭眼中…", "Eyes closed…")
    static let open = Phrase("检测中 · 已睁眼", "Watching for eye closure.")
    static let eyesMissing = Phrase("暂时未能识别双眼", "Couldn’t detect both eyes.")
    static let startingCamera = Phrase("正在启动摄像头…", "Starting camera…")
    static let lakeFailed = Phrase("湖景加载失败，请重试", "Couldn’t load the lake. Try again.")
    static let lakeFallback = Phrase("湖景载入失败，已切回桌宠", "Lake unavailable. Back in pet mode.")
    static let startFailed = Phrase("画面载入失败，请重新打开", "Display unavailable. Reopen Qiiwu.")
    static let playbackFailed = Phrase("无法播放音乐，请尝试其他音频。", "Playback failed. Try a different track.")
    static let load = Phrase("加载", "Load")
    static let chooseHint = Phrase("按住 ⌘ 可选择多个 GLB 模型和一首登场音乐。", "Hold ⌘ to select multiple GLB models and one music track.")
    static let fileType = Phrase("请选择 GLB、MP3、M4A 或 WAV 文件。", "Choose a GLB, MP3, M4A or WAV file.")
    static let duplicate = Phrase("每次只能添加一首登场音乐。", "Choose only one music track at a time.")
    static let missingModel = Phrase("保存的模型未能加载，请重新选择文件。", "Couldn’t reload your model. Choose the file again.")
    static let missingMusic = Phrase("保存的登场音乐未能加载，请重新选择文件。", "Couldn’t reload your music. Choose the file again.")
    static func size(_ limit: Int) -> Phrase {
        Phrase("请选择非空文件，最大 \(limit) MB。", "Choose a nonempty file up to \(limit) MB.")
    }
    static let saveFailed = Phrase("保存失败，已保留原设置。", "Save failed. Your previous settings were kept.")
    static let embedded = Phrase("请把所有贴图和网格嵌入同一个 GLB。", "Embed all textures and meshes in one GLB file.")
    static let invalidModel = Phrase("模型不可用，请使用自带贴图的未压缩 GLB 2.0。", "Use an uncompressed GLB 2.0 file with embedded textures.")
    static let invalidTrack = Phrase("无法播放，请使用 MP3、M4A 或 WAV。", "Couldn’t play this file. Use MP3, M4A or WAV.")
    static let removeFailed = Phrase("无法移除本地副本，请重试。", "Couldn’t remove the local copy. Try again.")
}

extension Phrase {
    static let packFailed = Phrase("无法读取角色包，请检查文件和资源。","Could not load the pack. Check its contents.")
    static let importPack = Phrase("导入包…","Import pack…")
    static let openPacks = Phrase("打开角色包目录","Open packs folder")
    static let peck = Phrase("啄苹果","Peck the Apple")
    static let perchHint = Phrase("点击桌面，让宠物前往附近的落点。","Click the desktop to move your pet to a nearby perch.")
}

extension Phrase {
    static let catTitle = Phrase("橘猫","Ginger cat")
    static let birdTitle = Phrase("翠鸟","Kingfisher")
    static let builtin = Phrase("内置","Built-in")
    static let packKind = Phrase("角色包","Pack")
    static let general = Phrase("全局设置","General settings")
    static let petSettings = Phrase("宠物设置","Pet settings")
    static let pickPet = Phrase("选择一只宠物，查看它的设置。","Choose a pet to see its settings.")
    static let petWallpaper = Phrase("专属壁纸","Wallpaper")
    static let patrolRange = Phrase("活动范围", "Roaming area")
    static let notchOnly = Phrase("仅刘海", "Notch only")
    static let roamFreely = Phrase("自由活动", "Roam freely")
    static let patrolRangeHint = Phrase("控制巡游和重生位置。切换时会停止摄像头检测。", "Controls roaming and respawning. Changing the area stops camera detection.")
    static let sharedMusic = Phrase("默认登场音乐","Default entrance music")
    static let sharedHint = Phrase("仅用于没有自带音乐的宠物。","Only for pets without their own music.")
    static let back = Phrase("返回","Back")
    static let allMuted = Phrase("全部静音","Mute all")
}
