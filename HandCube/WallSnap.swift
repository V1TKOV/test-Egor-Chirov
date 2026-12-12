import Foundation
import simd

enum WallSnap {
    struct Surface { let point:SIMD3<Float>;let normal:SIMD3<Float> }
    static func pose(position:SIMD3<Float>,front:SIMD3<Float>,viewer:SIMD3<Float>,width:Float,height:Float,
                     hit:(SIMD3<Float>,SIMD3<Float>)->Surface?)->simd_float4x4? {
        guard simd_length(front)>0.01 else { return nil }
        let direction=simd_normalize(front)
        guard let surface=hit(position+direction*0.05,position-direction*0.35),abs(surface.normal.y)<0.35,
              simd_distance(position,surface.point)<=0.36,simd_length(surface.normal)>0.01 else { return nil }
        var normal=simd_normalize(surface.normal)
        if simd_dot(normal,viewer-surface.point)<0 { normal = -normal }
        let right=simd_normalize(simd_cross(SIMD3<Float>(0,1,0),normal)),up=simd_normalize(simd_cross(normal,right))
        var confirmed=0
        for x in [Float(-1),1] { for y in [Float(-1),1] {
            let corner=surface.point+right*(x*width/2)+up*(y*height/2)
            if let sample=hit(corner+normal*0.12,corner-normal*0.12),simd_length(sample.normal)>0.01,
               abs(simd_dot(sample.point-surface.point,normal))<0.06,
               abs(simd_dot(simd_normalize(sample.normal),normal))>0.9 { confirmed+=1 }
        } }
        guard confirmed>=3 else { return nil }
        let center=surface.point+normal*0.04
        return simd_float4x4(columns:(SIMD4<Float>(right,0),SIMD4<Float>(up,0),SIMD4<Float>(normal,0),SIMD4<Float>(center,1)))
    }
}
