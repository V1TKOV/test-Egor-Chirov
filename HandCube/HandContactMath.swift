import Foundation

// Contact impulses are velocity-limited and never depend on penetration depth.
// A stationary hand overlapping an object cannot eject it.
enum HandContactMath {
    static func pushDelta(handSpeed:Double,objectSpeed:Double,dt:Double=0.05,objectMass:Double=0.15)->Double {
        guard handSpeed.isFinite,objectSpeed.isFinite,dt.isFinite,objectMass.isFinite,
              handSpeed>0.04,handSpeed<=5,dt>0,dt<=0.25,objectMass>0 else { return 0 }
        let relative=max(0,handSpeed-objectSpeed-0.035)
        let handMass=0.4,restitution=0.02
        let transfer=handMass/(handMass+objectMass)
        let response=1-exp(-dt/0.045)
        return min(3,(1+restitution)*relative*transfer*response)
    }
    static func stopDelta(objectNormalSpeed:Double,dt:Double)->Double {
        guard objectNormalSpeed<0,objectNormalSpeed.isFinite else { return 0 }
        return min(-objectNormalSpeed,min(0.12,max(0,dt)*3))
    }
    static func canSupport(horizontalDistance:Double,radius:Double,gap:Double,up:Double,palmFacing:Bool,retaining:Bool,twoHands:Bool=false)->Bool {
        guard palmFacing,up>(twoHands ? 0.3 : 0.5),horizontalDistance<radius else { return false }
        return retaining ? gap > -0.08 && gap<0.10 : gap > (twoHands ? -0.06 : -0.035) && gap<0.035
    }
}
