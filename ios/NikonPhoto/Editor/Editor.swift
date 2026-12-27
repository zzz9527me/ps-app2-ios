import SwiftUI
import PhotoDomain
import ImageCore

struct Editor: View {
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    private let accept: ((Frame) -> Void)?
    @State private var browsing = false
    @State private var draft: Draft
    @State private var exit = false
    @State private var saveAndLeave = false
    @State private var naming = false
    @State private var template = false
    @State private var name = ""
    @State private var target: Design?
    @State private var saving = false
    @State private var notice: String?
    @State private var clear = false
    #if DEBUG && targetEnvironment(simulator)
    @State private var previewed = false
    #endif
    private var tools: [(String,String)] { [("边框","rectangle.inset.filled"),("文字","pencil.line"),("图标","sparkle"),
                         ("图层","square.3.layers.3d"),("模板","square.grid.2x2")] + (draft.shot.info.format == "NEF" ? [("显影","camera.aperture")] : []) }
    init(session: Session, accept: ((Frame) -> Void)? = nil) {
        _draft = State(initialValue: Draft(session))
        self.accept = accept
    }
    var body: some View {
        @Bindable var d = draft
        VStack(spacing: 0) {
            toolbar
            if let pending = draft.pending { confirmation(pending) }
            GeometryReader { geo in
                if geo.size.width > geo.size.height * 1.25 {
                    HStack(spacing: 0) {
                        workspace
                        panel.frame(width: min(365,geo.size.width * 0.46))
                    }
                } else {
                    VStack(spacing: 0) {
                        workspace
                        panel.frame(height: min(354,geo.size.height * 0.49))
                    }
                }
            }
        }
        .background(Color.night.ignoresSafeArea())
        .disabled(saving)
        .onChange(of: draft.previewRequest) { _, request in
            if case .full = request, accept == nil, !saving { draft.schedule(library) }
        }
        .onChange(of: phase) { _, value in
            if value != .active, accept == nil, !saving { draft.schedule(library, now: true) }
        }
        .task {
            await draft.draw()
            #if DEBUG && targetEnvironment(simulator)
            if draft.ready && !previewed {
                previewed = true
                let args = ProcessInfo.processInfo.arguments
                if args.contains("show-aligned") { draft.select(draft.frame.layers.last?.id) }
                if args.contains("show-text") { draft.select(draft.frame.layers.first?.id) }
                if args.contains("show-brands") { draft.select(draft.frame.layers.first?.id) }
                if args.contains("show-icons") { draft.tool = 2 }
                if args.contains("show-templates") || args.contains("show-library") { draft.tool = 4 }
                if args.contains("show-export") { draft.requestExport() }
            }
            #endif
            await draft.updatePreview()
        }
        .sheet(isPresented: $browsing) {
            TemplateBrowser(draft: draft)
        }
        .sheet(isPresented: $d.exporting) { ExportView(draft: draft) }
        .message($d.error)
        .confirmationDialog("离开相框编辑器？", isPresented: $exit, titleVisibility: .visible) {
            Button("保存项目并退出") { saveAndLeave = true; requestName() }
            Button("保留草稿并退出") { leave(keeping: true) }
            Button("放弃修改", role: .destructive) { leave(keeping: false) }
            Button("继续编辑", role: .cancel) {}
        }
        .alert(clear ? "恢复无相框状态？" : "", isPresented: $clear) {
            Button("清空设计", role: .destructive) { draft.change { frame in
                let exposure = frame.rawExposure
                frame = Frame()
                frame.rawExposure = exposure
            }; draft.selected = nil; draft.tool = 0 }
            Button("取消", role: .cancel) {}
        } message: { Text("清除当前边框和图层，可撤销。原片不受影响。") }
        .alert(template ? "保存模板" : "保存项目", isPresented: $naming) {
            TextField("名称", text: $name)
            Button("保存") { save() }.disabled(cleanName.isEmpty || cleanName.count > 80)
            Button("取消", role: .cancel) { saveAndLeave = false }
        }
    }
    private var toolbar: some View {
        HStack(spacing: 4) {
            Button {
                if accept != nil { dismiss() }
                else if draft.pending != nil { draft.cancelTemplate() }
                else if draft.dirty { exit = true } else { leave(keeping: false) }
            } label: { RoundIcon("xmark") }.accessibilityLabel("关闭").accessibilityIdentifier("editor.close")
            Spacer()
            Button { draft.undo() } label: { Image(systemName: "arrow.uturn.backward").frame(width: 39,height: 44) }
                .disabled(!draft.history.canUndo).accessibilityLabel("撤销")
            Button { draft.undo(true) } label: { Image(systemName: "arrow.uturn.forward").frame(width: 39,height: 44) }
                .disabled(!draft.history.canRedo).accessibilityLabel("重做")
            if let accept {
                Spacer()
                Button("使用调整") { accept(draft.frame); dismiss() }
                    .disabled(!draft.ready).foregroundStyle(Color.gold)
            } else {
            Menu {
                Button("保存项目", systemImage: "square.and.arrow.down") { requestName() }
                Button("另存新项目", systemImage: "doc.on.doc") { requestName(copy: true) }
                Button("存为模板", systemImage: "square.grid.2x2") { requestName(asTemplate: true) }.disabled(!draft.ready)
                Button("清空设计", systemImage: "trash", role: .destructive) { clear = true }
            } label: { Image(systemName: "ellipsis.circle").frame(width: 42,height: 44) }
            .disabled(draft.pending != nil).accessibilityLabel("项目与模板")
            Spacer()
            Button("保存") { requestName() }.font(.subheadline.weight(.medium)).padding(.horizontal, 6)
                .disabled(draft.pending != nil || saving).accessibilityIdentifier("save.project")
            Button { draft.requestExport() } label: {
                Text("导出").font(.subheadline.bold()).foregroundStyle(.black).padding(.horizontal, 16)
                    .frame(height: 38).background(Color.gold, in: Capsule())
            }.accessibilityIdentifier("export.frame").disabled(!draft.canRequestExport)
                .opacity(draft.canRequestExport ? 1 : 0.42)
            }
        }.foregroundStyle(.white).padding(.horizontal, 14).padding(.vertical, 5).disabled(saving)
    }
    private var workspace: some View {
        VStack(spacing: 0) {
            CanvasView(draft: draft)
            if draft.pending == nil, accept == nil {
                if let problem = draft.saveError {
                    Button(problem) { draft.schedule(library, now: true) }.font(.caption.bold()).foregroundStyle(.orange)
                } else if let time = draft.savedAt {
                    Label("草稿已保存  \(time.formatted(date: .omitted, time: .standard))", systemImage: "checkmark.circle")
                        .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                        .accessibilityIdentifier("draft.saved").padding(.bottom, 4)
                }
            }
            if let id = draft.frame.layers.first(where: { draft.preview?.conflicts[$0.id] != nil })?.id,
               let reason = draft.preview?.conflicts[id] {
                HStack {
                    Button(reason) { draft.select(id) }.foregroundStyle(.orange)
                    if reason.hasPrefix("文字覆盖") {
                        Button("允许覆盖") {
                            draft.change({ frame in
                                if let i = frame.layers.firstIndex(where: { $0.id == id }) { frame.layers[i].approved = true }
                            }, resetApproval: false)
                        }
                    }
                }.font(.footnote.bold()).padding(.bottom, 10)
            } else if let message = draft.frame.missingInfoMessage {
                Button(message) { draft.select(draft.frame.layers.first(where: { $0.isMissingPhotoInfo })?.id) }
                    .font(.caption).foregroundStyle(Color.gold).lineLimit(1).padding(.bottom, 11)
            } else {
                Text(notice ?? "\(Int(draft.layout.canvas.width)) × \(Int(draft.layout.canvas.height)) px   ·   双指缩放")
                    .monospacedDigit().font(.caption).foregroundStyle(notice == nil ? Color.secondary : .gold)
                    .padding(.bottom, 11)
            }
        }
    }
    private var panel: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(tools.indices, id: \.self) { i in
                    Button {
                        draft.tool = i
                        if i == 0 { draft.selected = nil }
                    } label: {
                        VStack(spacing: 5) {
                            Image(systemName: tools[i].1).font(.system(size: 19, weight: .medium)).frame(height: 23)
                            Text(tools[i].0).font(.caption.weight(.medium))
                        }.frame(maxWidth: .infinity, minHeight: 62)
                            .foregroundStyle(draft.tool == i ? Color.gold : .secondary).contentShape(Rectangle())
                    }.accessibilityIdentifier("tool.\(i)")
                }
            }
            Divider()
            ScrollView {
                Group {
                    switch draft.tool {
                    case 0: BorderPanel(draft: draft)
                    case 1: MarkPanel(draft: draft, kind: .text)
                    case 2: MarkPanel(draft: draft, kind: .icon)
                    case 3: layers
                    case 5: rawPanel
                    default: templates
                    }
                }.padding(.horizontal, 18).padding(.vertical, 14)
            }.id(draft.tool)
        }.background(Color.panel.ignoresSafeArea(edges: .bottom))
    }
    private var rawPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("RAW 显影").font(.headline)
                Spacer()
                Button("恢复曝光") { draft.change({ $0.rawExposure = nil }, resetApproval: false) }
            }
            Adjustment(title: "曝光", value: Binding(get: { draft.frame.rawExposure ?? 0 },
                set: { value in draft.change({ $0.rawExposure = value == 0 ? nil : value }, resetApproval: false) }),
                range: -3...3, step: 0.1, suffix: " EV", onEdit: draft.editingChanged)
            Text("系统 RAW 显影 · 输出 sRGB。曝光随项目保存，原始 NEF 保持不变。请核对实拍色彩。")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
    private var layers: some View {
        VStack(spacing: 10) {
            if draft.frame.layers.isEmpty { Text("添加文字或图标后，可在这里选择和调整层序。").foregroundStyle(.secondary) }
            ForEach(Array(draft.frame.layers.reversed())) { m in
                HStack {
                    Button { draft.select(m.id) } label: {
                        Label(m.displayName, systemImage: m.kind == .icon ? "sparkle" : "pencil.line")
                            .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    }.foregroundStyle(draft.selected == m.id ? Color.gold : .white).accessibilityIdentifier("layer.row")
                    Menu {
                        Button("置顶", systemImage: "arrow.up.to.line") { move(m, .front) }
                            .disabled(draft.frame.layers.last?.id == m.id)
                        Button("置底", systemImage: "arrow.down.to.line") { move(m, .back) }
                            .disabled(draft.frame.layers.first?.id == m.id)
                    } label: { Image(systemName: "ellipsis").frame(width: 42, height: 42) }
                    .accessibilityLabel("调整层序")
                    Button { move(m, .up) } label: { Image(systemName: "arrow.up").frame(width: 40,height: 42) }
                        .disabled(draft.frame.layers.last?.id == m.id).accessibilityLabel("上移")
                    Button { move(m, .down) } label: { Image(systemName: "arrow.down").frame(width: 40,height: 42) }
                        .disabled(draft.frame.layers.first?.id == m.id).accessibilityLabel("下移")
                }
            }
        }
    }
    private var templates: some View {
        VStack(spacing: 12) {
            if accept != nil || draft.pending != nil {
                Text("当前正在调整模板，请使用边框、文字、图标和图层工具。").foregroundStyle(.secondary)
            } else {
                PresetStrip(draft: draft)
                HStack {
                    Button("存为模板", systemImage: "plus") { requestName(asTemplate: true) }.disabled(!draft.ready)
                    Spacer()
                    Button("我的模板  \(library.data.designs.filter { $0.source == nil }.count)", systemImage: "square.grid.2x2") {
                        browsing = true
                    }.accessibilityIdentifier("templates.open")
                }.buttonStyle(.bordered).font(.subheadline.weight(.medium))
                Text("套用时自动更新照片信息，缺失项会隐藏。确认后另存为新项目。").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
    private var ratio: Double { Double(draft.shot.info.width)/Double(draft.shot.info.height) }
    private func confirmation(_ item: Design) -> some View {
        HStack {
            if abs(item.ratio-ratio) > 0.0001 || draft.preview?.conflicts.isEmpty == false {
                Button("自动适配", systemImage: "wand.and.stars") {
                    let before = draft.frame
                    action {
                        let fit = try await draft.painter.fit(before)
                        if draft.pending?.id == item.id, draft.frame == before {
                            draft.change { $0 = fit }
                            notice = fit == before ? "已检查布局" : "已适配 · 可撤销"
                        }
                    }
                }
            } else { Text("试用「\(item.name)」").lineLimit(2) }
            Spacer()
            Button("取消") { draft.cancelTemplate() }
            Button("确认套用") { requestName(copy: true) }.disabled(!draft.ready || saving)
        }.padding(10).font(.footnote.bold()).background(Color.panel)
    }
    private func move(_ layer: Mark, _ direction: LayerMove) {
        draft.change { $0.moveLayer(layer.id, direction) }
    }
    private func leave(keeping: Bool) {
        saving = true
        action {
            defer { saving = false }
            if keeping {
                draft.changed = true
                draft.schedule(library, now: true)
                await draft.writing?.value
                guard draft.saveError == nil else { return }
            } else {
                draft.stopWriting()
                if draft.changed || draft.savedAt != nil {
                    try await library.update { try await $0.discard(draft.key) }
                }
            }
            dismiss()
        }
    }
    private var cleanName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private func requestName(asTemplate: Bool = false, copy: Bool = false) {
        template = asTemplate
        target = (asTemplate || copy) ? nil : draft.project
        name = target?.name ?? draft.pending?.name ?? (asTemplate ? "我的模板" : (draft.shot.name as NSString).deletingPathExtension)
        naming = true
    }
    private func action(_ work: @escaping @MainActor () async throws -> Void) {
        Task {
            do { try await work() } catch { draft.error = error.localizedDescription }
        }
    }
    private func save() {
        guard !saving, !cleanName.isEmpty else { return }
        let isTemplate = template
        var snapshot = draft.frame
        if isTemplate { snapshot.rawExposure = nil }
        let record = Design(id: target?.id ?? UUID(), name: cleanName, source: isTemplate ? nil : draft.shot.id,
                            frame: snapshot, ratio: ratio)
        let previous = draft.key
        let pending = draft.pending
        let close = saveAndLeave
        saveAndLeave = false
        saving = true
        action {
            defer { saving = false }
            if !isTemplate, pending == nil { draft.stopWriting() }
            do {
                let thumb = try await draft.painter.draw(record.frame, background: "262628", maxPixels: 480)
                if pending != nil {
                    await draft.writing?.value
                    if draft.saveError != nil {
                        draft.error = "先取消试用并保存之前的修改，避免丢失设计。"
                        return
                    }
                }
                try await library.update {
                    try await $0.save(record, image: thumb.image,
                                      clearing: isTemplate || pending != nil ? nil : previous, using: pending?.id)
                }
                if !isTemplate { draft.didSave(record) }
            } catch {
                if !isTemplate, pending == nil { draft.schedule(library) }
                throw error
            }
            if close && draft.frame == record.frame { dismiss() }
            else {
                notice = isTemplate ? "模板已保存" : "项目已保存"
                Task { try? await Task.sleep(for: .seconds(2)); notice = nil }
            }
        }
    }
}
