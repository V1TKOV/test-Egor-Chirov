import Foundation
import simd

struct FootSample {
    let identity:Int
    let point:SIMD3<Float>
}
struct FootMotion {
    let previous:SIMD3<Float>
    let point:SIMD3<Float>
    let velocity:SIMD3<Float>
    let dt:Float
}
struct FootMotionFilter {
    private var previous:[Int:(SIMD3<Float>,TimeInterval)]=[:]
    mutating func reset() { previous.removeAll() }
    mutating func update(_ samples:[FootSample],time:TimeInterval)->[FootMotion] {
        previous=previous.filter{time-$0.value.1<0.3}
        var result:[FootMotion]=[]
        for sample in samples {
            defer { previous[sample.identity]=(sample.point,time) }
            guard let old=previous[sample.identity] else { continue }
            let dt=Float(time-old.1)
            guard dt>=0.04,dt<=0.25 else { continue }
            let velocity=(sample.point-old.0)/dt,speed=simd_length(velocity)
            guard speed.isFinite,speed>=0.15,speed<=5 else { continue }
            result.append(FootMotion(previous:old.0,point:sample.point,velocity:velocity,dt:dt))
        }
        return result
    }
}
