import Foundation
import ImageIO
import CoreGraphics

// Materialize the JPEG into owned, opaque sRGB pixels before SceneKit sees it.
// Do this on the decoder queue, without holding a network buffer in the scene.
struct DeskFrame {
    let pixels:CGImage
    let black:Bool
    let allowsClicks:Bool

    init?(_ payload:Data) {
        guard let flag=payload.first,flag<2,payload.count>3,
              let source=CGImageSourceCreateWithData(Data(payload.dropFirst()) as CFData,nil),
              let info=CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
              let w=info[kCGImagePropertyPixelWidth] as? Int,
              let h=info[kCGImagePropertyPixelHeight] as? Int,
              (1...4096).contains(w),(1...4096).contains(h),w*h<=4096*2160,
              let decoded=CGImageSourceCreateImageAtIndex(source,0,nil),
              let space=CGColorSpace(name:CGColorSpace.sRGB),
              let ctx=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,
                                space:space,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
              let memory=ctx.data else { return nil }
        ctx.draw(decoded,in:CGRect(x:0,y:0,width:w,height:h))
        guard let image=ctx.makeImage() else { return nil }
        let bytes=memory.assumingMemoryBound(to:UInt8.self)
        var dark=true
        outer: for y in stride(from:0,to:h,by:max(1,h/90)) {
            for x in stride(from:0,to:w,by:max(1,w/160)) {
                let i=(y*w+x)*4
                if max(bytes[i],bytes[i+1],bytes[i+2])>5 { dark=false;break outer }
            }
        }
        pixels=image;black=dark;allowsClicks=flag==1
    }
}
