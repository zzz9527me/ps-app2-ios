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
    var cooldownRemaining = 0
    private var cooldownTask: Task<Void,Never>?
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
        if !message.isEmpty { problem = nil }
        status = message
    }

    private func resetCooldown() {
        cooldownTask?.cancel()
        cooldownTask = nil
        cooldownRemaining = 0
    }

    /// Nikon needs roughly ten seconds to release a half-open PTP/IP session.
    /// Keep the retry control disabled during that window instead of letting
    /// rapid taps push the camera into a longer rejection state.
    private func beginCooldown(_ seconds: Int = 10) {
        cooldownTask?.cancel()
        cooldownRemaining = seconds
        cooldownTask = Task { [weak self] in
            for remaining in stride(from: seconds - 1, through: 0, by: -1) {
                do { try await Task.sleep(for: .seconds(1)) }
                catch { return }
                guard let self else { return }
                self.cooldownRemaining = remaining
            }
        }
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
        let host = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard CameraPolicy.local(host), !busy, cooldownRemaining == 0 else { return }
        disconnect()
        resetCooldown()
        problem = nil
        job = Task {
            defer { job = nil; importing = false }
            do {
                // Give DHCP and the iPhone Wi-Fi route a moment before opening
                // the camera's single PTP/IP command channel.
                status = "等待相机 Wi‑Fi 网络就绪…"
                try await Task.sleep(for: .milliseconds(800))
                var lastError: Error?
                for attempt in 0..<2 {
                    try Task.checkCancellation()
                    let camera = CameraSession(
                        command: WiFiPipe(address: host),
                        events: WiFiPipe(address: host, settle: .zero)
                    )
                    session = camera
                    status = attempt == 0 ? "正在识别 Z50II 并核对机身…" : "正在重新建立相机会话…"
                    do {
                        // AP firmware conflicts with a reused initiator GUID.
                        // A fresh identity is required for every attempt.
                        let found = try await camera.connect(id: UUID())
                        try Task.checkCancellation()
                        device = found
                        problem = nil
                        status = ""
                        resetCooldown()
                        monitor = Task { [weak self] in
                            do { try await camera.monitorStorage() }
                            catch {
                                guard !Task.isCancelled, let self, self.session === camera else { return }
                                self.problem = error.localizedDescription
                                self.disconnect()
                                self.beginCooldown()
                            }
                        }
                        return
                    } catch {
                        camera.cancel()
                        lastError = error
                        if Task.isCancelled { throw CancellationError() }
                        guard attempt == 0 else { break }
                        session = nil
                        status = "连接未完成，正在释放相机上的残留会话…"
                        try await Task.sleep(for: .seconds(1))
                    }
                }
                throw lastError ?? CameraError("连接相机超时，请确认手机仍连接相机 Wi‑Fi。")
            } catch {
                if Task.isCancelled || error is CancellationError {
                    disconnect("已停止连接。")
                } else {
                    problem = error.localizedDescription
                    disconnect()
                    beginCooldown()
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
    @AppStorage("camera.lastHost") private var address = CameraPolicy.defaultHost
    @State private var confirm = false
    @State private var album = false
    @State private var preview: PTPPhoto?
    @State private var filter = ""
    @State private var showAddress = false
    private var visible: [PTPPhoto] { browser.photos.filter { filter.isEmpty || $0.format == filter } }
    private var bytes: Int64 { browser.picked.reduce(0) { $0 + Int64($1.size) } }
    var body: some View {
        NavigationStack {
            content
            .navigationTitle("连接尼康相机").navigationBarTitleDisplayMode(.inline)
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
            .onDisappear { browser.disconnect() }
        }.interactiveDismissDisabled(browser.busy)
    }
    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let device = browser.device {
                    connected(device)
                    activity
                    if let reason = browser.problem { issue(reason) }
                } else {
                    setup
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
        if browser.session != nil {
            confirm = false
            browser.disconnect("已暂停。请重新连接并选择未完成的照片。")
        }
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 15) {
                Image(systemName: "wifi")
                    .font(.system(size: 27, weight: .semibold))
                    .foregroundStyle(Color.gold)
                    .frame(width: 62, height: 62)
                    .background(Color.gold.opacity(0.12), in: RoundedRectangle(cornerRadius: 19, style: .continuous))
                VStack(alignment: .leading, spacing: 5) {
                    Text("Z50II 无线传图").font(.title2.bold())
                    Text("相机热点直连 · 只读 PTP/IP").font(.footnote).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                Text("AP")
                    .font(.system(.caption, design: .monospaced, weight: .bold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 11).padding(.vertical, 6)
                    .background(Color.gold, in: Capsule())
            }
            .padding(19)
            .background(
                LinearGradient(colors: [Color.panel, Color(hex: "24231F")], startPoint: .topLeading, endPoint: .bottomTrailing),
                in: RoundedRectangle(cornerRadius: 23, style: .continuous)
            )
            .overlay(RoundedRectangle(cornerRadius: 23).stroke(Color.white.opacity(0.07), lineWidth: 1))

            VStack(alignment: .leading, spacing: 15) {
                HStack {
                    Text("连接步骤").font(.headline)
                    Spacer()
                    Text("通常约 15 秒").font(.caption).foregroundStyle(.secondary)
                }
                guideStep("1", title: "相机开启 AP 热点",
                          detail: "网络菜单 → 连接至智能设备 → Wi‑Fi 连接（AP 模式），停留在连接画面。")
                guideStep("2", title: "iPhone 加入相机 Wi‑Fi",
                          detail: "在系统“设置 → Wi‑Fi”选择相机显示的网络；无互联网时选择保持连接。")
                guideStep("3", title: "连接并确认机身",
                          detail: "退出可能占用相机的 SnapBridge 或 NX MobileAir，再回到这里点击下方按钮。")
            }
            .padding(18)
            .background(Color.panel, in: RoundedRectangle(cornerRadius: 22, style: .continuous))

            if browser.busy || !browser.status.isEmpty { activity }
            if let reason = browser.problem { issue(reason) }

            Button {
                let host = address.trimmingCharacters(in: .whitespacesAndNewlines)
                address = host
                browser.connect(host)
            } label: {
                HStack(spacing: 9) {
                    if browser.busy {
                        ProgressView().tint(.black)
                    } else {
                        Image(systemName: browser.cooldownRemaining > 0 ? "clock" : "link")
                    }
                    Text(connectButtonTitle)
                }
            }
            .buttonStyle(Primary())
            .disabled(!CameraPolicy.local(address.trimmingCharacters(in: .whitespacesAndNewlines)) || browser.busy || browser.cooldownRemaining > 0)
            .accessibilityIdentifier("camera.connect")

            Button {
                withAnimation(.easeInOut(duration: 0.2)) { showAddress.toggle() }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "slider.horizontal.3").foregroundStyle(Color.gold)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("连接地址").font(.subheadline.weight(.medium)).foregroundStyle(.white)
                        Text(address.isEmpty ? "未填写" : address).font(.caption.monospaced()).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.caption.bold()).foregroundStyle(.secondary)
                        .rotationEffect(.degrees(showAddress ? 180 : 0))
                }
                .padding(16)
                .background(Color.panel, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .buttonStyle(.plain).disabled(browser.busy)
            .accessibilityIdentifier("camera.advanced")

            if showAddress {
                VStack(alignment: .leading, spacing: 9) {
                    TextField("相机局域网地址", text: $address)
                        .keyboardType(.numbersAndPunctuation)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(15)
                        .background(Color.panel, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                        .accessibilityIdentifier("camera.host")
                    Text("相机热点直连默认是 192.168.1.1；仅相机接入同一路由器时，才需改成机身显示的实际地址。")
                        .font(.caption).foregroundStyle(.secondary).lineSpacing(3)
                }
            }

            Label("只读访问，不扫描蓝牙，不删除或改写相机文件", systemImage: "checkmark.shield")
                .font(.footnote).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, 2)
        }
    }

    private var connectButtonTitle: String {
        if browser.busy { return "正在连接相机…" }
        if browser.cooldownRemaining > 0 { return "请等待 \(browser.cooldownRemaining) 秒后重试" }
        return "连接 Z50II"
    }

    private func guideStep(_ number: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(number)
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(.black)
                .frame(width: 27, height: 27)
                .background(Color.gold, in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.footnote).foregroundStyle(.secondary).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder private var activity: some View {
        if !browser.status.isEmpty {
            HStack(alignment: .center, spacing: 12) {
                if browser.busy { ProgressView().tint(Color.gold) }
                VStack(alignment: .leading, spacing: 3) {
                    Text(browser.status).font(.subheadline.weight(.medium))
                    if browser.importing { Text(ByteCountFormatter.string(fromByteCount: Int64(browser.transferred), countStyle: .file)).monospacedDigit().font(.caption).foregroundStyle(.secondary) }
                    else if browser.busy && browser.device == nil { Text("请保持相机停留在 Wi‑Fi 连接画面").font(.caption).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 0)
            }
            .padding(15)
            .background(Color.gold.opacity(0.09), in: RoundedRectangle(cornerRadius: 17, style: .continuous))
        }
    }

    private func issue(_ reason: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 9) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text("连接未完成").font(.subheadline.weight(.semibold))
            }
            Text(reason).font(.footnote).foregroundStyle(.secondary).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
            if browser.cooldownRemaining > 0 {
                Text("请等待 \(browser.cooldownRemaining) 秒，让相机释放残留会话。连续点击会延长恢复时间。")
                    .font(.caption.weight(.medium)).foregroundStyle(Color.gold)
            } else {
                Text("确认手机仍连接相机 Wi‑Fi，并让相机停留在 Wi‑Fi 连接等待画面。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 17, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 17).stroke(Color.orange.opacity(0.25), lineWidth: 1))
    }

    @ViewBuilder private func connected(_ device: PTPDevice) -> some View {
        Label(device.model, systemImage: "camera.fill").font(.title3.bold()).foregroundStyle(Color.gold)
        Text("固件 \(device.firmware)   ·   序列号尾号 \(device.suffix)   ·   \(device.supportsPartial ? "分块读取" : "整文件读取")").font(.subheadline)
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
            Text("仅列出可识别且不超过 160 MB 的原片。长按可查看机身缩略图。传输支持分块读取；HEIF 与 NEF 的无线兼容性仍需按固件核对。")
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
