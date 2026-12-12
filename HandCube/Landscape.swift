import SceneKit
import UIKit

enum Landscape: String, CaseIterable {
    case forest="Туманный лес", lake="Озеро на рассвете", winter="Зимние Альпы"
    var photo:String {
        switch self {
        case .forest:return "pano_misty_pines"
        case .lake:return "pano_lakeside_sunrise"
        case .winter:return "pano_lago_disola"
        }
    }
    var icon:String {
        switch self { case .forest:return "tree.fill"; case .lake:return "water.waves"; case .winter:return "mountain.2.fill" }
    }
    // Longitude at the centre of the initial view, as a fraction of photo width.
    var focus:Float {
        switch self { case .forest:return 0.50; case .lake:return 0.59; case .winter:return 0.72 }
    }
}

enum Panorama {
    // Keep the horizon level. The front ray is -Z and increasing longitude
    // looks right, so an interior viewer sees the original unmirrored photo.
    static func make(_ choice:Landscape)->SCNNode? {
        guard let path=Bundle.main.path(forResource:choice.photo,ofType:"jpg"),
              let image=UIImage(contentsOfFile:path),image.size.width==2*image.size.height else { return nil }
        let columns=160, rows=80
        var vertices=[SCNVector3](), uv=[CGPoint](), indices=[Int32]()
        for j in 0...rows {
            let v=Float(j)/Float(rows)
            let lat=(0.5-v)*Float.pi
            let r=22*cos(lat)
            for i in 0...columns {
                let u=Float(i)/Float(columns)
                let lon=(u-choice.focus)*2*Float.pi
                vertices.append(SCNVector3(r*sin(lon),22*sin(lat),-r*cos(lon)))
                uv.append(CGPoint(x:CGFloat(u),y:CGFloat(v)))
                if i<columns && j<rows {
                    let a=Int32(j*(columns+1)+i), b=a+Int32(columns+1)
                    indices.append(contentsOf:[a,b,a+1,a+1,b,b+1])
                }
            }
        }
        let geometry=SCNGeometry(sources:[SCNGeometrySource(vertices:vertices),SCNGeometrySource(textureCoordinates:uv)],
                                 elements:[SCNGeometryElement(indices:indices,primitiveType:.triangles)])
        let material=SCNMaterial()
        material.lightingModel = .constant
        material.isDoubleSided=true
        material.diffuse.contents=image
        material.diffuse.wrapS = .repeat
        material.diffuse.wrapT = .clamp
        material.diffuse.minificationFilter = .linear
        material.diffuse.magnificationFilter = .linear
        material.diffuse.mipFilter = .linear
        material.writesToDepthBuffer=false
        geometry.materials=[material]
        let node=SCNNode(geometry:geometry)
        node.renderingOrder = -1500
        return node
    }
}
