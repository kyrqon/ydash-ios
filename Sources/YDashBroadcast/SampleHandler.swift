import Foundation
import ReplayKit
import CoreMedia
import CoreVideo

/// ReplayKit Broadcast Upload Extension for live iOS screen mirroring to Yadea dashboards.
/// Designed strictly for iOS's 50MB extension memory ceiling via autoreleasepool + CIContext non-caching + FPS throttling.
final class SampleHandler: RPBroadcastSampleHandler {
    private let streamClient = YDLStreamClient()
    private let encoder = YDLFrameEncoder()
    private var settings = YDLCastSettings.load()

    private var targetWidth: Int = 800
    private var targetHeight: Int = 400
    private var lastFrameTimestamp: CFAbsoluteTime = 0
    private var sentFrameCount: Int = 0
    private var lastFrameBytes: Int = 0
    private var lastTelemetryWrite: CFAbsoluteTime = 0

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        settings = YDLCastSettings.load()
        let size = settings.effectiveSize
        targetWidth = size.width
        targetHeight = size.height
        sentFrameCount = 0
        lastFrameBytes = 0
        lastFrameTimestamp = 0
        lastTelemetryWrite = 0

        YDLBroadcastTelemetry.write(
            isActive: true,
            sentFrames: 0,
            lastFrameBytes: 0,
            statusText: "正在连接 \(settings.host):8888..."
        )

        streamClient.onStateChanged = { [weak self] state in
            guard let self else { return }
            switch state {
            case .connecting:
                YDLBroadcastTelemetry.write(
                    isActive: true,
                    sentFrames: self.sentFrameCount,
                    lastFrameBytes: self.lastFrameBytes,
                    statusText: "正在连接车机 \(self.settings.host)..."
                )
            case .connected(let canvas):
                if self.settings.autoNegotiate, let canvas {
                    let norm = canvas.normalizedCastSize
                    self.targetWidth = norm.width
                    self.targetHeight = norm.height
                }
                YDLBroadcastTelemetry.write(
                    isActive: true,
                    sentFrames: self.sentFrameCount,
                    lastFrameBytes: self.lastFrameBytes,
                    statusText: "投屏中（\(self.targetWidth)×\(self.targetHeight)）"
                )
            case .failed(let message):
                YDLBroadcastTelemetry.write(
                    isActive: true,
                    sentFrames: self.sentFrameCount,
                    lastFrameBytes: self.lastFrameBytes,
                    statusText: "连接失败：\(message)"
                )
            case .disconnected:
                YDLBroadcastTelemetry.write(
                    isActive: false,
                    sentFrames: self.sentFrameCount,
                    lastFrameBytes: self.lastFrameBytes,
                    statusText: "已断开"
                )
            }
        }

        streamClient.connect(host: settings.host, bindWiFiOnly: settings.bindWiFiOnly)
    }

    override func broadcastPaused() {
        YDLBroadcastTelemetry.write(
            isActive: true,
            sentFrames: sentFrameCount,
            lastFrameBytes: lastFrameBytes,
            statusText: "投屏已暂停"
        )
    }

    override func broadcastResumed() {
        YDLBroadcastTelemetry.write(
            isActive: true,
            sentFrames: sentFrameCount,
            lastFrameBytes: lastFrameBytes,
            statusText: "投屏已恢复（\(targetWidth)×\(targetHeight)）"
        )
    }

    override func broadcastFinished() {
        streamClient.disconnect()
        YDLBroadcastTelemetry.write(
            isActive: false,
            sentFrames: sentFrameCount,
            lastFrameBytes: lastFrameBytes,
            statusText: "投屏已结束（共发送 \(sentFrameCount) 帧）"
        )
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        guard sampleBufferType == .video else { return }

        let now = CFAbsoluteTimeGetCurrent()
        let minInterval = 1.0 / Double(max(1, min(30, settings.targetFPS)))
        guard now - lastFrameTimestamp >= minInterval else { return }

        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        // Reload dynamic preferences (fill mode / rotation / quality) periodically so changes take effect live.
        if now - lastTelemetryWrite >= 1.0 {
            let latest = YDLCastSettings.load()
            settings.fillMode = latest.fillMode
            settings.rotation = latest.rotation
            settings.jpegQuality = latest.jpegQuality
            settings.targetFPS = latest.targetFPS
        }

        guard let jpegData = encoder.encodePixelBuffer(
            pixelBuffer,
            targetWidth: targetWidth,
            targetHeight: targetHeight,
            fillMode: settings.fillMode,
            rotation: settings.rotation,
            quality: settings.jpegQuality
        ) else {
            return
        }

        if streamClient.sendJPEGFrame(jpegData) {
            lastFrameTimestamp = now
            sentFrameCount += 1
            lastFrameBytes = jpegData.count

            if now - lastTelemetryWrite >= 1.0 {
                lastTelemetryWrite = now
                YDLBroadcastTelemetry.write(
                    isActive: true,
                    sentFrames: sentFrameCount,
                    lastFrameBytes: lastFrameBytes,
                    statusText: "投屏中（\(targetWidth)×\(targetHeight)，末帧 \(lastFrameBytes / 1024) KB）"
                )
            }
        }
    }
}
