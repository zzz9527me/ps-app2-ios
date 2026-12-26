import SwiftUI
import Photos
import UIKit
import ImageCore

struct OutputOptions {
    var jpeg = true
    var quality = 92
    var width = 2400
    var exif = false
    var background = "FFFFFF"
}
struct ExportView: View {
    let draft: Draft
    @Environment(\.dismiss) private var dismiss
    @State private var options = OutputOptions()
    @State private var working = false
    @State private var done: URL?
    @State private var error: String?
    @State private var saveAlbum = false
    @State private var copied = false
    var body: some View {
        NavigationStack {
            List {
                Section("输出格式") {
                    Picker("格式", selection: $options.jpeg) {
                        Text("JPEG").tag(true); Text("PNG").tag(false)
                    }.pickerStyle(.segmented)
                    if options.jpeg {
                        HStack { Text("质量"); Slider(value: Binding(get: { Double(options.quality) }, set: { options.quality = Int($0.rounded()) }), in: 1...100, step: 1); Text("\(options.quality)").monospacedDigit() }
                    } else {
                        Toggle("保留透明背景", isOn: Binding(get: { options.background.isEmpty }, set: { options.background = $0 ? "" : "FFFFFF" }))
                        if !options.background.isEmpty { ColorPicker("合成底色", selection: Binding(get: { Color(hex: options.background) }, set: { options.background = $0.rgb }), supportsOpacity: false) }
                    }
                }
                Section("输出尺寸") {
                    HStack { Text("宽度"); Spacer(); TextField("像素", value: $options.width, format: .number).keyboardType(.numberPad).multilineTextAlignment(.trailing) }
                    Text("按原相框比例计算高度。最大 65 MP。").font(.caption).foregroundStyle(.secondary)
                }
                Section("拍摄信息") {
                    Toggle("保留可公开拍摄信息", isOn: $options.exif)
                    Text(options.exif ? "复制相机、镜头、曝光和日期，不复制 GPS。" : "不复制原片的可选拍摄信息，方向和尺寸仍会正确写入。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let image = done {
                    Section {
                        ShareLink(item: image) { Label("分享成片", systemImage: "square.and.arrow.up") }
                        Button("存入系统照片库") {
                            Task {
                                do {
                                    let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
                                    guard status == .authorized || status == .limited else { throw StudioError("请在设置中允许添加照片。") }
                                    try await PHPhotoLibrary.shared().performChanges {
                                        let req = PHAssetCreationRequest.forAsset()
                                        let opt = PHAssetResourceCreationOptions(); opt.shouldMoveFile = false
                                        req.addResource(with: .photo, fileURL: image, options: opt)
                                    }
                                    copied = true
                                } catch { error = error.localizedDescription }
                            }
                        }
                        if copied { Label("已添加到系统照片库", systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
                    } header: { Text("导出完成") }
                }
                if let preview = draft.preview {
                    Section("最终预览") { Image(decorative: preview.image, scale: 1).resizable().aspectRatio(contentMode: .fit).frame(maxHeight: 260).tile(8) }
                }
            }
            .navigationTitle("导出成片").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(working ? "生成中…" : "生成成片") { generate() }.disabled(working)
                }
            }
            .message($error)
            .onAppear { options.width = min(2400, Int(draft.layout.canvas.width)) }
        }
    }
    private func generate() {
        working = true; done = nil
        Task {
            defer { working = false }
            do { done = try await draft.painter.export(draft.frame, options: options) }
            catch { error = error.localizedDescription }
        }
    }
}
