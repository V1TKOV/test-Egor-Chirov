let r=Float(ResizeArcGeometry.radius),tail=Float(ResizeArcGeometry.tail)
for point in [(r,-tail),(r,Float(0)),(r/sqrt(2),r/sqrt(2)),(Float(0),r),(-tail,r)] {
    precondition(ResizeArcGeometry.contains(dx:point.0,dy:point.1),"Every visible handle segment must be clickable")
}
precondition(!ResizeArcGeometry.contains(dx:0,dy:0))
precondition(!ResizeArcGeometry.contains(dx:0.06,dy:0.06))
precondition(!ResizeArcGeometry.contains(dx:-0.02,dy:-0.02))
precondition(ResizeArcGeometry.stroke==0.014,"Handle thickness must match the grab strip")
precondition(2*ResizeArcGeometry.tail+Double.pi/2*ResizeArcGeometry.radius>0.08,"Extended corner must be longer than the old arc")
print("Extended corner: matched 14 mm thickness, both tails, curve and hit area passed")
