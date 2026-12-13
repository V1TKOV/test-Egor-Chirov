import ARKit
import SceneKit
import simd

// One history entry per grab. Changing the number of hands rebases the
// gesture on the visible pose, without changing the position of the grip.
final class AssemblyGrip {
    typealias Point=SIMD3<Float>
    var base=[simd_float4x4]()
    var anchor=Point.zero
    var current=Point.zero
    var orientation:simd_quatf?
    var filtered:simd_quatf?
    var pair:Point?
    var filteredPair:Point?
    var lastGood:TimeInterval=0
    var joinUntil:TimeInterval=0
    var selecting=false
    var message=""
    var messageUntil:TimeInterval=0
    func reset() {
        base=[];pair=nil;filteredPair=nil;orientation=nil;filtered=nil
        selecting=false;lastGood=0;joinUntil=0;message=""
    }
    func note(_ text:String) {
        message=text;messageUntil=CACurrentMediaTime()+1.4
    }
    func rebase(_ a:Assembly,at p:Point,hand:SpatialHandSample) {
        base=a.snapshot;anchor=p;current=p;pair=nil;filteredPair=nil
        orientation=hand.gripOrientation;filtered=orientation
    }
    func move(_ a:Assembly,right:SpatialHandSample,left:SpatialHandSample?,join:Bool) {
        let rightWorld=(right.index+right.thumb)*0.5
        let p=a.root.simdConvertPosition(rightWorld,from:nil)
        guard simd_distance(p,current)<0.20 else { return }
        current=current*0.32+p*0.68
        if let left {
            let other=(left.index+left.thumb)*0.5
            let vector=a.root.simdConvertPosition(other,from:nil)-p
            if let initial=pair {
                guard simd_length(vector)>0.035 else { return }
                let smooth=(filteredPair ?? vector)*0.45+vector*0.55
                filteredPair=smooth
                let factor=simd_length(smooth)/simd_length(initial)
                guard factor>0.08 else { return }
                let turn=simd_quatf(from:simd_normalize(initial),to:simd_normalize(smooth))
                a.transform(base,shift:current-anchor,scale:factor,rotation:turn,pivot:anchor)
                return
            }
            if join,simd_length(vector)>0.055,simd_distance(left.index,left.thumb)<0.05,
               a.contact(other,along:[0,0,1],selectedOnly:true) != nil {
                rebase(a,at:current,hand:right)
                pair=vector;filteredPair=vector
                note("Две руки · масштаб и поворот")
                return
            }
        }
        if pair != nil { rebase(a,at:current,hand:right);return }
        if let measured=right.gripOrientation {
            if let old=filtered {
                if abs(simd_dot(old.vector,measured.vector))>0.68 {
                    filtered=simd_slerp(old,measured,0.4)
                }
            } else { orientation=measured;filtered=measured }
        }
        var rotation=simd_quatf(angle:0,axis:[0,1,0])
        if let first=orientation,let now=filtered {
            let basis=a.root.simdWorldOrientation
            rotation=basis.inverse*now*first.inverse*basis
        }
        a.transform(base,shift:current-anchor,rotation:rotation,pivot:anchor)
    }
}

extension StudioSession {
    func manipulate(_ a:Assembly,hands:[HandPose],time:TimeInterval) {
        let w=workshop,g=w.grip
        let right=hands.first{$0.identity==2 && $0.canPinch}
        let left=hands.first{$0.identity==1 && $0.canPinch}
        func state(_ id:Int,_ hand:HandPose?)->Bool? {
            let value=w.active[id,default:PinchState()].update(ratio:hand.map{Double($0.pinchRatio)},time:time)
            if value==false { w.armed.insert(id) }
            if value==nil { w.armed.remove(id) }
            return value
        }
        let r=state(2,right),l=state(1,left)
        let modifier=l==true && left != nil && w.armed.contains(1)
        if w.owner != nil {
            if r==false || time-g.lastGood>0.24 {
                w.owner=nil;g.base=[];g.pair=nil;g.joinUntil=0
                if r != false { w.armed.remove(2) }
                return
            }
            guard let sample=right?.spatial,r==true else { return }
            if g.pair != nil && l != false && left?.spatial==nil { return }
            let p=a.root.simdConvertPosition((sample.index+sample.thumb)*0.5,from:nil)
            guard simd_distance(p,g.current)<0.20 else { return }
            g.lastGood=time
            if l==false { g.joinUntil=0 }
            if modifier && w.armed.remove(1) != nil { g.joinUntil=time+0.15 }
            let join=l==true && time<g.joinUntil
            g.move(a,right:sample,left:l==true ? left?.spatial : nil,join:join)
            return
        }
        if modifier && !g.selecting { g.note("Набор · щипок правой на детали") }
        g.selecting=modifier
        let began=r==true && right != nil && w.armed.remove(2) != nil
        if began,let sample=right?.spatial,simd_distance(sample.index,sample.thumb)<0.05,
           let camera=arView.pointOfView {
            let p=(sample.index+sample.thumb)*0.5
            let axis=simd_normalize(p-camera.simdWorldPosition)
            if let i=a.contact(p,along:axis) {
                w.feedback=""
                if modifier {
                    a.togglePart(i)
                    g.note("Выбрано · \(a.selected.count) из \(a.parts.count)")
                } else {
                    if !a.selected.contains(i) { a.select(i) }
                    a.checkpoint()
                    g.rebase(a,at:a.root.simdConvertPosition(p,from:nil),hand:sample)
                    w.owner=2;g.lastGood=time
                    g.note("Поворот кистью · вторая рука меняет размер")
                }
                selectionFeedback.selectionChanged()
                w.sync(workspace);paletteArmed=false;return
            }
        }
        if modifier { paletteArmed=false;return }
        if updateGamePalette(right.map{[$0]} ?? [],time:time) { return }
        if began { g.note("Сделай щипок у поверхности детали") }
    }
}
