import simd
import SceneKit
import UIKit

// Bake dimensions into geometry. SceneKit compound transforms must not be relied
// upon to apply a node's visual scale to its collision shape.
enum GamePhysicsShape {
    static func make(kind:CubeGame.Kind,geometry:SCNGeometry,scale:Float)->SCNPhysicsShape {
        let s=CGFloat(scale)
        switch kind {
        case .sphere:
            let radius=(geometry as? SCNSphere)?.radius ?? 0.05
            return SCNPhysicsShape(geometry:SCNSphere(radius:radius*s),options:nil)
        case .cube:
            let box=geometry as? SCNBox
            return SCNPhysicsShape(geometry:SCNBox(width:(box?.width ?? 0.1)*s,height:(box?.height ?? 0.1)*s,length:(box?.length ?? 0.1)*s,chamferRadius:(box?.chamferRadius ?? 0.004)*s),options:nil)
        case .star:
            guard let original=geometry as? SCNShape,let originalPath=original.path else {
                return SCNPhysicsShape(geometry:geometry,options:[.scale:NSValue(scnVector3:SCNVector3(scale,scale,scale))])
            }
            let path=UIBezierPath(cgPath:originalPath.cgPath)
            path.apply(CGAffineTransform(scaleX:s,y:s))
            let star=SCNShape(path:path,extrusionDepth:original.extrusionDepth*s)
            return SCNPhysicsShape(geometry:star,options:nil)
        case .dumbbell:
            let root=SCNNode(geometry:SCNCylinder(radius:0.009*s,height:0.11*s))
            for sign:Float in [-1,1] {
                let end=SCNNode(geometry:SCNSphere(radius:0.027*s));end.position=SCNVector3(0,sign*0.045*scale,0)
                root.addChildNode(end)
            }
            return SCNPhysicsShape(node:root,options:[.keepAsCompound:true])
        case .ring:
            var parts:[SCNPhysicsShape]=[],transforms:[NSValue]=[]
            for i in 0..<16 {
                let angle=Float(i)*2*Float.pi/16
                let capsule=SCNCapsule(capRadius:0.009*s,height:0.04*s)
                let n=SCNNode();n.simdPosition=SIMD3<Float>(cos(angle)*0.055*scale,0,sin(angle)*0.055*scale)
                n.simdOrientation=simd_quatf(from:SIMD3<Float>(0,1,0),to:SIMD3<Float>(-sin(angle),0,cos(angle)))
                parts.append(SCNPhysicsShape(geometry:capsule,options:nil));transforms.append(NSValue(scnMatrix4:n.transform))
            }
            return SCNPhysicsShape(shapes:parts,transforms:transforms)
        }
    }
}
