#if canImport(CoreImage)
import Foundation
import CoreImage
import CoreText
import ImageIO
import UniformTypeIdentifiers
import PhotoDomain

public struct ImageInfo: Codable, Sendable, Equatable {
    public let width, height: Int
    public let format, profile, camera, lens, exposure, date: String
    public var dimensions: String { "\(width) × \(height)" }
}
public struct StudioError: LocalizedError, Sendable {
    public let errorDescription: String?
    public init(_ message: String) { errorDescription = message }
}

/// File reads, decoding and output are invoked by the rendering actor.
public enum Studio {
    private static func source(_ url: URL) throws -> CGImageSource {
        guard let source = CGImageSourceCreateWithURL(url as CFURL,
            [kCGImageSourceShouldCache: false] as CFDictionary),
            CGImageSourceGetCount(source) > 0 else { throw StudioError("无法读取图片，请检查原文件。") }
        return source
    }
    static func properties(_ source: CGImageSource) -> [CFString: Any] {
        CGImageSourceCopyPropertiesAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), nil)
            as? [CFString: Any] ?? [:]
    }
    public static func info(_ url: URL, allowRaw: Bool = false) throws -> ImageInfo {
        let src = try source(url)
        guard let identifier = CGImageSourceGetType(src) as String? else { throw StudioError("无法识别文件。") }
        let format: String
        switch identifier {
        case "public.jpeg": format = "JPEG"
        case "public.heic", "public.heif", "public.heics": format = "HEIF"
        case "public.png": format = "PNG"
        default:
            guard allowRaw, RawDeveloper.isNEF(identifier) else {
                throw StudioError("无法识别此格式，请选用 JPEG、HEIF、PNG 或适用的 NEF。")
            }
            format = "NEF"
        }
        let props = properties(src)
        let size: PixelSize
        if format == "NEF" {
            let extent = try RawDeveloper.develop(url, source: src, exposure: 0).extent.integral
            guard let pixels = PixelSize(width: Int(extent.width), height: Int(extent.height)) else {
                throw StudioError("无法确定 RAW 尺寸。")
            }
            size = pixels
        } else {
            guard let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int,
                let input = PixelSize(width: w, height: h), input.pixelCount <= 160_000_000, max(w,h) <= 65535,
                let oriented = orientedSize(of: input, exifOrientation: props[kCGImagePropertyOrientation] as? Int ?? 1)
                else { throw StudioError("照片尺寸或方向异常，请选择其他文件。") }
            size = oriented
        }
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        var values = [String]()
        if let f = exif[kCGImagePropertyExifFocalLength] as? Double { values.append(String(format:"%.0f mm", f)) }
        if let n = exif[kCGImagePropertyExifFNumber] as? Double { values.append(String(format:"ƒ/%.1f", n)) }
        if let s = exif[kCGImagePropertyExifExposureTime] as? Double, s > 0 {
            values.append(s < 1 ? String(format:"1/%.0f s", 1/s) : String(format:"%.1f s", s))
        }
        if let iso = (exif[kCGImagePropertyExifISOSpeedRatings] as? [NSNumber])?.first {
            values.append("ISO \(iso)")
        }
        return ImageInfo(width: size.width, height: size.height, format: format,
            profile: format == "NEF" ? "系统 RAW 显影 · sRGB · 实拍待核对" : props[kCGImagePropertyProfileName] as? String ?? "未标记",
            camera: tiff[kCGImagePropertyTIFFModel] as? String ?? "",
            lens: exif[kCGImagePropertyExifLensModel] as? String ?? "",
            exposure: values.joined(separator:"   "), date: exif[kCGImagePropertyExifDateTimeOriginal] as? String ?? "")
    }

    /// A camera preview is never a source for export or the local asset index.
    public static func cameraThumbnail(_ bytes: Data) -> CGImage? {
        guard bytes.count <= 2_097_152, let source = CGImageSourceCreateWithData(bytes as CFData, nil),
              CGImageSourceGetType(source) as String? == "public.jpeg",
              CGImageSourceGetStatus(source) == .statusComplete else { return nil }
        let options: [CFString:Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 384,
            kCGImageSourceShouldCacheImmediately: true]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    public static func decode(_ url: URL, limit: Int, rawExposure: Double = 0) throws -> CGImage {
        let src = try source(url)
        if let id = CGImageSourceGetType(src) as String?, UTType(id)?.conforms(to: .rawImage) == true {
            return try RawDeveloper.render(url, source: src, limit: limit, exposure: rawExposure)
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, limit),
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(src, CGImageSourceGetPrimaryImageIndex(src),
                                                                options as CFDictionary) else {
            throw StudioError("解码失败，请检查照片是否完整。")
        }
        let profile = (image.colorSpace?.name as String? ?? "").uppercased()
        if profile.contains("HLG") || profile.contains("PQ") || profile.contains("2100") {
            let ci = CIImage(cgImage: image, options: [.toneMapHDRtoSDR: true])
            let context = CIContext(options: [
                .workingColorSpace: CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!,
                .workingFormat: CIFormat.RGBAh.rawValue
            ])
            guard let sdr = context.createCGImage(ci, from: ci.extent, format: .RGBA8,
                                   colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!) else {
                throw StudioError("无法转换 HDR 照片。")
            }
            return sdr
        }
        return image
    }

    private static func safeProperties(_ url: URL) throws -> [CFString: Any] {
        let input = properties(try source(url))
        let exif = input[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        let tiff = input[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        let allowed = [kCGImagePropertyExifLensModel, kCGImagePropertyExifExposureTime,
                       kCGImagePropertyExifDateTimeOriginal, kCGImagePropertyExifFNumber,
                       kCGImagePropertyExifISOSpeedRatings, kCGImagePropertyExifFocalLength]
        return [kCGImagePropertyExifDictionary: exif.filter { allowed.contains($0.key) },
                kCGImagePropertyTIFFDictionary: tiff.filter { $0.key == kCGImagePropertyTIFFModel }]
    }

    public static func write(_ image: CGImage, to url: URL, jpegQuality: Int?, metadataFrom original: URL?) throws {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: url.path) else { throw StudioError("该文件已存在，请另存为新文件。") }
        let staging = url.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: staging) }
        let type = jpegQuality == nil ? UTType.png : UTType.jpeg
        guard let dst = CGImageDestinationCreateWithURL(staging as CFURL, type.identifier as CFString, 1, nil)
            else { throw StudioError("无法创建文件，请检查可用空间。") }
        var props = try original.map(safeProperties) ?? [:]
        props[kCGImagePropertyOrientation] = 1
        if let quality = jpegQuality { props[kCGImageDestinationLossyCompressionQuality] = Double(quality)/100 }
        CGImageDestinationAddImage(dst, image, props as CFDictionary)
        guard CGImageDestinationFinalize(dst) else { throw StudioError("写入失败，请检查可用空间并重试。") }
        let saved = try info(staging)
        guard saved.width == image.width, saved.height == image.height,
              saved.format == (jpegQuality == nil ? "PNG" : "JPEG") else { throw StudioError("成片校验未通过。") }
        _ = try decode(staging, limit: 64)
        try fm.moveItem(at: staging, to: url)
    }
}
#endif
