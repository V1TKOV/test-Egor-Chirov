import UIKit
import SceneKit
import simd

final class DeskHandles {
    typealias P=SIMD3<Float>
    let bar=SCNNode(),corner=SCNNode()
    enum Operation { case move,scale }
    private var operation:Operation?
    private var localGrab=P.zero
    private var distance:Float=0
    private var initialWidth:Float=0
    private var initialHeight:Float=0
    private var start=P.zero
    private var position=P.zero
    var active:Bool { operation != nil }

    init() {
        let stripe=SCNPlane(width:0.20,height:0.016)
        stripe.cornerRadius=0.008
        let arc=SCNPlane(width:CGFloat(ResizeArcGeometry.size),height:CGFloat(ResizeArcGeometry.size))
        for plane in [stripe,arc] {
            let m=SCNMaterial();m.lightingModel = .constant;m.isDoubleSided=true
            plane.materials=[m]
        }
        stripe.firstMaterial?.diffuse.contents=Orbit.mint
        arc.firstMaterial?.diffuse.contents=ResizeArcTexture.make()
        bar.geometry=stripe;corner.geometry=arc
    }
    func layout(_ plane:SCNPlane,visible:Bool) {
        bar.simdPosition=[0,-Float(plane.height)/2-0.038,0.002]
        corner.simdPosition=[Float(plane.width)/2,-Float(plane.height)/2,0.002]
        bar.isHidden = !visible;corner.isHidden = !visible
    }
    func end() { operation=nil }
    func update(_ desk:Desk,origin:P,ray:P,begin:Bool)->P? {
        let node=desk.screen
        guard !node.isHidden,!bar.isHidden else { end();return nil }
        if operation == .move {
            let point=origin+ray*distance
            node.simdWorldPosition=point-node.simdWorldOrientation.act(localGrab)
            return point
        }
        let o=node.simdConvertPosition(origin,from:nil),v=node.simdConvertVector(ray,from:nil)
        guard v.z < -0.01,o.z>0 else { return nil }
        let p=o-v*(o.z/v.z)
        let world=node.simdConvertPosition(p,to:nil)
        if operation == .scale {
            let diagonal=P(initialWidth,-initialHeight,0)
            let delta=node.simdWorldOrientation.inverse.act(world-start)
            let fraction=1+simd_dot(delta,diagonal)/simd_dot(diagonal,diagonal)
            desk.resize(CGFloat(initialWidth*fraction))
            let change=P(Float(desk.plane.width)-initialWidth,initialHeight-Float(desk.plane.height),0)
            node.simdWorldPosition=position+node.simdWorldOrientation.act(change*0.5)
            return world
        }
        let c=corner.simdPosition
        let kind:Operation
        if abs(p.x)<0.117,abs(p.y-bar.simdPosition.y)<0.025 { kind = .move }
        else if ResizeArcGeometry.contains(dx:p.x-c.x,dy:c.y-p.y) ||
                    (abs(p.x-c.x)<0.035 && abs(p.y-c.y)<0.035) { kind = .scale }
        else { return nil }
        if begin {
            operation=kind;distance=simd_distance(origin,world);localGrab=p
            initialWidth=Float(desk.plane.width);initialHeight=Float(desk.plane.height)
            start=world;position=node.simdWorldPosition
        }
        return world
    }
}
