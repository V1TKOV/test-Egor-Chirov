import UIKit
import simd
import ARKit
import SceneKit

// Main-queue ownership. Geometry is invisible; the real camera image stays unchanged.
final class RoomCollisionWorld {
    private struct Voxel:Hashable { let x:Int32,y:Int32,z:Int32 }
    private var rejected:Set<Voxel>=[]
    private var anchors:[UUID:ARMeshAnchor]=[:]
    // Revalidate accepted geometry even when ARKit stops updating an anchor.
    private var installedAnchors:[UUID:ARMeshAnchor]=[:]
    private var checkedAt:[UUID:TimeInterval]=[:]
    private var maintenanceTurn=false
    private var installedIndices:[UUID:[Int32]]=[:]
    private var currentFrame:ARFrame?
    private var handsUntil:TimeInterval=0
    private var hadHands=false
    private let scene: SCNScene
    private var nodes: [UUID:SCNNode] = [:]
    private var pending: [UUID:ARMeshAnchor] = [:]
    private var order: [UUID] = []
    private var lastBuild: TimeInterval = 0
    private var grids:[UUID:SCNNode] = [:]
    private var nightNodes:[UUID:SCNNode]=[:]
    var nightMode=false { didSet { if oldValue != nightMode { updateAppearance() } } }
    var poseReliable=true { didSet { if oldValue != poseReliable { nodes.values.forEach{$0.isHidden = nightMode && !poseReliable} } } }
    var immersed=false { didSet { if oldValue != immersed { updateAppearance() } } }
    var showGrid=true { didSet { if oldValue != showGrid { updateAppearance() } } }
    private func appearance(id:UUID,node:SCNNode) {
        node.isHidden=nightMode && !poseReliable
        node.geometry?.firstMaterial?.colorBufferWriteMask=[]
        node.geometry?.firstMaterial?.writesToDepthBuffer = !nightMode && !immersed
        if nightMode,nightNodes[id]==nil,let geometry=node.geometry,
           let surface=NightSurface.node(geometry:geometry,transform:node.simdTransform,viewerY:currentFrame?.camera.transform.columns.3.y ?? 0) {
            node.addChildNode(surface);nightNodes[id]=surface
        }
        nightNodes[id]?.isHidden = !nightMode
        grids[id]?.isHidden = !showGrid || nightMode || immersed
    }
    private func updateAppearance() { for (id,node) in nodes { appearance(id:id,node:node) } }
    var usesMesh = false
    var count: Int { nodes.count }
    init(scene:SCNScene) { self.scene=scene }
    func setFrame(_ frame:ARFrame) { currentFrame=frame }
    func handsVisible(_ visible:Bool,time:TimeInterval) {
        if visible { handsUntil=time+0.8;hadHands=true;pending.removeAll();order.removeAll() }
        else if hadHands && time>=handsUntil {
            hadHands=false
            let camera=currentFrame?.camera.transform.columns.3 ?? SIMD4<Float>(0,0,0,1)
            let origin=SIMD3<Float>(camera.x,camera.y,camera.z)
            for anchor in anchors.values.sorted(by:{
                let a=$0.transform.columns.3,b=$1.transform.columns.3
                return simd_distance(origin,SIMD3<Float>(a.x,a.y,a.z))<simd_distance(origin,SIMD3<Float>(b.x,b.y,b.z))
            }) { queue(anchor) }
        }
    }
    func queue(_ anchor:ARMeshAnchor) {
        guard usesMesh else { return }
        anchors[anchor.identifier]=anchor
        guard CACurrentMediaTime()>=handsUntil else { return }
        if pending[anchor.identifier] == nil { order.append(anchor.identifier) }
        pending[anchor.identifier]=anchor
    }
    func process(time:TimeInterval) {
        guard poseReliable,time-lastBuild>=0.15 else { return }
        let camera=currentFrame?.camera.transform.columns.3 ?? SIMD4<Float>(0,0,0,1)
        let nearby=installedAnchors.values.filter {
            simd_distance(SIMD3<Float>($0.transform.columns.3.x,$0.transform.columns.3.y,$0.transform.columns.3.z),SIMD3<Float>(camera.x,camera.y,camera.z))<5
        }.min { (checkedAt[$0.identifier] ?? 0)<(checkedAt[$1.identifier] ?? 0) }
        let anchor:ARMeshAnchor
        if let nearby,(maintenanceTurn || order.isEmpty || time<handsUntil),time-(checkedAt[nearby.identifier] ?? 0)>=0.5 {
            anchor=nearby;maintenanceTurn=false
        } else {
            guard time>=handsUntil,!order.isEmpty else { return }
            let next=order.removeFirst()
            guard let pendingAnchor=pending.removeValue(forKey:next) else { return }
            anchor=pendingAnchor;installedAnchors[next]=anchor;installedIndices.removeValue(forKey:next);maintenanceTurn=true
        }
        lastBuild=time
        let id=anchor.identifier
        checkedAt[id]=time
        let mesh=anchor.geometry
        guard mesh.vertices.count>2,mesh.faces.count>0,mesh.faces.indexCountPerPrimitive==3 else { remove(id);return }
        var vertices: [SCNVector3]=[]
        vertices.reserveCapacity(mesh.vertices.count)
        for i in 0..<mesh.vertices.count {
            let raw=mesh.vertices.buffer.contents().advanced(by:mesh.vertices.offset+i*mesh.vertices.stride)
            vertices.append(SCNVector3(raw.load(as:Float.self),raw.advanced(by:4).load(as:Float.self),raw.advanced(by:8).load(as:Float.self)))
        }
        let faces=mesh.faces
        let validator=currentFrame.flatMap{MeshDepthValidator(frame:$0)}
        var indices:[Int32]=[]
        let raw=faces.buffer.contents()
        func index(_ i:Int)->Int {
            let p=raw.advanced(by:i*faces.bytesPerIndex)
            return faces.bytesPerIndex==2 ? Int(p.load(as:UInt16.self)) : Int(p.load(as:UInt32.self))
        }
        for face in 0..<faces.count {
            let a=index(face*3),b=index(face*3+1),c=index(face*3+2)
            guard a<vertices.count,b<vertices.count,c<vertices.count else { continue }
            let va=vertices[a],vb=vertices[b],vc=vertices[c]
            let local=SIMD4<Float>((va.x+vb.x+vc.x)/3,(va.y+vb.y+vc.y)/3,(va.z+vb.z+vc.z)/3,1)
            let w=anchor.transform*local,point=SIMD3<Float>(w.x,w.y,w.z)
            let key=Voxel(x:Int32((point.x*30).rounded()),y:Int32((point.y*30).rounded()),z:Int32((point.z*30).rounded()))
            let confirmation=validator?.confirms(point)
            if confirmation==false { rejected.insert(key);continue }
            if confirmation==true { rejected.remove(key) }
            guard !rejected.contains(key) else { continue }
            indices += [Int32(a),Int32(b),Int32(c)]
        }
        if rejected.count>20000 { rejected=Set(rejected.prefix(15000)) }
        guard installedIndices[id] != indices else { return }
        installedIndices[id]=indices
        guard !indices.isEmpty else { nodes.removeValue(forKey:id)?.removeFromParentNode();grids.removeValue(forKey:id);nightNodes.removeValue(forKey:id);return }
        let element=SCNGeometryElement(indices:indices,primitiveType:.triangles)
        let geometry=SCNGeometry(sources:[SCNGeometrySource(vertices:vertices)],elements:[element])
        install(id:id,geometry:geometry,transform:anchor.transform)
    }
    func update(_ plane:ARPlaneAnchor) {
        guard !usesMesh,CACurrentMediaTime()>=handsUntil else { return }
        // On devices without mesh, use every detected finite plane, not a chosen floor.
        let g=plane.geometry
        guard g.vertices.count>2,g.triangleCount>0 else { return }
        let vertices=g.vertices.map{SCNVector3($0.x,$0.y,$0.z)}
        let element=SCNGeometryElement(indices:g.triangleIndices,primitiveType:.triangles)
        install(id:plane.identifier,geometry:SCNGeometry(sources:[SCNGeometrySource(vertices:vertices)],elements:[element]),transform:plane.transform)
    }
    private func install(id:UUID,geometry:SCNGeometry,transform:simd_float4x4) {
        let material=SCNMaterial()
        material.colorBufferWriteMask=[];material.writesToDepthBuffer=true;material.readsFromDepthBuffer=true;material.isDoubleSided=true
        geometry.materials=[material]
        let node=SCNNode(geometry:geometry)
        node.simdTransform=transform
        node.renderingOrder = -1000
        node.castsShadow=false
        let shape=SCNPhysicsShape(geometry:geometry,options:[.type:SCNPhysicsShape.ShapeType.concavePolyhedron])
        let body=SCNPhysicsBody(type:.static,shape:shape)
        body.categoryBitMask=2;body.collisionBitMask=1|8;body.friction=0.85;body.restitution=0.0
        node.physicsBody=body
        nightNodes.removeValue(forKey:id)
        nodes[id]?.removeFromParentNode()
        scene.rootNode.addChildNode(node);nodes[id]=node
        grids.removeValue(forKey:id)
        // Sparse triangulation, at most 250 sampled triangles per anchor.
        if let element=geometry.elements.first {
            let data=element.data
            let stride=max(1,(element.primitiveCount+249)/250)
            var lines:[Int32]=[]
            data.withUnsafeBytes { (bytes:UnsafeRawBufferPointer) in
                func index(_ i:Int)->Int32 {
                    let offset=i*element.bytesPerIndex
                    if element.bytesPerIndex==2 { return Int32(bytes.loadUnaligned(fromByteOffset:offset,as:UInt16.self)) }
                    return Int32(bytes.loadUnaligned(fromByteOffset:offset,as:UInt32.self))
                }
                for face in Swift.stride(from:0,to:element.primitiveCount,by:stride) {
                    let a=index(face*3),b=index(face*3+1),c=index(face*3+2)
                    lines += [a,b,b,c,c,a]
                }
            }
            // Real ribbons instead of one-pixel GL-style lines: 1 mm across.
            guard let source=geometry.sources(for:.vertex).first,source.bytesPerComponent==4 else { return }
            var positions:[SIMD3<Float>]=[]
            source.data.withUnsafeBytes { (bytes:UnsafeRawBufferPointer) in
                for i in 0..<source.vectorCount {
                    let offset=source.dataOffset+i*source.dataStride
                    positions.append(SIMD3<Float>(bytes.loadUnaligned(fromByteOffset:offset,as:Float.self),bytes.loadUnaligned(fromByteOffset:offset+4,as:Float.self),bytes.loadUnaligned(fromByteOffset:offset+8,as:Float.self)))
                }
            }
            var ribbonVertices:[SCNVector3]=[],ribbonIndices:[Int32]=[]
            var seen:Set<UInt64>=[]
            for start in Swift.stride(from:0,to:lines.count,by:6) {
                let a=Int(lines[start]),b=Int(lines[start+1]),c=Int(lines[start+3])
                guard a<positions.count,b<positions.count,c<positions.count else { continue }
                let cross=simd_cross(positions[b]-positions[a],positions[c]-positions[a])
                guard simd_length(cross)>0.000001 else { continue }
                let normal=simd_normalize(cross)
                for (i,j) in [(a,b),(b,c),(c,a)] {
                    let key=UInt64(min(i,j))<<32 | UInt64(max(i,j))
                    guard seen.insert(key).inserted else { continue }
                    let delta=positions[j]-positions[i]
                    guard simd_length(delta)>0.0001 else { continue }
                    let side=simd_normalize(simd_cross(normal,delta))*0.0005
                    let from=positions[i]+normal*0.001,to=positions[j]+normal*0.001
                    let base=Int32(ribbonVertices.count)
                    for v in [from-side,from+side,to-side,to+side] { ribbonVertices.append(SCNVector3(v.x,v.y,v.z)) }
                    ribbonIndices += [base,base+1,base+2,base+2,base+1,base+3]
                }
            }
            let wire=SCNGeometry(sources:[SCNGeometrySource(vertices:ribbonVertices)],elements:[SCNGeometryElement(indices:ribbonIndices,primitiveType:.triangles)])
            let tint=SCNMaterial();tint.lightingModel = .constant
            tint.diffuse.contents=UIColor.systemMint.withAlphaComponent(0.16)
            tint.isDoubleSided=true;tint.writesToDepthBuffer=false
            wire.materials=[tint]
            let grid=SCNNode(geometry:wire);grid.isHidden = !showGrid;grid.renderingOrder=1
            node.addChildNode(grid);grids[id]=grid
            appearance(id:id,node:node)
        }
    }
    func remove(_ id:UUID) {
        installedAnchors.removeValue(forKey:id);checkedAt.removeValue(forKey:id)
        installedIndices.removeValue(forKey:id)
        nightNodes.removeValue(forKey:id)
        anchors.removeValue(forKey:id)
        grids.removeValue(forKey:id)
        pending.removeValue(forKey:id);order.removeAll{$0==id}
        nodes.removeValue(forKey:id)?.removeFromParentNode()
    }
    func wallPose(position:SIMD3<Float>,front:SIMD3<Float>,viewer:SIMD3<Float>,width:Float,height:Float)->simd_float4x4? {
        WallSnap.pose(position:position,front:front,viewer:viewer,width:width,height:height) { from,to in
            let hits=self.scene.physicsWorld.rayTestWithSegment(from:SCNVector3(from.x,from.y,from.z),to:SCNVector3(to.x,to.y,to.z),options:[.collisionBitMask:2,.searchMode:SCNPhysicsWorld.TestSearchMode.closest,.backfaceCulling:false])
            guard let hit=hits.first else { return nil }
            let p=hit.worldCoordinates,n=hit.worldNormal
            return WallSnap.Surface(point:SIMD3<Float>(p.x,p.y,p.z),normal:SIMD3<Float>(n.x,n.y,n.z))
        }
    }
    func freePanelPose(camera:simd_float4x4,width:Float,height:Float,distance:Float,xHint:Float=0,yHint:Float=0.12,maxRange:Float = .greatestFiniteMagnitude)->simd_float4x4? {
        PanelPlacement.find(camera:camera,width:width,height:height,distance:distance,xHint:xHint,yHint:yHint,maxRange:maxRange) { origin,target in
            self.isOccluded(origin:origin,target:target,tolerance:0)
        }
    }
    func isOccluded(origin:SIMD3<Float>,target:SIMD3<Float>,tolerance:Float=0.02,includeVirtual:Bool=false)->Bool {
        let distance=simd_distance(origin,target)
        guard distance>tolerance else { return false }
        let hits=scene.physicsWorld.rayTestWithSegment(from:SCNVector3(origin.x,origin.y,origin.z),to:SCNVector3(target.x,target.y,target.z),options:[.collisionBitMask:includeVirtual ? (2|1|8) : 2,.searchMode:SCNPhysicsWorld.TestSearchMode.all,.backfaceCulling:false])
        return hits.contains { hit in
            let p=hit.worldCoordinates
            let d=simd_distance(origin,SIMD3<Float>(p.x,p.y,p.z))
            return d>0.015 && d<distance-tolerance
        }
    }
    func surfaceBelow(_ position:SIMD3<Float>) -> SIMD3<Float>? {
        let end=position-SIMD3<Float>(0,5,0)
        let hits=scene.physicsWorld.rayTestWithSegment(from:SCNVector3(position.x,position.y,position.z),to:SCNVector3(end.x,end.y,end.z),options:[.collisionBitMask:2,.searchMode:SCNPhysicsWorld.TestSearchMode.all,.backfaceCulling:false])
        let supports=hits.filter{$0.worldNormal.y>0.4}.sorted{$0.worldCoordinates.y>$1.worldCoordinates.y}
        guard let p=supports.first?.worldCoordinates else { return nil }
        return SIMD3<Float>(p.x,p.y,p.z)
    }
    func reset() {
        installedAnchors.removeAll();checkedAt.removeAll();maintenanceTurn=false
        installedIndices.removeAll()
        nodes.values.forEach{$0.removeFromParentNode()};nodes.removeAll();nightNodes.removeAll();grids.removeAll();pending.removeAll();order.removeAll();lastBuild=0;anchors.removeAll();rejected.removeAll();currentFrame=nil;hadHands=false;handsUntil=0
    }
}
