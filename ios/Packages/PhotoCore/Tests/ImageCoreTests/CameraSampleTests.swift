import Foundation
import PhotoDomain
import Testing
#if canImport(CoreImage)
import ImageCore
import ImageIO
import CoreImage
import CryptoKit
#endif

@Test(.enabled(if: ProcessInfo.processInfo.environment["NIKON_TRIAL_SAMPLES"] != nil))
func independentCameraSamples() throws {
    let path = try #require(ProcessInfo.processInfo.environment["NIKON_TRIAL_SAMPLES"])
    let root = URL(fileURLWithPath: path, isDirectory: true)
    for name in ["vanilla", "tonecurve-noop"] {
        let url = root.appendingPathComponent(name + ".NP3")
        guard FileManager.default.fileExists(atPath: url.path) else { print("SAMPLE missing \(name)"); continue }
        let original = try Data(contentsOf: url)
        let control = try ControlFile(data: original)
        #expect(control.name == name)
        #expect(control.bytes == original)
        print("SAMPLE NP3 \(name) \(original.count) bytes")
    }
    #if canImport(CoreImage)
    for name in ["lossless", "he-star", "he"] {
        let url = root.appendingPathComponent(name + ".NEF")
        guard FileManager.default.fileExists(atPath: url.path) else { print("SAMPLE missing \(name)"); continue }
        try autoreleasepool {
            let original = SHA256.hash(data: try Data(contentsOf: url))
            let src = try #require(CGImageSourceCreateWithURL(url as CFURL,nil))
            let type = CGImageSourceGetType(src) as String? ?? "unknown"
            let system = CIRAWFilter(imageURL: url)
            print("SAMPLE NEF \(name) \(type) system \(String(describing: system?.outputImage?.extent))")
            #expect(throws: StudioError.self) { try Studio.info(url) }
            guard system?.outputImage != nil else {
                #expect(throws: StudioError.self) { try Studio.info(url, allowRaw: true) }
                print("SAMPLE NEF \(name) rejected by system")
                return
            }
            let info = try Studio.info(url, allowRaw: true)
            #expect(info.format == "NEF")
            #expect(info.width >= 5500 && info.height >= 3600)
            let normal = try Studio.decode(url,limit: 960)
            let minus = try Studio.decode(url,limit: 960,rawExposure: -1)
            let a = try #require(normal.dataProvider?.data as Data?)
            let b = try #require(minus.dataProvider?.data as Data?)
            #expect(a != b)
            let before = a.reduce(0) { $0 + Int($1) }
            let after = b.reduce(0) { $0 + Int($1) }
            #expect(before > after)
            let full = try Studio.decode(url,limit: info.width)
            #expect(full.width == info.width && full.height == info.height)
            let output = root.appendingPathComponent("\(UUID()).jpg")
            defer { try? FileManager.default.removeItem(at: output) }
            try Studio.write(full,to: output,jpegQuality: 92,metadataFrom: url)
            let readback = try Studio.info(output)
            #expect(readback.format == "JPEG" && readback.dimensions == info.dimensions)
            #expect(try SHA256.hash(data: Data(contentsOf: url)) == original)
            print("SAMPLE NEF \(name) \(info.camera) \(info.dimensions) RAW EV and export checked")
        }
    }
    #endif
}
