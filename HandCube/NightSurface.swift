import UIKit
import SceneKit
import simd

/// World-aligned grid and directional shading give scale and a stable up direction.
enum NightSurface {
    static let texture:UIImage = {
        let format=UIGraphicsImageRendererFormat();format.scale=1
        return UIGraphicsImageRenderer(size:CGSize(width:256,height:256),format:format).image { ctx in
            UIColor.white.setFill();ctx.fill(CGRect(x:0,y:0,width:256,height:256))
            UIColor(white:0.68,alpha:1).setStroke()
            let lines=UIBezierPath();lines.lineWidth=1
            for i in 0...4 { let v=CGFloat(i*64);lines.move(to:CGPoint(x:v,y:0));lines.addLine(to:CGPoint(x:v,y:256));lines.move(to:CGPoint(x:0,y:v));lines.addLine(to:CGPoint(x:256,y:v)) };lines.stroke()
            UIColor(white:0.40,alpha:1).setStroke();let border=UIBezierPath(rect:CGRect(x:0,y:0,width:256,height:256));border.lineWidth=3;border.stroke()
        }
    }()
    static func node(geometry:SCNGeometry,transform:simd_float4x4,viewerY:Float)->SCNNode? {
        guard let src=geometry.sources(for:.vertex).first,let element=geometry.elements.first else { return nil }
        var input:[SIMD3<Float>]=[]
        src.data.withUnsafeBytes { (bytes:UnsafeRawBufferPointer) in
            for i in 0..<src.vectorCount {
                let p=src.dataOffset+i*src.dataStride
                input.append(SIMD3<Float>(bytes.loadUnaligned(fromByteOffset:p,as:Float.self),bytes.loadUnaligned(fromByteOffset:p+4,as:Float.self),bytes.loadUnaligned(fromByteOffset:p+8,as:Float.self)))
            }
        }
        var vertices:[SCNVector3]=[],normals:[SCNVector3]=[],uv:[CGPoint]=[],groups=[[Int32]](repeating:[],count:4)
        element.data.withUnsafeBytes { (bytes:UnsafeRawBufferPointer) in
            func index(_ i:Int)->Int { element.bytesPerIndex==2 ? Int(bytes.loadUnaligned(fromByteOffset:i*2,as:UInt16.self)) : Int(bytes.loadUnaligned(fromByteOffset:i*4,as:UInt32.self)) }
            for face in 0..<element.primitiveCount {
                let ids=(0..<3).map{index(face*3+$0)}
                guard ids.allSatisfy({$0<input.count}) else { continue }
                let points=ids.map{input[$0]},cross=simd_cross(points[1]-points[0],points[2]-points[0])
                guard simd_length(cross)>0.000001 else { continue }
                let normal=simd_normalize(cross),nw=transform*SIMD4<Float>(normal.x,normal.y,normal.z,0)
                let world=points.map{transform*SIMD4<Float>($0.x,$0.y,$0.z,1)}
                let height=(world[0].y+world[1].y+world[2].y)/3
                // Mesh winding is not guaranteed. Use height as well as slope.
                let group:Int=abs(nw.y)<0.60 ? 1 : (height>viewerY+0.25 ? 2 : (height<viewerY-0.85 ? 0 : 3))
                let start=Int32(vertices.count)
                for (i,p) in points.enumerated() {
                    vertices.append(SCNVector3(p.x,p.y,p.z));normals.append(SCNVector3(normal.x,normal.y,normal.z))
                    let w=world[i]
                    uv.append(abs(nw.y)>=0.60 ? CGPoint(x:CGFloat(w.x),y:CGFloat(w.z)) : CGPoint(x:CGFloat(abs(nw.x)>abs(nw.z) ? w.z : w.x),y:CGFloat(w.y)))
                }
                groups[group]+=[start,start+1,start+2]
            }
        }
        let colors:[UIColor]=[UIColor(red:0.18,green:0.57,blue:0.52,alpha:1),UIColor(red:0.39,green:0.52,blue:0.72,alpha:1),UIColor(red:0.86,green:0.80,blue:0.62,alpha:1),UIColor(red:0.80,green:0.51,blue:0.27,alpha:1)]
        var elements:[SCNGeometryElement]=[],materials:[SCNMaterial]=[]
        for i in 0..<4 where !groups[i].isEmpty {
            let material=SCNMaterial();material.lightingModel = .lambert;material.isDoubleSided=true
            material.diffuse.contents=texture;material.diffuse.wrapS = .repeat;material.diffuse.wrapT = .repeat
            material.multiply.contents=colors[i];material.emission.contents=colors[i].withAlphaComponent(0.06)
            elements.append(SCNGeometryElement(indices:groups[i],primitiveType:.triangles));materials.append(material)
        }
        let mesh=SCNGeometry(sources:[SCNGeometrySource(vertices:vertices),SCNGeometrySource(normals:normals),SCNGeometrySource(textureCoordinates:uv)],elements:elements)
        mesh.materials=materials;let result=SCNNode(geometry:mesh);result.castsShadow=false;result.renderingOrder = -999;return result
    }
}
