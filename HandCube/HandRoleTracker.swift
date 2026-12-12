import Foundation

// Spatial roles: side is a prior for a newly appearing hand; continuous motion
// retains identity. Side correction is suspended while an object is held.
struct HandRoleTracker {
    struct Point { let x:Double;let y:Double }
    private struct Track { var point:Point;var time:Double }
    private var tracks:[Int:Track]=[:]
    private var visible:Set<Int>=[]
    private var sideSince:[Int:(Int,Double)]=[:]
    mutating func reset() { tracks.removeAll();visible=[];sideSince.removeAll() }
    mutating func update(_ points:[Point],time:Double,allowSideCorrection:Bool=true)->[Int] {
        tracks=tracks.filter{time-$0.value.time<0.45}
        var roles=Array(repeating:0,count:points.count)
        func side(_ p:Point)->Int { p.x<0.46 ? 1 : (p.x>0.54 ? 2 : 0) }
        func distance(_ a:Point,_ b:Point)->Double { hypot(a.x-b.x,a.y-b.y) }
        if tracks.isEmpty,points.count==2,abs(points[0].x-points[1].x)>0.10 {
            let left=points[0].x<points[1].x ? 0 : 1;roles[left]=1;roles[1-left]=2
        } else if points.count==2 && distance(points[0],points[1])<0.075 {
            visible=[];sideSince.removeAll();return roles
        } else {
            // A reappearing right-side hand must not inherit a recently lost left track.
            if points.count==1 {
                let p=points[0],expected=side(p)
                if expected != 0 {
                    let opposite=3-expected
                    let continuous=tracks[opposite].map{visible.contains(opposite)&&time-$0.time<0.18&&distance(p,$0.point)<0.26} ?? false
                    if !continuous && (tracks[expected]==nil || !visible.contains(expected)) {
                        roles[0]=expected
                        if let old=tracks[opposite],!visible.contains(opposite),distance(p,old.point)<0.22 { tracks.removeValue(forKey:opposite) }
                    }
                }
            }
            if points.count==2,let l=tracks[1],let r=tracks[2] {
                let normal=distance(points[0],l.point)+distance(points[1],r.point)
                let reverse=distance(points[1],l.point)+distance(points[0],r.point)
                if abs(normal-reverse)>=0.035 {
                    let left=normal<reverse ? 0 : 1,right=1-left
                    if distance(points[left],l.point)<0.30 && distance(points[right],r.point)<0.30 { roles[left]=1;roles[right]=2 }
                }
            } else {
                var candidates:[(Double,Int,Int)]=[]
                for (i,p) in points.enumerated() { for (role,track) in tracks {
                    let d=distance(p,track.point);if d<0.30 { candidates.append((d,i,role)) }
                } }
                for c in candidates.sorted(by:{$0.0<$1.0}) where roles[c.1]==0 && !roles.contains(c.2) {
                    let alternatives=candidates.filter{$0.1==c.1 && $0.2 != c.2}
                    if let alt=alternatives.min(by:{$0.0<$1.0}),abs(alt.0-c.0)<0.04 { continue }
                    roles[c.1]=c.2
                }
            }
            for (i,p) in points.enumerated() where roles[i]==0 {
                let expected=side(p)
                if expected != 0 && tracks[expected]==nil && !roles.contains(expected) { roles[i]=expected }
            }
        }
        if allowSideCorrection {
            var corrections:[Int:Int]=[:]
            for (i,p) in points.enumerated() where roles[i] != 0 {
                let expected=p.x<0.42 ? 1 : (p.x>0.58 ? 2 : 0),role=roles[i]
                if expected != 0 && expected != role {
                    if sideSince[role]?.0 != expected { sideSince[role]=(expected,time) }
                    if time-(sideSince[role]?.1 ?? time)>0.65 { corrections[i]=expected }
                } else { sideSince.removeValue(forKey:role) }
            }
            for (i,expected) in corrections {
                if !roles.contains(expected) || corrections.count==2 {
                    let old=roles[i];roles[i]=expected;sideSince.removeValue(forKey:old)
                    if points.count==1 { tracks.removeValue(forKey:old) }
                }
            }
        } else { sideSince.removeAll() }
        visible=Set(roles.filter{$0 != 0})
        for (i,role) in roles.enumerated() where role != 0 { tracks[role]=Track(point:points[i],time:time) }
        return roles
    }
}
