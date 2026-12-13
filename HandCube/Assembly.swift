import UIKit
import SceneKit
import SceneKit.ModelIO
import ModelIO
import simd

// Keep imported geometry separate from the physics world, lights and animations.
final class Assembly {
    typealias Matrix=simd_float4x4
    typealias Point=SIMD3<Float>
    let root=SCNNode()
    var parts=[SCNNode]()
    private var materials=[[SCNMaterial]]()
    private var source:URL?
    func saveLayout() throws {
        let rows=snapshot.map { m in [m.columns.0,m.columns.1,m.columns.2,m.columns.3] }
        let data=try JSONEncoder().encode(rows)
        try FileManager.default.createDirectory(at:ModelShelf.directory,withIntermediateDirectories:true)
        try data.write(to:ModelShelf.layout(for:source),options:.atomic)
    }
    private func loadLayout(_ url:URL?) {
        source=url
        guard let data=try? Data(contentsOf:ModelShelf.layout(for:url)),
              let rows=try? JSONDecoder().decode([[SIMD4<Float>]].self,from:data),
              rows.count==parts.count,rows.allSatisfy({$0.count==4}) else { return }
        restore(rows.map{ Matrix(columns:($0[0],$0[1],$0[2],$0[3])) })
    }
    private var original=[Matrix]()
    private var history=[[Matrix]]()
    var selected=Set<Int>()
    var cursor=0
    var tool="pick"
    var multi=false
    var snapshot:[Matrix] { parts.map{$0.simdTransform} }
    var label:String {
        let name=selected.count==1 ? parts[selected.first!].name ?? "" : "Группа"
        return "\(selected.count) из \(parts.count)  ·  \(name.prefix(23))"
    }
    static func satellite()->SCNScene {
        let scene=SCNScene()
        func add(_ name:String,_ size:Point,_ pos:Point,_ color:UIColor) {
            let box=SCNBox(width:CGFloat(size.x),height:CGFloat(size.y),length:CGFloat(size.z),chamferRadius:0.022)
            let m=SCNMaterial();m.diffuse.contents=color;box.materials=[m]
            let node=SCNNode(geometry:box);node.name=name;node.simdPosition=pos
            scene.rootNode.addChildNode(node)
        }
        add("Корпус",[1,1,1],.zero,.lightGray)
        add("Камера",[0.6,0.6,0.25],[0,0,0.61],.systemOrange)
        add("Объектив",[0.4,0.4,0.16],[0,0,0.8],.darkGray)
        add("Антенна",[0.09,0.67,0.09],[0,0.82,0],.systemYellow)
        for x:Float in [-1,1] {
            let side=x<0 ? "Л" : "П"
            add("Опора "+side,[0.4,0.13,0.14],[x*0.69,0,0],.systemGray)
            for i in 0...2 {
                add("Панель \(side)\(i+1)",[0.44,1.1,0.1],[x*(1.1+Float(i)*0.48),0,0],.systemIndigo)
            }
        }
        return scene
    }
    static func load(_ url:URL?) throws -> Assembly {
        let scene:SCNScene
        if let file=url {
            let url=try ModelShelf.resolve(file)
            if url.pathExtension.lowercased()=="obj" {
                let asset=MDLAsset(url:url)
                asset.loadTextures()
                scene=SCNScene(mdlAsset:asset)
            } else {
                scene=try SCNScene(url:url,options:[.checkConsistency:true,.overrideAssetURLs:true])
            }
        } else { scene=satellite() }
        let result=Assembly()
        var low=Point(repeating:.infinity),high = -low
        var vertices=0
        func visit(_ node:SCNNode) throws {
            if node.isHidden { return }
            if let mesh=node.geometry,let geo=mesh.copy() as? SCNGeometry,geo.elementCount>0 {
                vertices+=geo.sources(for:.vertex).first?.vectorCount ?? 0
                guard vertices<=600000,result.parts.count<400 else { throw CocoaError(.fileReadTooLarge) }
                let matrix=node.simdWorldTransform*simd_inverse(node.simdPivot)
                let (a,b)=geo.boundingBox
                var lo=Point(repeating:.infinity),hi = -lo
                for x in [a.x,b.x] { for y in [a.y,b.y] { for z in [a.z,b.z] {
                    let v=matrix*SIMD4<Float>(x,y,z,1)
                    guard v.x.isFinite,v.y.isFinite,v.z.isFinite else { throw CocoaError(.fileReadCorruptFile) }
                    let p=Point(v.x,v.y,v.z)
                    lo=simd_min(lo,p);hi=simd_max(hi,p)
                } } }
                let center=(lo+hi)*0.5
                let part=SCNNode(),child=SCNNode(geometry:geo)
                part.name=node.name ?? node.parent?.name ?? "Деталь \(result.parts.count+1)"
                part.simdPosition=center
                var local=matrix;local.columns.3-=SIMD4<Float>(center,0)
                child.simdTransform=local
                if geo.materials.isEmpty { geo.materials=[SCNMaterial()] }
                result.materials.append(geo.materials)
                part.addChildNode(child);result.parts.append(part);result.root.addChildNode(part)
                low=simd_min(low,lo);high=simd_max(high,hi)
            }
            for child in node.childNodes { try visit(child) }
        }
        try visit(scene.rootNode)
        let span=simd_reduce_max(high-low)
        guard !result.parts.isEmpty,span.isFinite,span>0.000001 else { throw CocoaError(.fileReadCorruptFile) }
        let factor:Float=0.34/span
        for part in result.parts {
            part.simdPosition=(part.simdPosition-(low+high)*0.5)*factor
            part.childNodes[0].simdTransform=simd_float4x4(diagonal:[factor,factor,factor,1])*part.childNodes[0].simdTransform
        }
        result.original=result.snapshot
        result.loadLayout(url)
        result.selected=Set(result.parts.indices)
        result.highlight()
        return result
    }
    func hit(_ origin:Point,_ direction:Point,length:Float=12)->(Int,Point)? {
        let start=root.simdConvertPosition(origin,from:nil)
        let end=root.simdConvertPosition(origin+direction*length,from:nil)
        guard let h=root.hitTestWithSegment(from:SCNVector3(start),to:SCNVector3(end),options:[SCNHitTestOption.searchMode.rawValue:SCNHitTestSearchMode.closest.rawValue,SCNHitTestOption.backFaceCulling.rawValue:false]).first,
              let index=parts.firstIndex(where:{$0 === h.node.parent}) else { return nil }
        return (index,h.node.simdConvertPosition(Point(h.localCoordinates),to:nil))
    }
    // Compare distances in metres. A short segment across the whole scene can
    // miss thin faces, particularly before SceneKit has presented a frame.
    func contact(_ p:Point,along direction:Point,selectedOnly:Bool=false)->Int? {
        var best:Float=0.036
        var index:Int?
        let axes:[Point]=[direction,[1,0,0],[0,1,0],[0,0,1]]
        for i in parts.indices where !selectedOnly || selected.contains(i) {
            let node=parts[i].childNodes[0]
            guard let geometry=node.geometry else { continue }
            let transform=node.simdWorldTransform
            let inverse=simd_inverse(transform)
            func xyz(_ v:SIMD4<Float>)->Point { Point(v.x,v.y,v.z) }
            let local=xyz(inverse*SIMD4<Float>(p,1))
            let (minCorner,maxCorner)=geometry.boundingBox
            let nearest=simd_min(simd_max(local,Point(minCorner)),Point(maxCorner))
            let bound=simd_distance(p,xyz(transform*SIMD4<Float>(nearest,1)))
            guard bound<best else { continue }
            // The demo consists of boxes. Its edge bevels are below a fingertip's radius.
            if source==nil || geometry is SCNBox {
                best=bound;index=i;continue
            }
            // For arbitrary meshes, reject empty space within the bounding box.
            for axis in axes {
                let span=xyz(inverse*SIMD4<Float>(axis*best,0))
                let hits=node.hitTestWithSegment(from:SCNVector3(local-span),to:SCNVector3(local+span),
                    options:[SCNHitTestOption.searchMode.rawValue:SCNHitTestSearchMode.all.rawValue,
                             SCNHitTestOption.backFaceCulling.rawValue:false])
                for h in hits {
                    let q=xyz(transform*SIMD4<Float>(Point(h.localCoordinates),1))
                    let distance=simd_distance(p,q)
                    if distance<best { best=distance;index=i }
                }
                if best<0.002 { break }
            }
        }
        return index
    }
    func togglePart(_ i:Int) {
        cursor=i
        if selected.count==parts.count { selected=[] }
        if selected.contains(i) { selected.remove(i) } else { selected.insert(i) }
        highlight()
    }
    func select(_ i:Int) {
        cursor=i
        if !multi { selected=[i] }
        else if selected.contains(i) { selected.remove(i) }
        else { selected.insert(i) }
        highlight()
    }
    func highlight() {
        for i in parts.indices {
            let geo=parts[i].childNodes[0].geometry
            if selected.contains(i) && selected.count<parts.count {
                geo?.materials=materials[i].map {
                    let tint=$0.copy() as! SCNMaterial
                    tint.emission.contents=UIColor(red:0.06,green:0.55,blue:0.36,alpha:1)
                    return tint
                }
            } else { geo?.materials=materials[i] }
        }
    }
    func checkpoint() {
        history.append(snapshot)
        if history.count>30 { history.removeFirst() }
    }
    func restore(_ matrices:[Matrix]) {
        for (p,m) in zip(parts,matrices) { p.simdTransform=m }
    }
    func action(_ id:String) {
        switch id {
        case "pick","shift","spin": tool=id
        case "multi": multi.toggle();tool="pick"
        case "all": selected=Set(parts.indices);highlight()
        case "none": selected=[];tool="pick";highlight()
        case "nextPart": cursor=(cursor+1)%parts.count
        case "choosePart": select(cursor)
        case "undoPart": if let last=history.popLast(){ restore(last) }
        case "resetParts": checkpoint();restore(original)
        case "smaller","bigger":
            if !selected.isEmpty { checkpoint();transform(snapshot,scale:id=="smaller" ? 1/1.2 : 1.2) }
        default: break
        }
    }
    func transform(_ base:[Matrix],shift:Point = .zero,scale:Float=1,rotation:simd_quatf=simd_quatf(angle:0,axis:[0,1,0]),pivot:Point?=nil) {
        guard !selected.isEmpty else { return }
        var low=Point(repeating:.infinity),high = -low
        for i in selected {
            let m=base[i],size=simd_length(m.columns.0)*scale
            guard size>=0.025,size<=24 else { return }
            let p=m.columns.3
            low=simd_min(low,Point(p.x,p.y,p.z));high=simd_max(high,Point(p.x,p.y,p.z))
        }
        let center=pivot ?? ((low+high)*0.5)
        var delta=Matrix(rotation)*Matrix(diagonal:[scale,scale,scale,1])
        delta.columns.3=SIMD4<Float>(center+shift-rotation.act(center*scale),1)
        for i in selected { parts[i].simdTransform=delta*base[i] }
    }
}
