import Foundation
import Testing
import PhotoDomain

@Test func oldFramesDoNotAcquireEffectsAndHistoryIsReversible() throws {
    var old = Frame()
    old.setThickness(840, on: .left)
    old[.top].transparent = true
    let encoder = JSONEncoder()
    let data = try encoder.encode(old)
    let json = String(decoding: data, as: UTF8.self)
    #expect(!json.contains("backdrop") && !json.contains("trim"))
    var edit = try JSONDecoder().decode(Frame.self, from: data)
    #expect(edit == old)
    var history = Timeline(edit)
    edit.usePhotoBackground(true)
    #expect(edit[.top].transparent && edit[.left].thickness == 840)
    #expect(edit.layout(1200, 800).canvas == old.layout(1200, 800).canvas)
    edit.backdrop?.light = -21
    edit.backdrop?.strength = 85
    edit.trim = .lift
    edit.layers = CameraEmblem.allCases.map { Mark(kind: .icon, body: $0.rawValue) }
    #expect(Set(edit.layers.map(\.displayName)).count == 8)
    #expect(Mark(kind: .text, body: "camera.nikon").emblem == nil)
    #expect(try JSONDecoder().decode(Frame.self, from: encoder.encode(edit)) == edit)
    history.commit(edit)
    history.undo()
    #expect(history.value == old)
    history.redo()
    #expect(history.value == edit)
    edit.usePhotoBackground(false)
    #expect(edit.backdrop == nil && edit.trim == .lift)
}

@Test func allCollectionIdentifiersRoundTrip() throws {
    let items = FrameMotif.allCases
    #expect(items.count == 50)
    #expect(Set(items.map { $0.catalog.name }).count == 50)
    #expect(Set(items.map { $0.catalog.group }).count == 10)
    for item in items {
        var current = Frame()
        current.motif = item
        let blob = try JSONEncoder().encode(current)
        #expect(try JSONDecoder().decode(Frame.self, from: blob) == current)
    }
}

@Test func emptyFrameGainsVisiblePhotoEdges() {
    for start in [Frame(), Frame.bare] {
        var frame = start
        frame.usePhotoBackground(true)
        #expect(frame.linked)
        #expect(frame.layout(1000, 800).canvas.size == CGSize(width: 1192, height: 992))
        for edge in EdgeSide.allCases { #expect(frame[edge].enabled && !frame[edge].transparent) }
    }
}
