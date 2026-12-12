import ARKit
import CoreVideo
import simd

// Raw sceneDepth from the SAME ARFrame as Vision. Missing/ambiguous depth is rejected,
// never replaced with room geometry or an assumed fixed hand distance.
final class HandDepthProjector {
    private let frame: ARFrame
    init(frame:ARFrame) { self.frame=frame }
    func sample(palm:CGPoint,index:CGPoint,thumb:CGPoint,wrist:CGPoint,middle:CGPoint,pinchRatio:CGFloat,joints:[CGPoint?]) -> SpatialHandSample? {
        guard let depth=frame.sceneDepth else { return nil }
        let map=depth.depthMap
        guard let confidence=depth.confidenceMap else { return nil }
        CVPixelBufferLockBaseAddress(map,.readOnly);CVPixelBufferLockBaseAddress(confidence,.readOnly)
        defer { CVPixelBufferUnlockBaseAddress(confidence,.readOnly);CVPixelBufferUnlockBaseAddress(map,.readOnly) }
        let width=CVPixelBufferGetWidth(map),height=CVPixelBufferGetHeight(map)
        guard width>4,height>4,CVPixelBufferGetWidth(confidence)==width,CVPixelBufferGetHeight(confidence)==height,
              let values=CVPixelBufferGetBaseAddress(map),let qualities=CVPixelBufferGetBaseAddress(confidence) else { return nil }
        let row=CVPixelBufferGetBytesPerRow(map),qualityRow=CVPixelBufferGetBytesPerRow(confidence)
        func depthAt(_ p:CGPoint)->Float? {
            guard p.x>0,p.x<1,p.y>0,p.y<1 else { return nil }
            let x=Int(p.x*CGFloat(width)),y=Int(p.y*CGFloat(height))
            guard x>1,x<width-2,y>1,y<height-2 else { return nil }
            var samples:[Float]=[]
            for yy in y-2...y+2 { for xx in x-2...x+2 {
                let quality=qualities.advanced(by:yy*qualityRow+xx).load(as:UInt8.self)
                let z=values.advanced(by:yy*row+xx*4).load(as:Float.self)
                if quality>=1,z.isFinite,z>=0.18,z<=1.3 { samples.append(z) }
            } }
            return HandDepthCluster.foreground(samples)
        }
        guard let palmDepth=depthAt(palm) else { return nil }
        let resolution=frame.camera.imageResolution
        let k=frame.camera.intrinsics
        let rawSpan=hypot(Float((middle.x-wrist.x)*resolution.width),Float((middle.y-wrist.y)*resolution.height))
        let apparentPalmLength=rawSpan*palmDepth/k.columns.0.x
        // Reject a likely room-background measurement behind a small hand.
        guard apparentPalmLength>=0.035,apparentPalmLength<=0.15 else { return nil }
        func world(_ point:CGPoint,_ z:Float)->SIMD3<Float> {
            let u=Float(point.x*resolution.width),v=Float(point.y*resolution.height)
            let cameraPoint=SIMD4<Float>((u-k.columns.2.x)*z/k.columns.0.x,-(v-k.columns.2.y)*z/k.columns.1.y,-z,1)
            let w=frame.camera.transform*cameraPoint
            return SIMD3<Float>(w.x,w.y,w.z)
        }
        // A missing fingertip depth is often background. Follow the closest
        // measured joint on that finger instead of flattening it to the palm.
        var depths=[Float?](repeating:nil,count:joints.count)
        var positions=[SIMD3<Float>?](repeating:nil,count:joints.count)
        for (i,point) in joints.enumerated() {
            guard let point else { continue }
            let parent=i>0 && (i-1)%4 != 0 ? depths[i-1] : nil
            let reference=parent ?? palmDepth
            let limit:Float=parent == nil ? 0.085 : 0.045
            let z:Float
            if let d=depthAt(point),abs(d-reference)<limit,abs(d-palmDepth)<0.145 {
                z=d
            } else if let parent {
                z=parent
            } else {
                continue
            }
            depths[i]=z
            positions[i]=world(point,z)
        }
        func tip(_ i:Int,_ point:CGPoint)->SIMD3<Float> {
            if i<positions.count,let p=positions[i] { return p }
            return world(point,palmDepth)
        }
        return SpatialHandSample(palm:world(palm,palmDepth),index:tip(8,index),thumb:tip(4,thumb),pinchRatio:Float(pinchRatio),joints:positions)
    }
}
