#if CAMERA_TRIAL || DEBUG
import SwiftUI
import PhotoDomain
import ImageCore

@MainActor @Observable final class CameraBrowser {
    var session: CameraSession?
    var device: PTPDevice?
    var selected = Set<UInt32>()
    var photos = [PTPPhoto]()
    var thumbs = [UInt32:CGImage]()
    private var currentFile: UInt32?
    private var monitor: Task<Void,Never>?
    var available: Int?
    var loaded = 0
    var status = ""
    var problem: String?
    var job: Task<Void,Never>?
    var transferred = 0
    var busy: Bool { job != nil }
    var picked: [PTPPhoto] { photos.filter { selected.contains($0.id) } }
    var summaries = [ImportReceipt.Entry]()
    var importing = false

    func disconnect(_ message: String = "") {
        monitor?.cancel()
        monitor = nil
        currentFile = nil
        session?.cancel()
        session = nil
        job?.cancel()
        device = nil
        available = nil
        photos.removeAll()
        selected.removeAll()
        thumbs.removeAll()
        loaded = 0
        status = message
    }

    private func run(_ operation: @escaping @MainActor (CameraSession) async throws -> Void) {
        guard let current = session, !busy else { return }
        problem = nil
        job = Task {
            defer { job = nil; importing = false }
            do {
                try await operation(current)
                try Task.checkCancellation()
                status = ""
            } catch {
                if !Task.isCancelled { problem = error.localizedDescription; disconnect() }
            }
        }
    }
    func connect(_ host: String) {
        guard CameraPolicy.local(host), !busy else { return }
        disconnect()
        session = CameraSession(command: WiFiPipe(address: host), events: WiFiPipe(address: host))
        status = "正在确认机型和读取能力…"
        run { camera in
            let key = "camera.initiator"
            let id = UserDefaults.standard.string(forKey: key).flatMap(UUID.init(uuidString:)) ?? UUID()
            UserDefaults.standard.set(id.uuidString, forKey: key)
            let found = try await camera.connect(id: id)
            try Task.checkCancellation()
            self.device = found
            self.monitor = Task { [weak self] in
                do { try await camera.monitorStorage() }
                catch {
                    guard !Task.isCancelled, let self, self.session === camera else { return }
                    self.problem = error.localizedDescription
                    self.disconnect()
                }
            }
        }
    }
    func loadPage() {
        status = "正在读取卡片目录…"
        run { camera in
            if self.available == nil {
                let count = try await camera.browse()
                try Task.checkCancellation()
                self.available = count
            }
            let page = try await camera.next()
            try Task.checkCancellation()
            self.loaded += page.count
            let visible = page.filter(\.eligible)
            self.photos.append(contentsOf: visible)
            self.photos.sort { ($0.date,$0.id) > ($1.date,$1.id) }
            if self.device?.thumbnails == true {
                for photo in visible {
                    self.status = "正在读取缩略图 · \(photo.name)"
                    do {
                        let bytes = try await camera.thumbnail(photo)
                        try Task.checkCancellation()
                        let preview = await Task.detached(priority: .utility) { Studio.cameraThumbnail(bytes) }.value
                        try Task.checkCancellation()
                        if let preview {
                            if self.thumbs.count >= 96, let old = self.photos.first(where: { self.thumbs[$0.id] != nil }) {
                                self.thumbs.removeValue(forKey: old.id)
                            }
                            self.thumbs[photo.id] = preview
                        }
                    } catch {
                        // A camera may not offer a preview for every format.
                        guard error is CameraResponse else { throw error }
                    }
                }
            }
        }
    }

    func transfer(_ batch: [PTPPhoto], album: Bool, library: Library) {
        guard !batch.isEmpty, let vault = library.vault, session != nil, !busy else { return }
        importing = true
        summaries = []
        let batchID = UUID(), date = Date()
        run { camera in
            var receipt = ImportReceipt(id: batchID, date: date, fromPhotos: false, album: album,
                items: batch.map { .init(id: UUID(), name: $0.name, shotID: nil, result: "未完成，请重新选择", copied: false) },
                camera: self.device?.model)
            try await vault.record(receipt)
            for (index, photo) in batch.enumerated() {
                try Task.checkCancellation()
                self.status = "\(index+1) / \(batch.count)  ·  \(photo.name)"
                self.currentFile = photo.id
                self.transferred = 0
                let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                defer { try? FileManager.default.removeItem(at: temp) }
                var received = false
                do {
                    if let free = try temp.deletingLastPathComponent().resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage,
                       free < Int64(photo.size) * (album ? 3 : 2) + 8_000_000 {
                        throw StudioError("剩余空间不足，已停止下载。")
                    }
                    try await camera.fetch(photo, to: temp) { amount in
                        Task { @MainActor in
                            if self.session === camera && self.importing && self.currentFile == photo.id { self.transferred = max(self.transferred, amount) }
                        }
                    }
                    received = true
                    let (shot, duplicate) = try await vault.ingest(temp, name: photo.name, expectedFormat: photo.format, allowRaw: true)
                    receipt.items[index].shotID = shot.id
                    receipt.items[index].result = duplicate ? "已在照片库" : "已存入 App"
                    self.selected.remove(photo.id)
                    try await vault.record(receipt)
                    library.data = try await vault.catalog()
                    if album && !duplicate {
                        try Task.checkCancellation()
                        try await library.saveCopy(shot)
                        receipt.items[index].copied = true
                        receipt.items[index].result = "已存入 App 和系统相册"
                    }
                } catch {
                    let reason = Task.isCancelled ? "已停止" : error.localizedDescription
                    receipt.items[index].result = (receipt.items[index].shotID == nil ? "" : "已入库，请核对相册。") + reason
                    if !received || Task.isCancelled {
                        self.summaries = Array(receipt.items.prefix(index+1))
                        try await vault.record(receipt)
                        library.data = try await vault.catalog()
                        throw error
                    }
                }
                self.summaries = Array(receipt.items.prefix(index+1))
                try await vault.record(receipt)
                library.data = try await vault.catalog()
            }
        }
    }
}

struct CameraView: View {
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var browser = CameraBrowser()
    @State private var nearby = NearbyCameras()
    @State private var address = ""
    @State private var confirm = false
    @State private var album = false
    @State private var preview: PTPPhoto?
    @State private var filter = ""
    private var visible: [PTPPhoto] { browser.photos.filter { filter.isEmpty || $0.format == filter } }
    private var bytes: Int64 { browser.picked.reduce(0) { $0 + Int64($1.size) } }
    var body: some View {
        NavigationStack {
            content
            .navigationTitle("Z50II 无线直连").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("完成") { dismiss() }.disabled(browser.busy)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if browser.session != nil {
                        Button(browser.busy ? "停止" : "断开") { browser.disconnect("已断开。已入库的照片会保留。") }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if !browser.selected.isEmpty && !browser.busy {
                    Button("确认导入 \(browser.selected.count) 张  ·  \(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))") { confirm = true }
                        .buttonStyle(Primary()).padding(16).background(.thinMaterial)
                }
            }
            .sheet(item: $preview) { photo in showPreview(photo) }
            .confirmationDialog("从此相机下载原文件？", isPresented: $confirm, titleVisibility: .visible) {
                Button("导入 \(browser.selected.count) 张") {
                    browser.transfer(browser.picked, album: album, library: library)
                    album = false
                }
            } message: {
                Text(album ? "新片将另存系统相册，原片可能含位置。请保持在前台，不要更换存储卡。" : "仅保存到 App。请保持在前台，不要更换存储卡。")
            }
            .onChange(of: phase, phaseChanged)
            .onDisappear { nearby.stop(); browser.disconnect() }
        }.interactiveDismissDisabled(browser.busy)
    }
    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let device = browser.device { connected(device) }
                else { setup }
                if !browser.status.isEmpty {
                    HStack {
                        if browser.busy { ProgressView() }
                        Text(browser.status)
                    }.font(.subheadline)
                    if browser.importing { Text(ByteCountFormatter.string(fromByteCount: Int64(browser.transferred), countStyle: .file)).monospacedDigit() }
                }
                if let reason = browser.problem {
                    Label(reason, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                }
                if !browser.summaries.isEmpty {
                    SectionTitle("本次入库", browser.summaries.filter { $0.shotID != nil }.count)
                    ForEach(browser.summaries) { entry in
                        LabeledContent(entry.name, value: entry.result).font(.footnote)
                    }
                }
            }.page().padding(.top, 10)
        }
        .background(Color.night.ignoresSafeArea())
    }
    private func showPreview(_ photo: PTPPhoto) -> some View {
        VStack {
            if let image = browser.thumbs[photo.id] {
                Image(decorative: image, scale: 1).resizable().scaledToFit()
            }
            Text(photo.name).font(.headline)
            Text("机身缩略图  ·  \(photo.width) × \(photo.height) px 原片").font(.footnote)
            Button("完成") { preview = nil }.padding()
        }.padding()
    }

    private func phaseChanged(_ previous: ScenePhase, _ current: ScenePhase) {
        guard current == .background else { return }
        nearby.stop()
        if browser.session != nil {
            confirm = false
            browser.disconnect("已暂停。请重新连接并选择未完成的照片。")
        }
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: 18) {
            Label("只读验证  ·  PTP/IP", systemImage: "camera.fill").foregroundStyle(Color.gold).font(.headline)
            Text("在机身选择“网络 → 连接至智能设备 → Wi-Fi 连接（AP mode）”，再到 iPhone 设置中加入相机显示的网络。")
            Text("从 Wi-Fi 详情查看“路由器”，核对它是自己的相机后输入该地址。若没有地址，请查看机身网络信息。")
            TextField("相机 IPv4 地址", text: $address)
                .keyboardType(.numbersAndPunctuation).textInputAutocapitalization(.never).autocorrectionDisabled()
                .padding(16).background(Color.panel, in: RoundedRectangle(cornerRadius: 14)).accessibilityIdentifier("camera.host")
            Button("连接并核对机身") { nearby.stop(); browser.connect(address) }
                .buttonStyle(Primary()).disabled(!CameraPolicy.local(address) || browser.busy).accessibilityIdentifier("camera.connect")
            Text("只访问你指定的局域网地址。机身若要求专用配对，请改用 SnapBridge 或读卡器。")
                .font(.footnote).foregroundStyle(.secondary)
            Divider()
            Button(nearby.searching ? "停止搜索" : "通过蓝牙辨认附近相机") {
                if nearby.searching { nearby.stop() } else { nearby.search() }
            }.disabled(browser.busy)
            ForEach(nearby.names.keys.sorted(by: { $0.uuidString < $1.uuidString }), id: \.self) { key in
                LabeledContent(nearby.names[key] ?? "Nikon", value: String(key.uuidString.suffix(4)))
            }
            if !nearby.message.isEmpty { Text(nearby.message).font(.footnote).foregroundStyle(.secondary) }
        }.font(.subheadline).lineSpacing(4)
    }

    @ViewBuilder private func connected(_ device: PTPDevice) -> some View {
        Label(device.model, systemImage: "camera.fill").font(.title3.bold()).foregroundStyle(Color.gold)
        Text("固件 \(device.firmware)   ·   序列号尾号 \(device.suffix)").font(.subheadline)
        if let count = browser.available {
            Text("已读取 \(browser.loaded) / \(count) 项   ·   可选 \(browser.photos.count) 张").font(.footnote)
            Picker("格式", selection: $filter) {
                Text("全部").tag("")
                ForEach(["JPEG","HEIF","NEF"], id: \.self) { Text($0).tag($0) }
            }.pickerStyle(.segmented)
            HStack {
                Button("选中当前列表") { browser.selected.formUnion(visible.map(\.id)) }
                Spacer()
                Button("清空") { browser.selected.removeAll() }
            }.disabled(browser.busy)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104))], spacing: 12) {
                ForEach(visible) { item in tile(item) }
            }.disabled(browser.busy)
            if count == 0 { Text("存储卡为空") }
            else if browser.loaded < count { Button("读取下一页") { browser.loadPage() }.disabled(browser.busy) }
            Toggle("新片同时保存到系统相册", isOn: $album).disabled(browser.busy)
            Text("仅列出可识别且不超过 160 MB 的原片。长按可查看已取得的机身缩略图。NEF 显影仍需核对。")
                .font(.footnote).foregroundStyle(.secondary)
        } else {
            Button("确认机身，读取存储卡") { browser.loadPage() }.buttonStyle(Primary()).disabled(browser.busy)
        }
    }

    private func tile(_ item: PTPPhoto) -> some View {
        let selected = browser.selected.contains(item.id)
        return VStack(alignment: .leading) {
            ZStack(alignment: .topTrailing) {
                Color.panel.aspectRatio(1,contentMode: .fit).overlay {
                    if let image = browser.thumbs[item.id] {
                        Image(decorative: image, scale: 1).resizable().scaledToFit()
                    } else { Text(item.format).font(.caption.bold()) }
                }.tile(12)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle").foregroundStyle(selected ? Color.gold : .white)
                    .background(.black.opacity(0.5), in: Circle()).padding(6)
            }
            Text(item.name).font(.caption2).lineLimit(1)
            Text(ByteCountFormatter.string(fromByteCount: Int64(item.size), countStyle: .file)).font(.caption2).foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
        .onTapGesture { if selected { browser.selected.remove(item.id) } else { browser.selected.insert(item.id) } }
        .onLongPressGesture { if browser.thumbs[item.id] != nil { preview = item } }
        .accessibilityAddTraits(.isButton).accessibilityValue(selected ? "已选" : "未选")
    }
}
#endif
