import SwiftUI
import ImageCore
import PhotosUI
import UniformTypeIdentifiers

struct ImportReceipt: Identifiable, Codable, Sendable, Equatable {
    struct Entry: Identifiable, Codable, Sendable, Equatable {
        let id: UUID
        var name: String
        var shotID: String?
        var result: String
        var copied: Bool
    }
    var id = UUID()
    var date = Date()
    let fromPhotos: Bool
    let album: Bool
    var items: [Entry]
    var camera: String?
    var stored: Int { items.filter { $0.shotID != nil }.count }
    var copies: Int { items.filter(\.copied).count }
}

struct ImportHistory: View {
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var removing: ImportReceipt?
    @State private var busy = false
    @State private var error: String?
    var body: some View {
        NavigationStack {
            List {
                ForEach(library.data.imports) { receipt in
                    Section {
                        DisclosureGroup {
                            ForEach(receipt.items) { entry in entryView(entry, receipt: receipt) }
                            Button("清除此条记录", role: .destructive) { removing = receipt }
                        } label: {
                            VStack(alignment: .leading, spacing: 7) {
                                Text(receipt.camera ?? (receipt.fromPhotos ? "系统相册" : "文件或读卡器")).font(.headline)
                                Text("入库 \(receipt.stored) / \(receipt.items.count)" +
                                    (receipt.album ? "   ·   相册已存 \(receipt.copies)" : "   ·   仅存 App"))
                                    .font(.footnote).foregroundStyle(.secondary)
                            }.padding(.vertical, 4).accessibilityIdentifier("receipt.summary")
                        }
                    } header: { Text(receipt.date.formatted(date: .abbreviated, time: .standard)) }
                }
            }.scrollContentBackground(.hidden).background(Color.night.ignoresSafeArea())
            .overlay {
                if library.data.imports.isEmpty { ContentUnavailableView("还没有导入记录", systemImage: "clock") }
            }
            .navigationTitle("导入记录").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("完成") { dismiss() } }
        }
        .disabled(busy)
        .interactiveDismissDisabled(busy)
        .message($error)
        .alert("清除这条导入记录？", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
               presenting: removing) { receipt in
            Button("清除记录", role: .destructive) {
                Task {
                    do { try await library.update { try await $0.record(receipt, remove: true) } }
                    catch { self.error = error.localizedDescription }
                }
            }
            Button("取消", role: .cancel) {}
        } message: { _ in Text("照片、相框和系统相册中的副本都会保留。") }
    }
    private func entryView(_ entry: ImportReceipt.Entry, receipt: ImportReceipt) -> some View {
        let shot = library.data.shots.first { $0.id == entry.shotID }
        return HStack(spacing: 10) {
            if let shot { Thumb(url: shot.thumb).frame(width: 46, height: 46).tile(9) }
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.name).font(.subheadline).lineLimit(2)
                Text(entry.result).font(.caption).foregroundStyle(.secondary)
                if entry.shotID == nil {
                    Text("请从原来源重新选择，已导入的文件会去重。").font(.caption).foregroundStyle(.orange)
                } else if shot == nil { Text("本地副本已移除").font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            if let shot, receipt.album, !entry.copied {
                if shot.albumCopy { Text("已补存").font(.caption) }
                else {
                    Button("补存相册") {
                        busy = true
                        Task {
                            defer { busy = false }
                            do {
                                try await library.saveCopy(shot)
                                var copy = receipt
                                if let index = copy.items.firstIndex(where: { $0.id == entry.id }) {
                                    copy.items[index].copied = true
                                    copy.items[index].result = "已存入 App 和系统相册"
                                    try await library.update { try await $0.record(copy) }
                                }
                            } catch { self.error = error.localizedDescription }
                        }
                    }.font(.footnote).buttonStyle(.borderless)
                }
            }
        }.padding(.vertical, 5)
    }
}

struct ImportReview: View {
    let jobs: [Job]
    let initialAlbum: Bool
    let confirm: ([Job], Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var album = false
    @State private var chosen = Set<UUID>()
    @State private var sizes = [UUID: Int]()
    @State private var free: Int64?
    @State private var checking = true
    private var files: Bool { jobs.first?.url != nil }
    private var included: [Job] { jobs.filter { chosen.contains($0.id) } }
    private var bytes: Int64 { included.reduce(0) { $0 + Int64(sizes[$1.id] ?? 0) } }
    private var needed: Int64 { bytes * (files && album ? 2 : 1) }
    private var insufficient: Bool { if let free { return needed + 8_000_000 > free }; return false }
    private func display(_ size: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    if files { Toggle("同时保存到系统相册", isOn: $album) }
                    LabeledContent("保存位置", value: files && album ? "App 和系统相册" : "仅存 App")
                    LabeledContent("质量", value: "原文件 · 不重新压缩")
                    if bytes > 0 { LabeledContent("预计占用", value: display(needed)) }
                    if let free { LabeledContent("本机可用", value: display(free)) }
                } footer: {
                    Text(insufficient ? "可用空间不足，请减少数量或清理空间。" : "未知大小的项目将在读取时检查。已入库的原文件会按内容去重。")
                        .foregroundStyle(insufficient ? Color.orange : .secondary)
                }
                Section {
                    ForEach(jobs) { job in
                        Button {
                            if !chosen.insert(job.id).inserted { chosen.remove(job.id) }
                        } label: {
                            HStack {
                                Image(systemName: chosen.contains(job.id) ? "checkmark.circle.fill" : "circle")
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(job.name).foregroundStyle(.white).lineLimit(1)
                                    let type = job.url?.pathExtension ?? job.item?.supportedContentTypes.first?.preferredFilenameExtension
                                    Text((type?.uppercased() ?? "图片") + "  ·  " +
                                            (sizes[job.id].map { display(Int64($0)) } ?? "读取后确认大小"))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                } header: {
                    HStack {
                        Text("已选 \(chosen.count) / \(jobs.count)")
                        Spacer()
                        Button(chosen.count == jobs.count ? "清空" : "全选") {
                            chosen = chosen.count == jobs.count ? [] : Set(jobs.map(\.id))
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden).background(Color.night.ignoresSafeArea())
            .navigationTitle("确认导入").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
            .safeAreaInset(edge: .bottom) {
                Button("导入 \(chosen.count) 张照片") {
                    confirm(included, files && album)
                    dismiss()
                }.buttonStyle(Primary()).disabled(checking || insufficient || chosen.isEmpty)
                    .accessibilityIdentifier("import.confirm").padding(16)
            }
        }
        .task {
            chosen = Set(jobs.map(\.id))
            album = initialAlbum && files
            let urls = jobs.compactMap { job in job.url.map { (job.id, $0) } }
            let report = await Task.detached {
                let space = try? Vault.directory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
                var lengths = [UUID: Int]()
                for (id, url) in urls {
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    lengths[id] = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize
                }
                return (lengths, space?.volumeAvailableCapacityForImportantUsage)
            }.value
            sizes = report.0
            free = report.1
            checking = false
        }
    }
}
