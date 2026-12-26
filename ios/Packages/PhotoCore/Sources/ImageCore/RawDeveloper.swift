#if canImport(CoreImage)
import Foundation
import CoreImage
import ImageIO
import PhotoDomain
import UniformTypeIdentifiers

enum RawDeveloper {
    private static let context = CIContext(options: [
        .workingColorSpace: CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!,
        .workingFormat: CIFormat.RGBAh.rawValue, .cacheIntermediates: false
    ])

    static func isNEF(_ type: String) -> Bool {
        guard let uniform = UTType(type), uniform.conforms(to: .rawImage) else { return false }
        return uniform == UTType(filenameExtension: "nef") || type == "com.nikon.raw-image"
    }

    /// Let Apple's decoder interpret the actual RAW payload and orientation. Never
    /// use a TIFF thumbnail, the MakerNote preview, or a JPEG as developed pixels.
    static func develop(_ url: URL, source: CGImageSource, exposure: Double) throws -> CIImage {
        let props = Studio.properties(source)
        let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString:Any]
        guard let type = CGImageSourceGetType(source) as String?, isNEF(type),
              let make = tiff?[kCGImagePropertyTIFFMake] as? String, make.uppercased().hasPrefix("NIKON"),
              let model = tiff?[kCGImagePropertyTIFFModel] as? String, CameraPolicy.z50II(model) else {
            throw StudioError("NEF 验证仅适用于可识别的尼康 Z50II 原片。")
        }
        guard (-3...3).contains(exposure), let filter = CIRAWFilter(imageURL: url) else {
            throw StudioError("系统未能解码此 NEF。请核对系统版本、机型及压缩方式，或使用同拍 JPEG。")
        }
        filter.exposure = Float(exposure)
        guard let image = filter.outputImage, !image.extent.isInfinite, !image.extent.isEmpty,
              image.extent.width <= 7200, image.extent.height <= 7200,
              image.extent.width * image.extent.height <= 26_000_000 else {
            throw StudioError("没有取得有效 RAW 像素，无法显影。")
        }
        return image
    }

    static func render(_ url: URL, source: CGImageSource, limit: Int, exposure: Double) throws -> CGImage {
        try Task.checkCancellation()
        let full = try develop(url, source: source, exposure: exposure)
        let scale = min(1, CGFloat(max(1,limit)) / max(full.extent.width, full.extent.height))
        let image = full.transformed(by: CGAffineTransform(translationX: -full.extent.minX, y: -full.extent.minY))
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        try Task.checkCancellation()
        guard let result = context.createCGImage(image, from: image.extent.integral, format: .RGBA8,
                colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!) else {
            throw StudioError("系统 RAW 显影失败。请检查文件、录制模式和可用内存。")
        }
        return result
    }
}
#endif
