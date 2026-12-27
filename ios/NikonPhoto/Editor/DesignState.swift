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
    private var exposure: Double?
    private var backdrop = PreviewBackdropCache()
    init(_ shot: Shot) { self.shot = shot }
    func draw(_ frame: Frame, background: String? = nil, maxPixels: Int = 1600,
              interactive: Bool = false) throws -> Preview {
        try Task.checkCancellation()
        let layout = frame.layout(shot.info.width, shot.info.height)
        if sample == nil || exposure != frame.rawExposure {
            sample = try Studio.decode(shot.original, limit: 2000, rawExposure: frame.rawExposure ?? 0)
            exposure = frame.rawExposure
            backdrop = PreviewBackdropCache()
        }
        guard let sample else { throw StudioError("无法加载照片。") }
        try Task.checkCancellation()
        let limit = interactive ? min(maxPixels, 800) : maxPixels
        let w = max(1, Int(min(1, CGFloat(limit)/max(layout.canvas.width, layout.canvas.height)) * layout.canvas.width))
        let image = try Studio.render(sample, layout: layout, frame: frame, width: w, background: background,
                                      previewCache: backdrop, interactive: interactive)
        try Task.checkCancellation()
        let boxes = Dictionary(uniqueKeysWithValues: frame.layers.filter { !$0.isMissingPhotoInfo }
            .map { ($0.id, Studio.bounds($0, layout: layout)) })
        return Preview(image: image, rectangles: boxes, conflicts: Studio.issues(frame, layout: layout))
    }
    func fit(_ frame: Frame) throws -> Frame {
        try Studio.fitted(frame, width: shot.info.width, height: shot.info.height)
    }
    func export(_ frame: Frame, options: OutputOptions) throws -> URL {
        let layout = frame.layout(shot.info.width, shot.info.height)
        guard Studio.issues(frame, layout: layout).isEmpty else { throw StudioError("请先处理图层冲突。") }
        guard options.fits(layout) else {
            throw StudioError("画布过大，请降低尺寸后重试。")
        }
        let scale = Double(options.width)/layout.canvas.width
        let limit = Int(ceil(Double(max(shot.info.width,shot.info.height))*scale))
        let source = try Studio.decode(shot.original, limit: limit, rawExposure: frame.rawExposure ?? 0)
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
    var key: UUID
    var revision: Int
    var changed = false
    var savedAt: Date?
    var saveError: String?
    var writing: Task<Void, Never>?
    var history: Timeline<Frame>
    var frame: Frame {
        didSet {
            exportAfterDraw = false
            previewChanges?.yield(())
        }
    }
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
    // One SwiftUI task per gesture. A new gesture can start before SwiftUI observes release.
    enum PreviewRequest: Equatable {
        case interactive(Int)
        case full(Frame)
    }
    private var gesture = 0
    private(set) var editing = false
    private var provisional = false
    @ObservationIgnored private var previewChanges: AsyncStream<Void>.Continuation?
    var previewRequest: PreviewRequest { editing ? .interactive(gesture) : .full(frame) }
    var dirty: Bool { frame != baseline || (project == nil && baseline != Frame()) }
    var layout: PhotoDomain.Layout { frame.layout(shot.info.width, shot.info.height) }
    var mark: Mark? { frame.layers.first { $0.id == selected } }
    // Keep the button stable between previews. Only a matching, valid render may open the sheet.
    private var exportAfterDraw = false
    var exporting = false
    var canRequestExport: Bool { pending == nil && rendered != nil && preview?.conflicts.isEmpty == true }
    var ready: Bool { !editing && !provisional && rendered == frame && preview?.conflicts.isEmpty == true }
    func requestExport() {
        NSLog("PREVIEW_TRACE export editing=\(editing) temporary=\(provisional) match=\(rendered == frame) ready=\(ready) valid=\(canRequestExport)")
        guard canRequestExport else { return }
        if ready { exporting = true }
        else { exportAfterDraw = true }
    }

    init(_ session: Session) {
        shot = session.shot
        painter = Painter(shot)
        project = session.design
        frame = session.initial
        history = Timeline(session.initial)
        baseline = session.design?.frame ?? (session.recovery == nil ? session.initial : Frame())
        changed = session.recovery != nil
        key = session.recovery?.id ?? session.design?.id ?? UUID()
        savedAt = session.recovery?.updated
        revision = session.recovery?.revision ?? 0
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
        if pending == nil { changed = true }
        frame = next
        if !editing { history.commit(next) }
    }
    func editingChanged(_ value: Bool) {
        guard value != editing else { return }
        NSLog("PREVIEW_TRACE editing=\(value) gesture=\(gesture)")
        editing = value
        if value {
            gesture += 1
        } else {
            previewChanges?.finish()
            previewChanges = nil
            history.commit(frame)
        }
    }
    func undo(_ redo: Bool = false) {
        editingChanged(false)
        if redo { history.redo() } else { history.undo() }
        if pending == nil { changed = true }
        frame = history.value
        if mark == nil { selected = nil }
    }
    func select(_ id: UUID?) {
        selected = id
        if let mark { side = mark.side; tool = mark.kind == .text ? 1 : 2 }
    }
    func add(_ kind: Mark.Kind, body: String, field: PhotoField? = nil) {
        var layer = Mark(kind: kind, body: body)
        if let field { layer.bind(field, info: shot.info, fileName: shot.name) }
        layer.side = side
        let neighbors = frame.layers.filter { $0.side == side && !$0.isMissingPhotoInfo }.map { freePosition($0) }
        if !neighbors.isEmpty {
            let horizontal = side == .top || side == .bottom
            let candidates = [15.0, 85.0, 50.0, 32.0, 68.0]
            if let space = candidates.first(where: { anchor in
                neighbors.allSatisfy { abs((horizontal ? $0.x : $0.y) - anchor) > 10 }
            }) {
                if horizontal { layer.x = space } else { layer.y = space }
            }
        }
        let band = layout.band(side)
        if !band.isEmpty {
            let available = min(band.width, band.height) / layout.short * 100
            layer.size = max(0.5, min(kind == .text ? 4.5 : 6.0, available * 0.70))
        }
        if side == .left || side == .right { layer.rotation = side == .left ? -90 : 90 }
        if let emblem = layer.emblem {
            let span = side == .left || side == .right ? layout.photo.height : layout.canvas.width
            let anchor = side == .left || side == .right ? layer.y : layer.x
            let capacity = 2 * min(anchor, 100-anchor) * span/layout.short / emblem.aspect
            layer.size = min(layer.size, emblem.isBadge ? 6 : 4.2, capacity * 0.92)
        }
        let n = Int(frame[side].hex, radix: 16) ?? 0
        let light = (n >> 16)*299 + (n >> 8 & 255)*587 + (n & 255)*114
        if (frame.backdrop.map { $0.light <= 0 } ?? (light < 135000)) {
            layer.hex = "FFFFFF"
        } else if layer.emblem == .canon {
            layer.hex = "C82028"
        }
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
    // Start a drag, copy or manual adjustment at the visible center, without typesetting on the UI thread.
    func freePosition(_ mark: Mark) -> Mark {
        guard mark.bandPosition != nil else { return mark }
        var copy = mark
        copy.bandPosition = nil
        if let box = preview?.rectangles[mark.id], let rendered {
            let band = rendered.layout(shot.info.width, shot.info.height).band(mark.side)
            if !band.isEmpty {
                copy.x = min(100, max(0, (box.midX - band.minX) / band.width * 100))
                copy.y = min(100, max(0, (box.midY - band.minY) / band.height * 100))
            }
        }
        return copy
    }
    func positionBinding(_ key: WritableKeyPath<Mark, Double>) -> Binding<Double> {
        Binding(get: {
            guard let mark = self.mark else { return 50 }
            return self.freePosition(mark)[keyPath: key]
        }, set: { value in
            self.modify {
                $0 = self.freePosition($0)
                $0[keyPath: key] = value
            }
        })
    }
    func binding<T>(_ key: WritableKeyPath<Mark, T>, _ fallback: T) -> Binding<T> {
        Binding(get: { self.mark?[keyPath: key] ?? fallback }, set: { value in self.modify { $0[keyPath: key] = value } })
    }
    func band<T>(_ key: WritableKeyPath<Band, T>) -> Binding<T> {
        let edge = side
        return Binding(get: { self.frame[edge][keyPath: key] }, set: { v in self.change { $0[edge][keyPath: key] = v } })
    }
    func schedule(_ library: Library, now: Bool = false) {
        guard pending == nil, changed, let vault = library.vault else { return }
        writing?.cancel()
        revision += 1
        let number = revision
        let id = key
        let snapshot = frame
        let name = project?.name ?? (shot.name as NSString).deletingPathExtension
        let needed = dirty
        writing = Task { [weak self] in
            do {
                if !now { try await Task.sleep(for: .milliseconds(800)) }
                try Task.checkCancellation()
                guard let self, self.key == id, self.revision == number else { return }
                let record = Recovery(id: id, source: self.shot.id, name: name, frame: snapshot, revision: number)
                if needed { try await vault.autosave(record) }
                else { try await vault.discard(id) }
                guard !Task.isCancelled, self.key == id, self.revision == number else { return }
                library.data.recoveries.removeAll { $0.id == id }
                if needed { library.data.recoveries.insert(record, at: 0) }
                self.savedAt = needed ? record.updated : nil
                self.saveError = nil
            } catch {
                if !Task.isCancelled { self?.saveError = "草稿保存失败，点按重试" }
            }
        }
    }
    func stopWriting() {
        writing?.cancel()
        writing = nil
        revision += 1
    }
    func didSave(_ record: Design) {
        key = record.id
        project = record
        baseline = record.frame
        pending = nil
        beforeTemplate = nil
        changed = false
        savedAt = nil
        saveError = nil
    }
    func apply(_ design: Design) {
        editingChanged(false)
        beforeTemplate = history
        pending = design
        selected = nil
        var copy = design.frame.applyingPhotoInfo(shot.info, fileName: shot.name)
        copy.rawExposure = frame.rawExposure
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
    func updatePreview() async {
        NSLog("PREVIEW_TRACE update editing=\(editing) temporary=\(provisional) match=\(rendered == frame) cancelled=\(Task.isCancelled)")
        defer { NSLog("PREVIEW_TRACE finished editing=\(editing) temporary=\(provisional) match=\(rendered == frame) cancelled=\(Task.isCancelled)") }
        guard !Task.isCancelled else { return }
        guard editing else {
            if !provisional, rendered == frame, !exportAfterDraw { return }
            await draw()
            return
        }

        // Keep only one wake-up while the painter is busy. A still finger does no work.
        let request = previewRequest
        let (changes, signal) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        previewChanges = signal
        defer { signal.finish() }
        signal.yield(())
        for await _ in changes {
            guard !Task.isCancelled, previewRequest == request else { return }
            guard rendered != frame else { continue }
            let next = ContinuousClock.now.advanced(by: .milliseconds(16))
            await draw()
            try? await Task.sleep(until: next, clock: .continuous)
        }
    }

    func draw() async {
        let current = frame
        let request = previewRequest
        let interactive = editing
        do {
            let output = try await painter.draw(current, interactive: interactive)
            // A completed intermediate image is useful within this drag only. Full renders
            // must match the current frame exactly, including after undo or release.
            guard !Task.isCancelled, previewRequest == request else { return }
            preview = output
            rendered = current
            provisional = interactive
            NSLog("PREVIEW_TRACE publish editing=\(editing) temporary=\(provisional) match=\(rendered == frame) ready=\(ready)")
            if !interactive && exportAfterDraw {
                exportAfterDraw = false
                exporting = canRequestExport
            }
        } catch {
            guard !Task.isCancelled, previewRequest == request, !interactive else { return }
            rendered = nil
            exportAfterDraw = false
            self.error = error.localizedDescription
        }
    }
}
