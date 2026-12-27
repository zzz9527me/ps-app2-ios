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

@Test func photoCornersScaleAndRestoreWithoutChangingLayout() throws {
    var frame = Frame()
    frame.setThickness(800, on: .left)
    let legacy = try JSONEncoder().encode(frame)
    #expect(!String(decoding: legacy, as: UTF8.self).contains("cornerTenths"))
    let old = try JSONDecoder().decode(Frame.self, from: legacy)
    #expect(old.photoCornerPercent == 0)
    let plain = frame.layout(3000, 2000)
    var history = Timeline(old)
    frame.photoCornerPercent = 12.34
    history.commit(frame)
    let saved = try JSONEncoder().encode(frame.templateSnapshot)
    let decoded = try JSONDecoder().decode(Frame.self, from: saved)
    #expect(decoded.photoCornerPercent == 12.3)
    #expect(decoded.layout(3000, 2000).photoRadius == 246)
    #expect(decoded.layout(1000, 2000).photoRadius == 123)
    #expect(decoded.layout(3000, 2000).canvas == plain.canvas)
    #expect(decoded.layout(3000, 2000).photo == plain.photo)
    frame.photoCornerPercent = 51
    #expect(frame.layout(500, 500).photoRadius == 250)
    history.commit(frame)
    history.undo()
    #expect(history.value == decoded)
    history.undo()
    #expect(history.value == old)
    history.redo()
    #expect(history.value == decoded)
    frame.photoCornerPercent = -1
    #expect(frame == old)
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
