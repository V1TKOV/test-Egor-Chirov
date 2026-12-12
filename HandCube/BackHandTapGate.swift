import Foundation

// A 2D intentional tap: observe the OTHER fingertip outside, then inside.
// No physical contact or metric hand depth is inferred from image overlap.
struct BackHandTapGate {
    private var armed = false
    private var entered: TimeInterval?
    private var lastSample: TimeInterval?
    private var cooldownUntil: TimeInterval = 0
    mutating func reset() { armed=false; entered=nil; lastSample=nil }
    static func isBack(right: Bool, ax: Double, ay: Double, bx: Double, by: Double) -> Bool {
        let length=hypot(ax,ay)*hypot(bx,by)
        guard length>1 else { return false }
        let signedArea=(ax*by-ay*bx)/length
        // Rear camera, unmirrored, display coordinates with y pointing down.
        // Reject near-edge views, where the side cannot be resolved reliably.
        return right ? signedArea>0.18 : signedArea < -0.18
    }
    mutating func update(valid: Bool, inside: Bool, time: TimeInterval) -> Bool {
        if let lastSample, time-lastSample>0.25 { reset() }
        lastSample=time
        guard valid else { armed=false;entered=nil;return false }
        guard time>=cooldownUntil else { entered=nil;return false }
        guard inside else { armed=true;entered=nil;return false }
        guard armed else { return false }
        if entered == nil { entered=time }
        guard time-(entered ?? time)>=2.0 else { return false }
        armed=false;entered=nil;cooldownUntil=time+1.0
        return true
    }
    func progress(at time: TimeInterval) -> Double {
        guard let entered else { return 0 }
        return min(1,max(0,(time-entered)/2.0))
    }
}
