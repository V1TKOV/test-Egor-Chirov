import UIKit
import AVFoundation

struct HandSkeletonSample {
    let role:Int
    let points:[CGPoint?]
}

// Screen-space Vision skeleton, independent of LiDAR validity. This is not a
// claim that all 21 joints have independently measured 3D positions.
final class HandSkeletonView:UIView {
    static let edges:[(Int,Int)] = [
        (0,1),(1,2),(2,3),(3,4),
        (0,5),(5,6),(6,7),(7,8),
        (0,9),(9,10),(10,11),(11,12),
        (0,13),(13,14),(14,15),(15,16),
        (0,17),(17,18),(18,19),(19,20),
        (5,9),(9,13),(13,17)
    ]
    private struct Cached { var points:[CGPoint?];var jointTimes:[TimeInterval];var time:TimeInterval }
    private var cache:[Int:Cached] = [:]
    private var bones:[Int:CAShapeLayer] = [:]
    private var joints:[Int:CAShapeLayer] = [:]
    private var cameraSize=CGSize(width:1,height:1)
    override init(frame:CGRect) {
        super.init(frame:frame);isUserInteractionEnabled=false;backgroundColor = .clear
        for role in 1...2 {
            let color=role==1 ? Orbit.mint : Orbit.lilac
            let b=CAShapeLayer();b.fillColor=UIColor.clear.cgColor;b.strokeColor=color.cgColor
            b.lineWidth=2.3;b.lineCap = .round;b.lineJoin = .round
            b.shadowColor=color.cgColor;b.shadowOpacity=0.6;b.shadowRadius=2;b.shadowOffset = .zero
            let j=CAShapeLayer();j.fillColor=UIColor.white.withAlphaComponent(0.95).cgColor
            j.strokeColor=color.cgColor;j.lineWidth=1
            layer.addSublayer(b);layer.addSublayer(j);bones[role]=b;joints[role]=j
        }
    }
    required init?(coder:NSCoder) { fatalError("init(coder:) has not been implemented") }
    func clear() { cache.removeAll();bones.values.forEach{$0.path=nil};joints.values.forEach{$0.path=nil} }
    func show(_ hands:[HandSkeletonSample],cameraSize:CGSize,time:TimeInterval) {
        self.cameraSize=cameraSize
        for hand in hands where hand.role>0 {
            let previous=cache[hand.role]
            let recent=previous.map{time-$0.time<0.18} ?? false
            let points=hand.points.enumerated().map { i,p -> CGPoint? in
                guard let p else { return recent && i<(previous?.points.count ?? 0) && time-(previous?.jointTimes[i] ?? 0)<0.15 ? previous?.points[i] : nil }
                if recent,let old=previous?.points[i],hypot(p.x-old.x,p.y-old.y)<0.12 {
                    return CGPoint(x:old.x*0.3+p.x*0.7,y:old.y*0.3+p.y*0.7)
                }
                return p
            }
            let jointTimes=hand.points.enumerated().map { i,p in
                p != nil ? time : (previous.flatMap{i<$0.jointTimes.count ? $0.jointTimes[i] : nil} ?? 0)
            }
            cache[hand.role]=Cached(points:points,jointTimes:jointTimes,time:time)
        }
        cache=cache.filter{time-$0.value.time<0.18}
        paint()
    }
    override func layoutSubviews() { super.layoutSubviews();paint() }
    private func paint() {
        let rect=AVMakeRect(aspectRatio:cameraSize,insideRect:bounds)
        CATransaction.begin();CATransaction.setDisableActions(true)
        for role in 1...2 {
            guard let c=cache[role] else { bones[role]?.path=nil;joints[role]?.path=nil;continue }
            func point(_ i:Int)->CGPoint? {
                guard i<c.points.count,let p=c.points[i] else { return nil }
                return CGPoint(x:rect.minX+p.x*rect.width,y:rect.minY+p.y*rect.height)
            }
            let lines=UIBezierPath(),dots=UIBezierPath()
            for (a,b) in Self.edges { if let start=point(a),let end=point(b) { lines.move(to:start);lines.addLine(to:end) } }
            for i in c.points.indices { if let p=point(i) { dots.append(UIBezierPath(ovalIn:CGRect(x:p.x-2.2,y:p.y-2.2,width:4.4,height:4.4))) } }
            bones[role]?.frame=bounds;joints[role]?.frame=bounds
            bones[role]?.path=lines.cgPath;joints[role]?.path=dots.cgPath
        }
        CATransaction.commit()
    }
}
