import UIKit
import SceneKit
import simd

final class HelicopterGame {
    private let scene: SCNScene
    private let room: RoomCollisionWorld
    private let root = SCNNode(), body = SCNNode(), rotor = SCNNode(), tailRotor = SCNNode(), pad = SCNNode()
    private(set) var motion = HelicopterMotion()
    private var lastTime: TimeInterval?
    private var rotorSpeed: Float = 0
    private var yaw: Float = 0
    private(set) var active = false
    private(set) var virtualPad = true
    private(set) var blocked = false
    init(scene: SCNScene, room: RoomCollisionWorld) {
        self.scene = scene; self.room = room
        func part(_ geometry: SCNGeometry, _ color: UIColor, _ position: SCNVector3, parent: SCNNode) -> SCNNode {
            let material = SCNMaterial(); material.lightingModel = .constant; material.diffuse.contents = color
            geometry.materials = [material]
            let node = SCNNode(geometry: geometry); node.position = position; parent.addChildNode(node); return node
        }
        root.addChildNode(body)
        let cabin = part(SCNSphere(radius: 0.075), .systemOrange, SCNVector3(0, 0.065, 0), parent: body)
        cabin.scale = SCNVector3(0.85, 0.8, 1.4)
        let glass = part(SCNSphere(radius: 0.055), .systemTeal, SCNVector3(0, 0.075, -0.055), parent: body)
        glass.scale = SCNVector3(0.9, 0.7, 1)
        _ = part(SCNBox(width: 0.018, height: 0.02, length: 0.23, chamferRadius: 0.005), .systemOrange, SCNVector3(0, 0.07, 0.16), parent: body)
        _ = part(SCNBox(width: 0.012, height: 0.08, length: 0.055, chamferRadius: 0.005), .systemYellow, SCNVector3(0, 0.095, 0.27), parent: body)
        _ = part(SCNCylinder(radius: 0.008, height: 0.07), .darkGray, SCNVector3(0, 0.13, 0), parent: body)
        rotor.position = SCNVector3(0, 0.17, 0); body.addChildNode(rotor)
        for angle: Float in [0, .pi / 2] {
            let blade = part(SCNBox(width: 0.38, height: 0.004, length: 0.018, chamferRadius: 0.002), .white, SCNVector3Zero, parent: rotor)
            blade.eulerAngles.y = angle
        }
        tailRotor.position = SCNVector3(0.018, 0.1, 0.27); body.addChildNode(tailRotor)
        for angle: Float in [0, .pi / 2] {
            let blade = part(SCNBox(width: 0.004, height: 0.09, length: 0.01, chamferRadius: 0.001), .white, SCNVector3Zero, parent: tailRotor)
            blade.eulerAngles.x = angle
        }
        for x: Float in [-0.055, 0.055] {
            _ = part(SCNBox(width: 0.012, height: 0.012, length: 0.19, chamferRadius: 0.005), .darkGray, SCNVector3(x, 0.006, 0), parent: body)
            _ = part(SCNCylinder(radius: 0.005, height: 0.05), .lightGray, SCNVector3(x, 0.03, 0), parent: body)
        }
        _ = part(SCNCylinder(radius: 0.24, height: 0.008), UIColor.systemBlue.withAlphaComponent(0.8), SCNVector3(0, -0.006, 0), parent: pad)
        for x: Float in [-0.055, 0.055] {
            _ = part(SCNBox(width: 0.018, height: 0.004, length: 0.14, chamferRadius: 0), .white, SCNVector3(x, 0.001, 0), parent: pad)
        }
        _ = part(SCNBox(width: 0.11, height: 0.004, length: 0.018, chamferRadius: 0), .white, SCNVector3(0, 0.001, 0), parent: pad)
    }
    @discardableResult func spawn(camera: simd_float4x4) -> Bool {
        let origin = SIMD3<Float>(camera.columns.3.x, camera.columns.3.y, camera.columns.3.z)
        var forward = -SIMD3<Float>(camera.columns.2.x, 0, camera.columns.2.z)
        guard simd_length(forward) > 0.1 else { return false }
        forward = simd_normalize(forward)
        var point = origin + forward * 0.9
        let ground = room.surfaceBelow(point)
        virtualPad = ground == nil
        point.y = ground.map { $0.y + 0.012 } ?? (origin.y - 0.45)
        guard !room.isOccluded(origin: origin, target: point + SIMD3<Float>(0, 0.15, 0)) else { return false }
        motion.reset(to: point); pad.simdPosition = point; root.simdPosition = point
        yaw = atan2(-forward.x, -forward.z); body.eulerAngles = SCNVector3(0, yaw, 0)
        scene.rootNode.addChildNode(pad); scene.rootNode.addChildNode(root)
        active = true; lastTime = nil; blocked = false; return true
    }
    func pause() { motion.pause(); lastTime = nil; rotorSpeed = 0 }
    func land() { guard active else { return }; motion.landing = true }
    func recall() {
        guard active else { return }
        motion.reset(to: motion.home); root.simdPosition = motion.position
        body.eulerAngles = SCNVector3(0, yaw, 0); lastTime = nil; blocked = false
    }
    func remove() { pause(); active = false; root.removeFromParentNode(); pad.removeFromParentNode() }
    func tick(time: TimeInterval, camera: simd_float4x4, input: HelicopterInput, ready: Bool) {
        guard active else { return }
        guard ready else { pause(); return }
        let dt = Float(min(0.05, max(0, time - (lastTime ?? time))))
        lastTime = time
        let old = motion.position
        let surface = room.surfaceBelow(old + SIMD3<Float>(0, 0.04, 0))
        let ground = max(motion.home.y, (surface?.y ?? motion.home.y) + (surface == nil ? 0 : 0.012))
        let forward = -SIMD3<Float>(camera.columns.2.x, camera.columns.2.y, camera.columns.2.z)
        motion.step(input: input, cameraForward: forward, ground: ground, dt: dt)
        let delta = motion.position - old
        blocked = false
        if simd_length(delta) > 0.0001 {
            // Conservative probes around the hull; protection depends on scanned room geometry.
            for offset in [SIMD3<Float>(0, 0.09, 0), SIMD3<Float>(0.11, 0.09, 0), SIMD3<Float>(-0.11, 0.09, 0), SIMD3<Float>(0, 0.09, 0.15), SIMD3<Float>(0, 0.18, 0)] {
                if room.isOccluded(origin: old + offset, target: motion.position + offset + simd_normalize(delta) * 0.08, tolerance: 0) {
                    motion.position = old; motion.velocity = .zero; blocked = true; break
                }
            }
        }
        root.simdPosition = motion.position
        let speed = simd_length(SIMD2<Float>(motion.velocity.x, motion.velocity.z))
        if speed > 0.04 {
            let desired = atan2(-motion.velocity.x, -motion.velocity.z)
            yaw += atan2(sin(desired - yaw), cos(desired - yaw)) * min(1, dt * 4)
        }
        body.eulerAngles = SCNVector3(-min(0.2, speed * 0.25), yaw, -input.right * 0.08)
        let flying = motion.position.y > ground + 0.015 || input.lift > 0
        rotorSpeed += ((flying ? Float(35) : 0) - rotorSpeed) * min(1, dt * 4)
        rotor.eulerAngles.y += rotorSpeed * dt; tailRotor.eulerAngles.x += rotorSpeed * dt * 1.5
    }
    var status: String {
        if blocked { return "Препятствие — измени направление" }
        if motion.landing { return "Посадка · движение стика отменяет" }
        return String(format: "Высота над стартом %.1f м · %@", max(0, motion.position.y - motion.home.y), virtualPad ? "виртуальная площадка" : "площадка на поверхности")
    }
}
