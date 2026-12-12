import UIKit
import CoreImage
import ARKit

// Low-resolution extension of the nearest border pixels. The sharp camera view
// keeps exactly the same frame and projection as before.
final class AmbientEdgeView:UIView {
    private static let context=CIContext(options:[.cacheIntermediates:false])
    private let imageView=UIImageView()
    private var previous:CGImage?
    private var lastTime:TimeInterval=0
    override init(frame:CGRect) {
        super.init(frame:frame);isUserInteractionEnabled=false;clipsToBounds=true
        imageView.contentMode = .scaleToFill;imageView.autoresizingMask=[.flexibleWidth,.flexibleHeight];addSubview(imageView)
    }
    required init?(coder:NSCoder) { fatalError("init(coder:) has not been implemented") }
    func invalidate() { previous=nil;lastTime=0 }
    override func layoutSubviews() { super.layoutSubviews();imageView.frame=bounds }
    func update(image:UIImage,pictureRect:CGRect,time:TimeInterval) {
        imageView.frame=bounds
        guard time-lastTime>=0.09,bounds.width>0,bounds.height>0,pictureRect.width>1,pictureRect.height>1,
              image.size.width>0,image.size.height>0 else { return }
        lastTime=time
        let format=UIGraphicsImageRendererFormat();format.scale=1;format.preferredRange = .standard
        let thumbnailSize=CGSize(width:96,height:max(1,96*image.size.height/image.size.width))
        let thumbnail=UIGraphicsImageRenderer(size:thumbnailSize,format:format).image { _ in
            image.draw(in:CGRect(origin:.zero,size:thumbnailSize))
        }
        guard let cg=thumbnail.cgImage else { return }
        let sourceWidth=cg.width,sourceHeight=cg.height
        var pixels=[UInt8](repeating:0,count:sourceWidth*sourceHeight*4)
        let colorSpace=CGColorSpaceCreateDeviceRGB()
        let bitmap=CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        let drawn=pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let context=CGContext(data:bytes.baseAddress,width:sourceWidth,height:sourceHeight,bitsPerComponent:8,bytesPerRow:sourceWidth*4,space:colorSpace,bitmapInfo:bitmap) else { return false }
            // Preserve CGImage row order when copying to another CGImage.
            context.draw(cg,in:CGRect(x:0,y:0,width:CGFloat(sourceWidth),height:CGFloat(sourceHeight)));return true
        }
        guard drawn else { return }
        let width=96,height=max(1,Int(ceil(bounds.height*96/bounds.width)))
        var filled=[UInt8](repeating:255,count:width*height*4)
        for y in 0..<height {
            let sy=AmbientFillMath.sample((Double(y)+0.5)*Double(bounds.height)/Double(height),start:Double(pictureRect.minY),length:Double(pictureRect.height),count:sourceHeight)
            for x in 0..<width {
                let sx=AmbientFillMath.sample((Double(x)+0.5)*Double(bounds.width)/Double(width),start:Double(pictureRect.minX),length:Double(pictureRect.width),count:sourceWidth)
                let source=(sy*sourceWidth+sx)*4,target=(y*width+x)*4
                for c in 0..<3 { filled[target+c]=AmbientFillMath.lift(pixels[source+c]) }
            }
        }
        let data=Data(filled)
        guard let provider=CGDataProvider(data:data as CFData),let extended=CGImage(width:width,height:height,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:width*4,space:colorSpace,bitmapInfo:CGBitmapInfo(rawValue:bitmap),provider:provider,decode:nil,shouldInterpolate:true,intent:.defaultIntent) else { return }
        let canvas=CGRect(x:0,y:0,width:CGFloat(width),height:CGFloat(height))
        var output=CIImage(cgImage:extended).clampedToExtent()
            .applyingFilter("CIGaussianBlur",parameters:[kCIInputRadiusKey:7])
            .cropped(to:canvas)
            .applyingFilter("CIColorControls",parameters:[kCIInputSaturationKey:1.15,kCIInputBrightnessKey:0,kCIInputContrastKey:1])
        if let previous,previous.width==Int(canvas.width),previous.height==Int(canvas.height) {
            output=CIImage(cgImage:previous).applyingFilter("CIDissolveTransition",parameters:[kCIInputTargetImageKey:output,kCIInputTimeKey:0.70])
        }
        guard let result=Self.context.createCGImage(output,from:canvas) else { return }
        previous=result;imageView.image=UIImage(cgImage:result)
    }
}
