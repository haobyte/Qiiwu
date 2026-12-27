import AppKit
import MetalKit
import Darwin

// Only the isolated test build records GPU execution intervals. Fixed
// sampling windows exclude app launch, texture uploads and mode changes.
final class LakeTiming: @unchecked Sendable {
    struct Sample {
        var frames=0, errors=0
        var gpu:Double=0
    }
    private let lock=NSLock()
    private var sample=Sample()
    func completed(_ command:MTLCommandBuffer) {
        lock.lock()
        defer { lock.unlock() }
        if command.status == .completed {
            sample.frames+=1
            sample.gpu+=max(0,command.gpuEndTime-command.gpuStartTime)
        } else { sample.errors+=1 }
    }
    func snapshot() -> Sample {
        lock.lock()
        defer { lock.unlock() }
        return sample
    }
}

private struct Usage {
    let cpu, memory, peak, time:Double
    init() throws {
        var raw=rusage_info_v4()
        let result=withUnsafeMutablePointer(to:&raw) {
            $0.withMemoryRebound(to:rusage_info_t?.self,capacity:1) {
                proc_pid_rusage(getpid(),RUSAGE_INFO_V4,$0)
            }
        }
        guard result==0 else { throw PoseError.invalidRig }
        var clock=mach_timebase_info_data_t()
        mach_timebase_info(&clock)
        cpu=Double(raw.ri_user_time+raw.ri_system_time)*Double(clock.numer)/Double(clock.denom)/1e9
        memory=Double(raw.ri_phys_footprint)/1048576
        peak=Double(raw.ri_lifetime_max_phys_footprint)/1048576
        time=ProcessInfo.processInfo.systemUptime
    }
}

extension MetalPetApp {
    func measureLake() async throws {
        func wait(_ t:Double) async throws { try await Task.sleep(nanoseconds:UInt64(t*1e9)) }
        func record(_ mode:String,_ seconds:Int) async throws {
            try await wait(2)
            let before=try Usage()
            let start=pet.timing.snapshot()
            let hits=pet.lake?.footfalls ?? 0
            var stats=[Double]()
            for i in 1...seconds {
                try await wait(max(0,before.time+Double(i)-ProcessInfo.processInfo.systemUptime))
                stats.append(try Usage().memory)
            }
            let end=try Usage()
            let done=pet.timing.snapshot()
            let duration=end.time-before.time, frames=done.frames-start.frames
            let row:[String:Any]=[
                "mode":mode,"offscreen":CommandLine.arguments.contains("--offscreen"),"seconds":duration,"width":Int(pet.pixels.width),"height":Int(pet.pixels.height),
                "cpu":100*(end.cpu-before.cpu)/duration,"memoryMiB":stats.reduce(0,+)/Double(stats.count),
                "peakMiB":end.peak,"gpuMs":1000*(done.gpu-start.gpu)/Double(max(1,frames)),
                "fps":Double(frames)/duration,"errors":done.errors-start.errors,
                "texture":pet.textureWidth,"rate":pet.rate,"contacts":(pet.lake?.footfalls ?? 0)-hits
            ]
            let bytes=try JSONSerialization.data(withJSONObject:row,options:[.sortedKeys])
            print(String(decoding:bytes,as:UTF8.self));fflush(stdout)
            guard pet.rate>0, Double(frames)/duration >= Double(pet.rate)*0.9, done.errors==0
            else { throw NSError(domain:"LakeTiming",code:1,userInfo:[
                NSLocalizedDescriptionKey:"Incomplete sample in "+mode+"; check display sleep and occlusion"
            ]) }
        }
        guard let choice=entries.first(where:{ !$0.bundled }) else { throw PoseError.invalidRig }
        let original=CommandLine.arguments.contains("--full-size")
        UserDefaults.standard.set(false,forKey:"lake."+choice.id)
        select(choice,originalTexture:original)
        while loading { try await wait(0.05) }
        guard current==choice else { throw PoseError.invalidRig }
        changeRange(false)
        try await record("desktop",24)
        try pet.setLake(true)
        try await record("wade",24)
        changeRange(true)
        try await record("notch",12)
        pet.toggleHidden()
        try await record("lakeOnly",10)
        pet.toggleHidden()
        try pet.setLake(false)
        changeRange(false)
        try await record("returned",12)
    }
}
