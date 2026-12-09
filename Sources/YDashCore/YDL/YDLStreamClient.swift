import Foundation
import Network

/// Manages TCP 8888 control/handshake/keepalive + UDP 8889 chunked JPEG video streaming to a Yadea dashboard.
public final class YDLStreamClient {
    public enum State: Equatable, Sendable {
        case disconnected
        case connecting
        case connected(canvas: YDLCanvasInfo?)
        case failed(String)
    }

    public var onLog: ((String) -> Void)?
    public var onStateChanged: ((State) -> Void)?

    private let queue = DispatchQueue(label: "com.ydash.ydl.stream", qos: .userInteractive)
    private var tcpConnection: NWConnection?
    private var udpConnection: NWConnection?
    private var keepaliveTimer: DispatchSourceTimer?
    private var decoder = YDLFrameDecoder()
    private var frameSequence: UInt32 = 0
    private var isSendingFrame = false
    private var negotiatedCanvas: YDLCanvasInfo?
    private var isActive = false

    public init() {}

    deinit {
        disconnect()
    }

    /// Quick TCP probe against host:8888 to check if the Yadea dashboard AP is reachable.
    public static func probeDashboard(
        host: String = YDLProtocol.defaultHost,
        port: UInt16 = YDLProtocol.controlTCPPort,
        bindWiFiOnly: Bool = true,
        timeoutSeconds: TimeInterval = 1.5,
        completion: @escaping (Bool) -> Void
    ) {
        let params = makeTCPParameters(bindWiFiOnly: bindWiFiOnly)
        let conn = NWConnection(
            host: NWEndpoint.Host(host),
            port: NWEndpoint.Port(rawValue: port)!,
            using: params
        )
        let probeQueue = DispatchQueue(label: "com.ydash.ydl.probe")
        var finished = false

        let finish: (Bool) -> Void = { ok in
            guard !finished else { return }
            finished = true
            conn.cancel()
            completion(ok)
        }

        conn.stateUpdateHandler = { state in
            switch state {
            case .ready:
                finish(true)
            case .failed, .cancelled:
                finish(false)
            default:
                break
            }
        }
        conn.start(queue: probeQueue)
        probeQueue.asyncAfter(deadline: .now() + timeoutSeconds) {
            finish(false)
        }
    }

    /// Connects TCP 8888 + UDP 8889 and performs 0x1F time sync + 0x10 cast start + 0x20 canvas negotiation.
    public func connect(host: String = YDLProtocol.defaultHost, bindWiFiOnly: Bool = true) {
        queue.async { [weak self] in
            guard let self else { return }
            self.teardownLocked()
            self.isActive = true
            self.negotiatedCanvas = nil
            self.frameSequence = 0
            self.notifyState(.connecting)
            self.log("正在连接车机 \(host):\(YDLProtocol.controlTCPPort) ...")

            let tcpParams = Self.makeTCPParameters(bindWiFiOnly: bindWiFiOnly)
            let tcp = NWConnection(
                host: NWEndpoint.Host(host),
                port: NWEndpoint.Port(rawValue: YDLProtocol.controlTCPPort)!,
                using: tcpParams
            )
            self.tcpConnection = tcp

            let udpParams = Self.makeUDPParameters(bindWiFiOnly: bindWiFiOnly)
            let udp = NWConnection(
                host: NWEndpoint.Host(host),
                port: NWEndpoint.Port(rawValue: YDLProtocol.streamUDPPort)!,
                using: udpParams
            )
            self.udpConnection = udp

            tcp.stateUpdateHandler = { [weak self] state in
                guard let self, self.isActive else { return }
                switch state {
                case .ready:
                    self.log("TCP 8888 已连接，发送 0x1F 校时与 0x10 投屏启动")
                    self.sendHandshakeLocked()
                    self.startReceiveLoopLocked()
                    self.startKeepaliveTimerLocked()
                case .failed(let error):
                    self.log("TCP 8888 连接失败：\(error.localizedDescription)")
                    self.notifyState(.failed(error.localizedDescription))
                case .waiting(let error):
                    self.log("等待车机网络：\(error.localizedDescription)")
                default:
                    break
                }
            }

            udp.start(queue: self.queue)
            tcp.start(queue: self.queue)
        }
    }

    public func disconnect() {
        queue.async { [weak self] in
            self?.teardownLocked()
            self?.notifyState(.disconnected)
        }
    }

    /// Sends a single JPEG frame over UDP 8889 as YDL 0x12 chunks. Drops frame if previous send is still in flight.
    @discardableResult
    public func sendJPEGFrame(_ jpegData: Data) -> Bool {
        var accepted = false
        queue.sync {
            guard isActive, let udp = udpConnection, !isSendingFrame, !jpegData.isEmpty else {
                return
            }
            isSendingFrame = true
            accepted = true
            frameSequence &+= 1
            let seq = frameSequence
            let chunks = YDLProtocol.buildChunkFrames(data: jpegData, frameSequence: seq)
            sendChunksSequentiallyLocked(chunks, index: 0, over: udp)
        }
        return accepted
    }

    private func sendChunksSequentiallyLocked(_ chunks: [Data], index: Int, over udp: NWConnection) {
        guard isActive, index < chunks.count else {
            isSendingFrame = false
            return
        }
        let isLast = (index == chunks.count - 1)
        udp.send(content: chunks[index], completion: .contentProcessed { [weak self] _ in
            guard let self else { return }
            if isLast {
                self.isSendingFrame = false
            } else {
                self.sendChunksSequentiallyLocked(chunks, index: index + 1, over: udp)
            }
        })
    }

    private func sendHandshakeLocked() {
        guard let tcp = tcpConnection else { return }
        let timeFrame = YDLProtocol.packFrame(command: YDLProtocol.cmdTimeSync, payload: YDLProtocol.makeTimeSyncPayload())
        let initFrame = YDLProtocol.packFrame(command: YDLProtocol.cmdStartSession, payload: YDLProtocol.castInitPayload)
        var combined = Data()
        combined.append(timeFrame)
        combined.append(initFrame)
        tcp.send(content: combined, completion: .contentProcessed { [weak self] error in
            if let error {
                self?.log("发送握手包失败：\(error.localizedDescription)")
            } else {
                self?.notifyState(.connected(canvas: self?.negotiatedCanvas))
            }
        })
    }

    private func startReceiveLoopLocked() {
        guard let tcp = tcpConnection, isActive else { return }
        tcp.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] data, _, isComplete, error in
            guard let self, self.isActive else { return }
            if let data, !data.isEmpty {
                let frames = self.decoder.append(data)
                for frame in frames {
                    self.handleResponseFrameLocked(frame)
                }
            }
            if isComplete {
                self.log("车机主动断开 TCP 8888")
                self.notifyState(.disconnected)
                return
            }
            if let error {
                self.log("TCP 8888 接收异常：\(error.localizedDescription)")
                return
            }
            self.startReceiveLoopLocked()
        }
    }

    private func handleResponseFrameLocked(_ frame: YDLResponseFrame) {
        switch frame.command {
        case YDLProtocol.rspCanvasInfo:
            if let info = YDLProtocol.parseCanvasInfo(frame.payload) {
                self.negotiatedCanvas = info
                let norm = info.normalizedCastSize
                self.log("0x20 画布协商成功：\(info.width)×\(info.height)（投屏适配 \(norm.width)×\(norm.height)，格式=0x\(String(format: "%02X", info.formatCode))）")
                self.notifyState(.connected(canvas: info))
            }
        default:
            break
        }
    }

    private func startKeepaliveTimerLocked() {
        keepaliveTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 5.0, repeating: 5.0)
        timer.setEventHandler { [weak self] in
            guard let self, self.isActive, let tcp = self.tcpConnection else { return }
            let timeFrame = YDLProtocol.packFrame(
                command: YDLProtocol.cmdTimeSync,
                payload: YDLProtocol.makeTimeSyncPayload()
            )
            tcp.send(content: timeFrame, completion: .contentProcessed { _ in })
        }
        timer.resume()
        keepaliveTimer = timer
    }

    private func teardownLocked() {
        isActive = false
        isSendingFrame = false
        keepaliveTimer?.cancel()
        keepaliveTimer = nil
        tcpConnection?.cancel()
        tcpConnection = nil
        udpConnection?.cancel()
        udpConnection = nil
        decoder = YDLFrameDecoder()
    }

    private func notifyState(_ state: State) {
        onStateChanged?(state)
    }

    private func log(_ message: String) {
        onLog?(message)
    }

    private static func makeTCPParameters(bindWiFiOnly: Bool) -> NWParameters {
        let tcpOptions = NWProtocolTCP.Options()
        tcpOptions.noDelay = true
        tcpOptions.connectionTimeout = 5
        let params = NWParameters(tls: nil, tcp: tcpOptions)
        if bindWiFiOnly {
            params.requiredInterfaceType = .wifi
        }
        return params
    }

    private static func makeUDPParameters(bindWiFiOnly: Bool) -> NWParameters {
        let params = NWParameters.udp
        if bindWiFiOnly {
            params.requiredInterfaceType = .wifi
        }
        return params
    }
}
