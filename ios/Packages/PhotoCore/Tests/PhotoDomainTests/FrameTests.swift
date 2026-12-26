import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Testing
import PhotoDomain

@Test func outsideFrameAndRounding() {
    var frame = Frame()
    for edge in EdgeSide.allCases { frame.setThickness(200, on: edge) }
    frame.setThickness(100, on: .top)
    frame.setThickness(300, on: .bottom)
    let layout = frame.layout(6000, 4000)
    #expect(layout.canvas.size == CGSize(width: 6160, height: 4160))
    #expect(layout.photo == CGRect(x: 80, y: 40, width: 6000, height: 4000))
    #expect(layout.band(.top).width == 6160)
    #expect(layout.band(.right).height == 4000)
    frame.linked = true
    frame[.left].enabled = false
    frame[.left].transparent = true
    frame.setThickness(500, on: .top)
    #expect(frame.layout(6000, 4000).canvas.width == 6200)
    frame[.left].enabled = true
    #expect(frame.layout(6000, 4000).canvas.size == CGSize(width: 6400, height: 4400))
    #expect(frame[.left].transparent)
    #expect(frame.layout(30, 80).photo.minX == 2)
}

@Test func designSnapshotsAreIndependent() throws {
    var h = Timeline(Frame())
    var changed = h.value
    changed.layers.append(Mark(kind: .text, body: "日落\nLake"))
    h.commit(changed)
    h.undo()
    #expect(h.value.layers.isEmpty)
    h.redo()
    #expect(h.value.layers.count == 1)
    let json = try JSONEncoder().encode(h.value)
    #expect(try JSONDecoder().decode(Frame.self, from: json) == changed)
    h.undo()
    h.commit(.bare)
    #expect(!h.canRedo)
    #expect(h.value.layout(60, 40).canvas.size == CGSize(width: 60, height: 40))
}

@Test func rejectInvalidNotesAndColors() throws {
    var note = Recipe()
    #expect(!note.valid)
    note.name = "  天空  "
    note.favorite = true
    #expect(try Recipe.read(note.exchange()).name == "天空")
    #expect(try !Recipe.read(note.exchange()).favorite)
    note.temperature = 1000000
    #expect(throws: (any Error).self) { try Recipe.read(note.exchange()) }
    #expect(validHex("#ab02FE") == "AB02FE")
    #expect(validHex("00000x") == nil)
}

@Test func resetStartsAtZeroAndRejectsInvalidSteps() {
    var frame = Frame()
    #expect(frame.layout(1200, 800).canvas.size == CGSize(width: 1200, height: 800))
    frame.setThickness(100, on: .bottom)
    let before = frame
    for invalid in [-1, 37, 5010, Int.max] {
        frame.setThickness(invalid, on: .bottom)
        #expect(frame == before)
    }
}
