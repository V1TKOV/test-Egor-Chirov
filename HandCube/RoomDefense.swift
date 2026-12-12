import UIKit
import SceneKit
import simd

/// Bounded, kinematic enemies: no extra physics bodies or navigation workers.
final class RoomDefense {
    private struct Enemy { let node:SCNNode; var health:Int }
    private let root=SCNNode(),aim=SCNNode()
    private let room:RoomCollisionWorld
    private var enemies:[Enemy]=[],spawns:[SIMD3<Float>]=[]
    private var base=SIMD3<Float>.zero
    private var last:TimeInterval=0,lastInput:TimeInterval=0,shot:TimeInterval=0,clock:TimeInterval=0,nextSpawn:TimeInterval=0
    private var armed=false,spawned=0
    var enemyCount:Int { enemies.count }
    private(set) var active=false
    private(set) var score=0,wave=1,lives=3
    var onFinish:((String)->Void)?
    var hud:String { "Волна \(wave)/3   •   \(score) очков   •   База \(lives)/3" }
    init(scene:SCNScene,room:RoomCollisionWorld) {
        self.room=room;scene.rootNode.addChildNode(root)
        aim.geometry=SCNSphere(radius:0.008);aim.geometry?.firstMaterial?.lightingModel = .constant
        aim.geometry?.firstMaterial?.diffuse.contents=UIColor.systemCyan
        scene.rootNode.addChildNode(aim);aim.isHidden=true
    }
    @discardableResult func start(camera:simd_float4x4)->Bool {
        stop()
        let p=camera.columns.3,f=camera.columns.2
        guard let ground=room.surfaceBelow(SIMD3<Float>(p.x-f.x*0.8,p.y,p.z-f.z*0.8)) else { return false }
        base=ground+SIMD3<Float>(0,0.28,0)
        for i in 0..<16 {
            let angle=Float(i)*Float.pi/8
            let candidate=base+SIMD3<Float>(cos(angle)*1.1,0.2,sin(angle)*1.1)
            guard let floor=room.surfaceBelow(candidate),abs(floor.y-ground.y)<0.25 else { continue }
            let target=SIMD3<Float>(candidate.x,base.y,candidate.z)
            guard !room.isOccluded(origin:target,target:base) else { continue }
            spawns.append(target)
        }
        return begin(ground:ground,positions:spawns)
    }
    @discardableResult func begin(ground:SIMD3<Float>,positions:[SIMD3<Float>])->Bool {
        stop()
        guard positions.count>=3 else { return false }
        spawns=positions;base=ground+SIMD3<Float>(0,0.28,0)
        let beacon=SCNNode(geometry:SCNCylinder(radius:0.10,height:0.08))
        beacon.geometry?.firstMaterial?.diffuse.contents=UIColor.systemTeal
        beacon.simdPosition=ground+SIMD3<Float>(0,0.04,0);root.addChildNode(beacon)
        active=true;score=0;wave=1;lives=3;spawned=0;clock=0;nextSpawn=1;last=0;shot=0;lastInput=0
        return true
    }
    func stop() { active=false;root.childNodes.forEach{$0.removeFromParentNode()};enemies=[];spawns=[];aim.isHidden=true;armed=false }
    func input(origin:SIMD3<Float>,direction:SIMD3<Float>,pinched:Bool,time:TimeInterval) {
        guard active else { return };lastInput=time
        let d=simd_normalize(direction)
        var nearest:Float=4,hit:Int?
        for (i,e) in enemies.enumerated() {
            let offset=origin-e.node.simdPosition,b=simd_dot(offset,d),c=simd_dot(offset,offset)-0.10*0.10,disc=b*b-c
            guard disc>=0 else { continue };let t = -b-sqrt(disc)
            if t>0,t<nearest,!room.isOccluded(origin:origin,target:origin+d*t) { nearest=t;hit=i }
        }
        aim.simdPosition=origin+d*nearest;aim.isHidden=false
        if !pinched { armed=true;return }
        guard armed,time-shot>=0.23 else { return };shot=time
        aim.geometry?.firstMaterial?.diffuse.contents=hit == nil ? UIColor.systemOrange : UIColor.systemGreen
        if let i=hit {
            enemies[i].health-=1
            if enemies[i].health<=0 { enemies[i].node.removeFromParentNode();enemies.remove(at:i);score+=100 }
        }
    }
    func update(time:TimeInterval,paused:Bool) {
        let dt=last==0 ? 0 : min(0.06,max(0,time-last));last=time
        guard active else { return }
        guard !paused,time-lastInput<0.35 else { aim.isHidden=true;armed=false;return }
        clock+=dt
        let quota=3+wave*2
        if spawned<quota,enemies.count<5,clock>=nextSpawn,let position=spawns.randomElement() {
            let node=SCNNode(geometry:SCNSphere(radius:0.075));(node.geometry as? SCNSphere)?.segmentCount=12
            node.geometry?.firstMaterial?.diffuse.contents=UIColor.systemOrange
            let wing=SCNNode(geometry:SCNBox(width:0.24,height:0.025,length:0.045,chamferRadius:0.01))
            wing.geometry?.firstMaterial?.diffuse.contents=UIColor.darkGray;node.addChildNode(wing)
            node.name="DefenseDrone";node.simdPosition=position;root.addChildNode(node);enemies.append(Enemy(node:node,health:wave==3 ? 2 : 1))
            spawned+=1;nextSpawn=clock+1.4
        }
        for i in enemies.indices.reversed() {
            let delta=base-enemies[i].node.simdPosition,distance=simd_length(delta)
            if distance<0.14 { enemies[i].node.removeFromParentNode();enemies.remove(at:i);lives-=1 }
            else { enemies[i].node.simdPosition+=delta/distance*Float(dt)*Float(0.10+Double(wave)*0.025) }
        }
        if lives<=0 { finish("База потеряна");return }
        if spawned==quota,enemies.isEmpty {
            if wave==3 { finish("Победа!") }
            else { wave+=1;spawned=0;nextSpawn=clock+2 }
        }
    }
    private func finish(_ title:String) {
        let best=max(score,UserDefaults.standard.integer(forKey:"defenseBest36"));UserDefaults.standard.set(best,forKey:"defenseBest36")
        let result="\(title) • \(score) очков. Рекорд: \(best).";stop();onFinish?(result)
    }
}
