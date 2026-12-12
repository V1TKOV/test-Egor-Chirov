import Foundation
import simd

enum PanelPlacement {
    static func find(camera:simd_float4x4,width:Float,height:Float,distance:Float,xHint:Float=0,yHint:Float=0.12,maxRange:Float = .greatestFiniteMagnitude,blocked:(SIMD3<Float>,SIMD3<Float>)->Bool)->simd_float4x4? {
        let origin=SIMD3<Float>(camera.columns.3.x,camera.columns.3.y,camera.columns.3.z)
        for d in [distance,min(distance,0.75),Float(0.55),Float(0.38)] {
            for y in [yHint,yHint+0.14] { for x in [xHint,xHint+0.20,xHint-0.20] {
                let offset=SIMD3<Float>(x,y,-d)
                let capped=offset*min(1,maxRange/max(0.001,simd_length(offset)))
                var pose=camera;pose.columns.3=camera*SIMD4<Float>(capped,1)
                let samples=[SIMD2<Float>(0,0),SIMD2<Float>(-width/2,-height/2),SIMD2<Float>(width/2,-height/2),SIMD2<Float>(-width/2,height/2),SIMD2<Float>(width/2,height/2),SIMD2<Float>(0,-height/2-0.05)]
                if samples.allSatisfy({ p in
                    let v=pose*SIMD4<Float>(p.x,p.y,0,1),target=SIMD3<Float>(v.x,v.y,v.z)
                    return !blocked(origin,target+simd_normalize(target-origin)*0.07)
                }) { return pose }
            } }
        }
        return nil
    }
}

enum MeshDepthPolicy {
    static func confirms(face:Double,observed:Double)->Bool? {
        guard face.isFinite,observed.isFinite,face>0.18,observed>0.18 else { return nil }
        if observed-face>max(0.10,face*0.05) { return false }
        if abs(observed-face)<0.07 { return true }
        return nil
    }
}
