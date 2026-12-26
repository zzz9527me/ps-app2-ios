#if canImport(CoreImage)
import Testing
import CoreGraphics
import Foundation
import ImageIO
import ImageCore
import PhotoDomain

@Test func canvasPixelsAndFileRoundTrip() throws {
    let ctx = try #require(CGContext(data: nil, width: 300, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    ctx.setFillColor(red: 0, green: 1, blue: 0, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: 300, height: 200))
    let image = try #require(ctx.makeImage())
    var frame = Frame()
    frame.linked = true
    frame.setThickness(500, on: .left)
    frame[.top].transparent = true
    frame[.bottom].hex = "FF0000"
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let png = root.appendingPathComponent("test.png")
    let jpeg = root.appendingPathComponent("test.jpg")
    let render = try Studio.render(image, layout: frame.layout(300, 200), frame: frame, width: 320)
    #expect(render.height == 220)
    let bytes = try #require(render.dataProvider?.data)
    let pixels = try #require(CFDataGetBytePtr(bytes))
    #expect(pixels[3] == 0)
    #expect(pixels[100 * render.bytesPerRow + 100 * 4 + 1] > 245)
    #expect(pixels[215 * render.bytesPerRow] > 245)
    try Studio.write(render, to: png, jpegQuality: nil, metadataFrom: nil)
    try Studio.write(render, to: jpeg, jpegQuality: 90, metadataFrom: nil)
    #expect(try Studio.decode(png, limit: 500).width == 320)
    #expect(try Studio.info(jpeg).height == 220)
    #expect(throws: (any Error).self) { try Studio.write(render, to: png, jpegQuality: nil, metadataFrom: nil) }
}

@Test func marksCannotEscape() {
    var frame = Frame()
    var icon = Mark(kind: .icon, body: "★")
    icon.size = 48
    frame.layers = [icon]
    #expect(!Studio.issues(frame, layout: frame.layout(600, 400)).isEmpty)
    icon.size = 3
    frame.layers = [icon]
    #expect(Studio.issues(frame, layout: frame.layout(600, 400)).isEmpty)
}
#endif
