#if canImport(CoreImage)
import Testing
import CoreGraphics
import Foundation
import ImageCore
import PhotoDomain

private func splitPhoto() throws -> CGImage {
    let context = try #require(CGContext(data: nil, width: 400, height: 300, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 200, height: 300))
    context.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
    context.fill(CGRect(x: 200, y: 0, width: 200, height: 300))
    return try #require(context.makeImage())
}

private func sample(_ image: CGImage, _ x: Int, _ y: Int) throws -> [Int] {
    let bytes = try #require(image.dataProvider?.data)
    let p = try #require(CFDataGetBytePtr(bytes))
    return (0..<4).map { Int(p[y * image.bytesPerRow + x * 4 + $0]) }
}

@Test func bandAlignmentMovesRenderedInkAtBothResolutions() throws {
    let source = try splitPhoto()
    var frame = Frame()
    frame.setThickness(2000, on: .bottom)
    frame[.bottom].hex = "FFFFFF"
    let layout = frame.layout(400, 300)
    var mark = Mark(kind: .icon, body: CameraEmblem.nikon.rawValue)
    mark.hex = "000000"
    mark.size = 7
    for position in [BandPosition.left, .center, .right] {
        mark.bandPosition = position
        frame.layers = [mark]
        let rect = Studio.bounds(mark, layout: layout)
        for scale in [1, 2] {
            let image = try Studio.render(source, layout: layout, frame: frame, width: 400 / scale)
            let data = try #require(image.dataProvider?.data)
            let ptr = try #require(CFDataGetBytePtr(data))
            var ink = 0, outside = 0
            for y in (300 / scale)..<image.height {
                for x in 0..<image.width where ptr[y * image.bytesPerRow + x * 4] < 140 {
                    ink += 1
                    let point = CGPoint(x: x * scale, y: y * scale)
                    if !rect.insetBy(dx: -3, dy: -3).contains(point) { outside += 1 }
                }
            }
            #expect(ink > 25)
            #expect(outside == 0)
        }
    }
}

@Test func fullImageBlurAndCleanForeground() throws {
    var frame = Frame()
    frame.usePhotoBackground(true)
    frame.setThickness(2000, on: .top)
    frame[.bottom].transparent = true
    let layout = frame.layout(400, 300)
    let source = try splitPhoto()
    func draw(_ width: Int) throws -> CGImage {
        try Studio.render(source, layout: layout, frame: frame, width: width)
    }
    let full = try draw(520)
    let thumb = try draw(260)
    let sharpLeft = try sample(full, 259, 200)
    let sharpRight = try sample(full, 260, 200)
    #expect(sharpLeft == [255, 0, 0, 255] && sharpRight == [0, 0, 255, 255])
    #expect(try sample(full, 260, 400)[3] == 0)
    #expect(try sample(full, 0, 0)[3] == 255)
    #expect(try sample(full, 515, 130)[2] > 245)
    let blended = try sample(full, 250, 24)
    #expect(blended[0] > 100 && blended[2] > 60 && blended[3] == 255)
    let preview = try sample(thumb, 125, 12)
    #expect(abs(blended[2] - preview[2]) < 18)
    frame.backdrop?.strength = 3
    let faint = try draw(520)
    #expect(try sample(faint, 250, 24)[2] < 10)
    frame.backdrop?.light = -70
    let dark = try draw(520)
    #expect(try sample(dark, 20, 20)[0] < 100)
    #expect(try sample(dark, 259, 200) == sharpLeft)
    for trim in FrameTrim.allCases {
        frame.trim = trim
        let decorated = try draw(520)
        #expect(try sample(decorated, 259, 200) == sharpLeft)
        #expect(try sample(decorated, 260, 410)[3] == 0)
    }
}

@Test func collectionArtIsClippedAndPaletteUsesCurrentPhoto() throws {
    var frame = Frame()
    frame.linked = true
    frame.setThickness(1800, on: .bottom)
    frame[.top].transparent = true
    let source = try splitPhoto()
    let layout = frame.layout(400, 300)
    let width = Int(layout.canvas.width)
    for item in FrameMotif.allCases {
        frame.motif = item
        let render = try Studio.render(source, layout: layout, frame: frame, width: width)
        #expect(try sample(render, 6, 6)[3] == 0)
        #expect(try sample(render, 120, 120) == [255,0,0,255])
        #expect(try sample(render, 380, 120) == [0,0,255,255])
    }
    frame.motif = .dots
    let chips = try Studio.render(source, layout: layout, frame: frame, width: width)
    let left = try sample(chips, width/2-66, 381)
    let right = try sample(chips, width/2+66, 381)
    #expect(left[2] > 240 && left[0] < 15)
    #expect(right[0] > 240 && right[2] < 15)
    let green = try #require(CGContext(data: nil, width: 24, height: 24, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    green.setFillColor(red: 0,green: 1,blue: 0,alpha: 1)
    green.fill(CGRect(x: 0,y: 0,width: 24,height: 24))
    let other = try #require(green.makeImage())
    let recolored = try Studio.render(other, layout: layout, frame: frame, width: width)
    #expect(try sample(recolored, width/2-66, 381)[1] > 245)
}

@Test func cameraEmblemsHaveRealInkAndRotatedBounds() throws {
    let source = try splitPhoto()
    var frame = Frame()
    frame.linked = true
    frame.setThickness(2000, on: .bottom)
    let layout = frame.layout(400, 300)
    for item in CameraEmblem.allCases {
        let preview = try #require(Studio.emblemPreview(item))
        #expect(preview.width > 2 * preview.height)
        var mark = Mark(kind: .icon, body: item.rawValue)
        mark.size = 10
        frame.layers = [mark]
        let image = try Studio.render(source, layout: layout, frame: frame, width: 520)
        let data = try #require(image.dataProvider?.data)
        let ptr = try #require(CFDataGetBytePtr(data))
        var ink = 0
        for y in 375..<405 {
            for x in 170..<350 where ptr[y * image.bytesPerRow + x * 4] < 140 { ink += 1 }
        }
        #expect(ink > 100)
        mark.rotation = -90
        mark.side = .left
        frame.layers = [mark]
        #expect(Studio.issues(frame, layout: layout).isEmpty)
        let box = Studio.bounds(mark, layout: layout)
        #expect(abs(box.width - 30) < 0.01 && box.height > 100)
        frame.layers[0].size = 30
        #expect(Studio.issues(frame, layout: layout)[mark.id] != nil)
    }
}
#endif
