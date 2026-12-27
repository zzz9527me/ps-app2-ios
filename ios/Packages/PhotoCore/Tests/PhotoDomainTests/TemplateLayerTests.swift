import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Testing
import PhotoDomain

@Test func templateLayerPreservesLegacyTextAndRoundTripsBindings() throws {
    let legacy = Mark(kind: .text, body: "NIKON Z 8")
    let oldData = try JSONEncoder().encode(legacy)
    let json = try #require(String(data: oldData, encoding: .utf8))
    #expect(!json.contains("photoField") && !json.contains("bandPosition"))
    let restored = try JSONDecoder().decode(Mark.self, from: oldData)
    #expect(restored == legacy)
    var field = Mark(kind: .text, body: legacy.body)
    field.photoField = .camera
    field.bandPosition = .bottomRight
    field.editText(legacy.body)
    #expect(field.photoField == .camera)
    var frame = Frame()
    frame.layers = [restored, field]
    frame.rawExposure = 1
    let encoded = try JSONEncoder().encode(frame.templateSnapshot)
    let template = try JSONDecoder().decode(Frame.self, from: encoded)
    #expect(template.rawExposure == nil)
    #expect(template.layers[0] == legacy)
    #expect(template.layers[1].body.isEmpty)
    #expect(template.layers[1].photoField == .camera)
    #expect(template.layers[1].bandPosition == .bottomRight)
    #expect(frame.layers[1].body == legacy.body)
    field.editText("手写签名")
    #expect(field.photoField == nil && field.bandPosition == .bottomRight)
}

@Test func bandPositionRespectsEveryEdgeAndKeepsManualCoordinates() {
    var frame = Frame()
    frame.linked = true
    frame.setThickness(2000, on: .bottom)
    var mark = Mark(kind: .text, body: "Z")
    mark.x = 25
    mark.y = 30
    for layout in [frame.layout(6000, 4000), frame.layout(4000, 6000)] {
        for side in EdgeSide.allCases {
            mark.side = side
            let band = layout.band(side)
            let size = CGSize(width: 400, height: 200)
            for position in BandPosition.allCases {
                mark.bandPosition = position
                let point = layout.center(mark, rotatedSize: size)
                let box = CGRect(x: point.x - 200, y: point.y - 100, width: 400, height: 200)
                #expect(band.insetBy(dx: 80, dy: 80).contains(box))
                if position == .left { #expect(box.minX == band.minX + 80) }
                if position == .center { #expect(point == CGPoint(x: band.midX, y: band.midY)) }
                if position == .right { #expect(box.maxX == band.maxX - 80) }
                if position == .topRight { #expect(box.minY == band.minY + 80 && box.maxX == band.maxX - 80) }
            }
            mark.bandPosition = nil
            let manual = layout.center(mark, rotatedSize: size)
            #expect(manual.x == band.minX + band.width / 4)
            #expect(manual.y == band.minY + band.height * 0.3)
        }
    }
}
