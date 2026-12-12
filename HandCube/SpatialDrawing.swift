import UIKit
import ARKit
import SceneKit
import simd

// One stroke belongs to one hand until release. The other hand can start next.
final class SpatialDrawing {
    private struct Stroke {
        let node:SCNNode
        var points:[SIMD3<Float>]
        let radius:Float
    }
    private let scene:SCNScene
    private var strokes:[Stroke]=[]
    private var undone:[Stroke]=[]
    var neon=false
    private var luminous=false
    private var strokeColor=UIColor.systemCyan
    private var active:Stroke?
    private var owner:Int?
    private var pinches:[Int:PinchState]=[:]
    private var armed:Set<Int>=[]
    private var lastSeen:TimeInterval=0
    var color:UIColor = .systemCyan
    var radius:Float=0.006
    var drawing:Bool { owner != nil }
    var count:Int { strokes.count }
    var onChange:(()->Void)?
    private(set) var status="Щипок — рисовать • отпусти, чтобы закрепить линию"
    init(scene:SCNScene) { self.scene=scene }
    func suspend() {
        finish();pinches.removeAll();armed.removeAll()
    }
    func clear() {
        suspend()
        for stroke in strokes { stroke.node.removeFromParentNode() }
        strokes.removeAll()
        undone.removeAll()
        status="Холст очищен"
        onChange?()
    }

    func undo() {
        suspend()
        guard let stroke=strokes.popLast() else { return }
        stroke.node.removeFromParentNode()
        undone.append(stroke)
        status="Штрих отменён"
        onChange?()
    }

    func redo() {
        suspend()
        guard let stroke=undone.popLast() else { return }
        scene.rootNode.addChildNode(stroke.node)
        strokes.append(stroke)
        status="Штрих восстановлен"
        onChange?()
    }

    private func material()->SCNMaterial {
        let m=SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents=luminous ? UIColor.white : strokeColor
        return m
    }

    // Add decorative light only after creating the collision shape.
    private func illuminate(_ stroke:Stroke) {
        let glow=SCNMaterial()
        glow.lightingModel = .constant
        glow.diffuse.contents=strokeColor
        glow.transparency=0.38
        glow.blendMode = .add
        glow.writesToDepthBuffer=false
        let shell=SCNNode()
        for part in stroke.node.childNodes {
            guard let capsule=part.geometry as? SCNCapsule else { continue }
            let r=capsule.capRadius
            let shape=SCNCapsule(capRadius:r*2.2,height:capsule.height+2.4*r)
            shape.radialSegmentCount=6;shape.capSegmentCount=2
            shape.materials=[glow]
            let light=SCNNode(geometry:shape)
            light.simdTransform=part.simdTransform
            light.renderingOrder=5
            shell.addChildNode(light)
        }
        stroke.node.addChildNode(shell.flattenedClone())
    }
    private struct Guide {
        let point:SIMD3<Float>
        let normal:SIMD3<Float>
    }
    private var guide:Guide?
    private var filtered:SIMD3<Float>?
    private var depthHistory:[Float]=[]
    private var airAxis=SIMD3<Float>(0,0,1)

    // Choose once, before the hand can contaminate subsequent depth readings.
    private func surface(_ p:SIMD3<Float>,eye:SIMD3<Float>,frame:ARFrame)->Guide? {
        var best:Guide?
        var limit:Float=0.075
        let ray=simd_normalize(eye-p)
        for case let plane as ARPlaneAnchor in frame.anchors {
            let local=simd_inverse(plane.transform)*SIMD4<Float>(p,1)
            guard abs(local.y)<limit else { continue }
            let bounds=plane.geometry.boundaryVertices
            guard bounds.count>=3 else { continue }
            var lo=SIMD2<Float>(repeating:Float.greatestFiniteMagnitude)
            var hi = -lo
            for v in bounds {
                let q=SIMD2<Float>(v.x,v.z)
                lo=simd_min(lo,q);hi=simd_max(hi,q)
            }
            guard local.x>=lo.x-0.025,local.x<=hi.x+0.025,
                  local.z>=lo.y-0.025,local.z<=hi.y+0.025 else { continue }
            let axis=plane.transform.columns.1
            let normal=SIMD3<Float>(axis.x,axis.y,axis.z)
            guard abs(simd_dot(normal,ray))>0.30 else { continue }
            best=Guide(point:p-normal*local.y,normal:simd_dot(normal,ray)>0 ? normal : -normal)
            limit=abs(local.y)
        }
        if let best { return best }
        // A reconstructed cabinet can be present before ARKit names a plane.
        let a=p+ray*0.065,b=p-ray*0.09
        let hits=scene.physicsWorld.rayTestWithSegment(from:SCNVector3(a.x,a.y,a.z),to:SCNVector3(b.x,b.y,b.z),options:[.collisionBitMask:2,.backfaceCulling:false,.searchMode:SCNPhysicsWorld.TestSearchMode.all])
        for hit in hits {
            let v=hit.worldCoordinates,n=hit.worldNormal
            let q=SIMD3<Float>(v.x,v.y,v.z)
            var normal=simd_normalize(SIMD3<Float>(n.x,n.y,n.z))
            guard abs(simd_dot(normal,ray))>0.35,simd_distance(q,p)<limit else { continue }
            if simd_dot(normal,ray)<0 { normal = -normal }
            best=Guide(point:q,normal:normal);limit=simd_distance(q,p)
        }
        return best
    }

    private func stabilized(_ p:SIMD3<Float>,frame:ARFrame?,start:Bool)->SIMD3<Float> {
        guard let frame else { return p }
        let t=frame.camera.transform.columns.3
        let eye=SIMD3<Float>(t.x,t.y,t.z)
        guard simd_distance(eye,p)>0.05 else { return filtered ?? p }
        let ray=simd_normalize(p-eye)
        if start {
            guide=surface(p,eye:eye,frame:frame)
            airAxis=ray;depthHistory.removeAll();filtered=nil
        }
        let result:SIMD3<Float>
        if let guide {
            let d=simd_dot(ray,guide.normal)
            guard d < -0.18 else { return filtered ?? p }
            let distance=(simd_dot(guide.point-eye,guide.normal)+radius+0.002)/d
            guard distance>0,abs(distance-simd_distance(p,eye))<0.19 else { return filtered ?? p }
            let projected=eye+ray*distance
            result=filtered.map { $0+(projected-$0)*0.78 } ?? projected
        } else {
            let z=simd_dot(p,airAxis)
            depthHistory.append(z)
            if depthHistory.count>3 { depthHistory.removeFirst() }
            let median=depthHistory.sorted()[(depthHistory.count-1)/2]
            let previous=filtered ?? p
            let dz=median-simd_dot(previous,airAxis)
            let lateral=p-previous-airAxis*simd_dot(p-previous,airAxis)
            let gain:Float=abs(dz)<0.006 ? 0.08 : 0.42
            result=previous+lateral*0.78+airAxis*max(-0.035,min(0.035,dz*gain))
        }
        filtered=result
        return result
    }
    private func begin(_ hand:SpatialHandSample,time:TimeInterval,frame:ARFrame?) {
        guard strokes.count<32 else { status="Уже 32 линии • удали последнюю, чтобы продолжить";onChange?();return }
        luminous=neon;strokeColor=color
        let node=SCNNode();node.name="DrawingStroke";node.simdPosition=stabilized((hand.index+hand.thumb)/2,frame:frame,start:true)
        let tip=SCNNode(geometry:SCNSphere(radius:CGFloat(radius)))
        (tip.geometry as? SCNSphere)?.segmentCount=8;tip.geometry?.materials=[material()];node.addChildNode(tip)
        scene.rootNode.addChildNode(node)
        active=Stroke(node:node,points:[.zero],radius:radius);owner=hand.identity;lastSeen=time
        status=guide == nil ? "Рисование в воздухе" : "По поверхности • отпусти, чтобы закончить";onChange?()
    }
    private func append(_ point:SIMD3<Float>) {
        guard var stroke=active,let last=stroke.points.last else { return }
        let local=point-stroke.node.simdPosition,delta=local-last,length=simd_length(delta)
        guard length>=max(0.004,stroke.radius*0.7) else { return }
        // Discontinuous depth must never create a long spike through the room.
        guard length<0.12,stroke.points.count<160 else { finish();return }
        let segment=SCNNode(geometry:SCNCapsule(capRadius:CGFloat(stroke.radius),height:CGFloat(length+2*stroke.radius)))
        (segment.geometry as? SCNCapsule)?.radialSegmentCount=8
        (segment.geometry as? SCNCapsule)?.capSegmentCount=3
        segment.geometry?.materials=[material()]
        segment.simdPosition=(last+local)/2
        segment.simdOrientation=simd_quatf(from:SIMD3<Float>(0,1,0),to:delta/length)
        stroke.node.addChildNode(segment);stroke.points.append(local);active=stroke
    }
    private func finish() {
        guard let stroke=active else { owner=nil;return }
        active=nil;owner=nil
        guard stroke.points.count>1 else { stroke.node.removeFromParentNode();return }
        // Keep the stroke in world space. Other objects can collide with its outline.
        let body=SCNPhysicsBody(type:.static,shape:SCNPhysicsShape(node:stroke.node,options:[.keepAsCompound:true]))
        body.isAffectedByGravity=false
        body.categoryBitMask=1
        body.collisionBitMask=1|2|8
        stroke.node.physicsBody=body
        if luminous { illuminate(stroke) }
        undone.removeAll()
        strokes.append(stroke)
        status="Линия закреплена • сделай щипок для нового штриха";onChange?()
    }
    func update(_ hands:[SpatialHandSample],time:TimeInterval,frame:ARFrame?=nil) {
        if owner != nil && time-lastSeen>0.2 { suspend() }
        let ids=Set(hands.map{$0.identity})
        for id in Array(pinches.keys) where !ids.contains(id) { pinches.removeValue(forKey:id);armed.remove(id) }
        for hand in hands {
            var state=pinches[hand.identity] ?? PinchState()
            let previous=state.value
            let down=state.update(ratio:Double(hand.pinchRatio),time:time)
            pinches[hand.identity]=state
            if down==false { armed.insert(hand.identity) }
            if owner==hand.identity {
                lastSeen=time
                if down==true { append(stabilized((hand.index+hand.thumb)/2,frame:frame,start:false)) } else { finish() }
            } else if owner==nil,down==true,previous==false,armed.contains(hand.identity) {
                armed.remove(hand.identity);begin(hand,time:time,frame:frame)
            }
        }
    }
}
