import SceneKit
import UIKit
import simd

final class FootInteraction {
    private var filter=FootMotionFilter()
    private let game:CubeGame
    private let markers=[SCNNode(),SCNNode()]
    private var lastTime:TimeInterval=0
    init(scene:SCNScene,game:CubeGame) {
        self.game=game
        for marker in markers {
            let geometry=SCNSphere(radius:0.008);geometry.segmentCount=8
            let material=SCNMaterial();material.lightingModel = .constant;material.diffuse.contents=UIColor.systemGreen
            geometry.materials=[material];marker.geometry=geometry;marker.isHidden=true;scene.rootNode.addChildNode(marker)
        }
    }
    func clear() { filter.reset();markers.forEach{$0.isHidden=true} }
    func expire(time:TimeInterval) { if time-lastTime>0.3 { clear() } }
    func update(_ samples:[FootSample],time:TimeInterval) {
        lastTime=time
        for (role,marker) in markers.enumerated() {
            if let sample=samples.first(where:{$0.identity==role}) { marker.simdPosition=sample.point;marker.isHidden=false }
            else { marker.isHidden=true }
        }
        guard !game.holding else { filter.reset();return }
        for motion in filter.update(samples,time:time) {
            game.selectNearest(to:[motion.point])
            if game.softPush(from:motion.previous,point:motion.point,velocity:motion.velocity,dt:motion.dt,radius:0.065) { break }
        }
    }
}
