import UIKit
import ARKit
import SceneKit
import simd

// Main-queue game state with automatically reconstructed room colliders.
final class CubeGame {
    private let scene: SCNScene
    let room: RoomCollisionWorld
    private var cube: SCNNode?
    private struct StoredObject {
        let node:SCNNode
        let kind:Kind
        let edge:Float
        let floor:Float
        let contact:TimeInterval
    }
    private var objects:[ObjectIdentifier:StoredObject]=[:]
    private var restoredContacts:[ObjectIdentifier:TimeInterval]=[:]
    var objectCount:Int { objects.count }
    var gravityEnabled=false {
        didSet {
            saveActive()
            for object in objects.values where object.node.physicsBody?.type == .dynamic {
                object.node.physicsBody?.isAffectedByGravity=gravityEnabled
            }
        }
    }
    private var lastStretchPhysics:TimeInterval=0
    private var stretchDistance:Float?
    private var stretchScale:Float=1
    private var stretchOffset=SIMD3<Float>.zero
    private func saveActive() {
        guard let cube else { return }
        objects[ObjectIdentifier(cube)]=StoredObject(node:cube,kind:objectKind,edge:cubeEdge,floor:spawnHeight,contact:contactUntil)
    }
    private func activate(_ object:StoredObject) {
        cube=object.node;objectKind=object.kind;cubeEdge=object.edge
        spawnHeight=object.floor;contactUntil=object.contact
    }
    func hasObject(near points:[SIMD3<Float>])->Bool {
        saveActive()
        return objects.values.contains { object in
            let radius=object.edge*object.node.simdScale.x*0.7+0.08
            return points.contains{simd_distance($0,object.node.presentation.simdWorldPosition)<radius}
        }
    }
    // Offset to the closest point of the solid in object coordinates.
    private static func surfaceOffset(_ p:SIMD3<Float>,kind:Kind,edge:Float)->SIMD3<Float> {
        func ball(_ center:SIMD3<Float>,_ radius:Float)->SIMD3<Float> {
            let delta=center-p, length=simd_length(delta)
            return length>radius ? delta*(1-radius/length) : .zero
        }
        let half=edge/2
        switch kind {
        case .sphere: return ball(.zero,half)
        case .cube:
            return simd_clamp(p,SIMD3<Float>(repeating:-half),SIMD3<Float>(repeating:half))-p
        case .ring:
            let r=hypot(p.x,p.z)
            let axis=r>0 ? SIMD3<Float>(p.x/r,0,p.z/r) : SIMD3<Float>(1,0,0)
            return ball(axis*0.055,0.009)
        case .dumbbell:
            let k:Float=0.009/max(0.009,hypot(p.x,p.z))
            var best=SIMD3<Float>(p.x*k,min(0.055,max(-0.055,p.y)),p.z*k)-p
            for y:Float in [-0.045,0.045] {
                let d=ball(SIMD3<Float>(0,y,0),0.027)
                if simd_length_squared(d)<simd_length_squared(best) { best=d }
            }
            return best
        case .star:
            let q=SIMD2<Float>(p.x,p.y)
            var inside=false, best=SIMD2<Float>(repeating:10)
            var a=SIMD2<Float>(0,-0.07)
            for i in 1...10 {
                let angle=Float(i)*Float.pi/5-Float.pi/2
                let b=SIMD2<Float>(cos(angle),sin(angle))*(i%2==0 ? 0.07 : 0.032)
                let v=b-a
                let t=min(1,max(0,simd_dot(q-a,v)/simd_length_squared(v)))
                let d=a+v*t-q
                if simd_length_squared(d)<simd_length_squared(best) { best=d }
                if (a.y>q.y) != (b.y>q.y), q.x<a.x+(q.y-a.y)*v.x/v.y { inside.toggle() }
                a=b
            }
            if inside { best = .zero }
            return SIMD3<Float>(best.x,best.y,min(0.024,max(0,p.z))-p.z)
        }
    }
    private func gap(_ item:StoredObject,_ point:SIMD3<Float>)->Float {
        let p=simd_inverse(item.node.presentation.simdWorldTransform)*SIMD4<Float>(point,1)
        let offset=Self.surfaceOffset(SIMD3<Float>(p.x,p.y,p.z),kind:item.kind,edge:item.edge)
        return simd_length(offset)*item.node.simdScale.x
    }
    func selectNearest(to points:[SIMD3<Float>]) {
        guard !holding,!previewing,!points.isEmpty else { return }
        saveActive()
        var best=Float.greatestFiniteMagnitude
        for item in objects.values {
            for point in points {
                let distance=gap(item,point)
                if distance<best { best=distance;activate(item) }
            }
        }
    }
    func canStretch(at point:SIMD3<Float>)->Bool {
        guard holding,let cube else { return false }
        let p=simd_inverse(cube.simdWorldTransform)*SIMD4<Float>(point,1)
        let offset=Self.surfaceOffset(SIMD3<Float>(p.x,p.y,p.z),kind:objectKind,edge:cubeEdge)
        return simd_length(offset)*cube.simdScale.x<0.022
    }
    func beginStretch(a:SIMD3<Float>,b:SIMD3<Float>)->Bool {
        guard holding,let cube,canStretch(at:b),simd_distance(a,b)>0.045 else { return false }
        stretchDistance=simd_distance(a,b);stretchScale=cube.simdScale.x
        stretchOffset=cube.simdWorldPosition-(a+b)/2;return true
    }
    func stretch(a:SIMD3<Float>,b:SIMD3<Float>,time:TimeInterval) {
        guard holding,let cube,let initial=stretchDistance else { return }
        let target=BimanualScale.value(initialScale:stretchScale,initialDistance:initial,distance:simd_distance(a,b),edge:cubeEdge)
        let smoothed=cube.simdScale.x*0.55+target*0.45
        cube.simdScale=SIMD3<Float>(repeating:smoothed)
        cube.simdWorldPosition=(a+b)/2+stretchOffset*(smoothed/stretchScale)
        if time-lastStretchPhysics>0.12,let geometry=cube.geometry {
            lastStretchPhysics=time
            let body=dynamicBody(geometry);body.type = .kinematic;body.isAffectedByGravity=false
            cube.physicsBody=body
        }
        estimator.reset();estimator.add(position:cube.simdWorldPosition,time:time)
    }
    func endStretch(point:SIMD3<Float>) {
        guard stretchDistance != nil,let cube else { return }
        stretchDistance=nil;holdOffset=cube.simdWorldPosition-point
        bindGrip(cube,point:point,orientation:nil,time:CACurrentMediaTime())
        if let geometry=cube.geometry {
            let body=dynamicBody(geometry);body.type = .kinematic;body.isAffectedByGravity=false;cube.physicsBody=body
        }
        estimator.reset();saveActive()
    }
    private var spawnHeight: Float = 0
    enum Kind: Equatable { case cube,sphere,star,dumbbell,ring }
    private var objectKind:Kind = .cube
    private var cubeEdge: Float = 0.1
    private var previewing = false
    private(set) var holding = false
    private var holdDistance: Float = 1
    private var holdOffset = SIMD3<Float>(repeating:0)
    private var estimator = ThrowEstimator()
    private var contactUntil:TimeInterval=0
    func updateHandContact(time:TimeInterval) {
        saveActive()
        for (id,object) in objects where time>object.contact && restoredContacts[id] != object.contact {
            object.node.physicsBody?.friction=object.kind == .sphere ? 0.55 : 0.75
            restoredContacts[id]=object.contact
        }
        if restoredContacts.count>objects.count+16 { restoredContacts=restoredContacts.filter{objects[$0.key] != nil} }
    }
    private(set) var status = "Осмотри пол и мебель • комната сканируется автоматически"
    var onChange: (() -> Void)?
    init(scene:SCNScene) {
        self.scene=scene;room=RoomCollisionWorld(scene:scene)
        let ambient=SCNNode();ambient.light=SCNLight();ambient.light?.type = .ambient;ambient.light?.intensity=350
        let key=SCNNode();key.light=SCNLight();key.light?.type = .directional;key.light?.intensity=700
        key.eulerAngles=SCNVector3(-0.8,-0.5,0)
        scene.rootNode.addChildNode(ambient);scene.rootNode.addChildNode(key)
        scene.physicsWorld.gravity=SCNVector3(0,-9.81,0)
        scene.physicsWorld.timeStep=1.0/120.0
    }
    @discardableResult func spawn(headPose: simd_float4x4? = nil,kind:Kind = .cube,lateralOffset:Float=0) -> Bool {
        guard let headPose else { status="Дождись восстановления AR-трекинга";onChange?();return false }
        let camera=SIMD3<Float>(headPose.columns.3.x,headPose.columns.3.y,headPose.columns.3.z)
        var forward = -SIMD3<Float>(headPose.columns.2.x,0,headPose.columns.2.z)
        guard simd_length(forward)>0.1 else { status="Посмотри немного вперёд";onChange?();return false }
        forward=simd_normalize(forward)
        let right=SIMD3<Float>(headPose.columns.0.x,headPose.columns.0.y,headPose.columns.0.z)
        let candidate=camera+forward*0.75+right*lateralOffset-SIMD3<Float>(0,0.15,0)
        let spawnPosition=candidate
        addObject(kind:kind,position:spawnPosition,orientation:simd_quatf(headPose),floor:room.surfaceBelow(candidate)?.y ?? candidate.y)
        return true
    }
    func addObject(kind:Kind,position:SIMD3<Float>,orientation:simd_quatf,floor:Float) {
        drop(throwing:false,time:CACurrentMediaTime());saveActive()
        spawnHeight=floor;contactUntil=0
        cubeEdge=0.1;previewing=false;objectKind=kind
        let node=makeObject(kind)
        node.name="GameCube";node.simdPosition=position;node.simdOrientation=orientation
        if kind == .ring { node.simdOrientation=node.simdOrientation*simd_quatf(angle:.pi/2,axis:SIMD3<Float>(1,0,0)) }
        node.physicsBody=dynamicBody(node.geometry!)
        scene.rootNode.addChildNode(node);cube=node;saveActive()
        status="Предметов: \(objectCount) • невесомость: толкай, бери и бросай";onChange?()
    }
    func targetForDeletion(origin:SIMD3<Float>,direction:SIMD3<Float>)->(SIMD3<Float>,Float)? {
        guard !holding,!previewing else { return nil };saveActive()
        let end=origin+direction*20
        let hits=scene.physicsWorld.rayTestWithSegment(from:SCNVector3(origin.x,origin.y,origin.z),to:SCNVector3(end.x,end.y,end.z),options:[.collisionBitMask:1,.searchMode:SCNPhysicsWorld.TestSearchMode.closest])
        guard let hit=hits.first,let object=objects[ObjectIdentifier(hit.node)] else { return nil }
        activate(object)
        let p=hit.worldCoordinates,point=SIMD3<Float>(p.x,p.y,p.z)
        return (point,simd_distance(origin,point))
    }
    func removeSelected() {
        guard let node=cube else { return }
        holding=false;previewing=false;stretchDistance=nil;estimator.reset()
        objects.removeValue(forKey:ObjectIdentifier(node));node.removeFromParentNode();cube=nil
        status="Предметов: \(objectCount)";onChange?()
    }
    func clearObjects() {
        previewing=false;holding=false;estimator.reset();stretchDistance=nil
        objects.values.forEach{$0.node.removeFromParentNode()};objects.removeAll()
        cube?.removeFromParentNode();cube=nil
        status="Предметы удалены • скан комнаты сохранён";onChange?()
    }
    private func makeObject(_ kind:Kind)->SCNNode {
        func material(_ color:UIColor)->SCNMaterial {
            let m=SCNMaterial();m.lightingModel = .constant;m.diffuse.contents=color;return m
        }
        switch kind {
        case .sphere:
            let shape=SCNSphere(radius:0.05);shape.segmentCount=32
            let m=material(.systemOrange);m.diffuse.contents=sphereTexture();shape.materials=[m]
            return SCNNode(geometry:shape)
        case .star:
            cubeEdge=0.14
            let path=UIBezierPath()
            for i in 0..<10 {
                let angle=CGFloat(i)*CGFloat.pi/5-CGFloat.pi/2
                let radius:CGFloat=i%2==0 ? 0.07 : 0.032
                let point=CGPoint(x:cos(angle)*radius,y:sin(angle)*radius)
                if i==0 { path.move(to:point) } else { path.addLine(to:point) }
            }
            path.close()
            let shape=SCNShape(path:path,extrusionDepth:0.024);shape.chamferRadius=0.002
            shape.materials=[material(.systemYellow)];return SCNNode(geometry:shape)
        case .dumbbell:
            cubeEdge=0.14
            let bar=SCNCylinder(radius:0.009,height:0.11);bar.radialSegmentCount=20;bar.materials=[material(.systemCyan)]
            let node=SCNNode(geometry:bar)
            for sign:Float in [-1,1] {
                let end=SCNSphere(radius:0.027);end.segmentCount=20;end.materials=[material(.systemPurple)]
                let ball=SCNNode(geometry:end);ball.position=SCNVector3(0,sign*0.045,0);node.addChildNode(ball)
            }
            return node
        case .ring:
            cubeEdge=0.13
            let shape=SCNTorus(ringRadius:0.055,pipeRadius:0.009);shape.ringSegmentCount=32;shape.pipeSegmentCount=12
            shape.materials=[material(.systemPink)]
            return SCNNode(geometry:shape)
        case .cube:
            let box=SCNBox(width:0.1,height:0.1,length:0.1,chamferRadius:0.005)
            box.materials=cubeMaterials()
            return SCNNode(geometry:box)
        }
    }
    private func cubeMaterials()->[SCNMaterial] {
        let colors:[UIColor]=[.systemTeal,.systemBlue,.systemOrange,.systemPurple,.systemCyan,.systemIndigo]
        return colors.enumerated().map { index,color in
            let m=SCNMaterial();m.lightingModel = .lambert
            m.diffuse.contents=UIGraphicsImageRenderer(size:CGSize(width:256,height:256)).image { context in
                color.setFill();context.fill(CGRect(x:0,y:0,width:256,height:256))
                UIColor.white.withAlphaComponent(0.18).setStroke()
                let border=UIBezierPath(roundedRect:CGRect(x:12,y:12,width:232,height:232),cornerRadius:16);border.lineWidth=5;border.stroke()
                let style=NSMutableParagraphStyle();style.alignment = .center
                ("\(index+1)" as NSString).draw(in:CGRect(x:0,y:65,width:256,height:140),withAttributes:[.font:UIFont.systemFont(ofSize:100,weight:.bold),.foregroundColor:UIColor.white.withAlphaComponent(0.85),.paragraphStyle:style])
            }
            return m
        }
    }
    private func sphereTexture()->UIImage {
        UIGraphicsImageRenderer(size:CGSize(width:512,height:256)).image { context in
            UIColor.systemOrange.setFill();context.fill(CGRect(x:0,y:0,width:512,height:256))
            UIColor.systemIndigo.setFill()
            for x in stride(from:0,to:512,by:64) { context.fill(CGRect(x:CGFloat(x),y:0,width:12,height:256)) }
            UIColor.white.setFill();context.fill(CGRect(x:0,y:122,width:512,height:12))
        }
    }
    private func dynamicBody(_ geometry:SCNGeometry)->SCNPhysicsBody {
        let scale=cube?.geometry === geometry ? (cube?.simdScale.x ?? 1) : 1
        let scaled=GamePhysicsShape.make(kind:objectKind,geometry:geometry,scale:scale)
        let body=SCNPhysicsBody(type:.dynamic,shape:scaled)
        body.isAffectedByGravity=gravityEnabled
        let size=cubeEdge*scale
        let volume=size*size*size*(objectKind == .sphere ? Float.pi/6 : 1)
        body.mass=CGFloat(max(0.03,min(2,150*volume)))
        body.friction=objectKind == .sphere ? 0.55 : 0.75
        body.rollingFriction=objectKind == .sphere ? 0.008 : 0.15
        body.restitution=0.25;body.damping=0.35
        body.angularDamping=0.4
        body.continuousCollisionDetectionThreshold=CGFloat(cubeEdge*0.2)
        body.categoryBitMask=1;body.collisionBitMask=1|2|8
        return body
    }
    func handObjectState()->(center:SIMD3<Float>,bottom:Float,radius:Float,height:Float)? {
        guard let cube,!previewing else { return nil }
        let node=cube.presentation
        let bounds=cube.boundingBox
        var minimum=SIMD3<Float>(repeating:Float.greatestFiniteMagnitude)
        var maximum=SIMD3<Float>(repeating:-Float.greatestFiniteMagnitude)
        for x in [bounds.min.x,bounds.max.x] { for y in [bounds.min.y,bounds.max.y] { for z in [bounds.min.z,bounds.max.z] {
            let p=node.simdWorldTransform*SIMD4<Float>(x,y,z,1)
            minimum=simd_min(minimum,SIMD3<Float>(p.x,p.y,p.z));maximum=simd_max(maximum,SIMD3<Float>(p.x,p.y,p.z))
        } } }
        return (node.simdWorldPosition,minimum.y,max(maximum.x-minimum.x,maximum.z-minimum.z)/2,node.simdWorldPosition.y-minimum.y)
    }
    // Apply only an upward, unilateral impulse. Horizontal velocity and spin
    // remain free and removing the hand immediately removes support.
    func supportFromBelow(palm:SIMD3<Float>,verticalSpeed:Float,dt:Float)->Bool {
        guard !holding,!previewing,let cube,let body=cube.physicsBody,body.type == .dynamic,
              let object=handObjectState(),palm.y<object.center.y,
              hypot(palm.x-object.center.x,palm.z-object.center.z)<min(0.055,0.018+object.radius*0.62),
              abs(verticalSpeed)<2.5 else { return false }
        let gap=object.bottom-palm.y
        guard gap >= -0.015,gap<=0.012,
              !room.isOccluded(origin:palm,target:object.center,tolerance:0.01) else { return false }
        let compensation:Float=gravityEnabled ? 9.81*min(dt,0.065) : 0
        let target=max(0,verticalSpeed-0.035)+compensation+min(0.18,max(0,-gap)*10)
        let delta=min(2.4,max(0,target-body.velocity.y))
        if delta>0 { body.applyForce(SCNVector3(0,delta*Float(body.mass),0),asImpulse:true) }
        return true
    }
    @discardableResult func softPush(from previous:SIMD3<Float>,point end:SIMD3<Float>,velocity:SIMD3<Float>,dt:Float,radius:Float=0.011)->Bool {
        guard let cube,!holding,!previewing,let body=cube.physicsBody,let object=handObjectState() else { return false }
        let path=end-previous, length=simd_length(path)
        let center=object.center
        let t=min(1,max(0,simd_dot(center-previous,path)/max(0.0000001,simd_length_squared(path))))
        let scale=cube.simdScale.x
        guard simd_distance(previous+path*t,center)<=cubeEdge*scale+radius else { return false }
        let inverse=simd_inverse(cube.presentation.simdWorldTransform)
        // Advance by the measured clearance. Stop at entry even if the finger
        // crosses the whole object between two Vision frames.
        var travel:Float=0
        var point=previous
        var inward=SIMD3<Float>.zero
        for _ in 0..<32 {
            let p=inverse*SIMD4<Float>(point,1)
            let offset=Self.surfaceOffset(SIMD3<Float>(p.x,p.y,p.z),kind:objectKind,edge:cubeEdge)
            let clearance=simd_length(offset)*scale-radius
            if clearance<=0.0005 {
                inward=cube.presentation.simdWorldOrientation.act(offset)
                if simd_length(inward)<0.0001 { inward=center-point }
                break
            }
            travel+=clearance
            guard travel<=length,length>0 else { return false }
            point=previous+path*(travel/length)
        }
        let speed=simd_length(velocity)
        guard !room.isOccluded(origin:point,target:center,tolerance:0.01) else { return false }
        guard simd_length(inward)>0.0001 else { return false }
        let normal=simd_normalize(inward)
        let current=SIMD3<Float>(body.velocity.x,body.velocity.y,body.velocity.z)
        if speed<=0.04 {
            let dv=Float(HandContactMath.stopDelta(objectNormalSpeed:Double(simd_dot(current,normal)),dt:Double(dt)))
            let impulse=normal*dv*Float(body.mass)
            body.applyForce(SCNVector3(impulse.x,impulse.y,impulse.z),asImpulse:true)
            return true
        }
        let normalSpeed=simd_dot(velocity,normal)
        let dv=Float(HandContactMath.pushDelta(handSpeed:Double(normalSpeed),objectSpeed:Double(simd_dot(current,normal)),dt:Double(dt),objectMass:Double(body.mass)))
        guard dv>0 else { return false }
        body.friction=0.03;contactUntil=CACurrentMediaTime()+0.20
        // Most impulse translates the centre of mass. A smaller share adds spin.
        let impulse=normal*dv*Float(body.mass)
        let contact=cube.presentation.convertPosition(SCNVector3(point.x,point.y,point.z),from:nil)
        let translation=impulse*0.9,rotation=impulse*0.1
        body.applyForce(SCNVector3(translation.x,translation.y,translation.z),asImpulse:true)
        body.applyForce(SCNVector3(rotation.x,rotation.y,rotation.z),at:contact,asImpulse:true)
        return true
    }
    private var gripBasis:simd_quatf?
    private var gripRotation=simd_quatf(angle:0,axis:SIMD3<Float>(0,1,0))
    private var localGrip=SIMD3<Float>.zero
    private var gripTime:TimeInterval=0
    private func bindGrip(_ node:SCNNode,point:SIMD3<Float>,orientation:simd_quatf?,time:TimeInterval) {
        gripBasis=orientation
        gripRotation=node.simdWorldOrientation
        localGrip=gripRotation.inverse.act(point-node.simdWorldPosition)
        gripTime=time
    }
    func grabDirect(point:SIMD3<Float>,time:TimeInterval,orientation:simd_quatf?=nil)->Bool {
        guard !previewing,!holding else { return false }
        saveActive()
        var best:Float=0.018
        var target:StoredObject?
        for item in objects.values {
            let distance=gap(item,point)
            guard distance<best,!room.isOccluded(origin:point,target:item.node.presentation.simdWorldPosition,tolerance:0.01) else { continue }
            best=distance;target=item
        }
        guard let target else { return false }
        activate(target)
        grab(origin:point,point:point,time:time)
        bindGrip(target.node,point:point,orientation:orientation,time:time)
        return true
    }
    func moveDirect(point:SIMD3<Float>,time:TimeInterval,orientation:simd_quatf?=nil) {
        guard holding,let cube else { return }
        if let orientation {
            if let basis=gripBasis {
                let desired=orientation*basis.inverse*gripRotation
                let dt=Float(min(0.1,max(0.001,time-gripTime)))
                let current=cube.simdWorldOrientation
                let angle=2*acos(min(Float(1),abs(simd_dot(current.vector,desired.vector))))
                let amount=min(1-exp(-dt/0.045),dt*9/max(angle,0.001))
                cube.simdWorldOrientation=simd_slerp(current,desired,amount)
            } else {
                gripBasis=orientation;gripRotation=cube.simdWorldOrientation
            }
        }
        gripTime=time
        cube.simdWorldPosition=point-cube.simdWorldOrientation.act(localGrip)
        cube.physicsBody?.resetTransform()
        estimator.add(position:cube.simdWorldPosition,time:time)
    }
    func beginCreation(center:SIMD3<Float>,edge:Float)->Bool {
        drop(throwing:false,time:CACurrentMediaTime());saveActive();contactUntil=0
        objectKind = .cube
        let geometry=SCNBox(width:0.1,height:0.1,length:0.1,chamferRadius:0.004)
        geometry.materials=cubeMaterials()
        geometry.materials.forEach{$0.transparency=0.55}
        let node=SCNNode(geometry:geometry);scene.rootNode.addChildNode(node);cube=node
        previewing=true;updateCreation(center:center,edge:edge)
        status="Разводи руки • отпусти щипок, чтобы создать куб";onChange?()
        return true
    }
    func updateCreation(center:SIMD3<Float>,edge:Float) {
        guard previewing,let cube,let box=cube.geometry as? SCNBox else { return }
        cubeEdge=max(0.05,min(1.2,edge))
        box.width=CGFloat(cubeEdge);box.height=CGFloat(cubeEdge);box.length=CGFloat(cubeEdge)
        cube.simdPosition=center
        spawnHeight=room.surfaceBelow(center)?.y ?? center.y
    }
    func finishCreation() {
        guard previewing,let cube,let geometry=cube.geometry else { return }
        previewing=false;geometry.materials.forEach{$0.transparency=1}
        cube.physicsBody=dynamicBody(geometry);saveActive()
        status="Куб создан • толкай, бери щипком или бросай";onChange?()
    }
    func cancelCreation() {
        guard previewing else { return }
        previewing=false
        if let cube { objects.removeValue(forKey:ObjectIdentifier(cube));cube.removeFromParentNode() };cube=nil
        status="Создание отменено: потеряна одна из рук";onChange?()
    }
    func hit(origin: SIMD3<Float>, direction: SIMD3<Float>) -> (SIMD3<Float>, Float)? {
        if !holding && !previewing {
            saveActive()
            let hits=scene.physicsWorld.rayTestWithSegment(from:SCNVector3(origin.x,origin.y,origin.z),to:SCNVector3(origin.x+direction.x*20,origin.y+direction.y*20,origin.z+direction.z*20),options:[.collisionBitMask:1,.searchMode:SCNPhysicsWorld.TestSearchMode.closest])
            if let node=hits.first?.node,let object=objects[ObjectIdentifier(node)] { activate(object) }
        }
        guard let cube else { return nil }
        let inverse = simd_inverse(cube.presentation.simdWorldTransform)
        let o = inverse * SIMD4<Float>(origin, 1)
        let v = inverse * SIMD4<Float>(direction, 0)
        var near: Float = 0
        var far: Float = 20
        let half=cubeEdge/2+0.008
        for i in 0..<3 {
            if abs(v[i]) < 0.00001 {
                if abs(o[i]) > half { return nil }
            } else {
                let a = (-half - o[i]) / v[i], b = (half - o[i]) / v[i]
                near = max(near, min(a,b)); far = min(far, max(a,b))
                if far < near { return nil }
            }
        }
        guard near > 0.02 else { return nil }
        return (origin + direction * near, near)
    }
    func grab(origin: SIMD3<Float>, point: SIMD3<Float>, time: TimeInterval) {
        guard let cube, !holding else { return }
        let transform = cube.presentation.simdWorldTransform
        cube.physicsBody?.type = .kinematic
        cube.simdWorldTransform = transform
        cube.physicsBody?.isAffectedByGravity = false
        cube.physicsBody?.velocity = SCNVector3Zero
        cube.physicsBody?.angularVelocity = SCNVector4(0,1,0,0)
        cube.physicsBody?.resetTransform()
        holding = true
        holdDistance = simd_distance(origin, point)
        holdOffset = cube.simdWorldPosition - point
        estimator.reset()
        estimator.add(position: cube.simdWorldPosition, time: time)
        status = "Объект в захвате • двигай руку и разожми пальцы для броска"
        onChange?()
    }
    func heldPoint(origin: SIMD3<Float>, direction: SIMD3<Float>) -> SIMD3<Float> { origin + direction * holdDistance }
    func move(origin: SIMD3<Float>, direction: SIMD3<Float>, time: TimeInterval) {
        guard holding, let cube else { return }
        let target = origin + direction * holdDistance + holdOffset
        cube.simdWorldPosition = cube.simdWorldPosition * 0.30 + target * 0.70
        cube.physicsBody?.resetTransform()
        estimator.add(position: cube.simdWorldPosition, time: time)
    }
    func drop(throwing: Bool, time: TimeInterval,maxSpeed:Float=4) {
        guard holding, let cube else { return }
        stretchDistance=nil
        holding = false
        if let geometry=cube.geometry {
            cube.physicsBody=dynamicBody(geometry)
        }
        var velocity = throwing ? estimator.velocity(at: time) : .zero
        let speed=simd_length(velocity)
        if speed>maxSpeed { velocity *= maxSpeed/speed }
        cube.physicsBody?.type = .dynamic
        cube.physicsBody?.isAffectedByGravity = gravityEnabled
        cube.physicsBody?.resetTransform()
        cube.physicsBody?.velocity = SCNVector3(velocity.x, velocity.y, velocity.z)
        cube.physicsBody?.angularVelocity = SCNVector4(0,1,0,simd_length(velocity) * 1.2)
        estimator.reset()
        status = gravityEnabled ? "Предмет отпущен • гравитация включена" : (throwing ? "Объект отпущен • летит в невесомости" : "Захват прерван • предмет парит на месте")
        onChange?()
    }
    func setVisible(_ visible:Bool) {
        objects.values.filter{$0.node.isHidden == visible}.forEach{$0.node.isHidden = !visible};if cube?.isHidden == visible { cube?.isHidden = !visible }
    }
    func setTracking(_ tracking: Bool) {
        if !tracking { drop(throwing: false, time: CACurrentMediaTime()) }
        scene.physicsWorld.speed = tracking ? 1 : 0
        saveActive()
        if tracking {
            let fallen=objects.values.filter { !($0.node === cube && (holding || previewing)) && $0.node.presentation.simdWorldPosition.y < $0.floor-4 }
            for object in fallen {
                object.node.removeFromParentNode();objects.removeValue(forKey:ObjectIdentifier(object.node))
                if object.node === cube { cube=nil }
            }
        }
    }

    func reset() {
        clearObjects();room.reset()
        status="Осмотри пол и мебель • комната сканируется автоматически";onChange?()
    }
}
