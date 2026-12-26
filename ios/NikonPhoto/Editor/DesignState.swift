import SwiftUI
import PhotoDomain
import ImageCore

struct Preview: Sendable {
    let image: CGImage
    let rectangles: [UUID: CGRect]
    let conflicts: [UUID: String]
}
actor Painter {
    let shot: Shot
    private var sample: CGImage?
    init(_ shot: Shot) { self.shot = shot }
    func draw(_ frame: Frame, background: String? = nil, maxPixels: Int = 1600) throws -> Preview {
        try Task.checkCancellation()
        let layout = frame.layout(shot.info.width, shot.info.height)
        if sample == nil { sample = try Studio.decode(shot.original, limit: 2000) }
        guard let sample else { throw StudioError("无法加载照片。") }
        let w = max(1, Int(min(1, CGFloat(maxPixels)/max(layout.canvas.width, layout.canvas.height)) * layout.canvas.width))
        let image = try Studio.render(sample, layout: layout, frame: frame, width: w, background: background)
        let boxes = Dictionary(uniqueKeysWithValues: frame.layers.map { ($0.id, Studio.bounds($0, layout: layout)) })
        return Preview(image: image, rectangles: boxes, conflicts: Studio.issues(frame, layout: layout))
    }
    func export(_ frame: Frame, options: OutputOptions) throws -> URL {
        let layout = frame.layout(shot.info.width, shot.info.height)
        guard Studio.issues(frame, layout: layout).isEmpty else { throw StudioError("请先处理图层冲突。") }
        guard options.width <= Int(layout.canvas.width), options.width > 0,
              options.width * layout.height(for: options.width) <= 65_000_000 else {
            throw StudioError("画布过大，请降低尺寸后重试。")
        }
        let scale = Double(options.width)/layout.canvas.width
        let limit = Int(ceil(Double(max(shot.info.width,shot.info.height))*scale))
        let source = try Studio.decode(shot.original, limit: limit)
        try Task.checkCancellation()
        let image = try Studio.render(source, layout: layout, frame: frame, width: options.width,
                                      background: options.background)
        let ext = options.jpeg ? "jpg" : "png"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Frame-\(UUID()).\(ext)")
        try Task.checkCancellation()
        try Studio.write(image, to: url, jpegQuality: options.jpeg ? options.quality : nil,
                         metadataFrom: options.exif ? shot.original : nil)
        return url
    }
}

@MainActor @Observable final class Draft {
    let shot: Shot
    let painter: Painter
    var history: Timeline<Frame>
    var frame: Frame
    var baseline: Frame
    var selected: UUID?
    var side: EdgeSide = .bottom
    var tool = 0
    var project: Design?
    var pending: Design?
    var beforeTemplate: Timeline<Frame>?
    var preview: Preview?
    var rendered: Frame?
    var error: String?
    var editing = false
    var dirty: Bool { frame != baseline || (project == nil && baseline != Frame()) }
    var layout: PhotoDomain.Layout { frame.layout(shot.info.width, shot.info.height) }
    var mark: Mark? { frame.layers.first { $0.id == selected } }
    var ready: Bool { rendered == frame && preview?.conflicts.isEmpty == true }
    init(_ session: Session) {
        shot = session.shot
        painter = Painter(shot)
        project = session.design
        frame = session.initial
        history = Timeline(session.initial)
        baseline = session.initial
    }
    func change(_ edit: (inout Frame) -> Void, resetApproval: Bool = true) {
        var next = frame
        edit(&next)
        guard next != frame else { return }
        if resetApproval {
            let prior = frame.layout(shot.info.width, shot.info.height)
            let after = next.layout(shot.info.width, shot.info.height)
            let moved = prior.canvas != after.canvas || prior.photo != after.photo
            for i in next.layers.indices where next.layers[i].approved {
                if moved || !frame.layers.contains(next.layers[i]) { next.layers[i].approved = false }
            }
        }
        frame = next
        if !editing { history.commit(next) }
    }
    func editingChanged(_ value: Bool) {
        editing = value
        if !value { history.commit(frame) }
    }
    func undo(_ redo: Bool = false) {
        editingChanged(false)
        if redo { history.redo() } else { history.undo() }
        frame = history.value
        if mark == nil { selected = nil }
    }
    func select(_ id: UUID?) {
        selected = id
        if let mark { side = mark.side; tool = mark.kind == .text ? 1 : 2 }
    }
    func add(_ kind: Mark.Kind, body: String) {
        var layer = Mark(kind: kind, body: body)
        layer.side = side
        let band = layout.band(side)
        if !band.isEmpty {
            let available = min(band.width, band.height) / layout.short * 100
            layer.size = max(0.5, min(kind == .text ? 4.5 : 6.0, available * 0.70))
        }
        if side == .left || side == .right { layer.rotation = side == .left ? -90 : 90 }
        if frame[side].hex == "16171A" { layer.hex = "FFFFFF" }
        change { frame in
            if band.isEmpty {
                frame[side].enabled = true
                if frame[side].thickness == 0 { frame.setThickness(1300, on: side) }
            }
            frame.layers.append(layer)
        }
        select(layer.id)
    }
    func modify(_ edit: (inout Mark) -> Void) {
        guard let i = frame.layers.firstIndex(where: { $0.id == selected }) else { return }
        change { edit(&$0.layers[i]) }
    }
    func binding<T>(_ key: WritableKeyPath<Mark, T>, _ fallback: T) -> Binding<T> {
        Binding(get: { self.mark?[keyPath: key] ?? fallback }, set: { value in self.modify { $0[keyPath: key] = value } })
    }
    func band<T>(_ key: WritableKeyPath<Band, T>) -> Binding<T> {
        let edge = side
        return Binding(get: { self.frame[edge][keyPath: key] }, set: { v in self.change { $0[edge][keyPath: key] = v } })
    }
    func apply(_ design: Design) {
        beforeTemplate = history
        pending = design
        selected = nil
        var copy = design.frame
        for i in copy.layers.indices { copy.layers[i].approved = false }
        history = Timeline(copy)
        frame = copy
        tool = 0
    }
    func cancelTemplate() {
        if let previous = beforeTemplate { history = previous; frame = previous.value }
        beforeTemplate = nil
        pending = nil
        selected = nil
    }
    func draw() async {
        let current = frame
        do {
            try await Task.sleep(for: .milliseconds(20))
            let output = try await painter.draw(current)
            guard !Task.isCancelled, frame == current else { return }
            preview = output
            rendered = current
        } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
    }
}
