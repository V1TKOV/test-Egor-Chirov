import Foundation

// UIKit top-left coordinates throughout: both vertical borders use the same rule.
enum AmbientFillMath {
    static func sample(_ position:Double,start:Double,length:Double,count:Int)->Int {
        guard length>0,count>0 else { return 0 }
        let t=min(0.98,max(0.02,(position-start)/length))
        return min(count-1,max(0,Int(t*Double(count))))
    }
    static func lift(_ byte:UInt8)->UInt8 {
        // Peripheral fill stays visible even when the camera edge itself is black.
        UInt8(min(255,36+Int(byte)*219/255))
    }
}
