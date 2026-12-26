import SwiftUI
import PhotoDomain
import ImageCore

struct Editor: View {
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Draft
    @State private var exit = false
    @State private var saveAndLeave = false
    @State private var naming = false
    @State private var template = false
    @State private var name = ""
    @State private var target: Design?
    @State private var replace = false
    @State private var remove = false
    @State private var exporting = false
    @State private var saving = false
    @State private var notice: String?
    @State private var rename = false
    @State private var clear = false
    #if DEBUG && targetEnvironment(simulator)
    @State private var previewed = false
    #endif
    private let tools = [("边框","rectangle.inset.filled"),("文字","textformat"),("图标","sparkle"),
                         ("图层","square.3.layers.3d"),("模板","square.grid.2x2")]
    init(session: Session) { _draft = State(initialValue: Draft(session)) }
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
        .task(id: draft.frame) {
            await draft.draw()
            #if DEBUG && targetEnvironment(simulator)
            if draft.ready && !previewed {
                previewed = true
                let args = ProcessInfo.processInfo.arguments
                if args.contains("show-templates") { draft.tool = 4 }
                if args.contains("show-export") { exporting = true }
            }
            #endif
        }
        .sheet(isPresented: $exporting) { ExportView(draft: draft) }
        .message($d.error)
        .confirmationDialog("离开相框编辑器？", isPresented: $exit, titleVisibility: .visible) {
            Button("保存项目并退出") { saveAndLeave = true; requestName() }
            Button("放弃修改", role: .destructive) { dismiss() }
            Button("继续编辑", role: .cancel) {}
        }
        .alert(clear ? "恢复无相框状态？" : "", isPresented: $clear) {
            Button("清空设计", role: .destructive) { draft.change { $0 = Frame() }; draft.selected = nil; draft.tool = 0 }
            Button("取消", role: .cancel) {}
        } message: { Text("清除当前边框和图层，可撤销。原片不受影响。") }
        .alert(rename ? "重命名模板" : template ? "保存模板" : "保存项目", isPresented: $naming) {
            TextField("名称", text: $name)
            Button("保存") {
                if rename, var item = target {
                    item.name = cleanName
                    action { try await library.update { try await $0.save(item, image: nil) } }
                } else { save() }
            }.disabled(cleanName.isEmpty || cleanName.count > 80)
            Button("取消", role: .cancel) { saveAndLeave = false }
        }
        .alert("用当前设计覆盖「\(target?.name ?? "")」？", isPresented: $replace) {
            Button("更新模板") { save() }
            Button("取消", role: .cancel) {}
        }
        .alert("删除模板「\(target?.name ?? "")」？", isPresented: $remove, presenting: target) { item in
            Button("删除", role: .destructive) { action { try await library.update { try await $0.delete(item) } } }
            Button("取消", role: .cancel) {}
        } message: { _ in Text("已经套用的项目会保留。") }
    }
    private var toolbar: some View {
        HStack(spacing: 4) {
            Button {
                if draft.pending != nil { draft.cancelTemplate() }
                else if draft.dirty { exit = true } else { dismiss() }
            } label: { RoundIcon("xmark") }.accessibilityLabel("关闭")
            Spacer()
            Button { draft.undo() } label: { Image(systemName: "arrow.uturn.backward").frame(width: 39,height: 44) }
                .disabled(!draft.history.canUndo).accessibilityLabel("撤销")
            Button { draft.undo(true) } label: { Image(systemName: "arrow.uturn.forward").frame(width: 39,height: 44) }
                .disabled(!draft.history.canRedo).accessibilityLabel("重做")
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
            Button { exporting = true } label: {
                Text("导出").font(.subheadline.bold()).foregroundStyle(.black).padding(.horizontal, 16)
                    .frame(height: 38).background(Color.gold, in: Capsule())
            }.accessibilityIdentifier("export.frame").disabled(!draft.ready || draft.pending != nil)
                .opacity(draft.ready && draft.pending == nil ? 1 : 0.42)
        }.foregroundStyle(.white).padding(.horizontal, 14).padding(.vertical, 5).disabled(saving)
    }
    private var workspace: some View {
        VStack(spacing: 0) {
            CanvasView(draft: draft)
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
                    default: templates
                    }
                }.padding(.horizontal, 18).padding(.vertical, 14)
            }.id(draft.tool)
        }.background(Color.panel.ignoresSafeArea(edges: .bottom))
    }
    private var layers: some View {
        VStack(spacing: 10) {
            if draft.frame.layers.isEmpty { Text("添加文字或图标后，可在这里选择和调整层序。").foregroundStyle(.secondary) }
            ForEach(Array(draft.frame.layers.reversed())) { m in
                HStack {
                    Button { draft.select(m.id) } label: {
                        Label(m.body, systemImage: m.kind == .icon ? "sparkle" : "textformat")
                            .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    }.foregroundStyle(draft.selected == m.id ? Color.gold : .white).accessibilityIdentifier("layer.row")
                    Button { move(m, 1) } label: { Image(systemName: "arrow.up").frame(width: 40,height: 42) }
                        .disabled(draft.frame.layers.last?.id == m.id).accessibilityLabel("上移")
                    Button { move(m, -1) } label: { Image(systemName: "arrow.down").frame(width: 40,height: 42) }
                        .disabled(draft.frame.layers.first?.id == m.id).accessibilityLabel("下移")
                }
            }
        }
    }
    private var templates: some View {
        VStack(spacing: 12) {
            if draft.pending == nil { PresetStrip(draft: draft) }
            Button("将当前设计存为模板") { requestName(asTemplate: true) }
                .disabled(!draft.ready || draft.pending != nil).buttonStyle(.bordered)
            ForEach(library.data.designs.filter { $0.source == nil }) { item in
                HStack {
                    Button { draft.apply(item) } label: {
                        HStack {
                            Thumb(url: item.preview, fill: false).frame(width: 72, height: 52).id(item.updated)
                            Text(item.name).lineLimit(2)
                            Spacer()
                        }
                    }.buttonStyle(.plain).disabled(draft.pending != nil)
                    Menu {
                        Button("重命名") { target = item; rename = true; name = item.name; naming = true }
                        Button("用当前设计更新") {
                            target = item; name = item.name; template = true; rename = false; replace = true
                        }.disabled(!draft.ready)
                        Button("删除", role: .destructive) { target = item; remove = true }
                    } label: { RoundIcon("ellipsis") }.disabled(draft.pending != nil)
                }
            }
            Text("轻点模板可在当前照片上试用，确认后另存独立项目。").font(.footnote).foregroundStyle(.secondary)
        }
    }
    private var ratio: Double { Double(draft.shot.info.width)/Double(draft.shot.info.height) }
    private func confirmation(_ item: Design) -> some View {
        HStack {
            Text(abs(item.ratio-ratio) > 0.0001 ? "比例不同，请检查并手动调整" : "试用「\(item.name)」").lineLimit(2)
            Spacer()
            Button("取消") { draft.cancelTemplate() }
            Button("确认套用") { requestName(copy: true) }.disabled(!draft.ready || saving)
        }.padding(10).font(.footnote.bold()).background(Color.panel)
    }
    private func move(_ layer: Mark, _ delta: Int) {
        guard let i = draft.frame.layers.firstIndex(where: { $0.id == layer.id }),
              draft.frame.layers.indices.contains(i+delta) else { return }
        draft.change { $0.layers.swapAt(i, i+delta) }
    }
    private var cleanName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private func requestName(asTemplate: Bool = false, copy: Bool = false) {
        rename = false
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
        let record = Design(id: target?.id ?? UUID(), name: cleanName, source: isTemplate ? nil : draft.shot.id,
                            frame: draft.frame, ratio: ratio)
        let close = saveAndLeave
        saveAndLeave = false
        saving = true
        action {
            defer { saving = false }
            let thumb = try await draft.painter.draw(record.frame, background: "262628", maxPixels: 480)
            try await library.update { try await $0.save(record, image: thumb.image) }
            if !isTemplate {
                draft.project = record
                draft.baseline = record.frame
                draft.pending = nil
                draft.beforeTemplate = nil
            }
            if close && draft.frame == record.frame { dismiss() }
            else {
                notice = isTemplate ? "模板已保存" : "项目已保存"
                Task { try? await Task.sleep(for: .seconds(2)); notice = nil }
            }
        }
    }
}
