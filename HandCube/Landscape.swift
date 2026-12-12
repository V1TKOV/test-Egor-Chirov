import SceneKit
import UIKit
import simd

enum Landscape: String, CaseIterable {
    case forest="Сосновый лес", lake="Озеро на закате", winter="Снежные Альпы"
    var icon:String {
        switch self { case .forest:return "tree.fill"; case .lake:return "water.waves"; case .winter:return "mountain.2.fill" }
    }
}

// Static batches keep the number of draw calls independent of the tree count.
private typealias V = SIMD3<Float>
private struct Facets {
    var positions:[SCNVector3]=[]
    var colors:[SIMD4<Float>]=[]
    mutating func triangle(_ a:V,_ b:V,_ c:V,_ color:V) {
        for p in [a,b,c] { positions.append(SCNVector3(p.x,p.y,p.z));colors.append(SIMD4<Float>(color,1)) }
    }
    func node() -> SCNNode {
        let tint=SCNGeometrySource(data:colors.withUnsafeBytes { Data($0) },semantic:.color,vectorCount:colors.count,usesFloatComponents:true,componentsPerVector:4,bytesPerComponent:4,dataOffset:0,dataStride:16)
        let indices=(0..<positions.count).map { Int32($0) }
        let geometry=SCNGeometry(sources:[SCNGeometrySource(vertices:positions),tint],elements:[SCNGeometryElement(indices:indices,primitiveType:.triangles)])
        let material=SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents=UIColor.white
        material.isDoubleSided=true
        geometry.materials=[material]
        return SCNNode(geometry:geometry)
    }
}

final class LandscapeBuilder {
    private var seed:UInt64=2047
    private var mesh=Facets()
    private func random()->Float {
        seed=seed &* 6364136223846793005 &+ 1442695040888963407
        return Float(seed >> 40)/16777216
    }
    private func radial(_ angle:Float,_ distance:Float,_ height:Float)->V {
        V(sin(angle)*distance,height,-cos(angle)*distance)
    }
    private func tree(at p:V,height h:Float,snow:Bool) {
        let tone:Float=0.76+random()*0.37
        for layer in 0...4 {
            let bark=layer==0
            let y:Float=bark ? 0 : 0.10+Float(layer-1)*0.17
            let radius:Float=bark ? 0.032 : 0.24-Float(layer)*0.035
            let top=p+V(0,h*(bark ? 0.78 : y+0.40),0)
            let base:V=bark ? V(0.25,0.16,0.12) : V(0.047,0.19,0.17)+V(repeating:Float(layer)*0.022)
            for i in 0..<8 {
                let a=Float(i)*Float.pi/4+Float(layer)
                let u=p+radial(a,h*radius,h*y)
                let v=p+radial(a+Float.pi/4,h*radius,h*y)
                let light:Float=tone*(0.91+0.27*cos(a+0.55))
                mesh.triangle(u,v,top,base*light)
                if snow && !bark {
                    let left=top+(u-top)*0.84+V(0,0.018,0)
                    let right=top+(v-top)*0.84+V(0,0.018,0)
                    mesh.triangle(left,right,top+V(0,0.018,0),V(0.74,0.87,1)*light)
                }
            }
        }
    }
    func build(_ kind:Landscape)->SCNNode {
        let root=SCNNode()
        let winter=kind == .winter, lake=kind == .lake
        let sky=SCNSphere(radius:25)
        sky.segmentCount=72
        let backdrop=SCNMaterial()
        backdrop.lightingModel = .constant;backdrop.isDoubleSided=true
        let palette:[UIColor]
        switch kind {
        case .forest: palette=[UIColor(red:0.12,green:0.43,blue:0.58,alpha:1),UIColor(red:0.98,green:0.91,blue:0.66,alpha:1),UIColor(red:0.18,green:0.17,blue:0.24,alpha:1)]
        case .lake: palette=[UIColor(red:0.19,green:0.14,blue:0.46,alpha:1),UIColor(red:1,green:0.59,blue:0.39,alpha:1),UIColor(red:0.18,green:0.17,blue:0.24,alpha:1)]
        case .winter: palette=[UIColor(red:0.07,green:0.20,blue:0.50,alpha:1),UIColor(red:0.80,green:0.91,blue:1,alpha:1),UIColor(red:1,green:1,blue:1,alpha:1)]
        }
        let format=UIGraphicsImageRendererFormat();format.scale=1
        backdrop.diffuse.contents=UIGraphicsImageRenderer(size:CGSize(width:16,height:512),format:format).image { ctx in
            guard let gradient=CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:palette.map{$0.cgColor} as CFArray,locations:[0.10,0.49,0.85]) else { return }
            ctx.cgContext.drawLinearGradient(gradient,start:.zero,end:CGPoint(x:0,y:512),options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
        }
        sky.materials=[backdrop];root.addChildNode(SCNNode(geometry:sky))
        let sun=SCNNode(geometry:SCNSphere(radius:lake ? 1.35 : 0.86))
        let light=SCNMaterial();light.lightingModel = .constant
        light.diffuse.contents=UIColor(red:1,green:0.93,blue:0.72,alpha:1)
        sun.geometry?.materials=[light];sun.simdPosition=radial(0.14,21,lake ? 3.3 : 8.8)
        root.addChildNode(sun)

        for band in 0...2 {
            let radius:Float=18-Float(band)*3.6
            let count=96
            var ridge:[V]=[]
            for i in 0..<count {
                let a=Float(i)*2*Float.pi/Float(count)
                let peak=abs(sin(3*a+Float(band)*0.68))+0.42*abs(cos(7*a))
                let amplitude:Float=winter ? 6.6 : (lake ? 2.8 : 3.4)
                var y=(peak+random()*0.32)*amplitude-Float(band)*1.10
                if lake { y *= 1-0.87*pow(max(0,cos(a-0.14)),14) }
                ridge.append(radial(a,radius+random()*1.3,y))
            }
            for i in 0..<count {
                let a=ridge[i], b=ridge[(i+1)%count]
                let u=V(a.x*0.84,-2.2,a.z*0.84),v=V(b.x*0.84,-2.2,b.z*0.84)
                let fade=Float(2-band)*0.095
                let color=(lake ? V(0.16,0.12,0.26) : V(0.17,0.30,0.39))+V(repeating:fade)
                let lit=color*(0.81+random()*0.34)
                mesh.triangle(a,u,v,lit);mesh.triangle(a,b,v,color)
                if winter {
                    let c=a+(u-a)*0.40+V(0,0.035,0)
                    let d=b+(v-b)*0.48+V(0,0.035,0)
                    let snow=V(0.76,0.86,0.99)*(0.80+random()*0.24)
                    let x=a+V(0,0.035,0),y=b+V(0,0.035,0)
                    mesh.triangle(x,c,d,snow);mesh.triangle(x,d,y,snow*0.93)
                }
            }
        }
        let ground:V=winter ? V(0.78,0.88,0.98) : (lake ? V(0.18,0.28,0.44) : V(0.15,0.32,0.23))
        let center=V(0,-1.5,0)
        for i in 0..<120 {
            let angle=Float(i)*Float.pi/60
            mesh.triangle(center,radial(angle,20,-1.5),radial(angle+Float.pi/60,20,-1.5),ground*(0.97+random()*0.04))
        }
        for _ in 0..<(lake ? 130 : 250) {
            let a=random()*2*Float.pi
            let r:Float=kind == .forest ? 2.8+random()*8 : 4+random()*7
            if lake && cos(a)>0.44 { continue }
            if winter && cos(a)>0.70 && r<8 { continue }
            tree(at:radial(a,r,-1.5),height:(kind == .forest ? 3.5 : 1.2)+random()*3,snow:winter)
        }
        if lake {
            for _ in 0..<1150 {
                let z=random()*10+0.6,x=(random()-0.5)*17
                let p=V(x,-1.493,-z)
                let w=random()*0.35+0.03
                let gold=abs(x-z*0.14)<0.15+random()*0.7
                let shade=gold ? V(1,0.68,0.38) : V(0.30,0.40,0.58)
                mesh.triangle(p-V(w,0,0),p+V(w,0,0),p+V(0,0,0.012+random()*0.042),shade*(0.8+random()*0.3))
            }
        }
        root.addChildNode(mesh.node())
        let particles=SCNParticleSystem()
        particles.emitterShape=SCNBox(width:12,height:0.1,length:12,chamferRadius:0)
        particles.birthRate=winter ? 96 : 12
        particles.particleLifeSpan=winter ? 9 : 6
        particles.particleSize=winter ? 0.018 : 0.013
        particles.particleColor=winter ? .white : UIColor(red:1,green:0.89,blue:0.44,alpha:1)
        particles.particleVelocity=winter ? 0.72 : 0.12
        particles.emittingDirection=SCNVector3(0,winter ? -1 : 1,0)
        particles.spreadingAngle=20
        particles.isAffectedByGravity=false
        let emitter=SCNNode();emitter.position=SCNVector3(0,winter ? 4 : -1,0)
        emitter.addParticleSystem(particles);root.addChildNode(emitter)
        return root
    }
}
