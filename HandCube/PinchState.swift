import Foundation

struct PinchState {
    private(set) var value:Bool?
    private var observedAt:TimeInterval?
    mutating func update(ratio:Double?,time:TimeInterval)->Bool? {
        if let ratio,ratio.isFinite {
            observedAt=time
            if ratio>0.58 { value=false }
            else if ratio<0.42 { value=true }
        } else if let observedAt,time-observedAt>0.3 { value=nil }
        return value
    }
}
