import SwiftUI
import ImageCore
import PhotoDomain

struct OutputOptions: Sendable, Equatable {
    var jpeg = true
    var quality = 92
    var width: Int
    var exif = false
    var keepAlpha = true
    var color = "FFFFFF"
    var background: String? { jpeg || !keepAlpha ? color : nil }
    func fits(_ layout: PhotoDomain.Layout) -> Bool {
        guard width > 0, width <= Int(layout.canvas.width), width <= 65535 else { return false }
        let height = layout.height(for: width)
        return height <= 65535 && width * height <= 65_000_000
    }
}
struct ExportView: View {
    let draft: Draft
    @Environment(\.dismiss) private var dismiss
    @State private var options: OutputOptions
    @State private var preview: CGImage?
    @State private var working = false
    @State private var done: URL?
    @State private var error: String?
    @State private var copied = false
    @State private var share = false
    @State private var shareResult: String?
    @State private var generating: Task<Void,Never>?
    @State private var widthText: String
    @FocusState private var entering: Bool
    init(draft: Draft) {
        self.draft = draft
        let rect = draft.layout.canvas
        let width = Int(rect.width)
        _options = State(initialValue: OutputOptions(width: width))
        _widthText = State(initialValue: String(width))
    }
    private var height: Int { draft.layout.height(for: options.width) }
    private var maxWidth: Int { Int(draft.layout.canvas.width) }
    private var valid: Bool {
        options.fits(draft.layout)
    }
    private var summary: String {
        let format = options.jpeg ? "JPEG  \(options.quality)%" : "PNG  无损"
        return "\(format)   ·   \(options.width) × \(height) px"
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ZStack {
                        Checkerboard()
                        if let preview {
                            Image(decorative: preview, scale: 1).resizable().scaledToFit()
                        } else { ProgressView() }
                    }.aspectRatio(draft.layout.canvas.width/draft.layout.canvas.height, contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: 300)
                    if let done { result(done) }
                    else { controls.disabled(working) }
                }.page()
            }.scrollDismissesKeyboard(.interactively)
            .background(Color.night.ignoresSafeArea())
            .navigationTitle(done == nil ? "导出成片" : "已生成成片").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(done == nil ? "取消" : "完成") { generating?.cancel(); dismiss() }.disabled(working)
                }
                ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("完成") { entering = false } }
            }
            .safeAreaInset(edge: .bottom) {
                if done == nil {
                    VStack(spacing: 6) {
                        Text(valid ? summary : "尺寸超过限制，请选择较小比例或调整宽度").font(.footnote.monospacedDigit())
                        Button { generate() } label: {
                            if working { ProgressView().tint(.black) }
                            else { Text("确认生成") }
                        }.buttonStyle(Primary()).disabled(working || !valid || preview == nil)
                            .accessibilityIdentifier("generate.frame")
                        if generating != nil { Button("停止生成") { generating?.cancel() } }
                    }.padding(.horizontal, 20).padding(.vertical, 10).background(.regularMaterial)
                }
            }
            .task(id: options.background) {
                guard done == nil else { return }
                preview = nil
                do {
                    let image = try await draft.painter.draw(draft.frame, background: options.background).image
                    if !Task.isCancelled { preview = image }
                } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
            }
            .interactiveDismissDisabled(working)
            .message($error)
        }
    }
    private var controls: some View {
        VStack(alignment: .leading, spacing: 14) {
            ExportFormatControls(options: $options)
            Divider()
            HStack {
                Text("宽度")
                TextField("像素", text: $widthText).keyboardType(.numberPad).focused($entering)
                    .multilineTextAlignment(.trailing).textFieldStyle(.roundedBorder).frame(width: 100)
                    .onChange(of: widthText) { _, text in
                        let n = Int(text) ?? 0
                        options.width = (1...131070).contains(n) ? n : 0
                    }
                Text("× \(height) px").monospacedDigit().foregroundStyle(.secondary)
                Spacer()
                Menu("比例") {
                    ForEach([100,75,50,25],id: \.self) { p in
                        Button("\(p)%") { widthText = String(max(1,maxWidth*p/100)) }
                    }
                }
            }
            Text("整幅宽度上限 \(maxWidth) px，成片最多 6500 万像素。导出为 SDR。")
                .font(.caption).foregroundStyle(.secondary)
            ExportMetadataControls(options: $options)
        }
    }
    private func result(_ url: URL) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(summary).font(.headline.monospacedDigit())
            Text(copied ? "已存入系统相册" : "成片已生成，请保存到相册或通过分享存到文件。")
                .foregroundStyle(.secondary).font(.subheadline)
            Button {
                working = true
                Task {
                    defer { working = false }
                    do { try await Album.add(url); copied = true }
                    catch { self.error = error.localizedDescription }
                }
            } label: { Label(copied ? "已保存" : "存入系统相册", systemImage: copied ? "checkmark" : "square.and.arrow.down") }
                .buttonStyle(Primary()).disabled(working || copied).accessibilityIdentifier("save.album")
            Button { share = true } label: { Label("分享或存储到文件", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity, minHeight: 46) }
                .sheet(isPresented: $share) {
                    SystemShare(url: url) { message in shareResult = message; share = false }
                }
            if let shareResult { Text(shareResult).foregroundStyle(.secondary).font(.footnote) }
        }
    }
    private func generate() {
        entering = false
        working = true
        generating = Task {
            defer { working = false; generating = nil }
            do {
                let url = try await draft.painter.export(draft.frame, options: options)
                try Task.checkCancellation()
                let decoded = try await Task.detached { try Studio.decode(url, limit: 1600) }.value
                try Task.checkCancellation()
                preview = decoded
                done = url
            } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
        }
    }
}
private struct SystemShare: UIViewControllerRepresentable {
    let url: URL
    let complete: @MainActor (String) -> Void
    func makeUIViewController(context: Context) -> UIActivityViewController {
        let view = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        view.completionWithItemsHandler = { _, success, _, error in
            let message = error?.localizedDescription ?? (success ? "分享操作完成" : "已取消分享")
            Task { @MainActor in complete(message) }
        }
        return view
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct ExportFormatControls: View {
    @Binding var options: OutputOptions
    var body: some View {
        VStack(spacing: 14) {
            Picker("格式", selection: $options.jpeg) {
                Text("JPEG").tag(true); Text("PNG · 无损").tag(false)
            }.pickerStyle(.segmented)
            if options.jpeg {
                Adjustment(title: "质量", value: Binding(get: { Double(options.quality) }, set: { options.quality = Int($0.rounded()) }),
                    range: 1...100, step: 1, onEdit: { _ in })
            } else { Toggle("保留透明背景", isOn: $options.keepAlpha) }
            if options.background != nil {
                HStack {
                    Text("透明区域底色")
                    Spacer()
                    Text("#"+options.color).font(.caption.monospaced()).foregroundStyle(.secondary)
                    ColorPicker("合成底色", selection: Binding(get: { Color(hex: options.color) },
                        set: { options.color = $0.rgb }), supportsOpacity: false).labelsHidden()
                }
            }
        }
    }
}

struct ExportMetadataControls: View {
    @Binding var options: OutputOptions
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Toggle("保留拍摄信息", isOn: $options.exif)
            Text(options.exif ? "按原片及格式可用情况保留机型、镜头、焦距、光圈、快门、ISO 和拍摄日期。始终省略位置和设备序列号。" :
                    "不复制原片拍摄信息及位置信息。")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}
