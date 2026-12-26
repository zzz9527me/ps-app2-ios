#if canImport(CoreImage)
import Foundation
import Testing
import ImageCore
import PhotoDomain

@Test func fitKeepsGeometryAndNeverDropsImpossibleLayers() throws {
    var frame = Frame()
    frame.setThickness(800, on: .bottom)
    var text = Mark(kind: .text, body: "Studio")
    text.size = 15
    text.x = 35
    text.approved = true
    var icon = Mark(kind: .icon, body: "★")
    icon.size = 12
    icon.x = 80
    frame.layers = [text, icon]
    for (w,h) in [(1600,900),(800,1200),(1000,1000),(2400,800)] {
        let fit = try Studio.fitted(frame, width: w, height: h)
        let layout = fit.layout(w,h)
        #expect(layout.photo.size == CGSize(width: w, height: h))
        #expect(fit.layers.map(\.id) == [text.id,icon.id])
        #expect(fit.layers.map(\.x) == [35,80])
        #expect(fit.layers.allSatisfy { !$0.approved && $0.side == .bottom })
        #expect(Studio.issues(fit, layout: layout).isEmpty)
        #expect(fit.layers[1].size < icon.size)
    }
    frame.layers[1].x = 0
    let impossible = try Studio.fitted(frame, width: 800, height: 1200)
    #expect(impossible.layers[1] == frame.layers[1])
    #expect(Studio.issues(impossible, layout: impossible.layout(800,1200))[icon.id] != nil)
    #expect(frame.layers[0].approved)
}

@Test func stylesAndOrderingAreIndependentEdits() {
    var frame = Frame()
    let a = Mark(kind: .text, body: "光 · 影")
    let b = Mark(kind: .icon, body: "◆")
    let c = Mark(kind: .text, body: "Z")
    frame.layers = [a,b,c]
    for style in LetterStyle.allCases {
        var copy = a
        style.apply(to: &copy)
        #expect(copy.body == a.body && copy.id == a.id)
    }
    var history = Timeline(frame)
    frame.moveLayer(c.id, .front)
    history.commit(frame)
    #expect(!history.canUndo)
    frame.moveLayer(c.id, .back)
    history.commit(frame)
    #expect(frame.layers == [c,a,b])
    frame.moveLayer(a.id, .up)
    #expect(frame.layers == [c,b,a])
    frame.moveLayer(a.id, .down)
    #expect(frame.layers == [c,a,b])
    history.undo()
    #expect(history.value.layers == [a,b,c])
    history.redo()
    #expect(history.value.layers == [c,a,b])
}
#endif
