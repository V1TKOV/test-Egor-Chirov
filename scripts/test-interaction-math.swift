for angle in stride(from:-150.0,through:150.0,by:5.0) {
    let axis=InteractionMath.calibratedAxis(degrees:angle)
    precondition(abs(hypot(axis.0,axis.1)-1)<0.000001)
}
precondition(InteractionMath.calibratedAxis(degrees:40).0>0)
precondition(InteractionMath.calibratedAxis(degrees:-40).0<0)
precondition(InteractionMath.calibratedAxis(degrees:90).0>0.999)
precondition(InteractionMath.calibratedAxis(degrees:-90).0 < -0.999)
precondition(InteractionMath.calibratedAxis(degrees:0).1 == -1)
precondition(abs(InteractionMath.uniformScale(initial:1,width:0.48,height:0.28,dx:0.48,dy:-0.28)-2)<0.00001)
precondition(InteractionMath.uniformScale(initial:1,width:0.48,height:0.28,dx:100,dy:-100)==3)
precondition(InteractionMath.uniformScale(initial:1,width:0.48,height:0.28,dx:-100,dy:100)==0.55)
precondition(InteractionMath.uniformScale(initial:1.5,width:0.48,height:0.28,dx:0,dy:0)==1.5)
print("Calibrated-angle and proportional-resize checks passed")
