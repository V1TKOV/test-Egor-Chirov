import XCTest
import SceneKit
import simd
@testable import HandCube

final class WorkshopTests:XCTestCase {
    func testContactIsLocalEvenForRotatedAssembly() throws {
        let scene=SCNScene()
        let a=try Assembly.load(nil)
        scene.rootNode.addChildNode(a.root)
        a.root.simdPosition=[0.3,1.2,-1.6]
        a.root.eulerAngles.y=0.8
        let i=try XCTUnwrap(a.parts.firstIndex{$0.name=="Панель П3"})
        let p=a.parts[i].simdWorldPosition
        let axis=a.root.simdWorldOrientation.act(SIMD3<Float>(0,0,1))
        XCTAssertEqual(a.contact(p+axis*0.014,along:axis),i)
        XCTAssertNil(a.contact(p+axis*0.14,along:axis))
        a.togglePart(i)
        XCTAssertEqual(a.selected,Set([i]))
        let j=try XCTUnwrap(a.parts.firstIndex{$0.name=="Панель Л3"})
        a.togglePart(j)
        XCTAssertEqual(a.selected,Set([i,j]))
        a.togglePart(i)
        XCTAssertNil(a.contact(p+axis*0.014,along:axis,selectedOnly:true))
    }

    func testSelectedGroupRotatesAndScalesAroundActualGrip() throws {
        let a=try Assembly.load(nil)
        let i=try XCTUnwrap(a.parts.firstIndex{$0.name=="Панель П3"})
        let j=try XCTUnwrap(a.parts.firstIndex{$0.name=="Панель Л3"})
        a.selected=[i,j]
        let start=a.parts[i].simdPosition,other=a.parts[j].simdPosition
        let fixed=a.parts[0].simdPosition
        let offset=SIMD3<Float>(0.012,0,0)
        let anchor=start+offset
        let shift=SIMD3<Float>(0.21,0.05,0.1)
        a.checkpoint()
        a.transform(a.snapshot,shift:shift,scale:1.6,rotation:simd_quatf(angle:Float.pi/2,axis:[0,1,0]),pivot:anchor)
        let held=a.parts[i].simdConvertPosition(offset,to:a.root)
        XCTAssertLessThan(simd_distance(held,anchor+shift),0.0001)
        XCTAssertEqual(simd_distance(a.parts[i].simdPosition,a.parts[j].simdPosition),1.6*simd_distance(start,other),accuracy:0.0001)
        XCTAssertEqual(a.parts[0].simdPosition,fixed)
        a.action("undoPart")
        XCTAssertLessThan(simd_distance(a.parts[i].simdPosition,start),0.0001)
        XCTAssertLessThan(simd_distance(a.parts[j].simdPosition,other),0.0001)
    }
}
