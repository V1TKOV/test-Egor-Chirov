func point(_ x:Double,_ y:Double)->MediaProjection.Point { .init(x:x,y:y) }
let rectangle=[point(10,20),point(210,20),point(210,120),point(10,120)]
let affine=MediaProjection.transform(rectangle)!
let centre=affine.point(0.5,0.5)
precondition(abs(centre.x-110)<0.000001 && abs(centre.y-70)<0.000001)
let skew=[point(20,20),point(240,40),point(210,180),point(30,150)]
let perspective=MediaProjection.transform(skew)!
for (i,uv) in [(0.0,0.0),(1.0,0.0),(1.0,1.0),(0.0,1.0)].enumerated() {
    let p=perspective.point(uv.0,uv.1)
    precondition(abs(p.x-skew[i].x)<0.000001 && abs(p.y-skew[i].y)<0.000001,"Projected corners must match the AR panel")
}
let middle=perspective.point(0.5,0.5)
precondition(middle.x>20 && middle.x<240 && middle.y>20 && middle.y<180)
precondition(MediaProjection.transform(Array(repeating:point(0,0),count:4))==nil)
precondition(MediaProjection.transform([point(0,0),point(1,0),point(1,1)])==nil)
precondition(MediaProjection.transform([point(.nan,0),point(1,0),point(1,1),point(0,1)])==nil)
print("Media projection: rectangle, perspective corners, interior and degenerate rejection passed")

let flat=MediaProjection.affine(rectangle)!
precondition(flat.g==0 && flat.h==0,"Native media must not receive perspective division")
for (i,uv) in [(0.0,0.0),(1.0,0.0),(1.0,1.0),(0.0,1.0)].enumerated() {
    let p=flat.point(uv.0,uv.1)
    precondition(abs(p.x-rectangle[i].x)<0.000001 && abs(p.y-rectangle[i].y)<0.000001)
}
precondition(MediaProjection.affine(Array(repeating:point(0,0),count:4))==nil)
