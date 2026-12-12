func wall(z:Float,normal:SIMD3<Float> = SIMD3<Float>(0,0,1),narrow:Bool=false)->(SIMD3<Float>,SIMD3<Float>)->WallSnap.Surface? {
    { from,to in
        let d=to.z-from.z
        guard abs(d)>0.0001 else { return nil }
        let t=(z-from.z)/d
        guard t>=0,t<=1 else { return nil }
        let p=from+(to-from)*t
        if narrow && abs(p.x)>0.05 { return nil }
        return WallSnap.Surface(point:p,normal:normal)
    }
}
let center=SIMD3<Float>(0,0,-0.8),front=SIMD3<Float>(0,0,1)
let pose=WallSnap.pose(position:center,front:front,viewer:.zero,width:0.6,height:0.4,hit:wall(z:-1))!
precondition(abs(pose.columns.3.z + 0.96)<0.0001,"Keep panel in front of the wall")
precondition(pose.columns.2.z>0.99 && pose.columns.1.y>0.99,"Panel must be upright and face the room")
precondition(WallSnap.pose(position:center,front:front,viewer:.zero,width:0.6,height:0.4,hit:wall(z:-2))==nil,"Do not teleport to distant walls")
precondition(WallSnap.pose(position:center,front:front,viewer:.zero,width:0.6,height:0.4,hit:wall(z:-1,normal:SIMD3<Float>(0,1,0)))==nil,"Reject floors")
precondition(WallSnap.pose(position:center,front:front,viewer:.zero,width:0.6,height:0.4,hit:wall(z:-1,narrow:true))==nil,"A tiny patch is not enough to mount a window")
print("Explicit wall attachment: distance, front clearance, upright orientation and coverage passed")
