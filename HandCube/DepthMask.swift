import ARKit
import SceneKit
import CoreVideo

// Write depth only. Never bridge silhouettes or reuse a stale pose.
final class DepthMask {
    private let node=SCNNode()
    private var last:TimeInterval=0
    private let material=SCNMaterial()
    init() {
        material.lightingModel = .constant
        material.colorBufferWriteMask=[]
        material.isDoubleSided=true
        material.writesToDepthBuffer=true
        node.renderingOrder = -2000
        node.castsShadow=false
    }
    func update(_ frame:ARFrame,root:SCNNode,enabled:Bool) {
        guard enabled,let depth=frame.sceneDepth,let quality=depth.confidenceMap else {
            node.geometry=nil;return
        }
        guard frame.timestamp-last>=0.049 else { return }
        last=frame.timestamp
        let map=depth.depthMap
        let width=CVPixelBufferGetWidth(map),height=CVPixelBufferGetHeight(map)
        guard CVPixelBufferGetWidth(quality)==width,CVPixelBufferGetHeight(quality)==height else { node.geometry=nil;return }
        CVPixelBufferLockBaseAddress(map,.readOnly);CVPixelBufferLockBaseAddress(quality,.readOnly)
        defer { CVPixelBufferUnlockBaseAddress(map,.readOnly);CVPixelBufferUnlockBaseAddress(quality,.readOnly) }
        guard let data=CVPixelBufferGetBaseAddress(map),let confidence=CVPixelBufferGetBaseAddress(quality) else { node.geometry=nil;return }
        let row=CVPixelBufferGetBytesPerRow(map),qrow=CVPixelBufferGetBytesPerRow(quality)
        let k=frame.camera.intrinsics,size=frame.camera.imageResolution
        let sx=Float(size.width)/Float(width),sy=Float(size.height)/Float(height)
        let count=(width+1)/2
        var points=[SCNVector3](),indices=[Int32]()
        points.reserveCapacity(count*((height+1)/2));indices.reserveCapacity(width*height*2)
        func triangle(_ i:Int,_ j:Int,_ l:Int) {
            let a=points[i].z,b=points[j].z,c=points[l].z
            let near=max(a,b,c)
            guard near<0,near-min(a,b,c)<max(0.045,-near*0.05) else { return }
            indices.append(Int32(i));indices.append(Int32(j));indices.append(Int32(l))
        }
        for y in stride(from:0,to:height,by:2) {
            for x in stride(from:0,to:width,by:2) {
                let z=data.advanced(by:y*row+x*4).load(as:Float.self)
                guard z>=0.18,z<4,confidence.advanced(by:y*qrow+x).load(as:UInt8.self)>0 else {
                    points.append(SCNVector3Zero);continue
                }
                let u=((Float(x)+0.5)*sx-k.columns.2.x)/k.columns.0.x
                let v=((Float(y)+0.5)*sy-k.columns.2.y)/k.columns.1.y
                let i=points.count
                points.append(SCNVector3(u*z,-v*z,-z-0.016))
                if x>0 && y>0 {
                    triangle(i-count-1,i-count,i-1)
                    triangle(i-1,i-count,i)
                }
            }
        }
        guard !indices.isEmpty else { node.geometry=nil;return }
        let element=SCNGeometryElement(indices:indices,primitiveType:.triangles)
        let geo=SCNGeometry(sources:[SCNGeometrySource(vertices:points)],elements:[element])
        geo.materials=[material]
        if node.parent !== root { root.addChildNode(node) }
        node.simdWorldTransform=frame.camera.transform
        node.geometry=geo
    }
}
