import CoreGraphics
import Foundation
import PhotoDomain

/// Applies the recipe's 256-entry tone LUT to R, G and B exactly as the upstream
/// 1dlut-z30-filters desktop preview does. Saturation and sharpening still run
/// in the camera, so this is a tone preview rather than an exported camera JPEG.
public enum PictureControlPreviewRenderer {
    public static func render(_ image: CGImage, spec: PictureControlSpec) -> CGImage? {
        guard spec.toneCurve.count == 256 else { return image }
        let width = image.width, height = image.height
        let count = width * height * 4
        var pixels = [UInt8](repeating: 0, count: count)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let made: CGImage? = pixels.withUnsafeMutableBytes { raw in
            guard let context = CGContext(data: raw.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: colorSpace, bitmapInfo: info) else { return nil }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            let buffer = raw.bindMemory(to: UInt8.self)
            for offset in stride(from: 0, to: count, by: 4) {
                buffer[offset] = spec.toneCurve[Int(buffer[offset])]
                buffer[offset + 1] = spec.toneCurve[Int(buffer[offset + 1])]
                buffer[offset + 2] = spec.toneCurve[Int(buffer[offset + 2])]
            }
            return context.makeImage()
        }
        return made
    }
}
