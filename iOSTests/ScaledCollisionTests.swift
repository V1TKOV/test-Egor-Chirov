import XCTest
import SceneKit
import Metal
@testable import HandCube

final class ScaledCollisionTests:XCTestCase {
    private func hitsExpandedSurface(kind:CubeGame.Kind,geometry:SCNGeometry)->Bool {
        let scene=SCNScene(),node=SCNNode(geometry:geometry)
        node.scale=SCNVector3(3,3,3)
        node.physicsBody=SCNPhysicsBody(type:.static,shape:GamePhysicsShape.make(kind:kind,geometry:geometry,scale:3))
        scene.rootNode.addChildNode(node)
        let camera=SCNNode();camera.camera=SCNCamera();camera.position=SCNVector3(0,0,2);scene.rootNode.addChildNode(camera)
        let renderer=SCNRenderer(device:MTLCreateSystemDefaultDevice(),options:nil)
        renderer.scene=scene;renderer.pointOfView=camera
        _=renderer.snapshot(atTime:0,with:CGSize(width:32,height:32),antialiasingMode:.none)
        scene.physicsWorld.updateCollisionPairs()
        // y=12 cm lies outside the original 5 cm radius / half-edge,
        // but inside the visible object's enlarged 15 cm boundary.
        let inside=scene.physicsWorld.rayTestWithSegment(from:SCNVector3(-1,0.12,0),to:SCNVector3(1,0.12,0),options:nil)
        let outside=scene.physicsWorld.rayTestWithSegment(from:SCNVector3(-1,0.18,0),to:SCNVector3(1,0.18,0),options:nil)
        return !inside.isEmpty && outside.isEmpty
    }
    func testScaledSphereCollisionReachesVisibleSurface() {
        XCTAssertTrue(hitsExpandedSurface(kind:.sphere,geometry:SCNSphere(radius:0.05)))
    }
    func testScaledCubeCollisionReachesVisibleSurface() {
        XCTAssertTrue(hitsExpandedSurface(kind:.cube,geometry:SCNBox(width:0.1,height:0.1,length:0.1,chamferRadius:0)))
    }
}
