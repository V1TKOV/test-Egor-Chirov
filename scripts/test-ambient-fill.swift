// The full destination must sample real source pixels even after eye calibration.
for start in [-180.0,0,90,190] {
    for length in [140.0,260,420] {
        for y in 0..<600 {
            let index=AmbientFillMath.sample(Double(y)+0.5,start:start,length:length,count:54)
            precondition(index>=0 && index<54)
        }
    }
}
precondition(AmbientFillMath.sample(0,start:160,length:260,count:100)==2)
precondition(AmbientFillMath.sample(590,start:160,length:260,count:100)==98)
precondition(AmbientFillMath.lift(0)==36,"Bottom cannot decay to black even for a dark edge")
precondition(AmbientFillMath.lift(255)==255)
print("Ambient full-canvas coverage and both edge clamps passed")
