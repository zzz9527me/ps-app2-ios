import SwiftUI
import UniformTypeIdentifiers
import PhotoDomain

struct BatchExportView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var job: BatchExport
    @State private var picking = false
    @State private var operation: Task<Void, Never>?
    @State private var stopping = false

    init(catalog: Catalog, batch: BatchPlan? = nil) {
        _job = State(initialValue: BatchExport(catalog: catalog, batch: batch))
    }
    private var busy: Bool { operation != nil }
    private var allDone: Bool { !job.items.isEmpty && job.saved.count == job.items.count }
    private var format: String { job.options.jpeg ? "JPEG · 质量 \(job.options.quality)%" : "PNG · 无损" }

    var body: some View {
        @Bindable var model = job
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if job.items.isEmpty {
                        ContentUnavailableView("没有可导出的项目", systemImage: "photo.badge.exclamationmark",
                            description: Text("请检查项目是否已删除，或重新导入缺失的原片。"))
                    } else {
                        if !allDone { settings }
                        if job.unavailable > 0 {
                            Label("已跳过 \(job.unavailable) 个缺少原片或已删除的项目", systemImage: "exclamationmark.circle")
                                .font(.footnote).foregroundStyle(.orange)
                        }
                        projects
                    }
                }.page().padding(.top, 12).disabled(busy)
            }
            .background(Color.night.ignoresSafeArea())
            .navigationTitle(allDone ? "导出完成" : "批量导出")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(job.saved.isEmpty ? "关闭" : "完成") { dismiss() }
                        .disabled(busy).accessibilityIdentifier("exports.close")
                }
            }
            .safeAreaInset(edge: .bottom) {
                if !job.items.isEmpty { footer }
            }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { response in
                switch response {
                case .success(let folder): start(.folder(folder))
                case .failure(let error):
                    if (error as? CocoaError)?.code != .userCancelled { job.error = error.localizedDescription }
                }
            }
            .message($model.error)
        }
        .interactiveDismissDisabled(busy)
        #if DEBUG && targetEnvironment(simulator)
        .onAppear {
            let args = ProcessInfo.processInfo.arguments
            if args.contains("show-exports"), job.selected.isEmpty, job.saved.isEmpty {
                job.toggleAll()
                if args.contains("show-exports-album") { start(.album) }
            }
        }
        #endif
        .onDisappear { operation?.cancel() }
    }

    private var settings: some View {
        @Bindable var model = job
        return VStack(alignment: .leading, spacing: 15) {
            Picker("导出到", selection: $model.toFiles) {
                Text("系统相册").tag(false)
                Text("文件夹").tag(true)
            }.pickerStyle(.segmented)
            ExportFormatControls(options: $model.options)
            Divider()
            Picker("成片尺寸", selection: $model.percent) {
                Text("原尺寸").tag(100)
                ForEach([75, 50, 25], id: \.self) { n in Text("\(n)%").tag(n) }
            }.pickerStyle(.segmented)
            ExportMetadataControls(options: $model.options)
        }.padding(16).background(Color.panel).tile(18)
    }

    private var projects: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionTitle(allDone ? "已导出" : "相框项目", job.items.count)
                if !allDone {
                    Button(job.selected == job.available ? "取消全选" : "全选") { job.toggleAll() }
                        .font(.subheadline.bold()).frame(minHeight: 36).accessibilityIdentifier("exports.all")
                }
            }
            if !allDone {
                Text("按已保存的设计导出，尺寸包含边框。未保存的草稿不会应用。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            LazyVStack(spacing: 10) {
                ForEach(job.items) { item in row(item) }
            }
        }
    }

    private func row(_ item: ExportProject) -> some View {
        let selected = job.selected.contains(item.id)
        let options = item.options(job.options, percent: job.percent)
        let result = job.saved[item.id]
        return Button {
            if selected { job.selected.remove(item.id) }
            else { job.selected.insert(item.id) }
        } label: {
            HStack(spacing: 12) {
                ExportThumbnail(item: item, background: options.background)
                    .frame(width: 74, height: 66).tile(8)
                VStack(alignment: .leading, spacing: 5) {
                    Text(item.project.name).lineLimit(1).truncationMode(.middle).font(.subheadline.bold())
                    if let result {
                        Text(result).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    } else {
                        Text("\(options.width) × \(item.layout.height(for: options.width)) px")
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        if !options.fits(item.layout) {
                            Text("尺寸超限，请降低比例").font(.caption).foregroundStyle(.orange)
                        } else if let problem = job.failures[item.id] {
                            Text(problem).font(.caption).foregroundStyle(.orange)
                        }
                    }
                }
                Spacer(minLength: 0)
                if job.current?.id == item.id {
                    ProgressView()
                } else {
                    Image(systemName: result != nil || selected ? "checkmark.circle.fill" : "circle")
                        .font(.title2).foregroundStyle(result != nil ? Color.green : selected ? Color.gold : Color.secondary)
                }
            }.padding(12).background(Color.panel).tile(15).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(result != nil)
            .accessibilityIdentifier("exports.item")
            .accessibilityValue(result != nil ? "已导出" : selected ? "已选择" : "未选择")
    }

    @ViewBuilder private var footer: some View {
        VStack(spacing: 9) {
            if busy {
                HStack {
                    Text(stopping ? "正在停止" : "正在导出 \(min(job.completed + 1, job.total)) / \(job.total)")
                        .font(.subheadline.bold()).monospacedDigit()
                    Spacer()
                    Button("停止") { stopping = true; operation?.cancel() }
                        .disabled(stopping).accessibilityIdentifier("exports.stop")
                }
                ProgressView(value: Double(job.completed), total: Double(max(1, job.total)))
                Text(job.current?.project.name ?? "正在准备").font(.caption).lineLimit(1).foregroundStyle(.secondary)
            } else {
                if job.stopped || !job.saved.isEmpty || !job.failures.isEmpty {
                    Text((job.stopped ? "已停止 · " : "") + "已导出 \(job.saved.count) 张" +
                         (job.failures.isEmpty ? "" : " · 失败 \(job.failures.count) 张，已保留待重试"))
                        .font(.subheadline.bold()).accessibilityIdentifier("exports.summary")
                }
                if allDone || (job.selected.isEmpty && !job.saved.isEmpty) {
                    Button("完成") { dismiss() }.buttonStyle(Primary()).accessibilityIdentifier("exports.done")
                } else {
                    let invalid = job.oversized
                    Text(invalid > 0 ? "\(invalid) 张超出尺寸限制，请降低比例或取消勾选" :
                        "\(format)  ·  \(job.percent == 100 ? "原尺寸" : "\(job.percent)%")  ·  SDR")
                        .font(.footnote.monospacedDigit()).foregroundStyle(invalid > 0 ? Color.orange : Color.secondary)
                    Button {
                        if job.toFiles { picking = true } else { start(.album) }
                    } label: {
                        Label(job.toFiles ? "选择文件夹并导出 \(job.selected.count) 张" : "导出 \(job.selected.count) 张到相册",
                              systemImage: job.toFiles ? "folder" : "square.and.arrow.down")
                    }.buttonStyle(Primary()).disabled(job.selected.isEmpty || invalid > 0)
                        .accessibilityIdentifier("exports.start")
                }
            }
        }.padding(.horizontal, 20).padding(.vertical, 12).background(.regularMaterial)
    }
    private func start(_ destination: ExportDestination) {
        guard operation == nil else { return }
        stopping = false
        operation = Task {
            defer { operation = nil }
            await job.run(to: destination)
        }
    }
}

private struct ExportThumbnail: View {
    let item: ExportProject
    let background: String?
    @State private var image: CGImage?
    @State private var failed = false

    var body: some View {
        let frame = item.project.frame
        if frame.photoCornerPercent > 0 || EdgeSide.allCases.contains(where: { frame[$0].enabled && frame[$0].transparent && frame[$0].thickness > 0 }) {
            ZStack {
                if let image {
                    Checkerboard()
                    Image(decorative: image, scale: 1).resizable().scaledToFit()
                } else if failed {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                } else { ProgressView() }
            }.aspectRatio(item.layout.canvas.width / item.layout.canvas.height, contentMode: .fit)
            .task(id: background) {
                do {
                    failed = false
                    try await Task.sleep(for: .milliseconds(100))
                    let result = try await Painter(item.shot).draw(frame, background: background, maxPixels: 240)
                    if !Task.isCancelled { image = result.image }
                } catch { if !Task.isCancelled { image = nil; failed = true } }
            }
        } else {
            Thumb(url: item.project.preview, limit: 240, fill: false)
        }
    }
}
