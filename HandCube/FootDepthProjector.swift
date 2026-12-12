import simd
import UIKit
import ARKit
import Vision
import CoreVideo

// Feet must have measured depth and a confidently detected ankle/knee pair.
// No floor points or extrapolated off-camera feet are treated as a kick.
enum FootDepthProjector {
    static func samples(frame:ARFrame,observation:VNHumanBodyPoseObservation)->[FootSample] {
        guard let depth=frame.sceneDepth,let points=try? observation.recognizedPoints(.all) else { return [] }
        let map=depth.depthMap
        guard let quality=depth.confidenceMap else { return [] }
        CVPixelBufferLockBaseAddress(map,.readOnly);CVPixelBufferLockBaseAddress(quality,.readOnly)
        defer { CVPixelBufferUnlockBaseAddress(quality,.readOnly);CVPixelBufferUnlockBaseAddress(map,.readOnly) }
        let width=CVPixelBufferGetWidth(map),height=CVPixelBufferGetHeight(map)
        guard CVPixelBufferGetWidth(quality)==width,CVPixelBufferGetHeight(quality)==height,
              let values=CVPixelBufferGetBaseAddress(map),let qualities=CVPixelBufferGetBaseAddress(quality) else { return [] }
        let row=CVPixelBufferGetBytesPerRow(map),qualityRow=CVPixelBufferGetBytesPerRow(quality)
        let k=frame.camera.intrinsics,resolution=frame.camera.imageResolution
        let pairs:[(VNHumanBodyPoseObservation.JointName,VNHumanBodyPoseObservation.JointName)]=[(.leftAnkle,.leftKnee),(.rightAnkle,.rightKnee)]
        var result:[FootSample]=[]
        for (role,pair) in pairs.enumerated() {
            guard let ankle=points[pair.0],let knee=points[pair.1],ankle.confidence>0.45,knee.confidence>0.35 else { continue }
            let u=ankle.location.x,v=1-ankle.location.y
            let x=Int(u*CGFloat(width)),y=Int(v*CGFloat(height))
            guard x>1,x<width-2,y>1,y<height-2 else { continue }
            var samples:[Float]=[]
            for yy in y-1...y+1 { for xx in x-1...x+1 {
                let q=qualities.advanced(by:yy*qualityRow+xx).load(as:UInt8.self)
                let z=values.advanced(by:yy*row+xx*4).load(as:Float.self)
                if q>=1,z.isFinite,z>=0.2,z<=3 { samples.append(z) }
            } }
            guard samples.count>=5 else { continue };samples.sort()
            guard let near=samples.first,let far=samples.last,far-near < 0.12 else { continue }
            let z=samples[samples.count/2]
            let px=Float(u*resolution.width),py=Float(v*resolution.height)
            let cameraPoint=SIMD4<Float>((px-k.columns.2.x)*z/k.columns.0.x,-(py-k.columns.2.y)*z/k.columns.1.y,-z,1)
            let world=frame.camera.transform*cameraPoint
            result.append(FootSample(identity:role,point:SIMD3<Float>(world.x,world.y-0.035,world.z)))
        }
        return result
    }
}
