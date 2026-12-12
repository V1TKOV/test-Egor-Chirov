import UIKit
import ARKit
import SceneKit
import simd

final class CarGame {
    private let scene:SCNScene
    private let room:RoomCollisionWorld
    private var chassis:SCNNode?
    private var vehicle:SCNPhysicsVehicle?
    private var lastInput:TimeInterval=0
    private var controls=DriveInputState()
    private var course: SCNNode?
    private var homeTransform = matrix_identity_float4x4
    private var lastTick: TimeInterval?
    private var smoothSteering: Double = 0
    private var appliedThrottle: Double = 0
    private var appliedSteering: Double = 0
    private var stalledFor: TimeInterval = 0
    private(set) var virtualCourse = false
    private(set) var status = "Осмотри пол или стол для старта"
    var speed: Double { abs(Double(vehicle?.speedInKilometersPerHour ?? 0)) / 3.6 }
    var position: SIMD3<Float>? { chassis?.presentation.simdWorldPosition }
    init(scene:SCNScene,room:RoomCollisionWorld) { self.scene=scene;self.room=room }
    @discardableResult func spawn(headPose:simd_float4x4?,allowVirtualCourse:Bool=false)->Bool {
        guard let pose=headPose else { return false }
        let camera=SIMD3<Float>(pose.columns.3.x,pose.columns.3.y,pose.columns.3.z)
        var forward = -SIMD3<Float>(pose.columns.2.x,0,pose.columns.2.z)
        guard simd_length(forward)>0.1 else { return false };forward=simd_normalize(forward)
        let target=camera+forward*0.85
        let detected = room.surfaceBelow(target)
        guard detected != nil || allowVirtualCourse else { status = "Осмотри пол или стол для старта"; return false }
        guard let node = CarModel.make() else { status = "Не удалось загрузить модель машины"; return false }
        let ground = detected ?? SIMD3<Float>(target.x, camera.y - 0.65, target.z)
        remove()
        virtualCourse = detected == nil
        if virtualCourse { makeCourse(center: ground) }
        let box=SCNBox(width:0.15,height:0.065,length:0.29,chamferRadius:0.015)
        node.simdPosition=ground+SIMD3<Float>(0,0.10,0)
        // Vehicle local +Z faces away from the viewer.
        node.eulerAngles.y=atan2(forward.x,forward.z)
        let body=SCNPhysicsBody(type:.dynamic,shape:SCNPhysicsShape(geometry:box,options:nil))
        body.mass=0.65;body.friction=0.65;body.restitution=0.05;body.damping=0.12;body.angularDamping=0.5
        body.centerOfMassOffset=SCNVector3(0,-0.018,0);body.categoryBitMask=8;body.collisionBitMask=2|1|16
        body.continuousCollisionDetectionThreshold = 0.025
        node.physicsBody=body
        var wheels:[SCNPhysicsVehicleWheel]=[]
        for name in ["wheel-front-left", "wheel-front-right", "wheel-back-left", "wheel-back-right"] {
            guard let holder = node.childNode(withName: name, recursively: false) else { remove(); return false }
            let wheel=SCNPhysicsVehicleWheel(node:holder)
            wheel.connectionPosition=SCNVector3(holder.position.x,holder.position.y + 0.012,holder.position.z)
            wheel.steeringAxis=SCNVector3(0,-1,0);wheel.axle=SCNVector3(-1,0,0)
            wheel.radius=0.3 * 0.32 / 2.55;wheel.suspensionRestLength=0.012;wheel.maximumSuspensionTravel=2
            // At 32 cm scale the 12 mm suspension needs a stiffer spring to keep
            // the chassis off the floor under its 0.65 kg mass.
            wheel.suspensionStiffness=400;wheel.suspensionCompression=8;wheel.suspensionDamping=8
            wheel.maximumSuspensionForce=100;wheel.frictionSlip=2
            wheels.append(wheel)
        }
        scene.rootNode.addChildNode(node)
        let vehicle=SCNPhysicsVehicle(chassisBody:body,wheels:wheels)
        scene.physicsWorld.addBehavior(vehicle);self.vehicle=vehicle;chassis=node
        homeTransform = node.simdTransform
        status = virtualCourse ? "Виртуальная площадка · 2.4 × 2.4 м" : "Езда по найденной поверхности"
        return true
    }
    func input(_ value:DriveInputState,time:TimeInterval) { controls=value;lastInput=time }
    func setVisible(_ visible:Bool) { chassis?.isHidden = !visible }
    func stop() { controls=DriveInputState();lastInput=0;appliedThrottle=0;appliedSteering=0;stalledFor=0 }
    func recall() {
        guard let chassis else { return }
        stop(); chassis.physicsBody?.clearAllForces()
        chassis.physicsBody?.velocity = SCNVector3Zero; chassis.physicsBody?.angularVelocity = SCNVector4(0,0,0,0)
        chassis.simdTransform = homeTransform; chassis.physicsBody?.resetTransform()
        smoothSteering = 0; lastTick = nil;stalledFor=0
    }
    func pause() {
        chassis?.physicsBody?.clearAllForces()
        chassis?.physicsBody?.velocity = SCNVector3Zero; chassis?.physicsBody?.angularVelocity = SCNVector4(0,0,0,0)
    }
    func tick(time:TimeInterval) {
        guard let vehicle else { return }
        let ready=controls.ready && time-lastInput<0.35
        let throttle=ready ? controls.throttle : 0
        let steering=ready ? controls.steering : 0
        let dt = min(0.05, max(0, time - (lastTick ?? time))); lastTick = time
        smoothSteering += (steering - smoothSteering) * min(1, dt * 9)
        let speed=Double(vehicle.speedInKilometersPerHour)/3.6
        let motor=DriveMotorControl.response(command:throttle,speed:speed,ready:ready)
        let supported = true // Vehicle wheel contacts are handled by SceneKit internally.
        let requestedThrottle = ready && supported ? motor.engine : 0
        let requestedBrake = !ready || !supported ? 0 : motor.brake
        let blend = min(1, dt * 8)
        appliedThrottle += (requestedThrottle - appliedThrottle) * blend
        appliedSteering += (steering - appliedSteering) * min(1, dt * 12)
        let brake = !ready || !supported ? 0 : (abs(throttle) < 0.001 ? 1.2 : requestedBrake)
        if !ready || !supported { stalledFor = 0 }
        else if abs(requestedThrottle) > 0.12 && abs(speed) < 0.025 { stalledFor += Double(dt) }
        else { stalledFor = 0 }
        if stalledFor > 0.7 {
            let forward = chassis?.presentation.simdWorldTransform.columns.2
            if let forward, abs(appliedThrottle) > 0.3 {
                let direction: Float = appliedThrottle > 0 ? -1 : 1
                chassis?.physicsBody?.applyForce(SCNVector3(forward.x * direction * 0.8, 0, forward.z * direction * 0.8), asImpulse: false)
            }
            stalledFor = 0.35
        }
        for i in 0..<4 {
            vehicle.applyBrakingForce(CGFloat(brake),forWheelAt:i)
            vehicle.applyEngineForce(i>=2 ? CGFloat(appliedThrottle) : 0,forWheelAt:i)
            vehicle.setSteeringAngle(i<2 ? CGFloat(appliedSteering)*0.42 : 0,forWheelAt:i)
        }
        if abs(throttle) < 0.001, abs(speed) < 0.035, let body = chassis?.physicsBody {
            body.velocity = SCNVector3Zero; body.angularVelocity = SCNVector4(0,0,0,0)
        }
        if let position = chassis?.presentation.simdWorldPosition,
           position.y < homeTransform.columns.3.y - 1.5 || simd_distance(position, SIMD3<Float>(homeTransform.columns.3.x,homeTransform.columns.3.y,homeTransform.columns.3.z)) > 6 {
            recall()
        }
    }
    func remove() {
        if let vehicle { scene.physicsWorld.removeBehavior(vehicle) }
        vehicle=nil;chassis?.removeFromParentNode();chassis=nil;course?.removeFromParentNode();course=nil
        smoothSteering=0;lastTick=nil;stop()
    }
    private func makeCourse(center: SIMD3<Float>) {
        let root = SCNNode(); root.simdPosition = center
        let slab = SCNBox(width: 2.4, height: 0.025, length: 2.4, chamferRadius: 0.01)
        let material = SCNMaterial(); material.lightingModel = .constant; material.diffuse.contents = UIColor(white: 0.14, alpha: 1)
        slab.materials = [material]
        let floor = SCNNode(geometry: slab); floor.position.y = -0.0125
        floor.physicsBody = SCNPhysicsBody(type: .static, shape: SCNPhysicsShape(geometry: slab, options: nil))
        floor.physicsBody?.categoryBitMask = 16; floor.physicsBody?.collisionBitMask = 1|8; floor.physicsBody?.friction = 0.9
        root.addChildNode(floor)
        for index in 0..<4 {
            let wall = SCNBox(width: 2.4, height: 0.06, length: 0.025, chamferRadius: 0.006)
            let paint = SCNMaterial(); paint.lightingModel = .constant; paint.diffuse.contents = UIColor.systemYellow
            wall.materials = [paint]
            let edge = SCNNode(geometry: wall)
            edge.position = index < 2 ? SCNVector3(0,0.03,index == 0 ? -1.19 : 1.19) : SCNVector3(index == 2 ? -1.19 : 1.19,0.03,0)
            if index >= 2 { edge.eulerAngles.y = .pi / 2 }
            edge.physicsBody = SCNPhysicsBody(type: .static, shape: SCNPhysicsShape(geometry: wall, options: nil))
            edge.physicsBody?.categoryBitMask = 16; edge.physicsBody?.collisionBitMask = 1|8
            root.addChildNode(edge)
        }
        scene.rootNode.addChildNode(root); course = root
    }
}
