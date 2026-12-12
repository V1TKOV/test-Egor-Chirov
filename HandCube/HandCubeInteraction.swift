import UIKit
import SceneKit
import simd

struct HandGestureSample {
    let identity:Int
    let pinchRatio:Float?
}

final class HandCubeInteraction {
    var creating:Bool { creationGate.active }
    private let game:CubeGame
    private var gestures:[Int:PinchState] = [:]
    private var observedAt:[Int:TimeInterval] = [:]
    private var depthAt:[Int:TimeInterval] = [:]
    private var armed:Set<Int> = []
    private var motionHistory:[Int:ThrowEstimator]=[:]
    private var pendingPinch:[Int:TimeInterval] = [:]
    private var holdingRole:Int?
    private var stretchRole:Int?
    private var creationGate=TwoHandCreationGate()
    private var lastPositions:[Int:SpatialHandSample] = [:]
    private var previousTime:TimeInterval?
    private var lastPreviewUpdate:TimeInterval=0
    private var lastPreviewDepth:TimeInterval=0
    private(set) var summary="Покажи обе кисти перед камерой"
    init(scene:SCNScene,game:CubeGame) { self.game=game }
    func clear() {
        if creationGate.active { game.cancelCreation() }
        creationGate.reset()
        if holdingRole != nil { game.drop(throwing:false,time:CACurrentMediaTime()) }
        holdingRole=nil;stretchRole=nil;gestures.removeAll();observedAt.removeAll();depthAt.removeAll()
        armed.removeAll();motionHistory.removeAll();pendingPinch.removeAll();lastPositions.removeAll();previousTime=nil
    }
    func update(_ raw:[SpatialHandSample],vision:[HandGestureSample],visibleCount:Int,time:TimeInterval) {
        if let previousTime,time-previousTime>0.45 { clear() }
        previousTime=time
        let oldPinches=gestures.compactMapValues{$0.value}
        for observation in vision {
            var state=gestures[observation.identity] ?? PinchState()
            let value=state.update(ratio:observation.pinchRatio.map{Double($0)},time:time)
            gestures[observation.identity]=state;observedAt[observation.identity]=time
            if value==false { armed.insert(observation.identity);pendingPinch.removeValue(forKey:observation.identity) }
            if value==true && oldPinches[observation.identity] != true { pendingPinch[observation.identity]=time }
        }
        for role in Array(gestures.keys) where time-(observedAt[role] ?? 0)>0.3 {
            gestures.removeValue(forKey:role);armed.remove(role);pendingPinch.removeValue(forKey:role)
        }
        var hands:[SpatialHandSample]=[]
        var supports:[(SpatialHandSample,Float,Float)]=[]
        var resting:[(SIMD3<Float>,Float)]=[]
        var motions:[(SIMD3<Float>,SIMD3<Float>,SIMD3<Float>,Float)]=[]
        for hand in raw {
            let last=lastPositions[hand.identity]
            let elapsed=Float(time-(depthAt[hand.identity] ?? time))
            let recent=elapsed>0 && elapsed<0.13
            if !recent {
                for i in 0..<21 { motionHistory.removeValue(forKey:hand.identity*32+i) }
            }
            if recent,let last,simd_distance(last.palm,hand.palm)>0.15 { continue }
            func smooth(_ p:SIMD3<Float>,_ old:SIMD3<Float>?)->SIMD3<Float> {
                guard recent,let old else { return p }
                let speed=simd_distance(p,old)/max(0.008,elapsed)
                let tau:Float=0.060/(1+min(5,speed*9))
                let alpha=1-exp(-elapsed/tau)
                return old+(p-old)*alpha
            }
            let h=SpatialHandSample(identity:hand.identity,palm:smooth(hand.palm,last?.palm),index:smooth(hand.index,last?.index),thumb:smooth(hand.thumb,last?.thumb),pinchRatio:hand.pinchRatio,
                joints:hand.joints.enumerated().map { i,p in
                    guard let p else { return nil }
                    let old=last.flatMap { i<$0.joints.count ? $0.joints[i] : nil }
                    return smooth(p,old)
                },palmFacing:hand.palmFacing)
            let dt=Float(time-(depthAt[h.identity] ?? time))
            if recent,dt>=0.008,let last,hand.pinchRatio>0.48,gestures[h.identity]?.value != true {
                for (i,p) in h.joints.enumerated() {
                    guard let p,i<last.joints.count,let old=last.joints[i] else { continue }
                    let key=h.identity*32+i
                    var estimator=motionHistory[key] ?? ThrowEstimator()
                    if motionHistory[key]==nil { estimator.add(position:old,time:time-Double(dt)) }
                    estimator.add(position:p,time:time);motionHistory[key]=estimator
                    let instant=(p-old)/dt
                    let trend=estimator.velocity(at:time)
                    guard simd_length(instant)<=4 else { continue }
                    let velocity=simd_dot(instant,trend)>0 ? trend*0.25+instant*0.75 : instant
                    if simd_length(velocity)<=0.04,simd_distance(p,old)/dt<=0.04 { resting.append((p,dt)) }
                    if simd_length(velocity)<=5,simd_distance(p,old)>0.00075 { motions.append((old,p,velocity,dt)) }
                }
            }
            if recent,dt>=0.008,let last,hand.pinchRatio>0.48,gestures[h.identity]?.value != true {
                supports.append((h,(h.palm.y-last.palm.y)/dt,dt))
                // Bone midpoints and the broad palm can touch even when no joint hits.
                var segments:[(SIMD3<Float>,SIMD3<Float>)]=[(last.palm,h.palm)]
                for (a,b) in HandSkeletonView.edges where a<h.joints.count && b<h.joints.count && a<last.joints.count && b<last.joints.count {
                    if let x=h.joints[a],let y=h.joints[b],let ox=last.joints[a],let oy=last.joints[b] {
                        segments.append(((ox+oy)/2,(x+y)/2))
                    }
                }
                for (old,p) in segments {
                    let velocity=(p-old)/dt,speed=simd_length(velocity)
                    if speed>0.04 && speed<=5 { motions.append((old,p,velocity,dt)) }
                    else if speed<=0.04 { resting.append((p,dt)) }
                }
            }
            lastPositions[h.identity]=h;depthAt[h.identity]=time;hands.append(h)
        }
        let validIDs=Set(hands.map{$0.identity})
        for role in Array(lastPositions.keys) where !validIDs.contains(role) && time-(depthAt[role] ?? 0)>0.35 {
            lastPositions.removeValue(forKey:role)
        }
        func pinch(_ role:Int)->Bool? { gestures[role]?.value }
        summary="Кистей: \(visibleCount)/2 • глубина: \(hands.count)/2\n" + (hands.isEmpty ? "Жду глубину • скелет показывает распознанные пальцы" : "Щипок рядом — взять • два щипка — новый куб\nПеред повтором разожми пальцы обеих рук")
        if creationGate.active && hands.count<2 { summary="Кистей: \(visibleCount)/2 • глубина: \(hands.count)/2\nПредпросмотр на паузе • жду глубину\nКраткий пропуск не сбрасывает щипок" }
        game.selectNearest(to:hands.flatMap{[$0.palm,$0.index,$0.thumb]+$0.joints.compactMap{$0}})
        if let role=holdingRole {
            if let hand=hands.first(where:{$0.identity==role}) {
                if pinch(role)==nil {
                    game.drop(throwing:false,time:time);holdingRole=nil;stretchRole=nil
                    return
                }
                if pinch(role)==true {
                    guard vision.contains(where:{$0.identity==role && $0.pinchRatio != nil}) else { return }
                    let a=(hand.index+hand.thumb)/2
                    if let other=hands.first(where:{$0.identity != role && pinch($0.identity)==true}) {
                        let b=(other.index+other.thumb)/2
                        if stretchRole==nil,game.beginStretch(a:a,b:b) { stretchRole=other.identity }
                        if stretchRole==other.identity { game.stretch(a:a,b:b,time:time);return }
                    }
                    if stretchRole != nil { game.endStretch(point:a);stretchRole=nil }
                    game.moveDirect(point:a,time:time,orientation:hand.gripOrientation)
                }
                else if pinch(role)==false { game.drop(throwing:true,time:time);holdingRole=nil;stretchRole=nil }
            } else if pinch(role)==false || time-(depthAt[role] ?? 0)>0.35 {
                game.drop(throwing:false,time:time);holdingRole=nil;stretchRole=nil
            }
        }
        let event=creationGate.update(left:pinch(1),right:pinch(2),time:time,canCreate:validIDs.contains(1) && validIDs.contains(2) && !game.holding && holdingRole==nil)
        switch event {
        case .cancel: game.cancelCreation();return
        case .finish: game.finishCreation();return
        case .update:
            guard hands.count==2 else {
                if time-lastPreviewDepth>0.6 { game.cancelCreation();creationGate.reset() }
                return
            }
            lastPreviewDepth=time
            if time-lastPreviewUpdate>0.07 {
                lastPreviewUpdate=time
                let a=(hands[0].index+hands[0].thumb)/2,b=(hands[1].index+hands[1].thumb)/2
                game.updateCreation(center:(a+b)/2,edge:simd_distance(a,b))
            }
            return
        case .begin:
            let a=(hands[0].index+hands[0].thumb)/2,b=(hands[1].index+hands[1].thumb)/2
            if game.beginCreation(center:(a+b)/2,edge:simd_distance(a,b)) { holdingRole=nil;lastPreviewDepth=time }
            else { creationGate.reset() }
            return
        case .none: break
        }
        guard holdingRole==nil else { return }
        for hand in hands where pinch(hand.identity)==true && time-(pendingPinch[hand.identity] ?? -100)<0.20 && armed.contains(hand.identity) && hand.pinchRatio<0.58 {
            if game.grabDirect(point:(hand.index+hand.thumb)/2,time:time,orientation:hand.gripOrientation) {
                holdingRole=hand.identity;armed.remove(hand.identity);pendingPinch.removeValue(forKey:hand.identity);return
            }
        }
        guard holdingRole==nil,let object=game.handObjectState() else { return }
        // Only contact from below can support weight. Never take ownership.
        for (hand,vy,dt) in supports where hand.palmFacing && hand.joints.count>17 {
            guard let w=hand.joints[0],let a=hand.joints[5],let b=hand.joints[17] else { continue }
            let n=simd_cross(a-w,b-w)
            guard simd_length(n)>0.0006,abs(simd_normalize(n).y)>0.80 else { continue }
            if game.supportFromBelow(palm:hand.palm,verticalSpeed:vy,dt:dt) { break }
        }
        // One contact impulse per update, not a sum of 21 penetrating joints.
        func distance(_ m:(SIMD3<Float>,SIMD3<Float>,SIMD3<Float>,Float))->Float {
            let d=m.1-m.0,t=min(1,max(0,simd_dot(object.center-m.0,d)/max(0.000001,simd_dot(d,d))))
            return simd_distance(m.0+d*t,object.center)
        }
        let candidates=motions.filter { simd_length($0.2)>0.04  }
            .sorted { distance($0)<distance($1) }
        var pushed=false
        for motion in candidates {
            if game.softPush(from:motion.0,point:motion.1,velocity:motion.2,dt:motion.3) { pushed=true;break }
        }
        if !pushed {
            for rest in resting {
                if game.softPush(from:rest.0,point:rest.0,velocity:.zero,dt:rest.1) { break }
            }
        }
    }
}

// The wrist and knuckles stay separated when the two fingertips coincide.
private extension SpatialHandSample {
    var gripOrientation:simd_quatf? {
        guard joints.count>17,let wrist=joints[0],let indexBase=joints[5],
              let littleBase=joints[17] else { return nil }
        let span=indexBase-littleBase
        let forward=(indexBase+littleBase)*0.5-wrist
        guard simd_length(span)>0.024,simd_length(span)<0.125,
              simd_length(forward)>0.028,simd_length(forward)<0.15 else { return nil }
        let x=simd_normalize(span)
        let normal=simd_cross(x,simd_normalize(forward))
        guard simd_length(normal)>0.5 else { return nil }
        let z=simd_normalize(normal)
        return simd_quatf(simd_float3x3(columns:(x,simd_cross(z,x),z)))
    }
}
