import UIKit
import SceneKit
import ARKit
import simd

final class SurfaceTarget {
    let marker=SCNNode()
    private let beacon=SCNNode(geometry:SCNSphere(radius:0.018))
    private let line=SCNNode(geometry:SCNBox(width:0.003,height:1,length:0.003,chamferRadius:0))
    var ready=false
    var touch=false
    var time:TimeInterval=0
    var height:Float=0
    var point:SIMD3<Float> { marker.simdWorldPosition+SIMD3<Float>(0,height,0) }
    init() {
        let m=SCNMaterial();m.lightingModel = .constant;m.diffuse.contents=Orbit.mint
        for i in 0..<4 {
            let rail=SCNNode(geometry:SCNBox(width:0.265,height:0.005,length:0.009,chamferRadius:0.002))
            rail.geometry?.materials=[m]
            let side:Float=i%2==0 ? -0.13 : 0.13
            rail.simdPosition=i<2 ? [0,0,side] : [side,0,0]
            if i>=2 { rail.eulerAngles.y=Float.pi/2 }
            marker.addChildNode(rail)
        }
        for node in [beacon,line] { node.geometry?.materials=[m];marker.addChildNode(node) }
    }
    func clear() {
        marker.removeFromParentNode();ready=false;touch=false
    }
    func show(_ base:SIMD3<Float>,lift:Float,root:SCNNode,now:TimeInterval,tapped:Bool) {
        var p=base
        if ready && !tapped && simd_distance(marker.simdPosition,base)<0.14 {
            p=marker.simdPosition*0.62+base*0.38
        }
        if marker.parent==nil { root.addChildNode(marker) }
        marker.simdPosition=p
        height=lift;beacon.simdPosition=[0,lift,0]
        line.simdScale=[1,lift,1];line.simdPosition=[0,lift/2,0]
        ready=true;time=now;touch=tapped
    }
}

extension StudioSession {
    func beginPlacement(_ a:Assembly) {
        let w=workshop
        clearHand();w.target.clear();w.pending=a
        w.assembly?.root.isHidden=true
        menuHidden=true;panel?.isHidden=true
        w.sync(workspace)
    }
    func aimPlacement(_ pixel:CGPoint,now:TimeInterval,tapped:Bool=false) {
        let target=workshop.target
        guard let query=arView.raycastQuery(from:pixel,allowing:.existingPlaneGeometry,alignment:.horizontal),
              let result=arView.session.raycast(query).first,
              let camera=arView.pointOfView else { target.clear();return }
        let t=result.worldTransform.columns.3
        let drop=camera.simdWorldPosition.y-t.y
        guard drop>0.15,result.worldTransform.columns.1.y>0.9 else { target.clear();return }
        let plane=result.anchor as? ARPlaneAnchor
        let isFloor:Bool
        if let plane {
            switch plane.classification {
            case .floor: isFloor=true
            case .none(_): isFloor=drop>1.12
            default: isFloor=false
            }
        } else { isFloor=drop>1.12 }
        let lift:Float=isFloor ? 1.25 : 0.50
        let base=SIMD3<Float>(t.x,t.y+0.009,t.z)
        if tapped,target.ready,target.touch,simd_distance(base,target.marker.simdPosition)<0.16 {
            confirmPlacement();return
        }
        target.show(base,lift:lift,root:arView.scene.rootNode,now:now,tapped:tapped)
    }
    func confirmPlacement() {
        let w=workshop
        guard let model=w.pending,w.target.ready,let camera=arView.pointOfView else { return }
        let pos=w.target.point
        let back=camera.simdWorldPosition-pos
        if w.assembly !== model { w.assembly?.root.removeFromParentNode() }
        w.assembly=model;w.pending=nil;w.target.clear();w.shelf=false
        if model.root.parent==nil { arView.scene.rootNode.addChildNode(model.root) }
        model.root.simdWorldPosition=pos
        model.root.simdWorldOrientation=simd_quatf(angle:atan2(back.x,back.z),axis:[0,1,0])
        model.root.isHidden=false
        w.release();w.sync(workspace)
        if !ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth) {
            showGamePalette(reposition:true)
        } else { w.grip.note("Правой — взять · с левым щипком — выбрать") }
        selectionFeedback.selectionChanged()
    }
    func updatePlacement(_ hands:[HandPose],time:TimeInterval) {
        let w=workshop
        guard let h=hands.first(where:{$0.identity==2 && $0.canPinch}) ?? hands.first(where:{$0.canPinch}) else {
            if !w.target.touch { w.target.clear() }
            w.release();return
        }
        let state=w.active[h.identity,default:PinchState()].update(ratio:Double(h.pinchRatio),time:time)
        if state==false {
            w.armed=[h.identity]
            aimPlacement(CGPoint(x:h.indexTip.x*arView.bounds.width,y:h.indexTip.y*arView.bounds.height),now:time)
        } else if state==true,w.armed.remove(h.identity) != nil,time-w.target.time<0.26 {
            confirmPlacement()
        }
    }
}
