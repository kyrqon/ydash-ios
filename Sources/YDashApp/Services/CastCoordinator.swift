import Foundation
import SwiftUI
import UIKit

struct YDLLogEntry: Identifiable, Equatable {
    let id = UUID()
    let timestamp: Date
    let message: String
}

@MainActor
final class CastCoordinator: ObservableObject {
    @Published var settings: YDLCastSettings {
        didSet {
            settings.save()
        }
    }
    @Published var isDashboardOnline: Bool = false
    @Published var isProbing: Bool = false
    @Published var broadcastTelemetry: YDLBroadcastTelemetry = .load()

    // In-app casting (Custom Dashboard / Static Image)
    @Published var isLocalCasting: Bool = false
    @Published var localCastStatus: String = "未连接"
    @Published var localSentFrames: Int = 0
    @Published var negotiatedCanvas: YDLCanvasInfo?

    // Wallpaper push state
    @Published var isUploadingWallpaper: Bool = false
    @Published var wallpaperProgress: Double = 0
    @Published var wallpaperStatusText: String = ""

    @Published var logs: [YDLLogEntry] = []

    private let streamClient = YDLStreamClient()
    private let wallpaperClient = YDLWallpaperClient()
    private let encoder = YDLFrameEncoder()
    let cameraManager = CameraCastManager()
    let videoManager = VideoCastManager()
    private var telemetryTimer: Timer?
    private var staticImageTimer: Timer?

    init() {
        self.settings = YDLCastSettings.load()
        setupCallbacks()
        startTelemetryPolling()
        probeDashboard()
    }

    deinit {
        telemetryTimer?.invalidate()
        staticImageTimer?.invalidate()
    }

    private func setupCallbacks() {
        streamClient.onLog = { [weak self] msg in
            Task { @MainActor in
                self?.appendLog(msg)
            }
        }
        streamClient.onStateChanged = { [weak self] state in
            Task { @MainActor in
                guard let self else { return }
                switch state {
                case .disconnected:
                    self.localCastStatus = "已断开"
                    self.isLocalCasting = false
                case .connecting:
                    self.localCastStatus = "正在连接 \(self.settings.host)..."
                case .connected(let canvas):
                    self.negotiatedCanvas = canvas
                    let sz = self.resolvedLocalSize()
                    self.localCastStatus = "投屏中（\(sz.width)×\(sz.height)）"
                case .failed(let err):
                    self.localCastStatus = "连接失败：\(err)"
                    self.isLocalCasting = false
                }
            }
        }
    }

    func appendLog(_ message: String) {
        logs.insert(YDLLogEntry(timestamp: Date(), message: message), at: 0)
        if logs.count > 120 {
            logs.removeLast(logs.count - 120)
        }
    }

    func clearLogs() {
        logs.removeAll()
    }

    func probeDashboard() {
        guard !isProbing else { return }
        isProbing = true
        let host = settings.host
        let bindWifi = settings.bindWiFiOnly
        YDLStreamClient.probeDashboard(host: host, bindWiFiOnly: bindWifi) { [weak self] online in
            Task { @MainActor in
                guard let self else { return }
                self.isProbing = false
                self.isDashboardOnline = online
                self.appendLog(online ? "仪表在线（\(host):8888 探测通过）" : "等待车机（\(host):8888 暂不可达）")
            }
        }
    }

    func startLocalCastSession() {
        stopLocalCastSession()
        localSentFrames = 0
        isLocalCasting = true
        streamClient.connect(host: settings.host, bindWiFiOnly: settings.bindWiFiOnly)
    }

    func stopLocalCastSession() {
        staticImageTimer?.invalidate()
        staticImageTimer = nil
        cameraManager.stop()
        videoManager.stop()
        streamClient.disconnect()
        isLocalCasting = false
        localCastStatus = "未连接"
    }

    /// Sends a single CVPixelBuffer frame (used by Camera or Video cast).
    func pushLocalPixelBuffer(_ pixelBuffer: CVPixelBuffer) {
        guard isLocalCasting else { return }
        let size = resolvedLocalSize()
        guard let jpeg = encoder.encodePixelBuffer(
            pixelBuffer,
            targetWidth: size.width,
            targetHeight: size.height,
            fillMode: settings.fillMode,
            rotation: settings.rotation,
            quality: settings.jpegQuality
        ) else {
            return
        }
        if streamClient.sendJPEGFrame(jpeg) {
            localSentFrames += 1
        }
    }

    func startCameraCast(front: Bool = false) {
        startLocalCastSession()
        cameraManager.targetFPS = settings.targetFPS
        cameraManager.onPixelBuffer = { [weak self] pb in
            Task { @MainActor in
                self?.pushLocalPixelBuffer(pb)
            }
        }
        cameraManager.start(front: front)
        appendLog("开始手机相机投屏（\(front ? "前置" : "后置")）")
    }

    func startVideoCast(url: URL) {
        startLocalCastSession()
        videoManager.onPixelBuffer = { [weak self] pb in
            Task { @MainActor in
                self?.pushLocalPixelBuffer(pb)
            }
        }
        videoManager.start(url: url, targetFPS: settings.targetFPS)
        appendLog("开始本地视频循环投屏：\(url.lastPathComponent)")
    }

    /// Sends a single CGImage frame (used by Custom Dashboard timer or Static Image cast).
    func pushLocalCGImage(_ cgImage: CGImage) {
        guard isLocalCasting else { return }
        let size = resolvedLocalSize()
        guard let jpeg = encoder.encodeCGImage(
            cgImage,
            targetWidth: size.width,
            targetHeight: size.height,
            fillMode: settings.fillMode,
            rotation: settings.rotation,
            quality: settings.jpegQuality
        ) else {
            return
        }
        if streamClient.sendJPEGFrame(jpeg) {
            localSentFrames += 1
        }
    }

    /// Continuously streams a static UIImage at 2 FPS to keep the dashboard image live.
    func startStaticImageCast(_ image: UIImage) {
        guard let cgImage = image.cgImage else {
            appendLog("无法读取所选图片像素")
            return
        }
        startLocalCastSession()
        appendLog("开始图片投屏（2 FPS 持续保活）")
        staticImageTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.pushLocalCGImage(cgImage)
            }
        }
    }

    func pushWallpaper(image: UIImage, preset: YDLCanvasPreset, fillMode: YDLFillMode) {
        guard !isUploadingWallpaper else { return }
        guard let cgImage = image.cgImage else {
            wallpaperStatusText = "图片解码失败"
            return
        }

        let target = preset.wallpaperSize
        isUploadingWallpaper = true
        wallpaperProgress = 0.01
        wallpaperStatusText = "正在裁切并压缩壁纸（≤128 KiB）..."
        appendLog("开始准备壁纸：\(target.width)×\(target.height)")

        guard let jpegData = encoder.encodeWallpaperJPEG(
            cgImage,
            targetWidth: target.width,
            targetHeight: target.height,
            fillMode: fillMode,
            maxBytes: 128 * 1024
        ) else {
            isUploadingWallpaper = false
            wallpaperStatusText = "壁纸编码失败"
            appendLog("壁纸编码失败")
            return
        }

        appendLog("壁纸压缩完成：\(jpegData.count) 字节，开始连接 8880")
        let host = settings.host
        let bindWifi = settings.bindWiFiOnly

        Task {
            do {
                _ = try await wallpaperClient.uploadWallpaper(
                    host: host,
                    bindWiFiOnly: bindWifi,
                    imageData: jpegData
                ) { progress, status in
                    Task { @MainActor in
                        self.wallpaperProgress = progress
                        self.wallpaperStatusText = status
                    }
                }
                self.isUploadingWallpaper = false
                WallpaperHistoryStore.shared.record(jpegData: jpegData, preset: preset)
                self.appendLog("壁纸推送成功并已生效（\(jpegData.count) 字节）")
            } catch {
                self.isUploadingWallpaper = false
                self.wallpaperStatusText = error.localizedDescription
                self.appendLog("壁纸推送失败：\(error.localizedDescription)")
            }
        }
    }

    func pushRawWallpaperData(_ jpegData: Data, presetLabel: String) {
        guard !isUploadingWallpaper else { return }
        isUploadingWallpaper = true
        wallpaperProgress = 0.05
        wallpaperStatusText = "正在重推历史壁纸（\(presetLabel)）..."
        let host = settings.host
        let bindWifi = settings.bindWiFiOnly
        Task {
            do {
                _ = try await wallpaperClient.uploadWallpaper(
                    host: host,
                    bindWiFiOnly: bindWifi,
                    imageData: jpegData
                ) { progress, status in
                    Task { @MainActor in
                        self.wallpaperProgress = progress
                        self.wallpaperStatusText = status
                    }
                }
                self.isUploadingWallpaper = false
                self.appendLog("历史壁纸重推成功（\(jpegData.count) 字节）")
            } catch {
                self.isUploadingWallpaper = false
                self.wallpaperStatusText = error.localizedDescription
                self.appendLog("历史壁纸重推失败：\(error.localizedDescription)")
            }
        }
    }

    func pushSkinPack(url: URL) {
        guard !isUploadingWallpaper else { return }
        let didAccess = url.startAccessingSecurityScopedResource()
        defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
        guard let packData = try? Data(contentsOf: url) else {
            wallpaperStatusText = "无法读取皮肤包文件"
            return
        }
        isUploadingWallpaper = true
        wallpaperProgress = 0.05
        wallpaperStatusText = "正在推送 5 寸皮肤包（\(packData.count / 1024) KB）..."
        let host = settings.host
        let bindWifi = settings.bindWiFiOnly
        Task {
            do {
                _ = try await wallpaperClient.uploadSkinPack(
                    host: host,
                    bindWiFiOnly: bindWifi,
                    packData: packData
                ) { progress, status in
                    Task { @MainActor in
                        self.wallpaperProgress = progress
                        self.wallpaperStatusText = status
                    }
                }
                self.isUploadingWallpaper = false
                self.appendLog("5 寸皮肤包推送成功（\(packData.count / 1024) KB）")
            } catch {
                self.isUploadingWallpaper = false
                self.wallpaperStatusText = error.localizedDescription
                self.appendLog("5 寸皮肤包推送失败：\(error.localizedDescription)")
            }
        }
    }

    func cancelWallpaperUpload() {
        wallpaperClient.cancel()
        isUploadingWallpaper = false
        wallpaperStatusText = "已取消壁纸上传"
    }

    func resolvedLocalSize() -> (width: Int, height: Int) {
        if settings.autoNegotiate, let canvas = negotiatedCanvas {
            return canvas.normalizedCastSize
        }
        return settings.effectiveSize
    }

    private func startTelemetryPolling() {
        telemetryTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.broadcastTelemetry = YDLBroadcastTelemetry.load()
            }
        }
    }
}
