import AppKit
import MetalKit
import simd

private final class TransparentSurface: MTKView {
    override var isOpaque: Bool { false }
}

// Metal advances the pet every frame. AppKit only moves the panel when
// the pet runs out of space inside its transparent margins.
@MainActor
final class DesktopPet: NSObject, MTKViewDelegate {
    private let surface: MTKView
    let panel: PetPanel
    private let renderer: MetalRenderer
    private var actor: PetMotion?
    let wallpaper=LakeWindow()
    private(set) var grove:MetalGrove?
    private var groveSpec:GroveSpec?
    private var backingPanel:PetPanel?
    private var shieldData:Data?
    private var anchor:(String,PetPoint)?
    private var performance:MetalShow?
    private var journey=LakeJourney()
    private var crossing=false
    private var ridge:Float=0,lip:Float=0
    private var lastShot:CGPoint?
    private var preparing=false
    private var redirected=0
    private(set) var frame:BattleFrame?
    var input:(()->ShowInput)?
    var onFrame:((BattleFrame)->Void)?
    var onFinish:(()->Void)?
    var onFailure:(()->Void)?
    var hasShield:Bool { shieldData != nil }
    var active:Bool { performance != nil }
    var statusPose:PatrolPose? { latest }
    var kind:PetSpecies? { actor?.species }
    private(set) var lake:LakeScene?
    var hasLake:Bool { lake != nil }
    var canUseLake:Bool { actor?.species == .guardian || actor?.species == .generic }
    #if METAL_CHECK
    var timing:LakeTiming { renderer.timing }
    var pixels:CGSize { surface.drawableSize }
    #endif
    private var route = MetalPatrol()
    private var latest: PatrolPose?
    private var clock: Timer?
    private var previous: Double = 0
    private var elapsed: Float = 0
    private var flipTime: Float?
    private var stopped = false
    private var systemSleeping = false
    private var displaySleeping = false
    private var displayNumber: NSNumber?
    private var screenBounds = CGRect.zero
    private(set) var cutout: CGRect?
    private var model = matrix_identity_float4x4
    private var projection = matrix_identity_float4x4
    private var pendingOrigin: CGPoint?
    private var pulse: Float = 0
    private(set) var notchOnly = false
    private(set) var paused = false
    private(set) var hidden = false
    private(set) var rate = 0
    var selectedDisplay: NSScreen? {
        NSScreen.screens.first { Self.displayID($0) == displayNumber }
    }

    init(device: MTLDevice) throws {
        let box=NSRect(x:0,y:0,width:180,height:180)
        let view=TransparentSurface(frame:box,device:device)
        view.isPaused=true
        view.enableSetNeedsDisplay=false
        view.autoResizeDrawable=true
        surface=view
        renderer=try MetalRenderer(view:view)
        panel=PetPanel(contentRect:box,styleMask:[.nonactivatingPanel,.borderless],backing:.buffered,defer:false)
        super.init()
        panel.title="Qiiwu Metal"
        panel.isReleasedWhenClosed=false
        panel.allowsTopEdge=true
        panel.ignoresMouseEvents=true
        panel.hasShadow=false
        panel.isOpaque=false
        panel.backgroundColor = .clear
        panel.hidesOnDeactivate=false
        panel.animationBehavior = .none
        panel.level=NSWindow.Level(rawValue:NSWindow.Level.statusBar.rawValue+1)
        panel.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle,.stationary]
        panel.contentView=view
        view.delegate=self
        let workspace=NSWorkspace.shared.notificationCenter
        for event in [NSWorkspace.screensDidSleepNotification,NSWorkspace.screensDidWakeNotification,
                      NSWorkspace.willSleepNotification,NSWorkspace.didWakeNotification] {
            workspace.addObserver(self,selector:#selector(powerChanged(_:)),name:event,object:nil)
        }
        NotificationCenter.default.addObserver(self,selector:#selector(screenChanged),
            name:NSApplication.didChangeScreenParametersNotification,object:nil)
        NotificationCenter.default.addObserver(self,selector:#selector(occlusionChanged),
            name:NSWindow.didChangeOcclusionStateNotification,object:panel)
        setScreen(NSScreen.screens.first { $0.safeAreaInsets.top>0 } ?? NSScreen.main)
    }

    var textureWidth:Int { renderer.textureWidth }
    func load(_ asset:MetalAsset, restricted:Bool, fullTexture:Bool, preservePose:Bool, shield:Data?=nil) throws {
        let next=try PetMotion(asset)
        try renderer.load(asset.mesh,fullTexture:fullTexture)
        if !preservePose {
            detachLake()
            shieldData=shield
            anchor=nil
            try? renderer.loadShield(nil)
        }
        actor=next
        if preservePose { refresh(); return }
        paused=false; hidden=false
        setRange(restricted)
    }

    func clear() {
        detachLake()
        actor=nil; anchor=nil; shieldData=nil
        renderer.clearModel()
        refresh()
    }

    func rotate(_ quarter:Int) { actor?.turn(quarter);refresh() }
    func attachBeam(joint:String?,origin:[Double]?) -> Bool {
        anchor=nil
        actor?.aimJoint=nil
        guard let joint,let origin,origin.count==3,actor?.joint(joint) != nil else { return false }
        actor?.aimJoint=joint
        anchor=(joint,PetPoint(Float(origin[0]),Float(origin[1]),Float(origin[2])))
        return true
    }

    func portrait(_ asset:MetalAsset) throws -> Data {
        let motion=try PetMotion(asset)
        let pose=PatrolPose(x:108,y:76,size:145,yaw:-0.95,roll:0,steps:0,walk:0,look:0,zone:"portrait")
        motion.animate(pose,time:0,bob:0,tuck:0,screen:CGSize(width:216,height:152))
        let scale:Float=motion.species == .guardian ? 183 : 177
        let r=simd_quatf(angle:0.19,axis:PetPoint(1,0,0))*simd_quatf(angle:-0.86,axis:PetPoint(0,1,0))
        var ortho=PetMatrix(diagonal:SIMD4(2/216,2/152,-0.002,1))
        ortho.columns.3.z=0.5
        return try renderer.thumbnail(mesh:asset.mesh,bones:motion.bones,model:petTransform(.zero,r,PetPoint(repeating:scale)),
            projection:ortho,guardian:motion.species == .guardian,morphWeights:motion.morphWeights)
    }

    func setGrove(_ spec:GroveSpec) throws {
        guard let device=surface.device,let screen=selectedDisplay else { throw PoseError.invalidRig }
        let background=try MetalGrove(device:device,spec:spec,size:screen.frame.size)
        detachLake()
        panel.orderOut(nil);surface.autoResizeDrawable=false
        grove=background;groveSpec=spec
        wallpaper.enter(panel,screen:screen) { [weak self] point in
            guard let self,!self.paused,!self.hidden,!self.active else { return }
            self.grove?.click(point)
        }
        renderer.configure(lake:true,size:screen.frame.size)
        renderer.drawBackdrop={ [weak background] in background?.draw($0) }
        latest=nil;previous=0;flipTime=nil
        refresh()
    }

    func disableWallpaper() {
        guard wallpaper.isRunning else { return }
        detachLake()
        // Leaving a wallpaper orders the shared panel out. Rebuild its
        // desktop pose and visibility even if occlusion stopped the timer.
        setRange(notchOnly)
    }

    func setLake(_ enabled:Bool) throws {
        guard enabled != hasLake else { return }
        if enabled {
            guard canUseLake,let device=surface.device,let screen=selectedDisplay else { throw PoseError.invalidRig }
            // Load successfully before changing either the window or the user's selection.
            let scene=try LakeScene(device:device)
            detachLake()
            panel.orderOut(nil)
            surface.autoResizeDrawable=false
            lake=scene
            wallpaper.enter(panel,screen:screen) { [weak self] point in
                self?.lake?.click(point)
            }
            renderer.configure(lake:true,size:screen.frame.size)
        } else {
            detachLake()
        }
        setRange(notchOnly)
    }

    private func detachLake() {
        guard wallpaper.isRunning else { return }
        panel.orderOut(nil)
        wallpaper.leave(panel)
        lake=nil; grove=nil; groveSpec=nil;renderer.drawBackdrop=nil
        panel.level=NSWindow.Level(rawValue:NSWindow.Level.statusBar.rawValue+1)
        panel.setContentSize(NSSize(width:180,height:180))
        renderer.configure(lake:false,size:panel.frame.size)
    }

    func setRange(_ restricted:Bool) {
        lake?.reset(); journey.reset(); crossing=false;ridge=0;lip=0
        notchOnly=restricted
        route.reset()
        flipTime=nil; previous=0; latest=nil
        refresh()
    }

    func togglePause() {
        paused.toggle()
        if paused { clearCutout() }
        previous=0
        refresh()
    }

    // Do not freeze a pose behind the physical camera housing.
    private func clearCutout() {
        guard notchOnly,let cutout,let p=latest,
              cutout.insetBy(dx:-CGFloat(p.size)*0.34,dy:0).contains(CGPoint(x:CGFloat(p.x),y:CGFloat(p.y)))
        else { return }
        route.reset()
        latest=nil
    }

    func toggleHidden() {
        hidden.toggle()
        if hidden { flipTime=nil }
        previous=0
        refresh()
    }

    func flip() {
        guard !wallpaper.isRunning, !hidden, actor != nil, flipTime == nil else { return }
        clearCutout()
        flipTime=0
        previous=0
        syncTimer()
    }

    func stop() {
        stopped=true
        cancelShow()
        detachLake()
        syncTimer()
        panel.orderOut(nil)
        surface.releaseDrawables()
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    static func displayID(_ s:NSScreen) -> NSNumber? {
        s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
    }

    func setScreen(_ s:NSScreen?) {
        guard let s else { return }
        displayNumber=Self.displayID(s)
        screenBounds=s.frame
        if let l=s.auxiliaryTopLeftArea, let r=s.auxiliaryTopRightArea,
           let notch=PetPlacement.hardwareNotch(screen:s.frame,safeTop:s.safeAreaInsets.top,
                notchCenter:(l.maxX+r.minX)*0.5,notchWidth:r.minX-l.maxX) {
            cutout=CGRect(x:notch.minX-s.frame.minX,y:s.frame.maxY-notch.maxY,width:notch.width,height:notch.height)
        } else { cutout=nil }
        if active { cancelShow();onFinish?() }
        if let spec=groveSpec {
            do { try setGrove(spec) } catch { onFailure?() }
        } else if let lake {
            panel.setFrame(screenBounds,display:false)
            renderer.configure(lake:true,size:screenBounds.size)
            lake.releaseBuffers()
        }
        latest=nil; previous=0
        refresh()
    }

    func refreshAfterWake() { screenChanged() }
    @objc private func screenChanged() { setScreen(selectedDisplay ?? NSScreen.main) }

    @objc private func powerChanged(_ note:Notification) {
        switch note.name {
        case NSWorkspace.willSleepNotification: systemSleeping=true
        case NSWorkspace.didWakeNotification: systemSleeping=false
        case NSWorkspace.screensDidSleepNotification: displaySleeping=true
        case NSWorkspace.screensDidWakeNotification: displaySleeping=false
        default: return
        }
        previous=0
        wallpaper.displaySleeping=displaySleeping
        wallpaper.systemSleeping=systemSleeping
        if sleeping { syncTimer(); surface.releaseDrawables(); lake?.releaseBuffers() }
        else { screenChanged() }
    }

    private var sleeping:Bool { systemSleeping || displaySleeping }
    private var visible:Bool { actor != nil && (!hidden || wallpaper.isRunning || active) && !stopped && !screenBounds.isEmpty }
    @objc private func occlusionChanged() {
        guard wallpaper.isRunning else { return }
        previous=0
        syncTimer()
    }

    private func syncTimer() {
        var covered=wallpaper.isRunning && !panel.occlusionState.contains(.visible)
        #if APP_CHECK
        covered=false
        #elseif METAL_CHECK
        // Explicitly render for QA when the display is already off. A new
        // sleep notification still suspends the renderer, as in the app.
        if CommandLine.arguments.contains("--offscreen") { covered=false }
        #endif
        let fps=FramePacing.rate(visible:visible,suspended:sleeping,covered:covered,wallpaper:wallpaper.isRunning,
                                 performing:active,trick:flipTime != nil,paused:paused || hidden,small:notchOnly)
        guard fps != rate else { return }
        clock?.invalidate()
        clock=nil; rate=fps
        guard fps>0 else { return }
        let timer=Timer(timeInterval:1.0/Double(fps),repeats:true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance=0.002
        RunLoop.main.add(timer,forMode:.common)
        clock=timer
    }

    private func refresh() {
        if visible && !sleeping {
            let reveal = !panel.isVisible
            tick()
            if reveal { panel.orderFrontRegardless(); surface.draw() }
        } else if !visible {
            panel.orderOut(nil)
            surface.releaseDrawables()
        }
        syncTimer()
    }

    private func tick() {
        guard visible, !sleeping else { return }
        let now=ProcessInfo.processInfo.systemUptime
        let delta=previous == 0 ? 0 : max(0,now-previous)
        let dt=min(0.085,delta)
        previous=now
        if !paused && !hidden || flipTime != nil { elapsed += Float(dt) }
        if active {
            #if APP_CHECK
            if stoppedForTest { return }
            #endif
            advanceShow(dt:delta)
            return
        }
        if let grove,let actor {
            let p=grove.advance(paused || hidden ? 0:dt)
            latest=p
            screenModel(p,actor:actor)
            if hidden { model.columns.3.x=100000 }
            actor.animate(p,time:elapsed,bob:0,tuck:0,screen:screenBounds.size,fly:grove.fly)
            surface.draw()
            return
        }
        if let lake {
            renderLake(lake,dt:dt)
            return
        }
        let running = !paused && flipTime == nil
        if running || latest == nil {
            latest=route.advance(dt:running ? dt : 0,screen:screenBounds.size,cutout:cutout,notchOnly:notchOnly)
        }
        guard let pose=latest else { return }
        var arc:Float=0,spin:Float=0
        if let old=flipTime {
            let time=old+Float(dt)
            let f=max(0,min(1,(time-0.13)/0.86))
            arc=max(0,sin(f * .pi))
            spin = -2 * Float.pi * f*f*(3-2*f)
            if time>=1.14 { flipTime=nil; syncTimer() }
            else { flipTime=time }
        }
        render(pose,arc:arc,spin:spin)
    }

    private func renderLake(_ scene:LakeScene,dt:Double) {
        guard let actor else { return }
        let screen=screenBounds.size
        // Project the skyline and render it with the same lens, including
        // after the view has just returned from a camera push-in.
        let lens=LakeCamera(aspect:Float(screen.width/screen.height),time:scene.time+Float(dt))
        let journeyFrame=actor.species == .guardian && !notchOnly ?
            journey.advance(dt:paused || hidden ? 0 : dt,screen:screen,cutout:cutout,camera:lens.eye,projection:lens.projection) : nil
        if crossing && journeyFrame == nil { scene.reset() }
        crossing=journeyFrame != nil
        ridge=journeyFrame?.ridge ?? 0
        scene.update(dt:dt,screen:screen,wading:(!notchOnly || actor.species == .generic) && journeyFrame==nil,paused:paused,hidden:hidden,lens:lens)
        if let j=journeyFrame,!hidden {
            latest=j.pose
            model=j.model;projection=scene.camera.projection
            // Ease into the foreground occluder only when all claws have
            // reached the ridge. Keep the armour visible through haze.
            lip=(j.pose.y+j.pose.size*(0.2+0.6*(1-j.ridge)))/Float(screen.height)
            ridge *= 0.52
            actor.animate(j.pose,time:elapsed,bob:0,tuck:0,screen:screen,target:j.target)
            scene.showActor=true
            scene.setVisitor(position:PetPoint(model.columns.3.x,model.columns.3.y,model.columns.3.z),
                             size:simd_length(PetPoint(model.columns.0.x,model.columns.0.y,model.columns.0.z)),grounded:j.world)
            if j.world && !paused { scene.contact(actor.feet,model:model) }
            pulse=0.22
            surface.draw()
            return
        }
        if let body=scene.wader,!hidden {
            if actor.species == .generic {
                let pose=PatrolPose(x:0,y:0,size:body.size,yaw:body.yaw,roll:0,steps:body.steps,walk:body.walk,look:body.look,zone:"water")
                actor.animate(pose,time:elapsed,bob:0,tuck:0,screen:screen)
            } else { actor.wade(body,time:elapsed) }
            model=petTransform(body.position,simd_quatf(angle:body.yaw,axis:PetPoint(0,1,0)),
                               PetPoint(repeating:body.size))
            projection=scene.camera.projection
            let center=project(.zero)
            latest=PatrolPose(x:Float(center.x),y:Float(center.y),size:body.size,yaw:body.yaw,roll:0,steps:body.steps,walk:body.walk,look:body.look,zone:"water")
            if !paused { scene.contact(actor.feet,model:model) }
        } else if !hidden {
            let w=Float(screen.width),h=Float(screen.height)
            var pose=route.advance(dt:paused ? 0 : dt,screen:screen,cutout:cutout,notchOnly:true)
            // A desktop-level window is behind the menu bar. Stay below the
            // housing while the lake continues to move underneath.
            if let cutout {
                let x=Float(cutout.midX)
                pose.x=x+(pose.x-x)*0.53
                pose.size=min(72,pose.size*1.5)
                pose.y=Float(cutout.maxY)+pose.size*0.282+4
                pose.yaw = -.pi-pose.yaw
                pose.roll = .pi
                pose.look = -pose.look
            }
            latest=pose
            let facing=simd_quatf(angle:pose.roll,axis:PetPoint(0,0,1)) *
                       simd_quatf(angle:pose.yaw,axis:PetPoint(0,1,0))
            model=petTransform(PetPoint(pose.x-w/2,h/2-pose.y,0),facing,PetPoint(repeating:pose.size))
            projection=PetMatrix(diagonal:SIMD4(2/w,2/h,-0.5/pose.size,1))
            projection.columns.3.z=0.25
            actor.animate(pose,time:elapsed,bob:0,tuck:0,screen:screen)
        }
        pulse=0.16+0.07*sin(elapsed*1.8)
        surface.draw()
    }

    func render(_ pose:PatrolPose,arc:Float=0,spin:Float=0) {
        guard let actor else { return }
        let offset=Float(arc*pose.size*0.34)
        let center=CGPoint(x:screenBounds.minX+CGFloat(pose.x-offset*sin(pose.roll)),
                           y:screenBounds.maxY-CGFloat(pose.y-offset*cos(pose.roll)))
        let current=panel.frame
        var window=DesktopViewport.frame(center:center,size:CGFloat(pose.size),notch:pose.zone=="notch",
                                         screen:screenBounds,current:current)
        if window.size != current.size {
            panel.setFrame(window,display:false)
            window=panel.frame
        } else if current.origin != window.origin {
            pendingOrigin=window.origin
        }
        defer { pendingOrigin=nil }
        // MTKView can retain the wallpaper's 1x drawable scale after
        // leaving fullscreen. Restore native pixel density for the pet.
        let scale=panel.backingScaleFactor
        let pixels=CGSize(width:window.width*scale,height:window.height*scale)
        if surface.drawableSize != pixels { surface.drawableSize=pixels }
        let size=pose.size*actor.scale*(1-arc*0.16)
        let bob:Float=0.005*sin(pose.steps*4*Float.pi/0.35)*pose.walk
        let facing=simd_quatf(angle:pose.roll+spin,axis:PetPoint(0,0,1)) *
                   simd_quatf(angle:pose.yaw,axis:PetPoint(0,1,0))
        var origin=PetPoint(Float(center.x-window.midX),Float(center.y-window.midY),0)
        origin += facing.act(PetPoint(0,bob*size,0))
        model=petTransform(origin,facing,PetPoint(repeating:size))
        let depth=Float(DesktopViewport.diameter(for:CGFloat(pose.size)))
        projection=PetMatrix(diagonal:SIMD4(2/Float(window.width),2/Float(window.height),-0.5/depth,1))
        projection.columns.3.z=0.5
        pulse=0.19+0.075*sin(elapsed*1.8)+0.1*pow(max(0,sin(elapsed*0.63)),6)
        actor.animate(pose,time:elapsed,bob:bob,tuck:arc,screen:screenBounds.size)
        surface.draw()
    }

    #if APP_CHECK
    var stoppedForTest=false
    func sampleJourney(_ t:Double) {
        guard let lake, !notchOnly else { return }
        journey.reset()
        lake.reset()
        crossing=false
        renderLake(lake,dt:t)
    }
    func seek(_ t:Double) { stoppedForTest=true; advanceShow(dt:max(0,t-Double(frame?.elapsed ?? 0))) }
    #endif

    func draw(in view: MTKView) {
        guard let actor, visible, !sleeping else { return }
        renderer.draw(bones:actor.bones,model:model,projection:projection,pulse:pulse,guardian:actor.species == .guardian,lake:lake,battle:frame,ridge:active ? 0:ridge,lip:lip,morphWeights:actor.morphWeights,moveTo:pendingOrigin)
    }
    func mtkView(_ view:MTKView,drawableSizeWillChange size:CGSize) {}
    #if APP_CHECK || METAL_CHECK
    func snapshot() -> CGImage? {
        renderer.frameImage=nil
        renderer.capture=true
        surface.draw()
        renderer.capture=false
        defer { renderer.frameImage=nil }
        return renderer.frameImage
    }
    #endif
}

struct ShowInput {
    var cursor:CGPoint?
    var hand:CGPoint?
    var direction:String?
}

extension DesktopPet {
    func startShow(_ kind:BattleKind,palm:Bool,beam:Bool,hits:[Float],reach:Float) -> Bool {
        guard actor != nil,!active,!sleeping,!screenBounds.isEmpty else { return false }
        if palm {
            do { try renderer.loadShield(shieldData) } catch { return false }
        }
        let start=latest ?? route.advance(dt:0,screen:screenBounds.size,cutout:cutout,notchOnly:notchOnly)
        let bar=max(NSStatusBar.system.thickness,selectedDisplay?.safeAreaInsets.top ?? 0)
        let target=CGPoint(x:bar>=30 ? 25:20,y:bar/2)
        let next=MetalShow(kind:kind,screen:screenBounds.size,start:start,lake:hasLake,
                           palm:palm,beam:beam,apple:target,hits:hits,reach:reach,
                           notchOnly:notchOnly,startWorld:lake?.wader,cutout:cutout)
        flipTime=nil;redirected=0;lastShot=nil
        #if APP_CHECK
        stoppedForTest=false
        #endif
        if kind == .bird,let grove {
            // Keep the app's own painting under the desktop icons while
            // the bird flies above windows. Never read the user's screen.
            let bottom=PetPanel(contentRect:screenBounds,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
            bottom.allowsTopEdge=true
            bottom.setFrame(screenBounds,display:false)
            bottom.level=LakeWindow.level
            bottom.collectionBehavior=[.stationary,.canJoinAllSpaces,.ignoresCycle]
            bottom.ignoresMouseEvents=true
            bottom.hasShadow=false
            bottom.animationBehavior = .none
            let image=NSImageView(frame:CGRect(origin:.zero,size:screenBounds.size))
            image.image=NSImage(cgImage:grove.painting,size:screenBounds.size)
            image.imageScaling = .scaleAxesIndependently
            bottom.contentView=image
            #if APP_CHECK
            bottom.alphaValue=0
            #endif
            bottom.orderFrontRegardless()
            backingPanel=bottom
            renderer.drawBackdrop=nil
            panel.isOpaque=false;panel.backgroundColor = .clear
            panel.level=NSWindow.Level(rawValue:NSWindow.Level.statusBar.rawValue+1)
        }
        if !wallpaper.isRunning {
            surface.autoResizeDrawable=false
            panel.setFrame(screenBounds,display:false)
            renderer.configure(lake:true,size:screenBounds.size)
        }
        performance=next;previous=0
        preparing=true
        refresh()
        preparing=false
        previous=ProcessInfo.processInfo.systemUptime
        return true
    }

    func cancelShow() {
        guard let show=performance else { return }
        if frame?.born == true {
            if hasLake && !notchOnly { lake?.reset();journey.reset(); crossing=false }
            else { route=show.reentryRoute }
        }
        performance=nil
        frame=nil
        lastShot=nil
        previous=0
        try? renderer.loadShield(nil)
        if let grove,backingPanel != nil {
            panel.level=LakeWindow.level;panel.isOpaque=true
            panel.backgroundColor=NSColor(calibratedRed:0.28,green:0.41,blue:0.43,alpha:1)
            renderer.drawBackdrop={ [weak grove] in grove?.draw($0) }
            backingPanel?.orderOut(nil);backingPanel=nil
        }
        if !wallpaper.isRunning {
            panel.setContentSize(NSSize(width:180,height:180))
            renderer.configure(lake:false,size:panel.frame.size)
        }
        refresh()
    }

    private func screenModel(_ pose:PatrolPose,actor:PetMotion) {
        let w=Float(screenBounds.width),h=Float(screenBounds.height)
        let r=simd_quatf(angle:pose.roll,axis:PetPoint(0,0,1)) * simd_quatf(angle:pose.yaw,axis:PetPoint(0,1,0))
        let size=max(1,pose.size*actor.scale)
        model=petTransform(PetPoint(pose.x-w/2,h/2-pose.y,0),r,PetPoint(repeating:size))
        projection=PetMatrix(diagonal:SIMD4(2/w,2/h,-0.45/size,1))
        projection.columns.3.z=0.41
    }

    private func project(_ point:PetPoint) -> CGPoint {
        let p=projection*(model*SIMD4(point,1))
        let w=max(0.0001,p.w)
        return CGPoint(x:CGFloat(1+p.x/w)*screenBounds.width*0.5,y:CGFloat(1-p.y/w)*screenBounds.height*0.5)
    }

    private func advanceShow(dt:Double) {
        guard let show=performance,let actor else { return }
        let state=input?() ?? ShowInput()
        var f=show.advance(dt:dt,cursor:state.cursor,hand:state.hand,direction:state.direction)
        if f.finished {
            cancelShow()
            onFinish?()
            return
        }
        let size=screenBounds.size
        let body=f.pose
        let step=Double(max(0,f.time-(frame?.time ?? f.time)))
        if f.restore,let lake {
            frame=f
            renderLake(lake,dt:min(step,0.09))
            onFrame?(f)
            return
        }
        lake?.update(dt:min(step,0.09),screen:size,wading:false,paused:false,hidden:false,focus:f.focusDrop)
        if let world=f.world,let lake {
            projection=lake.camera.projection
            model=f.blendReturn(camera:lake.camera.eye,projection:projection) ??
                petTransform(world.position,simd_quatf(angle:world.yaw,axis:PetPoint(0,1,0)),
                             PetPoint(repeating:world.size))
            lake.setVisitor(position:world.position,size:world.size,grounded:f.visible)
        } else {
            screenModel(body,actor:actor)
            lake?.setVisitor(position:.zero,size:0,grounded:false)
        }
        let aiming:SIMD2<Float>?=f.kind == .bird ? nil:SIMD2(body.look,f.pitch)
        actor.animate(body,time:f.time,bob:0,tuck:0,screen:size,aim:aiming,
                      fly:f.fly,peck:f.peck,startle:f.startle,blink:f.blink,target:f.entranceTarget)
        if f.world != nil, f.visible { lake?.contact(actor.feet,model:model) }
        var source=actor.eye
        if let (name,offset)=anchor,let point=actor.point(offset,on:name) { source=point }
        if f.kind == .bird {
            let tip=actor.joint("BeakTip") ?? source
            let beak=project(tip)
            model.columns.3.x+=Float(f.target.x-beak.x)*f.peck
            model.columns.3.y-=Float(f.target.y-beak.y)*f.peck
            f.eye=project(tip)
        } else {
            let eye=project(source)
            if f.fired && lastShot==nil { lastShot=eye }
            f.eye=lastShot ?? eye
            if f.peek>0 {
                // Zoom about the live eye and translate it to the glass hole
                // in clip space. The background camera stays fixed.
                let x=Float(2*eye.x/size.width-1),y=Float(1-2*eye.y/size.height)
                let z=1+1.52*f.peek
                var adjust=PetMatrix(diagonal:SIMD4(z,z,1,1))
                adjust.columns.3.x=(1-f.peek-z)*x+f.glance*0.022*f.peek
                adjust.columns.3.y=(1-f.peek-z)*y-0.015*f.peek
                projection=adjust*projection
            }
        }
        if let lake {
            if f.direction == .left { f.redirectTarget=lake.screenPoint(PetPoint(-3.28,0.46,-1.8),screen:size) }
            if f.direction == .right || f.direction == .down {
                let down=f.direction == .down
                let u=f.age-0.82
                while redirected < (down ? 1:6) && u>=0.09*Float(redirected) {
                    let dx=min((size.width-f.redirectTarget.x)*0.85,min(size.width,size.height)*0.34)*CGFloat(redirected)/5
                    lake.strike(at:CGPoint(x:f.redirectTarget.x+dx,y:f.redirectTarget.y-dx*0.16),screen:size,strong:down)
                    redirected+=1
                }
            } else if redirected==0 {
                if f.kind == .aim && f.fired {
                    lake.strike(at:f.target,screen:size,strong:false)
                    redirected=1
                } else if f.direction.direct && f.burst>=0,let world=f.world {
                    lake.blast(world.position)
                    redirected=1
                }
            }
        }
        pulse=f.pulse
        frame=f
        if !preparing { onFrame?(f) }
        surface.draw()
    }
}
