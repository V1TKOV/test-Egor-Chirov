import UIKit
import ARKit
import SceneKit
import CoreVideo

/// Camera-relative live LiDAR points, usable without trusting a world-space pose.
final class LiveDepthView {
    let node=SCNNode()
    private var lastTime:TimeInterval=0
    func update(frame:ARFrame,camera:SCNNode?,enabled:Bool) {
        node.isHidden = !enabled
        guard enabled,let camera else { return }
        if node.parent !== camera { node.removeFromParentNode();camera.addChildNode(node) }
        node.simdWorldTransform=frame.camera.transform
        guard frame.timestamp-lastTime>0.09 else { return };lastTime=frame.timestamp
        guard let depth=frame.sceneDepth else { node.geometry=nil;return }
        let map=depth.depthMap
        CVPixelBufferLockBaseAddress(map,.readOnly)
        defer { CVPixelBufferUnlockBaseAddress(map,.readOnly) }
        guard let bytes=CVPixelBufferGetBaseAddress(map) else { node.geometry=nil;return }
        let width=CVPixelBufferGetWidth(map),height=CVPixelBufferGetHeight(map),row=CVPixelBufferGetBytesPerRow(map)
        let k=frame.camera.intrinsics,resolution=frame.camera.imageResolution
        let sx=Float(resolution.width)/Float(width),sy=Float(resolution.height)/Float(height)
        var points:[SCNVector3]=[]
        for y in stride(from:0,to:height,by:3) { for x in stride(from:0,to:width,by:3) {
            let z=bytes.advanced(by:y*row+x*4).load(as:Float.self)
            guard z.isFinite,z>=0.2,z<5 else { continue }
            let u=(Float(x)+0.5)*sx,v=(Float(y)+0.5)*sy
            points.append(SCNVector3((u-k.columns.2.x)*z/k.columns.0.x,-(v-k.columns.2.y)*z/k.columns.1.y,-z))
        } }
        guard !points.isEmpty else { node.geometry=nil;return }
        let element=SCNGeometryElement(indices:(0..<points.count).map{Int32($0)},primitiveType:.point)
        element.pointSize=3;element.minimumPointScreenSpaceRadius=1;element.maximumPointScreenSpaceRadius=4
        let geometry=SCNGeometry(sources:[SCNGeometrySource(vertices:points)],elements:[element])
        let material=SCNMaterial();material.lightingModel = .constant;material.diffuse.contents=UIColor.systemGreen
        material.writesToDepthBuffer=false;geometry.materials=[material];node.geometry=geometry
    }
}
