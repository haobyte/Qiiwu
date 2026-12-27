import AppKit
import SwiftUI

@MainActor extension AppDelegate {
    func checkStunts(check:(Bool,String)throws->Void) async throws {
        let url=URL(fileURLWithPath:ProcessInfo.processInfo.environment["QIIWU_TEST_PACK"]!)
        popover.performClose(nil)
        if !muted { toggleMute() }
        await choosePack(url.lastPathComponent,external:url)
        try check(stage.kind == .guardian && supportsEyes && supportsPatrolRange && canPerform,"Loaded six-leg rig")
        try check(actions==[.pause,.hide,.flip,.aim,.entrance],"Five supported actions")
        try check(stage.hasShield || ProcessInfo.processInfo.environment["QIIWU_EXPECT_SHIELD_MODEL"] != "1","Native shield path")
        func seek(_ time:Double,_ name:String?=nil) throws -> BattleFrame {
            stage.seek(time)
            guard let f=stage.frame else { throw PoseError.invalidRig }
            if let name { try snapshot(name) }
            return f
        }
        for mode in [true,false] {
            setWallpaper(mode)
            let label=mode ? "lake":"desktop"
            try check(mode==stage.hasLake && panel.ignoresMouseEvents,"Selected "+label)
            if mode {
                for (time,zone) in [(30.0,"bank"),(41.0,"ridge"),(63.0,"top"),(82.0,"bottom")] {
                    stage.sampleJourney(time)
                    try check(stage.statusPose?.zone==zone,"Native lake journey "+zone)
                    try snapshot("lake-"+zone)
                }
                stage.sampleJourney(1.5)
            } else {
                setNotchOnly(false)
                let first=stage.statusPose
                var prior=panel.frame, moves=0
                for _ in 0..<24 {
                    try await Task.sleep(nanoseconds:42_000_000)
                    if panel.frame.origin != prior.origin { moves+=1 }
                    prior=panel.frame
                }
                try check((stage.statusPose?.steps ?? 0) > (first?.steps ?? 0) && (1...8).contains(moves),
                          "Desktop gait advances with infrequent panel moves")
            }
            for direction in ["center","left","right","down","perfect","miss"] {
                setNotchOnly(direction=="perfect")
                setPalmDetection(true)
                queueShow()
                try check(attacking && stage.rate==30,"Starting "+label+" "+direction)
                guard let detector=EyeDetector.last,let id=detector.palmSession else { throw PoseError.invalidRig }
                func hand() {
                    if direction=="miss" { return }
                    let t=ProcessInfo.processInfo.systemUptime
                    detector.onGesture?(id,direction,t)
                    detector.onPalm?(id,CGPoint(x:0.73,y:0.58),t)
                }
                let pre=label+"-"+direction
                if direction=="center" {
                    let start=try seek(2.55,label+"-entry")
                    try check(mode ? start.world != nil : start.pose.x>Float(panel.frame.width)*0.82,"Native entrance path")
                    _=try seek(6.8,label+"-ready")
                }
                hand()
                _=try seek(8.7)
                hand()
                let charge=try seek(9.65,direction=="center" ? label+"-shield":nil)
                try check(direction=="miss" ? charge.shield==0 : charge.shield>0,"Hand-following shield")
                hand()
                let shot=try seek(10.51)
                try check(shot.direction.rawValue==direction && detector.palmSession==nil && EyeDetector.starts==EyeDetector.stops,"Latch and release at fire")
                if direction=="miss" {
                    let peek=try seek(12.89,pre)
                    try check(peek.glassAge>0 && peek.peek>0.8 && peek.visible && peek.white==0,"Glass inspection")
                    stage.seek(15.9)
                } else if shot.direction.redirected {
                    _=try seek(11.04,pre+"-beam")
                    let strike=try seek(11.71,pre+"-impact")
                    try check(strike.visible && strike.diverted && strike.burst<0 && strike.white==0,"Directed shot spares pet")
                    stage.seek(14.15)
                } else {
                    let contact=try seek(direction=="perfect" ? 11.34:10.8,pre+"-block")
                    try check(contact.wave>0.7 && contact.white==0,"Incoming wave locked on shield")
                    if direction=="perfect" { try check(contact.time<10.88,"Perfect time stop") }
                    let offset=direction=="perfect" ? 0.66:0
                    let overloaded=try seek(12.81+offset,pre+"-overload")
                    try check(overloaded.overload>0.85,"Overload before breakup")
                    let explosion=try seek(13.88+offset,pre+"-fire")
                    try check(!explosion.visible && explosion.burst>0,"Body removed on explosion")
                    _=try seek(15.23+offset,pre+"-debris")
                    let empty=try seek(19.43+offset)
                    try check(!empty.born && !empty.visible && empty.fade==0,"Empty interval")
                    let born=try seek(21.65+offset,pre+"-respawn")
                    try check(born.born && born.visible && born.pose.zone==(notchOnly ? "notch":"right"),"Respects the selected respawn range")
                    stage.seek(26.5)
                }
                try check(!attacking && !stage.active && !eyeRunning && panel.ignoresMouseEvents,"Return to idle")
            }
            setNotchOnly(false)
            beginAttack()
            try check(attacking && !cinematic,"Aim at cursor")
            let shot=try seek(3.59,label+"-aim")
            try check(shot.fired && shot.eye.x.isFinite && shot.target.x>0,"Projected eye anchor")
            cancel()
        }
        togglePause()
        try check(stage.rate==0,"Paused desktop stops rendering")
        flipNotch()
        try check(stage.rate==30,"Paused flip runs")
        try await Task.sleep(nanoseconds:1_400_000_000)
        try check(stage.rate==0 && paused,"Flip returns to pause")
        togglePause()
        setPetHidden(true)
        try check(!panel.isVisible && stage.rate==0,"Hide stops rendering")
        setPetHidden(false)
        // One complete unseeked charge catches clock and audio failures
        // which are invisible to deterministic screenshots.
        if muted { toggleMute() }
        setPalmDetection(true)
        queueShow()
        guard let live=EyeDetector.last,let token=live.palmSession else { throw PoseError.invalidRig }
        for _ in 0..<250 {
            live.onPalm?(token,CGPoint(x:0.58,y:0.54),ProcessInfo.processInfo.systemUptime)
            if (stage.frame?.time ?? 0)>11.35 { break }
            try await Task.sleep(nanoseconds:55_000_000)
        }
        try check(stage.frame?.direction == .center && live.palmSession==nil,"Real clock, simulated palm and firing cutoff")
        if score.packCues {
            try check(score.events.contains("charge") && score.events.contains("reflect"),"Playback cues fire on the show clock")
        }
        cancel()
        try check(!score.playing && score.events.isEmpty,"Stopping clears active playback")
        toggleMute()
        setNotchOnly(true)
        setWallpaper(true)
        try check(stage.hasLake && notchOnly && !palmEnabled && !eyeEnabled,"Save selected range without camera")
        await choosePack("@cat")
        try check(!stage.hasLake && !stage.hasShield && !score.packCues,"Cat clears active effects")
    }
}
