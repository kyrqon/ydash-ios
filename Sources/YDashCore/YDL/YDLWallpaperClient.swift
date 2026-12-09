import Foundation
import Network

/// Uploads static wallpapers over TCP 8880 using the YDL protocol:
/// 0x10 negotiate -> 0x20 canvas -> 0x11 file meta -> 0x21 ack -> 0x12 chunks + 0x24 acks -> 0x13 commit -> 0x23 ack.
public final class YDLWallpaperClient {
    public enum UploadError: LocalizedError {
        case connectionFailed(String)
        case rejected(String)
        case timeout
        case cancelled

        public var errorDescription: String? {
            switch self {
            case .connectionFailed(let msg): return "连接仪表 8880 失败：\(msg)"
            case .rejected(let msg): return "仪表拒绝请求：\(msg)"
            case .timeout: return "等待仪表应答超时"
            case .cancelled: return "上传已取消"
            }
        }
    }

    private let queue = DispatchQueue(label: "com.ydash.ydl.wallpaper")
    private var connection: NWConnection?
    private var decoder = YDLFrameDecoder()
    private var pendingFrames: [YDLResponseFrame] = []
    private var frameWaiter: ((Result<YDLResponseFrame, Error>) -> Void)?
    private var isCancelled = false

    public init() {}

    public func cancel() {
        queue.async { [weak self] in
            guard let self else { return }
            self.isCancelled = true
            self.connection?.cancel()
            self.connection = nil
            self.frameWaiter?(.failure(UploadError.cancelled))
            self.frameWaiter = nil
        }
    }

    /// Uploads prepared wallpaper bytes (JPEG <= 128 KiB) to the Yadea dashboard over TCP 8880.
    public func uploadWallpaper(
        host: String = YDLProtocol.defaultHost,
        bindWiFiOnly: Bool = true,
        imageData: Data,
        onProgress: @escaping @Sendable (Double, String) -> Void
    ) async throws -> YDLCanvasInfo? {
        try await uploadPayload(
            host: host,
            bindWiFiOnly: bindWiFiOnly,
            initPayload: YDLProtocol.wallpaperInitPayload,
            label: "壁纸",
            payloadData: imageData,
            onProgress: onProgress
        )
    }

    /// Uploads a 5-inch 800x480 compiled skin pack (>= 300 KB) over TCP 8880 using skinInitPayload.
    public func uploadSkinPack(
        host: String = YDLProtocol.defaultHost,
        bindWiFiOnly: Bool = true,
        packData: Data,
        onProgress: @escaping @Sendable (Double, String) -> Void
    ) async throws -> YDLCanvasInfo? {
        guard packData.count >= 300 * 1024 else {
            throw UploadError.rejected("皮肤包不足 300KB，已拒绝推送以避免半成品损坏主题")
        }
        return try await uploadPayload(
            host: host,
            bindWiFiOnly: bindWiFiOnly,
            initPayload: YDLProtocol.skinInitPayload,
            label: "皮肤包",
            payloadData: packData,
            onProgress: onProgress
        )
    }

    private func uploadPayload(
        host: String,
        bindWiFiOnly: Bool,
        initPayload: Data,
        label: String,
        payloadData: Data,
        onProgress: @escaping @Sendable (Double, String) -> Void
    ) async throws -> YDLCanvasInfo? {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { [weak self] in
                guard let self else {
                    continuation.resume(throwing: UploadError.cancelled)
                    return
                }
                self.isCancelled = false
                self.decoder = YDLFrameDecoder()
                self.pendingFrames.removeAll()
                self.connection?.cancel()

                let tcpOptions = NWProtocolTCP.Options()
                tcpOptions.noDelay = true
                tcpOptions.connectionTimeout = 6
                let params = NWParameters(tls: nil, tcp: tcpOptions)
                if bindWiFiOnly {
                    params.requiredInterfaceType = .wifi
                }

                let conn = NWConnection(
                    host: NWEndpoint.Host(host),
                    port: NWEndpoint.Port(rawValue: YDLProtocol.wallpaperTCPPort)!,
                    using: params
                )
                self.connection = conn
                onProgress(0.02, "正在连接 \(host):8880 ...")

                var startedFlow = false
                conn.stateUpdateHandler = { [weak self] state in
                    guard let self else { return }
                    switch state {
                    case .ready:
                        guard !startedFlow else { return }
                        startedFlow = true
                        self.startReceiveLoopLocked(conn: conn)
                        self.runUploadStateMachineLocked(
                            conn: conn,
                            initPayload: initPayload,
                            label: label,
                            imageData: payloadData,
                            onProgress: onProgress,
                            completion: { result in
                                self.connection?.cancel()
                                self.connection = nil
                                continuation.resume(with: result)
                            }
                        )
                    case .failed(let err):
                        if !startedFlow {
                            startedFlow = true
                            conn.cancel()
                            continuation.resume(throwing: UploadError.connectionFailed(err.localizedDescription))
                        }
                    default:
                        break
                    }
                }
                conn.start(queue: self.queue)
            }
        }
    }

    private func runUploadStateMachineLocked(
        conn: NWConnection,
        initPayload: Data,
        label: String,
        imageData: Data,
        onProgress: @escaping @Sendable (Double, String) -> Void,
        completion: @escaping (Result<YDLCanvasInfo?, Error>) -> Void
    ) {
        onProgress(0.08, "发送 0x10 \(label)协商...")
        let initFrame = YDLProtocol.packFrame(command: YDLProtocol.cmdStartSession, payload: initPayload)

        sendLocked(initFrame, over: conn) { [weak self] err in
            guard let self else { return }
            if let err { completion(.failure(err)); return }

            self.waitForCommandLocked(YDLProtocol.rspCanvasInfo, timeout: 12.0) { result in
                switch result {
                case .failure(let error):
                    completion(.failure(error))
                case .success(let canvasResp):
                    let canvasInfo = YDLProtocol.parseCanvasInfo(canvasResp.payload)
                    let dimText = canvasInfo.map { "\($0.width)×\($0.height)" } ?? "默认"
                    onProgress(0.15, "仪表画布 \(dimText)，发送 0x11 文件声明（\(imageData.count) B）...")

                    let metaFrame = YDLProtocol.packFrame(
                        command: YDLProtocol.cmdFileMeta,
                        payload: YDLProtocol.makeFileMetaPayload(byteCount: imageData.count)
                    )
                    self.sendLocked(metaFrame, over: conn) { err in
                        if let err { completion(.failure(err)); return }
                        self.waitForCommandLocked(YDLProtocol.rspFileMetaAck, timeout: 15.0) { metaAck in
                            switch metaAck {
                            case .failure(let error):
                                completion(.failure(error))
                            case .success:
                                let chunks = YDLProtocol.buildChunkFrames(data: imageData, frameSequence: 1)
                                self.sendWallpaperChunksLocked(
                                    chunks,
                                    index: 0,
                                    conn: conn,
                                    onProgress: onProgress
                                ) { chunkResult in
                                    switch chunkResult {
                                    case .failure(let error):
                                        completion(.failure(error))
                                    case .success:
                                        onProgress(0.95, "分片完成，发送 0x13 生效确认...")
                                        let commitFrame = YDLProtocol.packFrame(
                                            command: YDLProtocol.cmdFileCommit,
                                            payload: YDLProtocol.fileCommitPayload
                                        )
                                        self.sendLocked(commitFrame, over: conn) { err in
                                            if let err { completion(.failure(err)); return }
                                            self.waitForCommandLocked(YDLProtocol.rspFileCommitAck, timeout: 20.0) { commitAck in
                                                switch commitAck {
                                                case .failure(let error):
                                                    completion(.failure(error))
                                                case .success:
                                                    onProgress(1.0, "壁纸已生效（\(imageData.count) 字节）")
                                                    completion(.success(canvasInfo))
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func sendWallpaperChunksLocked(
        _ chunks: [Data],
        index: Int,
        conn: NWConnection,
        onProgress: @escaping @Sendable (Double, String) -> Void,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        guard !isCancelled else {
            completion(.failure(UploadError.cancelled))
            return
        }
        guard index < chunks.count else {
            completion(.success(()))
            return
        }
        let pct = 0.15 + 0.78 * Double(index + 1) / Double(max(1, chunks.count))
        onProgress(pct, "上传壁纸 \(Int(pct * 100))%（\(index + 1)/\(chunks.count) 包）")

        sendLocked(chunks[index], over: conn) { [weak self] err in
            guard let self else { return }
            if let err { completion(.failure(err)); return }
            self.waitForCommandLocked(YDLProtocol.rspChunkAck, timeout: 15.0) { ack in
                switch ack {
                case .failure(let error):
                    completion(.failure(error))
                case .success:
                    self.sendWallpaperChunksLocked(
                        chunks,
                        index: index + 1,
                        conn: conn,
                        onProgress: onProgress,
                        completion: completion
                    )
                }
            }
        }
    }

    private func sendLocked(_ data: Data, over conn: NWConnection, completion: @escaping (Error?) -> Void) {
        conn.send(content: data, completion: .contentProcessed { error in
            if let error {
                completion(UploadError.connectionFailed(error.localizedDescription))
            } else {
                completion(nil)
            }
        })
    }

    private func startReceiveLoopLocked(conn: NWConnection) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] data, _, isComplete, error in
            guard let self, !self.isCancelled else { return }
            if let data, !data.isEmpty {
                let frames = self.decoder.append(data)
                for frame in frames {
                    if let waiter = self.frameWaiter {
                        self.frameWaiter = nil
                        waiter(.success(frame))
                    } else {
                        self.pendingFrames.append(frame)
                    }
                }
            }
            if isComplete || error != nil {
                if let waiter = self.frameWaiter {
                    self.frameWaiter = nil
                    waiter(.failure(UploadError.connectionFailed(error?.localizedDescription ?? "连接已关闭")))
                }
                return
            }
            self.startReceiveLoopLocked(conn: conn)
        }
    }

    private func waitForCommandLocked(
        _ expected: UInt8,
        timeout: TimeInterval,
        completion: @escaping (Result<YDLResponseFrame, Error>) -> Void
    ) {
        let deadline = Date().addingTimeInterval(timeout)

        func nextFrame() {
            if isCancelled {
                completion(.failure(UploadError.cancelled))
                return
            }
            let remaining = deadline.timeIntervalSinceNow
            if remaining <= 0 {
                completion(.failure(UploadError.timeout))
                return
            }
            if !pendingFrames.isEmpty {
                let frame = pendingFrames.removeFirst()
                handleFrame(frame)
                return
            }
            var timedOut = false
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + remaining)
            timer.setEventHandler { [weak self] in
                timedOut = true
                self?.frameWaiter = nil
                completion(.failure(UploadError.timeout))
            }
            timer.resume()

            frameWaiter = { result in
                timer.cancel()
                guard !timedOut else { return }
                switch result {
                case .failure(let error):
                    completion(.failure(error))
                case .success(let frame):
                    handleFrame(frame)
                }
            }
        }

        func handleFrame(_ frame: YDLResponseFrame) {
            if frame.command == YDLProtocol.rspReject {
                let hex = frame.payload.map { String(format: "%02X", $0) }.joined(separator: " ")
                completion(.failure(UploadError.rejected(hex.isEmpty ? "0xF1" : hex)))
            } else if frame.command == expected {
                completion(.success(frame))
            } else {
                // Ignore unrelated keepalive/heartbeat frames (e.g., 0x1F)
                nextFrame()
            }
        }

        nextFrame()
    }
}
