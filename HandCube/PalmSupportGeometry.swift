import Foundation
import simd

struct PalmSupportCandidate {
    let point:SIMD3<Float>
    let roles:Set<Int>
}

enum PalmSupportGeometry {
    static func candidate(hands:[SpatialHandSample],object:(center:SIMD3<Float>,bottom:Float,radius:Float,height:Float),retaining:Bool)->PalmSupportCandidate? {
        var contacts:[(SpatialHandSample,Float)]=[]
        for hand in hands where hand.palmFacing && hand.joints.count>=18 {
            guard let wrist=hand.joints[0],let index=hand.joints[5],let little=hand.joints[17] else { continue }
            let cross=simd_cross(index-wrist,little-wrist)
            guard simd_length(cross)>0.0001 else { continue }
            let up=abs(simd_normalize(cross).y)
            let distance=hypot(hand.palm.x-object.center.x,hand.palm.z-object.center.z)
            guard up>0.25,distance<min(0.16,0.065+object.radius*0.65) else { continue }
            contacts.append((hand,up))
        }
        guard !contacts.isEmpty else { return nil }
        let pair=contacts.count==2
        if pair {
            let a=contacts[0].0.palm-object.center,b=contacts[1].0.palm-object.center
            // Two palms must cradle opposite sides rather than both approach from the same side.
            if a.x*b.x+a.z*b.z>0.002 { return nil }
        }
        let point=contacts.reduce(SIMD3<Float>.zero){$0+$1.0.palm}/Float(contacts.count)
        let up=contacts.map{$0.1}.reduce(0,+)/Float(contacts.count)
        let distance=hypot(point.x-object.center.x,point.z-object.center.z)
        let radius:Float = pair ? min(0.17,0.08+object.radius*0.6) : 0.045+object.radius*0.45
        guard HandContactMath.canSupport(horizontalDistance:Double(distance),radius:Double(radius),gap:Double(object.bottom-point.y),up:Double(up),palmFacing:true,retaining:retaining,twoHands:pair) else { return nil }
        return PalmSupportCandidate(point:point,roles:Set(contacts.map{$0.0.identity}))
    }
}
