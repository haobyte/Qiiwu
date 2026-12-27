import AppKit
import MetalKit
import simd

extension MetalPetApp {
    func runChecks() async {
        do {
            if CommandLine.arguments.contains("--measure") {
                try await measureLake()
                NSApp.terminate(nil)
                return
            }
            func wait(_ seconds:Double) async throws {
                try await Task.sleep(nanoseconds:UInt64(seconds*1e9))
            }
            func check(_ pass: Bool, _ message:String) throws {
                guard pass else { throw NSError(domain:"MetalCheck",code:1,userInfo:[NSLocalizedDescriptionKey:message]) }
                print("✓",message)
            }
            func desktopFrame() throws -> (image:CGImage, solid:Int, transparent:Int, screenY:CGFloat) {
                guard let image=pet.snapshot(),let pixels=image.dataProvider?.data else { throw PoseError.invalidRig }
                let base=CFDataGetBytePtr(pixels)!
                var solid=0,transparent=0,sumY=0
                for y in 0..<image.height {
                    for x in 0..<image.width {
                        let alpha=base[y*image.bytesPerRow+x*4+3]
                        if alpha==255 { solid+=1; sumY+=y }
                        if alpha==0 { transparent+=1 }
                    }
                }
                try check(solid>30 && transparent>image.width*image.height/3,"Visible, transparent Metal draw")
                // The patrol starts down the right edge. Combine the pixel
                // centroid with the panel origin even when the panel stays put.
                let frame=pet.panel.frame
                let y=(CGFloat(sumY)/CGFloat(solid)+0.5)*frame.height/CGFloat(image.height)
                return (image,solid,transparent,frame.maxY-y)
            }
            func sample(_ label:String) async throws {
                try await wait(0.15)
                let (image,solid,transparent,_)=try desktopFrame()
                let folder=Bundle.main.bundleURL.deletingLastPathComponent()
                try NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:])!
                    .write(to:folder.appendingPathComponent(label+".png"))
                print("PIXELS",label,solid,transparent)
                print("FRAME",label,pet.panel.windowNumber); fflush(stdout)
                try await wait(0.50)
            }
            for key in UserDefaults.standard.dictionaryRepresentation().keys where
                key.hasPrefix("lake.") || key.hasPrefix("notchOnly.") || key=="originalTexture" {
                UserDefaults.standard.removeObject(forKey:key)
            }
            try check(entries.filter(\.bundled).count==2,"Both bundled pets available")
            if ProcessInfo.processInfo.environment["QIIWU_TEST_PACK"] != nil {
                try check(entries.contains { !$0.bundled },"Requested external pack available")
            }
            try check(pet.panel.ignoresMouseEvents && !pet.panel.isOpaque && !pet.panel.hasShadow,
                      "Transparent, click-through Metal window")
            try check(pet.panel.contentView is MTKView,"Native MetalKit view")
            try check(Bundle.main.url(forResource:"scene",withExtension:"js")==nil,"No web scene")
            let size=pet.panel.screen?.frame.size ?? NSScreen.main!.frame.size
            let order=entries.filter{!$0.bundled}.prefix(1)+entries.filter{$0.bundled}
            for choice in order {
                select(choice)
                for _ in 0..<100 where current?.url != choice.url { try await wait(0.05) }
                try check(current?.url == choice.url,"Loaded requested character")
                changeRange(false)
                let key=choice.bundled ? String(choice.id.dropFirst()) : "six"
                try await wait(0.2)
                try check(pet.panel.isVisible && pet.rate==24,"Active desktop clock")
                let desktopSize=pet.panel.frame.size
                guard let start=pet.statusPose else { throw PoseError.invalidRig }
                let startY=try desktopFrame().screenY
                let rendered=pet.timing.snapshot().frames
                try await wait(0.28)
                guard let end=pet.statusPose else { throw PoseError.invalidRig }
                try check(end.steps>start.steps && pet.timing.snapshot().frames>=rendered+2,"Gait and Metal frames advance")
                let travel=CGFloat(end.y-start.y)
                let endY=try desktopFrame().screenY
                try check(travel>0 && abs(startY-endY-travel)<travel*0.6,"Visible movement follows the patrol")
                try await sample(key+"-right")
                if !choice.bundled {
                    func lakeImage(_ name:String) throws {
                        guard let frame=pet.snapshot() else { throw PoseError.invalidRig }
                        print("SIZE",frame.width,frame.height,pet.rate)
                        try check(frame.width*frame.height<=2_110_000 && frame.width>=800,"Full lake rendered within pixel budget")
                        let folder=Bundle.main.bundleURL.deletingLastPathComponent()
                        try NSBitmapImageRep(cgImage:frame).representation(using:.png,properties:[:])!
                            .write(to:folder.appendingPathComponent(name+".png"))
                        print("LAKE",name,frame.width,frame.height,pet.rate);fflush(stdout)
                    }
                    try pet.setLake(true)
                    try await wait(0.4)
                    try check(pet.panel.frame==pet.selectedDisplay?.frame && pet.panel.ignoresMouseEvents &&
                              pet.panel.level==LakeWindow.level && pet.panel.isOpaque,"Click-through desktop-level panel")
                    try lakeImage("lake-near")
                    let sky=pet.lake?.click(CGPoint(x:0.5,y:0.9))
                    let hit=pet.lake?.click(CGPoint(x:0.5,y:0.19))
                    try check(sky==false && hit==true,"Lake ignores sky and accepts water clicks")
                    try await wait(0.51)
                    try lakeImage("lake-ripples")
                    try await wait(1.34)
                    try check((pet.lake?.footfalls ?? 0)>0,"Solved claws generate water contacts")
                    try lakeImage("lake-walk")
                    pet.togglePause()
                    let previous=pet.lake?.wader?.position, frames=pet.timing.snapshot().frames
                    try await wait(0.35)
                    try check(pet.lake?.wader?.position==previous && pet.timing.snapshot().frames>frames,"Pet pauses independently of the lake")
                    pet.togglePause()
                    changeRange(true)
                    try await wait(0.21)
                    try check(pet.lake?.wader==nil && pet.hasLake,"Notch-only mode retains wallpaper")
                    try lakeImage("lake-notch")
                    pet.toggleHidden()
                    try await wait(0.23)
                    try check(pet.hidden && pet.panel.isVisible && pet.lake?.showActor==false,"Hidden pet leaves live lake")
                    try lakeImage("lake-only")
                    pet.toggleHidden()
                    changeRange(false)
                    try pet.setLake(false)
                    try await wait(0.3)
                    try check(!pet.hasLake && !pet.panel.isOpaque && pet.panel.frame.size==desktopSize &&
                        pet.panel.level.rawValue>NSWindow.Level.statusBar.rawValue,"Release lake and restore desktop surface")
                    try await sample("six-again")
                    let scale=pet.panel.backingScaleFactor
                    try check(pet.pixels == CGSize(width:desktopSize.width*scale,height:desktopSize.height*scale),"Retina resolution restored")
                }
                pet.togglePause()
                let pausedFrame=pet.panel.frame, pausedSteps=pet.statusPose?.steps
                try await wait(0.21)
                try check(pet.rate==0 && pausedFrame==pet.panel.frame && pausedSteps==pet.statusPose?.steps,"Pause sleeps")
                let pose=PatrolPose(x:Float(size.width)/2,y:Float(size.height)*0.32,size:320,yaw:-1.29,
                    roll:0,steps:1.16,walk:0.52,look:0.14,zone:"bottom")
                pet.render(pose)
                try await sample(key+"-front")
                try check(pet.textureWidth<=1024,"Bounded daily atlas")
                var side=pose
                side.yaw = -Float.pi+0.25
                side.steps = 1.28
                pet.render(side)
                try await sample(key+"-side")
                changeRange(true)
                try check(pet.notchOnly && pet.rate==0,"Range change retains pause")
                try await sample(key+"-notch")
                pet.toggleHidden()
                try check(!pet.panel.isVisible && pet.rate==0,"Hide stops all ticks")
                pet.toggleHidden()
                try check(pet.panel.isVisible && pet.paused,"Restore remains paused")
                pet.flip()
                try check(pet.rate==30,"Flip uses action clock")
                try await wait(1.55)
                try check(pet.rate==0 && pet.paused,"Trick returns to sleep")
                pet.togglePause()
                try check(pet.rate==18,"Top-centre clock")
                menuNeedsUpdate(menu)
                try check(menu.items.contains { $0.state == .on },"Menu reflects selection")
            }
            if let first=order.first {
                select(first)
                for _ in 0..<100 where current?.url != first.url { try await wait(0.05) }
                try check(current?.url==first.url && pet.notchOnly,"Reload restores per-character range")
                changeRange(false)
                let key=first.bundled ? String(first.id.dropFirst()) : "six"
                try await sample(key+"-reloaded")
                pet.togglePause()
                try await sample(key+"-daily")
                toggleQuality()
                for _ in 0..<100 where loading { try await wait(0.05) }
                try check(pet.paused && fullTexture && pet.textureWidth==4096,"4K toggle keeps the paused pose")
                try await sample(key+"-full")
                toggleQuality()
                for _ in 0..<100 where loading { try await wait(0.05) }
                try check(pet.paused && !fullTexture && pet.textureWidth==1024,"Return to daily texture")
            }
            print("COMPLETE");fflush(stdout)
            NSApp.terminate(nil)
        } catch {
            print("FAILED",error);fflush(stdout)
            exit(1)
        }
    }
}
