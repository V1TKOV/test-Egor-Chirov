import UIKit
import SceneKit

/// Kenney Car Kit 3.1 sedan-sports, CC0. See CarLicense.txt and import script.
enum CarModel {
    struct Asset: Decodable { let meshes: [Mesh] }
    struct Mesh: Decodable { let name: String; let position: [Float]; let vertices: [Float]; let indices: [Int32] }
    static func make() -> SCNNode? {
        guard let url = Bundle.main.url(forResource: "SportsCar", withExtension: "json"),
              let data = try? Data(contentsOf: url), let asset = try? JSONDecoder().decode(Asset.self, from: data),
              let texture = UIImage(named: "CarPalette") else { return nil }
        let root = SCNNode()
        for mesh in asset.meshes {
            guard mesh.position.count == 3, mesh.vertices.count % 8 == 0, mesh.indices.count % 3 == 0 else { return nil }
            let count = mesh.vertices.count / 8
            guard mesh.indices.allSatisfy({ $0 >= 0 && Int($0) < count }) else { return nil }
            let bytes = mesh.vertices.withUnsafeBytes { Data($0) }
            func source(_ semantic: SCNGeometrySource.Semantic, _ components: Int, _ offset: Int) -> SCNGeometrySource {
                SCNGeometrySource(data: bytes, semantic: semantic, vectorCount: count, usesFloatComponents: true,
                                  componentsPerVector: components, bytesPerComponent: 4, dataOffset: offset * 4, dataStride: 32)
            }
            let indices = mesh.indices.withUnsafeBytes { Data($0) }
            let element = SCNGeometryElement(data: indices, primitiveType: .triangles, primitiveCount: mesh.indices.count / 3, bytesPerIndex: 4)
            let geometry = SCNGeometry(sources: [source(.vertex, 3, 0), source(.normal, 3, 3), source(.texcoord, 2, 6)], elements: [element])
            let material = SCNMaterial(); material.lightingModel = .blinn
            material.diffuse.contents = texture; material.diffuse.magnificationFilter = .nearest
            material.diffuse.minificationFilter = .linear
            material.specular.contents = UIColor(white: 0.2, alpha: 1); material.shininess = 0.45
            // Gentle self illumination keeps the authored palette visible in an unlit AR room.
            material.emission.contents = texture; material.emission.intensity = 0.18
            geometry.materials = [material]
            let node = SCNNode(geometry: geometry); node.name = mesh.name
            node.position = SCNVector3(mesh.position[0], mesh.position[1], mesh.position[2]); root.addChildNode(node)
        }
        for (type, intensity, position) in [(SCNLight.LightType.ambient, CGFloat(450), SCNVector3Zero), (.omni, CGFloat(650), SCNVector3(-0.5, 1, 0.6))] {
            let node = SCNNode(); node.light = SCNLight(); node.light?.type = type
            node.light?.intensity = intensity; node.position = position
            node.light?.categoryBitMask = 32; root.addChildNode(node)
        }
        root.enumerateChildNodes { node, _ in if node.geometry != nil { node.categoryBitMask = 32 } }
        return root
    }
}
