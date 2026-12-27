import SwiftUI
import PhotoDomain
import ImageCore

struct BatchView: View {
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var plan: BatchPlan
    @State private var selected = Set<String>()
    @State private var preset = 0
    @State private var browsing = false
    @State private var builtIns: [Design] = []
    @State private var samplePainter: Painter?
    @State private var template: Design?
    @State private var previews = [UUID: CGImage]()
    @State private var editing: BatchTarget?
    @State private var busy = false
    @State private var error: String?
    @State private var finished = 0
    @State private var abandon = false
    @State private var exporting = false
    let photos: [Shot]
    init(plan: BatchPlan, photos: [Shot]) {
        _plan = State(initialValue: plan)
        self.photos = photos
    }
    private var choosing: Bool { plan.rows.isEmpty }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if choosing { selection } else { summary }
                }.page().padding(.top, 12)
            }
            .background(Color.night.ignoresSafeArea())
            .navigationTitle(choosing ? "批量套框" : plan.confirmed ? "批量结果" : "逐张预览")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(choosing || plan.confirmed ? "关闭" : "返回") {
                        if choosing || plan.confirmed { dismiss() }
                        else { plan = BatchPlan(); previews.removeAll() }
                    }.disabled(busy)
                }
                if plan.confirmed {
                    ToolbarItem(placement: .primaryAction) {
                        Button("结束批次") { abandon = true }.disabled(busy)
                    }
                }
            }
            .safeAreaInset(edge: .bottom) { footer }
        }
        .interactiveDismissDisabled(busy)
        .message($error)
        .alert("结束这个批次？", isPresented: $abandon) {
            Button("结束批次", role: .destructive) { finish() }
            Button("取消", role: .cancel) {}
        } message: { Text("保留已创建的项目，清除本次处理记录。") }
        .sheet(isPresented: $exporting) {
            BatchExportView(catalog: library.data, batch: plan)
        }
        .fullScreenCover(item: $editing) { row in
            Editor(session: Session(shot: row.shot, initial: row.frame)) { corrected in
                guard let i = plan.rows.firstIndex(where: { $0.id == row.id }) else { return }
                plan.rows[i].frame = corrected
                plan.rows[i].manual = true
                prepare([i])
            }
        }
        .onAppear {
            if plan.confirmed, previews.isEmpty, !busy {
                prepare(plan.rows.indices.filter { ![.skipped, .created].contains(plan.rows[$0].state) })
            }
            #if DEBUG && targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("show-batch"), choosing, let first = photos.first {
                selected = [first.id]
                begin()
            }
            #endif
        }
    }
    @ViewBuilder private var selection: some View {
        if let first = photos.first {
            let saved = library.data.designs.filter { $0.source == nil }
            HStack {
                SectionTitle("选择模板")
                if !saved.isEmpty {
                    Menu {
                        ForEach(saved) { item in
                            Button(item.name) { template = item }
                        }
                    } label: { Label("我的模板", systemImage: "chevron.down") }.font(.subheadline)
                }
            }
            if let template {
                HStack {
                    Thumb(url: template.preview, fill: false).frame(width: 60, height: 60)
                    Text(template.name).lineLimit(2)
                    Spacer()
                    Button("换成内置") { self.template = nil }
                }.padding(12).background(Color.panel).tile(16)
            } else {
                Button { browsing = true } label: {
                    HStack {
                        if builtIns.indices.contains(preset) { Text(builtIns[preset].name).foregroundStyle(.white) }
                        Spacer()
                        Text("全部 \(builtIns.count)")
                        Image(systemName: "chevron.right")
                    }.padding(15).background(Color.panel).tile(14)
                }
                .accessibilityIdentifier("batch.presets")
                .onAppear {
                    if builtIns.isEmpty {
                        builtIns = FramePresets.choices(for: first)
                        samplePainter = Painter(first)
                    }
                }
                .sheet(isPresented: $browsing) {
                    if let samplePainter {
                        PresetLibrary(painter: samplePainter, designs: builtIns) { preset = $0 }
                    }
                }
            }
            HStack {
                SectionTitle("选择照片", selected.count)
                Button(selected.isEmpty ? "全选" : "清空") {
                    selected = selected.isEmpty ? Set(photos.map(\.id)) : []
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 8)], spacing: 8) {
                ForEach(photos) { shot in
                    Button {
                        if !selected.insert(shot.id).inserted { selected.remove(shot.id) }
                    } label: {
                        Thumb(url: shot.thumb).aspectRatio(1, contentMode: .fit)
                            .overlay(alignment: .topTrailing) {
                                Image(systemName: selected.contains(shot.id) ? "checkmark.circle.fill" : "circle")
                                    .font(.title2).foregroundStyle(selected.contains(shot.id) ? Color.gold : .white)
                                    .background(Color.black.opacity(0.5), in: Circle()).padding(7)
                            }.tile(12)
                    }.accessibilityLabel(shot.name)
                }
            }
        }
    }
    private var summary: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("\(plan.name)  ·  \(plan.rows.count) 张").font(.title2.bold())
            HStack(spacing: 6) {
                metric(plan.confirmed ? .created : .ready)
                metric(.conflict)
                metric(.skipped)
                metric(.failed)
            }
            Text(plan.confirmed ? "可先导出已创建的项目。结束批次后，仍可在照片库的「相框项目」中批量导出。" :
                "按照片比例自动适配。点按预览可单独调整，确认后每张照片生成一个新项目。")
                .font(.footnote).foregroundStyle(.secondary).lineSpacing(3)
            LazyVStack(spacing: 14) {
                ForEach(plan.rows.indices, id: \.self) { index in rowView(index) }
            }
        }
    }
    private func metric(_ state: BatchTarget.State) -> some View {
        VStack(spacing: 4) {
            Text("\(plan.count(state))").font(.title3.bold().monospacedDigit())
                .foregroundStyle(state == .created || state == .ready ? Color.gold : .white)
            Text(state.rawValue).font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity).padding(.vertical, 12).background(Color.panel).tile(14)
    }
    private func rowView(_ index: Int) -> some View {
        let row = plan.rows[index]
        return VStack(alignment: .leading, spacing: 12) {
            Button { editing = row } label: {
                if let image = previews[row.id] {
                    Image(decorative: image, scale: 1).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: 260)
                } else {
                    let url = row.state == .created ? Vault.directory.appendingPathComponent(row.id.uuidString + ".jpg") : row.shot.thumb
                    Thumb(url: url, fill: false).frame(height: 100)
                }
            }.buttonStyle(.plain).disabled(![.ready,.conflict].contains(row.state))
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(row.shot.name).lineLimit(1).font(.subheadline.bold())
                    Text(row.state.rawValue).font(.caption).foregroundStyle(
                        [.conflict,.failed].contains(row.state) ? Color.orange : .secondary)
                }
                Spacer()
                if row.state == .failed || row.state == .skipped {
                    Button(row.state == .failed ? "重试" : "恢复") { prepare([index]) }
                } else if row.state == .ready || row.state == .conflict {
                    Button("调整") { editing = row }
                }
                if ![.created,.skipped,.waiting].contains(row.state) {
                    Button("跳过") {
                        plan.rows[index].state = .skipped
                        plan.rows[index].detail = ""
                        persist()
                    }.foregroundStyle(.secondary)
                }
            }.font(.subheadline.bold()).frame(minHeight: 42)
            if !row.detail.isEmpty { Text(row.detail).font(.footnote).foregroundStyle(.orange) }
        }.padding(14).background(Color.panel).tile(18).disabled(busy)
    }
    @ViewBuilder private var footer: some View {
        VStack {
            if busy {
                ProgressView("正在处理  \(finished) / \(plan.rows.count)", value: Double(finished), total: Double(max(1,plan.rows.count)))
            } else if choosing {
                Button("预览所选照片  ·  \(selected.count)") { begin() }.buttonStyle(Primary()).disabled(selected.isEmpty)
            } else {
                let created = plan.count(.created)
                if created > 0 {
                    Button { exporting = true } label: {
                        Label("批量导出  ·  \(created) 张", systemImage: "square.and.arrow.down")
                    }.buttonStyle(Primary()).accessibilityIdentifier("batch.export")
                }
                if plan.confirmed && plan.outstanding == 0 {
                    Button("完成") { finish() }.frame(minHeight: 38)
                } else if created == 0 || plan.count(.ready) > 0 {
                    let create = Button("确认创建 \(plan.count(.ready)) 个项目") { commit() }
                        .disabled(plan.count(.ready) == 0).accessibilityIdentifier("batch.create")
                    if created == 0 { create.buttonStyle(Primary()) }
                    else { create.frame(minHeight: 38) }
                }
            }
        }.padding(16).background(.ultraThinMaterial)
    }
    private func begin() {
        guard let first = photos.first else { return }
        plan.name = template?.name ?? FramePresets.choices(for: first)[preset].name
        plan.templateID = template?.id
        plan.rows = photos.filter { selected.contains($0.id) }.map { shot in
            BatchTarget(shot: shot, frame: template?.frame ?? FramePresets.chosenFrame(preset, for: shot))
        }
        prepare(Array(plan.rows.indices))
    }
    private func prepare(_ indices: [Int]) {
        guard !busy, !indices.isEmpty else { return }
        busy = true
        finished = plan.rows.count - indices.count
        Task {
            for index in indices {
                do {
                    let (row, image) = try await plan.rows[index].preview()
                    plan.rows[index] = row
                    previews[row.id] = image
                } catch {
                    plan.rows[index].state = .failed
                    plan.rows[index].detail = error.localizedDescription
                }
                finished += 1
            }
            busy = false
            #if DEBUG && targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("show-batch-result"), !plan.confirmed, plan.count(.ready) > 0 {
                commit()
                return
            }
            #endif
            persist()
        }
    }
    private func persist() {
        guard plan.confirmed else { return }
        busy = true
        plan.updated = Date()
        Task {
            defer { busy = false }
            do { try await library.update { try await $0.storeBatch(plan) } }
            catch { self.error = error.localizedDescription }
        }
    }
    private func commit() {
        guard let vault = library.vault, !busy else { return }
        busy = true
        finished = 0
        Task {
            defer { busy = false }
            do {
                plan.confirmed = true
                try await vault.storeBatch(plan)
                for index in plan.rows.indices {
                    let row = plan.rows[index]
                    defer { finished += 1 }
                    guard row.state == .ready, let image = previews[row.id] else { continue }
                    do {
                        plan = try await vault.create(plan, index: index, image: image)
                        if plan.rows[index].state == .created { previews[row.id] = nil }
                    }
                    catch {
                        plan.rows[index].state = .failed
                        plan.rows[index].detail = error.localizedDescription
                    }
                }
                try await library.update { try await $0.storeBatch(plan) }
            } catch {
                library.data = (try? await vault.catalog()) ?? library.data
                self.error = error.localizedDescription
            }
        }
    }
    private func finish() {
        busy = true
        Task {
            defer { busy = false }
            do { try await library.update { try await $0.storeBatch(plan, remove: true) }; dismiss() }
            catch { self.error = error.localizedDescription }
        }
    }
}
