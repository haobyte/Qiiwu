import Foundation

// Debounces ordinary blinks and requires open eyes before a second alarm.
struct EyeClosureGate {
    var hold:Double=0.50
    var cooldown:Double=20
    private var closedSince:Double?
    private var openedSince:Double?
    private var lastSample:Double?
    private(set) var lastTrigger:Double = -.infinity
    private(set) var armed=true
    mutating func update(closed:Bool?,at now:Double)->Bool {
        if let last=lastSample,now-last>0.35 {closedSince=nil;openedSince=nil}
        lastSample=now
        guard let closed=closed else {closedSince=nil;openedSince=nil;return false}
        if !closed {
            closedSince=nil
            if openedSince==nil {openedSince=now}
            if now-(openedSince ?? now)>=0.30 && now-lastTrigger>=cooldown {armed=true}
            return false
        }
        openedSince=nil
        guard armed,now-lastTrigger>=cooldown else {closedSince=nil;return false}
        if closedSince==nil {closedSince=now}
        if now-(closedSince ?? now)>=hold {
            lastTrigger=now;armed=false;closedSince=nil;return true
        }
        return false
    }
}
