import ARKit
import CoreVideo
import simd

// Current observed depth can disprove a stale mesh face in front of the room.
final class MeshDepthValidator {
    private let map:CVPixelBuffer,confidence:CVPixelBuffer
    private let inverse:simd_float4x4,k:simd_float3x3,resolution:CGSize
    init?(frame:ARFrame) {
        guard case .normal=frame.camera.trackingState else { return nil }
        guard let depth=frame.sceneDepth,let confidence=depth.confidenceMap else { return nil }
        self.map=depth.depthMap;self.confidence=confidence
        inverse=simd_inverse(frame.camera.transform);k=frame.camera.intrinsics;resolution=frame.camera.imageResolution
        CVPixelBufferLockBaseAddress(map,.readOnly);CVPixelBufferLockBaseAddress(confidence,.readOnly)
    }
    deinit { CVPixelBufferUnlockBaseAddress(confidence,.readOnly);CVPixelBufferUnlockBaseAddress(map,.readOnly) }
    // nil means unobserved, true confirms the surface, false means clear space at that face.
    func confirms(_ world:SIMD3<Float>)->Bool? {
        let p=inverse*SIMD4<Float>(world,1),z = -p.z
        guard z>0.18,z<4.5 else { return nil }
        let u=(k.columns.0.x*p.x/z+k.columns.2.x)/Float(resolution.width)
        let v=(k.columns.2.y-k.columns.1.y*p.y/z)/Float(resolution.height)
        let w=CVPixelBufferGetWidth(map),h=CVPixelBufferGetHeight(map)
        guard CVPixelBufferGetWidth(confidence)==w,CVPixelBufferGetHeight(confidence)==h,u.isFinite,v.isFinite else { return nil }
        let x=Int(u*Float(w)),y=Int(v*Float(h))
        guard x>0,x<w-1,y>0,y<h-1,let base=CVPixelBufferGetBaseAddress(map),let quality=CVPixelBufferGetBaseAddress(confidence) else { return nil }
        var values:[Float]=[]
        for yy in y-1...y+1 { for xx in x-1...x+1 {
            let q=quality.advanced(by:yy*CVPixelBufferGetBytesPerRow(confidence)+xx).load(as:UInt8.self)
            let d=base.advanced(by:yy*CVPixelBufferGetBytesPerRow(map)+xx*4).load(as:Float.self)
            if q==2,d.isFinite,d>0.18 { values.append(d) }
        } }
        guard values.count>=5 else { return nil };values.sort()
        let depth=values[values.count/2]
        return MeshDepthPolicy.confirms(face:Double(z),observed:Double(depth))
    }
}
