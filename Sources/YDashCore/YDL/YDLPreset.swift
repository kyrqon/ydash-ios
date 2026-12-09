import Foundation

/// Shared configuration and presets for Yadea dashboard casting and wallpaper transfer.
public enum YDashAppGroup {
    public static let suiteName = "group.com.ydash.shared"
    public static let hostKey = "ydl_host"
    public static let presetKey = "ydl_canvas_preset"
    public static let customWidthKey = "ydl_custom_width"
    public static let customHeightKey = "ydl_custom_height"
    public static let autoNegotiateKey = "ydl_auto_negotiate"
    public static let fillModeKey = "ydl_fill_mode"
    public static let rotationKey = "ydl_rotation"
    public static let targetFPSKey = "ydl_target_fps"
    public static let jpegQualityKey = "ydl_jpeg_quality"
    public static let bindWiFiKey = "ydl_bind_wifi"

    // Live broadcast telemetry written by YDashBroadcast extension
    public static let broadcastActiveKey = "ydl_broadcast_active"
    public static let broadcastSentFramesKey = "ydl_broadcast_sent_frames"
    public static let broadcastLastFrameBytesKey = "ydl_broadcast_last_bytes"
    public static let broadcastStatusTextKey = "ydl_broadcast_status"
    public static let broadcastUpdatedAtKey = "ydl_broadcast_updated_at"

    public static var defaults: UserDefaults {
        UserDefaults(suiteName: suiteName) ?? .standard
    }
}

public enum YDLCanvasPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case inch5 = "5寸 (800×400)"
    case inch6 = "6寸 (1280×640)"
    case inch7 = "7寸 (1024×600)"
    case custom = "自定义"

    public var id: String { rawValue }

    public var castSize: (width: Int, height: Int) {
        switch self {
        case .inch5: return (800, 400)
        case .inch6: return (1280, 640)
        case .inch7: return (1024, 600)
        case .custom: return (800, 400)
        }
    }

    public var wallpaperSize: (width: Int, height: Int) {
        switch self {
        case .inch5: return (800, 480)
        case .inch6: return (1280, 640)
        case .inch7: return (1024, 600)
        case .custom: return (800, 480)
        }
    }
}

public enum YDLFillMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case aspectFit = "等比留黑边"
    case aspectFill = "裁剪铺满"
    case stretch = "拉伸铺满"

    public var id: String { rawValue }
}

public enum YDLRotation: Int, CaseIterable, Identifiable, Codable, Sendable {
    case deg0 = 0
    case deg90 = 90
    case deg180 = 180
    case deg270 = 270

    public var id: Int { rawValue }
    public var title: String { "\(rawValue)°" }
}

public struct YDLCastSettings: Equatable, Sendable {
    public var host: String
    public var preset: YDLCanvasPreset
    public var customWidth: Int
    public var customHeight: Int
    public var autoNegotiate: Bool
    public var fillMode: YDLFillMode
    public var rotation: YDLRotation
    public var targetFPS: Int
    public var jpegQuality: Double
    public var bindWiFiOnly: Bool

    public init(
        host: String = "192.168.7.1",
        preset: YDLCanvasPreset = .inch5,
        customWidth: Int = 800,
        customHeight: Int = 400,
        autoNegotiate: Bool = true,
        fillMode: YDLFillMode = .aspectFill,
        rotation: YDLRotation = .deg0,
        targetFPS: Int = 18,
        jpegQuality: Double = 0.65,
        bindWiFiOnly: Bool = true
    ) {
        self.host = host
        self.preset = preset
        self.customWidth = customWidth
        self.customHeight = customHeight
        self.autoNegotiate = autoNegotiate
        self.fillMode = fillMode
        self.rotation = rotation
        self.targetFPS = targetFPS
        self.jpegQuality = jpegQuality
        self.bindWiFiOnly = bindWiFiOnly
    }

    public var effectiveSize: (width: Int, height: Int) {
        if preset == .custom {
            return (max(64, customWidth), max(64, customHeight))
        }
        return preset.castSize
    }

    public static func load(from defaults: UserDefaults = YDashAppGroup.defaults) -> YDLCastSettings {
        let host = defaults.string(forKey: YDashAppGroup.hostKey) ?? "192.168.7.1"
        let preset = YDLCanvasPreset(rawValue: defaults.string(forKey: YDashAppGroup.presetKey) ?? "") ?? .inch5
        let cw = defaults.integer(forKey: YDashAppGroup.customWidthKey)
        let ch = defaults.integer(forKey: YDashAppGroup.customHeightKey)
        let autoNeg = defaults.object(forKey: YDashAppGroup.autoNegotiateKey) as? Bool ?? true
        let fill = YDLFillMode(rawValue: defaults.string(forKey: YDashAppGroup.fillModeKey) ?? "") ?? .aspectFill
        let rot = YDLRotation(rawValue: defaults.integer(forKey: YDashAppGroup.rotationKey)) ?? .deg0
        let fps = defaults.integer(forKey: YDashAppGroup.targetFPSKey)
        let q = defaults.object(forKey: YDashAppGroup.jpegQualityKey) as? Double ?? 0.65
        let bindWifi = defaults.object(forKey: YDashAppGroup.bindWiFiKey) as? Bool ?? true
        return YDLCastSettings(
            host: host.isEmpty ? "192.168.7.1" : host,
            preset: preset,
            customWidth: cw > 0 ? cw : 800,
            customHeight: ch > 0 ? ch : 400,
            autoNegotiate: autoNeg,
            fillMode: fill,
            rotation: rot,
            targetFPS: fps > 0 ? fps : 18,
            jpegQuality: min(max(q, 0.2), 0.95),
            bindWiFiOnly: bindWifi
        )
    }

    public func save(to defaults: UserDefaults = YDashAppGroup.defaults) {
        defaults.set(host, forKey: YDashAppGroup.hostKey)
        defaults.set(preset.rawValue, forKey: YDashAppGroup.presetKey)
        defaults.set(customWidth, forKey: YDashAppGroup.customWidthKey)
        defaults.set(customHeight, forKey: YDashAppGroup.customHeightKey)
        defaults.set(autoNegotiate, forKey: YDashAppGroup.autoNegotiateKey)
        defaults.set(fillMode.rawValue, forKey: YDashAppGroup.fillModeKey)
        defaults.set(rotation.rawValue, forKey: YDashAppGroup.rotationKey)
        defaults.set(targetFPS, forKey: YDashAppGroup.targetFPSKey)
        defaults.set(jpegQuality, forKey: YDashAppGroup.jpegQualityKey)
        defaults.set(bindWiFiOnly, forKey: YDashAppGroup.bindWiFiKey)
    }
}

public struct YDLBroadcastTelemetry: Equatable, Sendable {
    public let isActive: Bool
    public let sentFrames: Int
    public let lastFrameBytes: Int
    public let statusText: String
    public let updatedAt: Date?

    public static func load(from defaults: UserDefaults = YDashAppGroup.defaults) -> YDLBroadcastTelemetry {
        let active = defaults.bool(forKey: YDashAppGroup.broadcastActiveKey)
        let frames = defaults.integer(forKey: YDashAppGroup.broadcastSentFramesKey)
        let bytes = defaults.integer(forKey: YDashAppGroup.broadcastLastFrameBytesKey)
        let status = defaults.string(forKey: YDashAppGroup.broadcastStatusTextKey) ?? "未开始"
        let ts = defaults.double(forKey: YDashAppGroup.broadcastUpdatedAtKey)
        let updatedAt = ts > 0 ? Date(timeIntervalSince1970: ts) : nil
        return YDLBroadcastTelemetry(
            isActive: active,
            sentFrames: frames,
            lastFrameBytes: bytes,
            statusText: status,
            updatedAt: updatedAt
        )
    }

    public static func write(
        isActive: Bool,
        sentFrames: Int,
        lastFrameBytes: Int,
        statusText: String,
        to defaults: UserDefaults = YDashAppGroup.defaults
    ) {
        defaults.set(isActive, forKey: YDashAppGroup.broadcastActiveKey)
        defaults.set(sentFrames, forKey: YDashAppGroup.broadcastSentFramesKey)
        defaults.set(lastFrameBytes, forKey: YDashAppGroup.broadcastLastFrameBytesKey)
        defaults.set(statusText, forKey: YDashAppGroup.broadcastStatusTextKey)
        defaults.set(Date().timeIntervalSince1970, forKey: YDashAppGroup.broadcastUpdatedAtKey)
    }
}
