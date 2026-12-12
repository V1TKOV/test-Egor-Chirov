import UIKit
import SceneKit
import simd

// An ephemeral world-space menu spawned near the palm. It stays in place after
// invocation so the same hand can leave the open-palm pose and select a button.
final class PalmQuickMenu {
    let node: SCNNode
    private let width: Float
    private let height: Float
    private let items=[("quickHome","Меню"),("quickView","Вид"),("quickGame","Предметы"),("quickBring","Перед собой"),("quickHide","Скрыть окно"),("quickClose","Закрыть")]
    init(width: Float) {
        let h=width*0.9
        self.width=width;self.height=h
        let plane=SCNPlane(width:CGFloat(width),height:CGFloat(h))
        let material=SCNMaterial();material.lightingModel = .constant;material.isDoubleSided=true
        plane.materials=[material]
        node=SCNNode(geometry:plane)
        paint(hover:nil)
    }
    private func rect(_ i: Int) -> CGRect { CGRect(x:CGFloat(18+(i%2)*294),y:CGFloat(62+(i/2)*153),width:276,height:137) }
    func paint(hover: String?) {
        let format=UIGraphicsImageRendererFormat();format.scale=1
        let image=UIGraphicsImageRenderer(size:CGSize(width:600,height:540),format:format).image { _ in
            Orbit.plate(CGRect(x:2,y:2,width:596,height:536),Orbit.night,36,edge:Orbit.lilac)
            Orbit.label("Быстрые действия",CGRect(x:26,y:9,width:500,height:44),27,.white,left:true)
            Orbit.icon("hand.raised.fill",CGRect(x:536,y:14,width:32,height:32),Orbit.mint)
            let icons=["house.fill","eye.fill","cube.fill","arrow.down.forward.and.arrow.up.backward","eye.slash.fill","xmark"]
            for (i,item) in self.items.enumerated() {
                let r=self.rect(i), selected=item.0==hover
                let tint:UIColor=i==5 ? Orbit.rose : (i%2==0 ? Orbit.mint : Orbit.lilac)
                Orbit.plate(r,selected ? tint : Orbit.panel,22,edge:selected ? .white : Orbit.tile)
                Orbit.icon(icons[i],CGRect(x:r.midX-22,y:r.minY+21,width:44,height:44),selected ? Orbit.night : tint)
                Orbit.label(item.1,CGRect(x:r.minX+10,y:r.minY+72,width:r.width-20,height:48),30,selected ? Orbit.night : .white)
            }
        }
        node.geometry?.firstMaterial?.diffuse.contents=image
    }
    func hit(origin: SIMD3<Float>,direction: SIMD3<Float>) -> (SIMD3<Float>,String?)? {
        guard !node.isHidden else { return nil }
        let inverse=simd_inverse(node.simdWorldTransform)
        let o=inverse*SIMD4<Float>(origin,1),d=inverse*SIMD4<Float>(direction,0)
        guard abs(d.z)>0.00001 else { return nil }
        let t = -o.z/d.z
        guard t>0.02 else { return nil }
        let p=o+d*t
        guard abs(p.x)<=width/2,abs(p.y)<=height/2 else { return nil }
        let pixel=CGPoint(x:CGFloat(p.x/width+0.5)*600,y:CGFloat(0.5-p.y/height)*540)
        let id=items.indices.first { rect($0).contains(pixel) }.map { items[$0].0 }
        return (origin+direction*t,id)
    }
}
