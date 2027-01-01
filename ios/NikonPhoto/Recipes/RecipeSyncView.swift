import SwiftUI
import PhotoDomain

@MainActor @Observable final class RecipeCameraClient {
    var session: CameraSession?
    var device: PTPDevice?
    var slots = [CameraPictureControlSlot]()
    var status = ""
    var problem: String?
    var notice: String?
    var busy = false
    var writing = false
    var cooldownRemaining = 0
    private var monitor: Task<Void, Never>?
    private var cooldownTask: Task<Void, Never>?

    func disconnect(_ message: String = "") {
        monitor?.cancel(); monitor = nil
        session?.cancel(); session = nil
        device = nil
        slots = []
        writing = false
        if !message.isEmpty { problem = nil; notice = nil }
        status = message
    }

    private func resetCooldown() {
        cooldownTask?.cancel(); cooldownTask = nil; cooldownRemaining = 0
    }

    private func beginCooldown() {
        cooldownTask?.cancel()
        cooldownRemaining = 10
        cooldownTask = Task { [weak self] in
            for remaining in stride(from: 9, through: 0, by: -1) {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                guard let self else { return }
                self.cooldownRemaining = remaining
            }
        }
    }

    func connect(_ host: String) {
        guard CameraPolicy.local(host), !busy, cooldownRemaining == 0 else { return }
        disconnect()
        resetCooldown()
        problem = nil
        notice = nil
        busy = true
        Task {
            defer { busy = false }
            do {
                status = "等待相机 Wi‑Fi 网络就绪…"
                try await Task.sleep(for: .milliseconds(800))
                var lastError: Error?
                for attempt in 0..<2 {
                    try Task.checkCancellation()
                    let camera = CameraSession(command: WiFiPipe(address: host), events: WiFiPipe(address: host, settle: .zero))
                    session = camera
                    status = attempt == 0 ? "正在识别 Z50II 与自定义优化校准槽…" : "正在重新建立相机会话…"
                    do {
                        let found = try await camera.connect(id: UUID())
                        try Task.checkCancellation()
                        device = found
                        status = "正在读取相机 C1–C9…"
                        guard found.supportsPictureControlWrite else {
                            throw CameraError("此机身或固件没有公布自定义优化校准读写能力，请改用“优化校准文件 → 导出到存储卡”。")
                        }
                        slots = try await camera.pictureControlSlots()
                        guard session === camera else { return }
                        problem = nil
                        notice = nil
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

    func refreshSlots() {
        guard let camera = session, !busy else { return }
        busy = true
        problem = nil
        status = "正在刷新 C1–C9…"
        Task {
            defer { busy = false }
            do {
                let latest = try await camera.pictureControlSlots()
                guard session === camera else { return }
                slots = latest
                status = ""
                notice = nil
            } catch {
                guard session === camera else { return }
                problem = error.localizedDescription
                status = ""
            }
        }
    }

    func write(_ recipe: TonalRecipe, slot: Int, activate: Bool) {
        guard let camera = session, let payload = recipe.wirePayload, !busy else { return }
        busy = true; writing = true; problem = nil; notice = nil
        status = "正在写入 C\(slot)…"
        Task {
            defer { busy = false; writing = false }
            do {
                let result = try await camera.writePictureControl(payload, to: slot, activate: activate)
                guard session === camera else { return }
                let latest = try await camera.pictureControlSlots()
                slots = latest
                status = ""
                if result.verified {
                    if activate {
                        notice = result.active
                            ? "已写入 C\(slot) 并读回校验；相机当前优化校准已切换为 C\(slot)。"
                            : "已写入 C\(slot) 并读回校验；但“设为当前”未得到机身确认，请在相机上手动选择。"
                    } else {
                        notice = "已写入 C\(slot) 并读回校验通过。可在相机“设定优化校准”中选择 C\(slot)。"
                    }
                } else {
                    problem = "写入后读回的内容与发送方案不一致。请刷新槽位并在相机上核对，暂不要把它当作成功同步。"
                }
            } catch {
                guard session === camera else { return }
                problem = error.localizedDescription
                status = ""
            }
        }
    }
}

struct RecipeSyncView: View {
    let recipe: TonalRecipe
    @Environment(\.dismiss) private var dismiss
    @AppStorage("camera.lastHost") private var host = CameraPolicy.defaultHost
    @State private var client = RecipeCameraClient()
    @State private var selectedSlot = 1
    @State private var activate = false
    @State private var confirmOverwrite = false
    private var selected: CameraPictureControlSlot? { client.slots.first(where: { $0.slot == selectedSlot }) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    recipeCard
                    if let device = client.device { connected(device) } else { setup }
                    if !client.status.isEmpty {
                        HStack(spacing: 12) {
                            if client.busy { ProgressView().tint(Color.gold) }
                            Text(client.status).font(.subheadline.weight(.medium))
                            Spacer(minLength: 0)
                        }
                        .padding(15).background(Color.gold.opacity(0.09), in: RoundedRectangle(cornerRadius: 17))
                    }
                    if let reason = client.problem { message(reason, success: false) }
                    if let notice = client.notice { message(notice, success: true) }
                }.page().padding(.top, 12)
            }
            .background(Color.night.ignoresSafeArea())
            .navigationTitle("同步到相机").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("完成") { dismiss() }.disabled(client.busy) }
                ToolbarItem(placement: .confirmationAction) {
                    if client.session != nil { Button("断开") { client.disconnect("已断开相机。") }.disabled(client.busy) }
                }
            }
            .confirmationDialog("覆盖 \(selected?.code ?? "")？", isPresented: $confirmOverwrite, titleVisibility: .visible) {
                Button("覆盖并写入 \(recipe.name)") { client.write(recipe, slot: selectedSlot, activate: activate) }
                Button("取消", role: .cancel) {}
            } message: {
                Text("\(selected?.code ?? "") 当前为「\(selected?.name ?? "已有机身方案")」。此操作只覆盖该优化校准槽，不删除照片，但原有自定义校准将被替换。")
            }
            .onDisappear { client.disconnect() }
            .interactiveDismissDisabled(client.busy)
        }
    }

    private var recipeCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(recipe.cat).font(.caption.bold()).foregroundStyle(Color.gold)
                Spacer()
                Label("标准 NP3 · \(((recipe.wirePayload?.count) ?? 0)) B", systemImage: "checkmark.seal.fill")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text(recipe.name).font(.title2.bold())
            Text(recipe.desc).font(.subheadline).foregroundStyle(.secondary).lineSpacing(3)
        }
        .padding(18)
        .background(LinearGradient(colors: [Color(hex: "263548"), Color.panel], startPoint: .topLeading,
                                   endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 22))
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: 15) {
            Label("通过相机热点写入", systemImage: "wifi").font(.headline).foregroundStyle(Color.gold)
            guide("1", "相机开启智能设备 AP", "网络菜单 → 连接至智能设备 → Wi‑Fi 连接（AP 模式）。")
            guide("2", "iPhone 加入相机热点", "退出 SnapBridge / NX MobileAir，避免占用相机的唯一会话。")
            guide("3", "连接后选择 C1–C9", "App 会先读取九个槽位，写入后再从机身读回校验。")
            Text("默认地址 \(host)")
                .font(.caption.monospaced()).foregroundStyle(.secondary)
            Button {
                client.connect(host.trimmingCharacters(in: .whitespacesAndNewlines))
            } label: {
                HStack(spacing: 8) {
                    if client.busy { ProgressView().tint(.black) } else { Image(systemName: "link") }
                    Text(client.cooldownRemaining > 0 ? "请等待 \(client.cooldownRemaining) 秒后重试" : "连接 Z50II 并读取槽位")
                }
            }
            .buttonStyle(Primary())
            .disabled(client.busy || client.cooldownRemaining > 0)
            .accessibilityIdentifier("recipe.sync.connect")
        }.padding(18).background(Color.panel, in: RoundedRectangle(cornerRadius: 22))
    }

    private func guide(_ number: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(number).font(.caption.bold()).foregroundStyle(.black).frame(width: 27, height: 27)
                .background(Color.gold, in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private func connected(_ device: PTPDevice) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(device.model).font(.headline)
                    Text("固件 \(device.firmware) · 序列号尾号 \(device.suffix)").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("刷新槽位") { client.refreshSlots() }.font(.footnote.bold()).disabled(client.busy)
            }
            if device.supportsPictureControlWrite && !client.slots.isEmpty {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                    ForEach(client.slots) { slot in slotButton(slot) }
                }
                Toggle("写入后立即设为相机当前优化校准", isOn: $activate)
                    .font(.subheadline).tint(Color.gold).disabled(client.busy)
                Button {
                    if selected?.populated == true { confirmOverwrite = true }
                    else { client.write(recipe, slot: selectedSlot, activate: activate) }
                } label: {
                    HStack(spacing: 8) {
                        if client.writing { ProgressView().tint(.black) } else { Image(systemName: "square.and.arrow.down.on.square") }
                        Text(client.writing ? "正在写入并校验…" : "写入 C\(selectedSlot) 并读回校验")
                    }
                }
                .buttonStyle(Primary()).disabled(client.busy)
                .accessibilityIdentifier("recipe.sync.write")
                Text("只会改动你选中的机身 C\(selectedSlot) 槽位。写入后仍需在相机“设定优化校准”中选择它，除非上面已开启立即激活。")
                    .font(.footnote).foregroundStyle(.secondary).lineSpacing(3)
            } else if !device.supportsPictureControlWrite {
                Label("此机身或固件未公布 0x90CC / 0x90CD，无法直接写入 C1–C9。请返回“优化校准文件”使用读卡器导出。", systemImage: "sdcard")
                    .font(.subheadline).foregroundStyle(.orange)
            } else if client.busy {
                HStack { ProgressView(); Text("正在读取槽位…").font(.subheadline) }
            }
        }.padding(18).background(Color.panel, in: RoundedRectangle(cornerRadius: 22))
    }

    private func slotButton(_ slot: CameraPictureControlSlot) -> some View {
        let chosen = selectedSlot == slot.slot
        return Button { selectedSlot = slot.slot } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(slot.code).font(.headline.monospaced()).foregroundStyle(chosen ? Color.black : Color.gold)
                    Spacer()
                    if slot.active { Image(systemName: "checkmark.circle.fill").foregroundStyle(chosen ? Color.black : Color.gold) }
                }
                Text(slot.populated ? (slot.name ?? "自定义方案") : "空闲").font(.caption2)
                    .lineLimit(1).foregroundStyle(chosen ? Color.black.opacity(0.7) : Color.secondary)
            }
            .padding(11).frame(maxWidth: .infinity, alignment: .leading)
            .background(chosen ? Color.gold : Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
        }.buttonStyle(.plain).disabled(client.busy)
            .accessibilityIdentifier("recipe.sync.slot.\(slot.slot)")
    }

    private func message(_ text: String, success: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: success ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(success ? Color.green : Color.orange)
            Text(text).font(.footnote).foregroundStyle(.secondary).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        }
        .padding(15).frame(maxWidth: .infinity, alignment: .leading)
        .background((success ? Color.green : Color.orange).opacity(0.1), in: RoundedRectangle(cornerRadius: 17))
        .accessibilityIdentifier(success ? "recipe.sync.success" : "recipe.sync.error")
    }
}
