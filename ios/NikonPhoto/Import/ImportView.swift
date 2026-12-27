import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import ImageCore

private struct PickedFile: Transferable {
    let url: URL
    let name: String
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { file in
            let target = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.copyItem(at: file.file, to: target)
            return PickedFile(url: target, name: file.file.lastPathComponent)
        }
    }
}

enum Album {
    static func add(_ url: URL) async throws {
        try await requestAccess()
        try await addAuthorized(url)
    }
    static func requestAccess() async throws {
        let access = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard access == .authorized || access == .limited else {
            throw StudioError("请在“设置”中允许添加照片，然后重试。")
        }
    }
    static func addAuthorized(_ url: URL) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            let options = PHAssetResourceCreationOptions()
            options.shouldMoveFile = false
            request.addResource(with: .photo, fileURL: url, options: options)
        }
    }
}
extension Library {
    func saveCopy(_ shot: Shot) async throws {
        guard !shot.albumCopy && data.shots.first(where: { $0.id == shot.id })?.albumCopy != true else { return }
        guard pendingCopies.insert(shot.id).inserted else { throw StudioError("正在保存此照片。") }
        defer { pendingCopies.remove(shot.id) }
        try await Album.add(shot.original)
        guard var copy = data.shots.first(where: { $0.id == shot.id }) else { return }
        copy.albumCopy = true
        try await update { try await $0.save(copy) }
    }
}
struct Job: Identifiable {
    let id = UUID()
    var name: String
    var item: PhotosPickerItem?
    var url: URL?
    var shot: Shot?
    var status = "等待导入"
    var failed = false
    var done = false
    var copied = false
}
private struct ImportSelection: Identifiable {
    let id = UUID()
    let jobs: [Job]
    let album: Bool
}

struct ImportView: View {
    @Environment(Library.self) private var library
    @State private var selected = [PhotosPickerItem]()
    @State private var camera = false
    @State private var files = false
    @State private var album = false
    @State private var jobs = [Job]()
    @State private var pending: ImportSelection?
    @State private var history = false
    @State private var batchID = UUID()
    @State private var started = Date()
    @State private var requestedCopy = false
    @State private var work: Task<Void, Never>?
    @State private var error: String?
    private var running: Bool { work != nil }
    private var successes: Int { jobs.filter { $0.shot != nil }.count }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Header(tag: "IMPORT", title: "导入照片") {
                    Button { history = true } label: { RoundIcon("clock.arrow.circlepath") }
                        .disabled(running).accessibilityLabel("导入记录").accessibilityIdentifier("import.history")
                }
                VStack(spacing: 12) {
                    #if CAMERA_TRIAL || DEBUG
                    Button { camera = true } label: {
                        ActionRow(symbol: "camera.fill", title: "尼康无线直连", detail: "Z50II  ·  Wi-Fi 只读验证")
                    }.accessibilityIdentifier("camera.open")
                    #endif
                    PhotosPicker(selection: $selected, selectionBehavior: .ordered, matching: .images,
                                 preferredItemEncoding: .current) {
                        ActionRow(symbol: "photo.on.rectangle.angled", title: "从系统相册选择", detail: "只读取你选中的照片")
                    }
                    Button { files = true } label: {
                        ActionRow(symbol: "sdcard", title: "从文件或读卡器导入", detail: "浏览本机、iCloud 云盘或外接存储卡")
                    }
                }.buttonStyle(.plain).disabled(running)
                if !jobs.isEmpty { results }
                settings

            }.page()
        }.background(Color.night.ignoresSafeArea())
        #if DEBUG && targetEnvironment(simulator)
        .onAppear {
            if ProcessInfo.processInfo.arguments.contains("show-camera") { camera = true }
            if ProcessInfo.processInfo.arguments.contains("show-review"),
               let url = Bundle.main.url(forResource: "Alpenglow", withExtension: "jpg") {
                pending = ImportSelection(jobs: [Job(name: "暮色山湖.jpg", url: url)], album: false)
            }
        }
        #endif
        .onChange(of: selected) { _, items in
            guard !items.isEmpty else { return }
            let list = items.enumerated().map { Job(name: "相册照片 \($0.offset+1)", item: $0.element) }
            pending = ImportSelection(jobs: list, album: false)
            selected = []
        }
        #if CAMERA_TRIAL || DEBUG
        .sheet(isPresented: $camera) { CameraView() }
        #endif
        .fileImporter(isPresented: $files, allowedContentTypes: Self.types, allowsMultipleSelection: true) { result in
            do {
                let urls = try result.get()
                guard !urls.isEmpty else { return }
                let list = urls.map { Job(name: $0.lastPathComponent, url: $0) }
                pending = ImportSelection(jobs: list, album: album)
            } catch {
                if (error as NSError).code != NSUserCancelledError { self.error = error.localizedDescription }
            }
        }
        .sheet(isPresented: $history) { ImportHistory() }
        .sheet(item: $pending) { batch in
            ImportReview(jobs: batch.jobs, initialAlbum: batch.album) { list, copy in
                jobs = list
                batchID = UUID()
                started = Date()
                requestedCopy = copy
                album = false
                start()
            }
        }
        .message($error)
    }
    private static var types: [UTType] {
        var kinds: [UTType] = [.jpeg, .heic, .heif, .png, UTType(filenameExtension: "hif") ?? .heif]
        if Vault.trial { kinds.append(UTType(filenameExtension: "nef") ?? .rawImage) }
        return kinds
    }
    @ViewBuilder private var settings: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("保存位置")
            Toggle(isOn: $album) {
                Text("同时保存到系统相册").font(.body.weight(.medium))
            }.tint(Color.gold).disabled(running)
            Text("默认仅存入 App。相册中选取的照片不会重复写入相册。")
                .font(.footnote).lineSpacing(4).foregroundStyle(.secondary)
        }.padding(18).background(Color.panel, in: RoundedRectangle(cornerRadius: 20))
        VStack(alignment: .leading, spacing: 12) {
            Label("读卡器导入", systemImage: "sdcard").font(.headline)
            Text("将 SD 卡插入连接 iPhone 的读卡器，在“文件”中打开存储卡的 DCIM 文件夹，选择照片。")
                .font(.subheadline).foregroundStyle(.secondary).lineSpacing(4)
            if Vault.trial {
                Text("Z50II NEF 使用系统 RAW 显影，机型及压缩模式尚待实拍核对。不支持的文件会提示原因。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Text(Vault.trial ? "JPEG   /   HEIF   /   PNG   /   NEF" : "JPEG   /   HEIF   /   PNG").font(.system(.caption, design: .monospaced)).foregroundStyle(Color.gold)
        }.padding(.horizontal, 4)
    }
    private var results: some View {
        VStack(spacing: 12) {
            HStack {
                Text("已入库 \(successes) / \(jobs.count)").font(.headline).monospacedDigit()
                Spacer()
                if running { Button("停止") { work?.cancel() } }
                else if jobs.contains(where: { !$0.done }) {
                    Button("重试未完成项") { start() }
                }
            }
            if !running {
                HStack {
                    Text("失败 \(jobs.filter(\.failed).count)  ·  未开始 \(jobs.filter { !$0.done && !$0.failed }.count)")
                    Spacer()
                    if requestedCopy { Text("相册已存 \(jobs.filter(\.copied).count)") }
                }.font(.caption).foregroundStyle(.secondary)
            }
            ProgressView(value: Double(jobs.filter(\.done).count), total: Double(max(1,jobs.count)))
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(jobs) { job in
                        HStack {
                            if let shot = job.shot { Thumb(url: shot.thumb).frame(width: 48, height: 48).tile(8) }
                            VStack(alignment: .leading, spacing: 3) {
                                Text(job.name).font(.subheadline).lineLimit(1)
                                Text(job.status).font(.caption).foregroundStyle(job.failed ? Color.orange : .secondary)
                            }
                            Spacer()
                            if let shot = job.shot, !running {
                                Button("编辑") { library.open(shot) }
                            }
                        }
                    }
                }
            }.frame(height: min(176, CGFloat(jobs.count) * 65))
            if !running && successes > 0 {
                Button { jobs = []; library.tab = 0 } label: { Text("查看照片库") }.buttonStyle(Primary()).accessibilityIdentifier("import.done")
            }
        }.padding(16).background(Color.panel, in: RoundedRectangle(cornerRadius: 20))
    }
    private func checkpoint(_ vault: Vault) async {
        let items = jobs.map { job in
            ImportReceipt.Entry(id: job.id, name: job.name, shotID: job.shot?.id,
                                result: job.status, copied: job.copied)
        }
        let receipt = ImportReceipt(id: batchID, date: started, fromPhotos: jobs.first?.item != nil,
                                    album: requestedCopy, items: items)
        do { try await vault.record(receipt) }
        catch { self.error = "无法保存导入记录，请在照片库核对本次结果。" }
    }
    private func start() {
        guard let vault = library.vault, work == nil else { return }
        work = Task {
            defer { work = nil }
            await checkpoint(vault)
            for i in jobs.indices where !jobs[i].done {
                if Task.isCancelled { jobs[i].status = "已停止"; break }
                jobs[i].status = "读取中…"
                jobs[i].failed = false
                do {
                    let duplicate: Bool
                    let shot: Shot
                    if let copy = jobs[i].shot { (shot, duplicate) = (copy, true) }
                    else if let item = jobs[i].item {
                        guard let file = try await item.loadTransferable(type: PickedFile.self) else {
                            throw StudioError("读取失败，请重新选择照片。")
                        }
                        defer { try? FileManager.default.removeItem(at: file.url) }
                        (shot, duplicate) = try await vault.ingest(file.url, name: file.name, allowRaw: Vault.trial)
                    } else if let url = jobs[i].url {
                        (shot, duplicate) = try await vault.ingest(url, name: nil, allowRaw: Vault.trial)
                    } else { throw StudioError("请重新选择文件。") }
                    jobs[i].shot = shot
                    jobs[i].name = shot.name
                    jobs[i].status = duplicate ? "已在照片库，跳过重复文件" : "已存入 App"
                    if requestedCopy && jobs[i].url != nil {
                        try Task.checkCancellation()
                        library.data = try await vault.catalog()
                        try await library.saveCopy(shot)
                        jobs[i].copied = true
                        jobs[i].status = "已存入 App 和系统相册"
                    }
                    jobs[i].done = true
                } catch {
                    jobs[i].failed = true
                    let reason = Task.isCancelled ? "已停止" : error.localizedDescription
                    jobs[i].status = (jobs[i].shot == nil ? "" : "已入库，相册未确认。") + reason
                }
                await checkpoint(vault)
            }
            if Task.isCancelled {
                for i in jobs.indices where !jobs[i].done && !jobs[i].failed { jobs[i].status = "已停止" }
                await checkpoint(vault)
            }
            do { library.data = try await vault.catalog() }
            catch { self.error = error.localizedDescription }
        }
    }
}
