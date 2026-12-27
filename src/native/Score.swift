import AVFoundation
import Foundation

/// Optional local cues are independent of the shared entrance music. A pet
/// cannot specify files to open. All paths belong to the local effects folder.
struct BeamAnchor: Decodable {
    let joint: String
    let origin: [Double]

    static func load(from folder: URL, id: String) -> BeamAnchor? {
        let url = folder.appendingPathComponent("models.json")
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 1024 * 1024,
              let data = try? Data(contentsOf: url),
              let entries = try? JSONDecoder().decode([String: Self].self, from: data),
              let anchor = entries[id], !anchor.joint.isEmpty, anchor.origin.count == 3,
              anchor.origin.allSatisfy({ $0.isFinite && abs($0) < 10000 }) else { return nil }
        return anchor
    }
}

/// Only the selected archive owns these players. Changing pets releases
/// the recordings without replacing the user's separately imported music.
struct SoundProfile {
    let music:AVAudioPlayer?
    let cues:[String:AVAudioPlayer]
    init(_ payload:PackPayload) throws {
        music=try payload.music.map { try AVAudioPlayer(data:$0) }
        if let music,!(music.duration.isFinite && music.duration>0 && music.numberOfChannels>0) {
            throw ImportIssue.format
        }
        var result=[String:AVAudioPlayer]()
        for (key,data) in payload.cues {
            guard let seconds=["charge":3.82,"parry":4.85,"miss":1.52][key],
                  Self.valid(data,seconds:seconds) else { throw ImportIssue.format }
            let sound=try AVAudioPlayer(data:data)
            sound.enableRate=true
            result[key]=sound
        }
        cues=result
    }
    private static func valid(_ data:Data,seconds:Double)->Bool {
        func tag(_ i:Int)->String { String(decoding:data[i..<(i+4)],as:UTF8.self) }
        guard data.count>=12,tag(0)=="RIFF",tag(8)=="WAVE",data.metalUInt32(4)+8==data.count else { return false }
        var offset=12,fmt=false,pcm=false
        while offset+8<=data.count {
            let id=tag(offset),n=data.metalUInt32(offset+4),i=offset+8
            guard i+n<=data.count else { return false }
            if id=="fmt " {
                guard !fmt,n>=16,data.metalUInt32(i)==0x00020001,data.metalUInt32(i+4)==44100,
                      data.metalUInt32(i+8)==176400,data.metalUInt32(i+12)==0x00100004 else { return false }
                fmt=true
            } else if id=="data" {
                guard fmt,!pcm,n==Int((seconds*44100).rounded())*4 else { return false }
                pcm=true
            }
            offset=i+n+(n&1)
        }
        return pcm && offset==data.count
    }
}

@MainActor final class Score {
    private(set) var imported:AVAudioPlayer?
    private var pack:SoundProfile?
    private var player:AVAudioPlayer?
    private var cue:AVAudioPlayer?
    private var effects=[AVAudioPlayer]()
    private var sounded=Set<String>()
    private var muted=false
    private var lastFrame:BattleFrame?
    private var fallback: [String:Data]=[:]

    func decode(_ bytes:Data) throws -> AVAudioPlayer {
        let audio=try AVAudioPlayer(data:bytes)
        guard audio.duration.isFinite,audio.duration>0,audio.numberOfChannels>0 else { throw ImportIssue.format }
        return audio
    }

    func use(_ next:AVAudioPlayer?) { stop(); imported=next }
    func setPack(_ profile:SoundProfile?) { stop(); pack=profile }
    func begin(kind:BattleKind,muted:Bool,effects folder:URL?) throws {
        stop()
        self.muted=muted
        if kind != .aim { player=pack?.music ?? imported }
        if kind != .bird {
            let local=kind == .aim ? "attack" : "entrance"
            let system=local+"-sfx"
            if let folder {
                let url=folder.appendingPathComponent(local+".wav")
                if FileManager.default.fileExists(atPath:url.path) {
                    let fx=try AVAudioPlayer(contentsOf:url)
                    guard abs(fx.duration-(kind == .aim ? 5.55 : 14))<0.05 else { throw ImportIssue.format }
                    cue=fx
                }
            }
            if cue == nil, let url=Bundle.main.url(forResource:system,withExtension:"wav") {
                cue=try AVAudioPlayer(contentsOf:url)
            }
        }
        for sound in [player,cue].compactMap({$0}) {
            sound.numberOfLoops=sound===player ? -1 : 0
            sound.currentTime=0
            sound.volume=0
            if !muted { _=sound.prepareToPlay(); _=sound.play() }
        }
    }
    func setMuted(_ value:Bool) {
        muted=value
        if muted {
            player?.pause();cue?.pause()
            effects.forEach { $0.stop() }; effects=[]
        } else if let frame=lastFrame {
            for sound in [player,cue].compactMap({$0}) {
                let t=Double(frame.elapsed)
                if sound===cue && t>=sound.duration { continue }
                sound.currentTime=t.truncatingRemainder(dividingBy:sound.duration)
                _=sound.play()
            }
            update(frame:frame,muted:false)
        }
    }
    private func volume(_ level:Float)->Float {
        #if APP_CHECK
        return 0
        #else
        return muted ? 0 : min(1,max(0,level))
        #endif
    }
    private func once(_ tag:String,_ key:String,age:Float,gain:Float=0.8,custom:Bool=true) {
        guard age>=0,sounded.insert(tag).inserted,!muted else { return }
        let sound:AVAudioPlayer
        if custom,let recorded=pack?.cues[key] { sound=recorded }
        else {
            if fallback[key]==nil { fallback[key]=Self.effect(key) }
            guard let data=fallback[key],let fx=try? AVAudioPlayer(data:data) else { return }
            sound=fx
        }
        guard Double(age)<sound.duration else { return }
        sound.volume=volume(gain);sound.currentTime=Double(age)
        _=sound.play()
        effects.append(sound)
    }

    func update(frame f:BattleFrame,muted:Bool) {
        self.muted=muted
        lastFrame=f
        effects.removeAll { !$0.isPlaying }
        let recorded=pack?.cues.isEmpty==false
        player?.volume=volume(f.musicGain*(recorded && f.attackTime>=0 ? 0.09 : 1))
        cue?.volume=volume(recorded && f.attackTime>=0 ? 0 : f.sfxGain)
        if f.kind == .bird {
            once("tweet","tweet",age:f.time-0.32)
            if f.peckIndex>0 { once("hit"+String(f.peckIndex),f.peckIndex==3 ? "glass":"tap",age:0) }
            return
        }
        if recorded { once("charge","charge",age:f.attackTime) }
        if f.direction.direct || f.diverted {
            once("reflect","parry",age:f.contactTime,custom:!f.diverted)
            if f.direction == .perfect,let track=pack?.cues["parry"],track.isPlaying {
                let age=f.contactTime
                if age<0.74 { track.rate=0.5 }
                else if track.rate != 1 { track.currentTime=Double(max(0,age-0.66));track.rate=1 }
            }
            if f.diverted { once("redirect",f.direction == .left ? "rock":"splash",age:f.age-0.65) }
            if !recorded && f.direction.direct { once("blast","rock",age:f.burst) }
        } else {
            if recorded { once("miss","miss",age:f.age-0.19) }
            if f.direction == .miss { once("crack","glass",age:f.glassAge) }
        }
    }
    func stop() {
        for sound in [player,cue].compactMap({$0})+effects {
            sound.stop()
            sound.currentTime=0
            if sound.enableRate { sound.rate=1 }
        }
        player=nil;cue=nil;effects=[];sounded=[];lastFrame=nil
    }

    // Short local one-shot Foley for impacts and bird calls.
    private static func effect(_ kind:String)->Data {
        let rate=22050
        let duration:Double=["tap":0.09,"tweet":0.34,"glass":0.79,"rock":1.15,"splash":0.85][kind] ?? 0.68
        let count=Int(duration*Double(rate))
        var data=Data()
        func number<T:FixedWidthInteger>(_ v:T) {
            withUnsafeBytes(of:v.littleEndian) { data.append(contentsOf:$0) }
        }
        data.append(Data("RIFF".utf8));number(UInt32(36+count*2));data.append(Data("WAVEfmt ".utf8))
        number(UInt32(16));number(UInt16(1));number(UInt16(1));number(UInt32(rate))
        number(UInt32(rate*2));number(UInt16(2));number(UInt16(16))
        data.append(Data("data".utf8));number(UInt32(count*2))
        var seed:UInt32=3197,lo=0.0
        for i in 0..<count {
            seed=seed &* 1664525 &+ 1013904223
            let t=Double(i)/Double(rate),a=t*2*Double.pi,noise=Double(seed)/2147483648-1
            lo=0.85*lo+0.15*noise
            let v:Double
            switch kind {
            case "tweet":
                let u=t.truncatingRemainder(dividingBy:0.11)
                v=sin(2*Double.pi*u*(1830+u*2400))*sin(u*Double.pi/0.11)*0.28
            case "tap": v=0.5*sin(a*970)+0.42*noise
            case "glass": v=0.56*noise+0.24*sin(a*3901)+0.19*sin(a*4837)
            case "rock": v=1.62*lo+0.45*sin(a*(83-32*t))+0.31*noise
            case "splash": v=0.5*noise+lo*0.69
            default: v=0.35*sin(a*1183)+0.22*sin(a*2622)+0.24*noise+0.22*sin(a*730)
            }
            number(Int16(26000*max(-1,min(1,v*exp(-4*t/duration)*min(t*500,1)))))
        }
        return data
    }
    #if APP_CHECK
    var playing:Bool { player?.isPlaying==true || cue?.isPlaying==true }
    var usingImport:Bool { player != nil && player===imported }
    var effectPlayer:AVAudioPlayer? { cue }
    var events:Set<String> { sounded }
    var packCues:Bool { pack?.cues.count==3 }
    var silenced:Bool { muted || (player?.volume ?? 0)==0 && (cue?.volume ?? 0)==0 }
    #endif
}
