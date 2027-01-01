#if CAMERA_TRIAL || DEBUG
import Foundation
import Network
import os
import PhotoDomain
import ImageCore

/// PTP/IP over the Wi-Fi interface only. Only the endpoint the photographer
/// supplied is contacted. No vendor pairing or card writes.
final class WiFiPipe: CameraPipe {
    private let link: NWConnection
    private let queue = DispatchQueue(label: "photo.wifi")
    private let settle: Duration
    init(address: String, settle: Duration = .milliseconds(350)) {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.connectionTimeout = 10
        let parameters = NWParameters(tls: nil, tcp: tcp)
        parameters.requiredInterfaceType = .wifi
        link = NWConnection(host: NWEndpoint.Host(address), port: 15740, using: parameters)
        self.settle = settle
    }

    private let started = OSAllocatedUnfairLock(initialState: false)
    /// Returns true only for the write that brought this TCP connection up.
    private func startIfNeeded() -> Bool {
        started.withLock { active in
            guard !active else { return false }
            active = true
            link.start(queue: queue)
            return true
        }
    }
    func cancel() { link.cancel() }
    private func deadline() -> DispatchWorkItem {
        let timer = DispatchWorkItem { [link] in link.cancel() }
        queue.asyncAfter(deadline: .now()+15, execute: timer)
        return timer
    }
    func write(_ data: Data) async throws {
        let timeout = deadline()
        defer { timeout.cancel() }
        if startIfNeeded() {
            // EXPEED bodies can drop a new PTP/IP peer that talks immediately
            // after accepting TCP. Start connecting first, then let the link settle.
            do { try await Task.sleep(for: settle) }
            catch { throw CameraError("连接已取消。") }
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            link.send(content: data, completion: .contentProcessed { error in
                if error != nil { continuation.resume(throwing: CameraError("无法连接相机。请确认 iPhone 已加入相机热点，并在相机上停留在 Wi‑Fi 连接画面。")) }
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
        var result = Data()
        result.reserveCapacity(count)
        while result.count < count {
            let remaining = count - result.count
            let part: Data = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, Error>) in
                link.receive(minimumIncompleteLength: 1, maximumLength: remaining) { data, _, complete, error in
                    if let data, !data.isEmpty {
                        continuation.resume(returning: data)
                    } else if error != nil || complete {
                        continuation.resume(throwing: CameraError("与相机的连接中断或超时。请唤醒相机并保持在 Wi‑Fi 连接画面，等待约 10 秒后重试。"))
                    } else {
                        continuation.resume(returning: Data())
                    }
                }
            }
            if part.isEmpty {
                guard !Task.isCancelled else { throw CameraError("连接已取消。") }
                continue
            }
            result.append(part)
        }
        return result
    }
}
#endif
