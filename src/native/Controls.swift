import SwiftUI

/// The status bar is the only control surface. All actions use the live app state.
struct Controls: View {
  static let width: CGFloat = 364
  @ObservedObject var app: AppDelegate
  var maximumHeight: CGFloat? = nil
  private var lake: Bool { app.wallpaper.isRunning }
  private let accent = Color(red: 0.05, green: 0.43, blue: 0.45)
  private func t(_ key: Phrase) -> String { app.text(key) }

  private var languagePicker: some View {
    HStack {
      Label(t(.language), systemImage: "globe").font(.callout)
      Spacer()
      Picker(t(.language), selection: Binding(get: { app.language }, set: app.setLanguage)) {
        Text(t(.system)).tag(InterfaceLanguage.system)
        Text("中文").tag(InterfaceLanguage.chinese)
        Text("English").tag(InterfaceLanguage.english)
      }
      .labelsHidden().pickerStyle(.segmented).controlSize(.small)
    }
  }

  private var patrolRangePicker: some View {
    HStack {
      Label(t(.patrolRange), systemImage: "arrow.left.and.right").font(.callout)
      Spacer()
      Picker(t(.patrolRange), selection: Binding(get: { app.notchOnly }, set: app.setNotchOnly)) {
        Text(t(.notchOnly)).tag(true)
        Text(t(.roamFreely)).tag(false)
      }
      .labelsHidden().pickerStyle(.segmented).controlSize(.small)
      .accessibilityHint(t(.patrolRangeHint))
    }
    .help(t(.patrolRangeHint))
    .disabled(app.busy || !app.started)
  }

  private var status: Phrase {
    if let error = app.loadIssue { return error }
    if !app.started { return .loading }
    if app.manuallyHidden { return .hidden }
    if app.importing { return .reading }
    if !app.hasModel { return .pickPet }
    if app.requestingCamera != nil { return .allowCamera }
    if app.performing { return app.cinematic ? .entering : app.hasBeam ? .tracking : .pointing }
    if app.eyeEnabled { return .listening }
    if app.paused { return .paused }
    if app.supportsPatrolRange && app.notchOnly {
      if app.notchCutout == nil { return .topCenterPatrol }
      return lake ? .underNotch : .notchPatrol
    }
    if lake && app.pack?.lake == false { return Phrase("正在壁纸中活动","Exploring the wallpaper") }
    if app.edgeMode { return .edgePatrol }
    return lake ? .lakePatrol : app.notchMode ? .notchPatrol : .topPatrol
  }

  private var showTitle: Phrase {
    if app.performing { return .stop }
    if app.actions.contains(.peck) { return .peck }
    if lake && app.pack?.lake == true { return .lakeEntrance }
    if app.edgeMode { return .edgeEntrance }
    return app.notchMode ? .notchEntrance : .entrance
  }

  private func action(_ title: String, _ icon: String, perform: @escaping () -> Void) -> some View {
    Button(action: perform) {
      VStack(spacing: 5) {
        Image(systemName: icon).font(.system(size: 16)).frame(height: 20)
        Text(title).font(.system(size: 12)).lineLimit(1).minimumScaleFactor(0.8)
      }
      .frame(maxWidth: .infinity, minHeight: 52)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(title)
  }

  private var music: some View {
    HStack(spacing: 10) {
      Image(systemName: "music.note").foregroundStyle(accent).frame(width: 20)
      VStack(alignment: .leading, spacing: 3) {
        Text(t(.sharedMusic)).fontWeight(.medium)
        Text(app.musicName ?? t(.musicHint)).lineLimit(1).truncationMode(.middle)
          .font(.caption).foregroundStyle(.secondary).help(app.musicName ?? t(.musicHint))
      }
      Spacer(minLength: 0)
      if app.musicName != nil {
        Button(t(.remove), action: app.removeMusic).buttonStyle(.link)
          .help(t(.removeHint)).accessibilityLabel(t(.removeMusic))
      } else {
        Button(t(.selectMusic)) { app.chooseFiles(musicOnly: true) }.buttonStyle(.link)
      }
    }
  }

  var body: some View {
    if let maximumHeight {
      ViewThatFits(in: .vertical) {
        content
        ScrollView(.vertical) { content }.frame(height: maximumHeight)
      }
      .frame(width: Self.width).frame(maxHeight: maximumHeight)
      .fixedSize(horizontal: false, vertical: true)
    } else {
      content
    }
  }


  private var title: String {
    if let pack = app.pack { return t(pack.title) }
    return ((app.activePet?.name ?? "") as NSString).deletingPathExtension
  }

  private var header: some View {
    HStack(spacing:10) {
      if app.showPreferences {
        Button { app.showSettings(false) } label: { Image(systemName:"chevron.left") }
          .accessibilityLabel(t(.back)).buttonStyle(.borderless)
        Text(t(.general)).font(.headline)
        Spacer()
      } else {
        Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:34,height:34)
        Text("Qiiwu").font(.system(size:17,weight:.semibold))
        Spacer()
        Button { app.showSettings(true) } label: {
          Image(systemName:"gearshape").font(.system(size:16))
        }.buttonStyle(.borderless).help(t(.general)).accessibilityLabel(t(.general))
      }
      Divider().frame(height:15)
      Button(t(.quit),action:app.quitApp).buttonStyle(.borderless).keyboardShortcut("q")
    }
  }

  private var general: some View {
    VStack(alignment:.leading,spacing:14) {
      languagePicker
      HStack {
        Label(t(.allMuted),systemImage:"speaker.slash")
        Spacer()
        Toggle(t(.allMuted),isOn:Binding(get:{app.muted},set:{_ in app.toggleMute()}))
          .labelsHidden().toggleStyle(.switch).controlSize(.small)
      }
      Divider()
      music.disabled(!app.started || app.busy)
      Text(t(.sharedHint)).font(.caption).foregroundStyle(.secondary)
    }
  }

  private var settings: some View {
    VStack(alignment:.leading,spacing:11) {
      HStack {
        Text(title).font(.system(size:15,weight:.semibold)).lineLimit(1).truncationMode(.middle)
        Spacer()
        if !app.actions.isEmpty || app.supportsWallpaper || app.supportsPatrolRange || app.activePet != nil {
          Text(t(.petSettings)).font(.caption).foregroundStyle(.secondary)
        }
      }
      Text(t(status)).font(.callout).foregroundStyle(.secondary)
      if let pet = app.activePet {
        HStack {
          Label(t(pet.animated ? .animated : .still),systemImage:"cube")
          Spacer()
          Button(t(.rotate),action:app.rotateModel)
          Button(t(.remove)) { Task { await app.removePet(pet.id) } }.help(t(.removeHint))
        }.font(.callout).buttonStyle(.borderless).disabled(app.busy)
      }
      if app.supportsWallpaper, let pack = app.pack {
        HStack {
          Label(t(.petWallpaper),systemImage:pack.lake ? "water.waves" : "photo")
          Spacer()
          Text(t(pack.wallpaper)).lineLimit(1).foregroundStyle(.secondary)
          Toggle(t(.petWallpaper),isOn:Binding(get:{lake},set:app.setWallpaper))
            .labelsHidden().toggleStyle(.switch).controlSize(.small).disabled(app.busy || !app.started)
        }
        if lake {
          Text(t(pack.lake ? .lakeHint : .perchHint)).font(.caption).foregroundStyle(.secondary)
        }
      }
      if app.supportsPatrolRange { patrolRangePicker }
      if app.pack != nil {
        let textureLabel=t(Phrase("原始分辨率贴图","Full-resolution texture"))
        HStack {
          Label(textureLabel,systemImage:"square.grid.3x3").accessibilityHidden(true)
          Spacer()
          Toggle(textureLabel,isOn:Binding(get:{app.fullTexture},set:{_ in app.toggleTexture()}))
            .labelsHidden().toggleStyle(.switch).controlSize(.small)
            .accessibilityLabel(Text(textureLabel)).disabled(app.busy)
        }.help(t(Phrase("默认按最长边 1024 像素加载。","The default uses up to 1024 pixels on the longest side.")))
      }
      if app.supportsEyes {
        VStack(alignment:.leading,spacing:5) {
          HStack {
            Label(t(.eye),systemImage:"video")
            Spacer()
            if app.eyeEnabled && app.eyeRunning && !app.performing { Button(t(.recalibrate),action:app.recalibrateEyes).buttonStyle(.link) }
            Toggle(t(.eye),isOn:Binding(get:{app.eyeEnabled || app.requestingCamera == .eye},set:app.setEyeDetection))
              .labelsHidden().toggleStyle(.switch).controlSize(.small)
              .disabled(!app.eyeEnabled && app.requestingCamera != .eye && (!app.canPerform || app.wallpaper.suspended))
          }
          HStack {
            Label(t(.palm),systemImage:"hand.raised")
            Spacer()
            Toggle(t(.palm),isOn:Binding(get:{app.palmEnabled || app.requestingCamera == .palm},set:app.setPalmDetection))
              .labelsHidden().toggleStyle(.switch).controlSize(.small)
              .disabled(!app.palmEnabled && app.requestingCamera != .palm && (!app.canPerform || app.wallpaper.suspended))
          }
          if app.palmEnabled {
            Text(t(.palmHint)).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
          }
          if let message=app.eyeMessage, app.requestingCamera == nil {
            Text(t(message)).foregroundColor(.orange).fixedSize(horizontal:false,vertical:true)
            if message == .settings,
               let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") {
              Link(t(.cameraSettings),destination:url)
            }
          }
          Text(t(app.eyeEnabled ? .eyeActive : app.palmEnabled ? .palmPrivacy : .eyePrivacy)).font(.caption)
            .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        }
      }
      if app.offersFlip || !app.actions.isDisjoint(with: [.pause, .hide, .aim]) {
        HStack(spacing:0) {
          if app.actions.contains(.pause) {
            action(app.paused ? t(.resume) : t(.pause),app.paused ? "play.fill" : "pause.fill",perform:app.togglePause)
              .disabled(!app.canPerform || app.eyeEnabled)
          }
          if app.actions.contains(.hide) {
            action(app.eyeEnabled ? t(.keepVisible) : app.manuallyHidden ? t(.show) : t(.hide),
                   app.manuallyHidden || app.eyeEnabled ? "eye" : "eye.slash",perform:app.togglePetVisibility)
              .disabled(!app.started || app.importing)
          }
          if app.offersFlip {
            action(t(.flip),"arrow.triangle.2.circlepath",perform:app.flipNotch).disabled(!app.canPerform)
          }
          if app.actions.contains(.aim) {
            action(t(.aim),"scope",perform:app.queueAttack).help(t(.aimHint)).disabled(!app.canPerform)
          }
        }.padding(.vertical,2).background(.primary.opacity(0.045),in:RoundedRectangle(cornerRadius:10))
      }
      if app.hasShow || app.performing {
        Button(action:app.performing ? app.cancel : app.queueShow) {
          Label(t(showTitle),
                systemImage:app.performing ? "stop.fill" : "play.fill").frame(maxWidth:.infinity)
        }
        .controlSize(.large).buttonStyle(.borderedProminent).tint(app.performing ? .red : accent)
        .disabled(!app.canPerform && !app.performing)
      }
    }
  }

  private var content: some View {
    VStack(alignment:.leading,spacing:13) {
      header
      if app.showPreferences { Divider(); general }
      else {
        PetGallery(app:app,accent:accent).disabled(!app.started || app.busy)
        Divider()
        if app.hasModel { settings }
        else { Text(t(status)).foregroundStyle(.secondary) }
      }
      if let issue = app.loadIssue.map(t) ?? app.importNote {
        Text(issue).font(.callout).foregroundStyle(.orange).lineLimit(3).help(issue)
      }
    }.padding(17).frame(width:Self.width,alignment:.leading).fixedSize(horizontal:false,vertical:true)
  }
}
