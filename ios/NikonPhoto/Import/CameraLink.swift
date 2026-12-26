#if CAMERA_TRIAL || DEBUG
import Foundation
import Network
import os
import PhotoDomain
import ImageCore
import CoreBluetooth

/// Standard PTP/IP over the Wi-Fi interface only. Only the endpoint the photographer
/// supplied is contacted. No network discovery, vendor pairing or card writes.
final class WiFiPipe: CameraPipe {
    private let link: NWConnection
    private let queue = DispatchQueue(label: "photo.wifi")
    init(address: String) {
        let parameters = NWParameters.tcp
        parameters.requiredInterfaceType = .wifi
        link = NWConnection(host: NWEndpoint.Host(address), port: 15740, using: parameters)
    }

    private let started = OSAllocatedUnfairLock(initialState: false)
    private func startIfNeeded() {
        started.withLock { active in
            guard !active else { return }
            active = true
            link.start(queue: queue)
        }
    }
    func cancel() { link.cancel() }
    private func deadline() -> DispatchWorkItem {
        let timer = DispatchWorkItem { [link] in link.cancel() }
        queue.asyncAfter(deadline: .now()+15, execute: timer)
        return timer
    }
    func write(_ data: Data) async throws {
        startIfNeeded()
        let timeout = deadline()
        defer { timeout.cancel() }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            link.send(content: data, completion: .contentProcessed { error in
                if error != nil { continuation.resume(throwing: CameraError("无法连接。请确认 iPhone 已加入机身热点，并允许本地网络访问。")) }
                else { continuation.resume() }
            })
        }
    }
    func waitForEventHeader() async throws -> Data { try await receive(8, idle: true) }
    func read(_ count: Int) async throws -> Data { try await receive(count, idle: false) }
    private func receive(_ count: Int, idle: Bool) async throws -> Data {
        guard count > 0 else { return Data() }
        let timeout = idle ? nil : deadline()
        defer { timeout?.cancel() }
        return try await withCheckedThrowingContinuation { continuation in
            link.receive(minimumIncompleteLength: count, maximumLength: count) { data, _, _, error in
                guard error == nil, let data, data.count == count else {
                    continuation.resume(throwing: CameraError("连接中断或超时。请唤醒相机，并确认机身允许 PTP/IP 访问。"))
                    return
                }
                continuation.resume(returning: data)
            }
        }
    }
}

@MainActor @Observable final class NearbyCameras: NSObject, @preconcurrency CBCentralManagerDelegate {
    private var central: CBCentralManager?
    private var timeout: Task<Void, Never>?
    var names = [UUID:String]()
    var message = ""
    var searching = false
    func search() {
        stop()
        names.removeAll()
        searching = true
        message = "正在检查蓝牙…"
        if let central { centralManagerDidUpdateState(central) }
        else { central = CBCentralManager(delegate: self, queue: .main) }
    }
    func stop() {
        searching = false
        timeout?.cancel()
        if central?.state == .poweredOn { central?.stopScan() }
        message = names.isEmpty ? "未发现广播。也可以直接加入相机 Wi-Fi。" : "蓝牙广播仅用于辨认附近机身，不代表已配对。"
    }
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard searching else { return }
        switch central.state {
        case .poweredOn:
            message = "正在搜索附近的尼康相机…"
            central.scanForPeripherals(withServices: nil)
            timeout?.cancel()
            timeout = Task { [weak self] in
                try? await Task.sleep(for: .seconds(12))
                if !Task.isCancelled { self?.stop() }
            }
        case .unknown, .resetting: break
        case .unauthorized: stop(); message = "蓝牙权限未开启，可在系统设置中允许。"
        case .poweredOff: stop(); message = "请先打开蓝牙。"
        default: stop(); message = "此设备无法使用蓝牙搜索。"
        }
    }
    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String:Any], rssi RSSI: NSNumber) {
        guard searching, let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name,
              name.localizedCaseInsensitiveContains("nikon") || name.uppercased().replacingOccurrences(of: " ", with: "").hasPrefix("Z50")
        else { return }
        names[peripheral.identifier] = name
    }
}
#endif
