import Foundation

public enum UnitPlacement: String, CaseIterable, Identifiable, Codable, Sendable {
    case right = "右侧"
    case left = "左侧"
    case top = "上方"
    case bottom = "下方"

    public var id: String { rawValue }
}

public enum SpeedAlignment: String, CaseIterable, Identifiable, Codable, Sendable {
    case center = "居中（1/2 位数自适应）"
    case trailingFixedOnes = "数字靠右（个位固定）"

    public var id: String { rawValue }
}

public struct DashboardWidget: Identifiable, Equatable, Codable, Sendable {
    public var id: UUID
    public var metric: RideMetricType
    /// Percentage coordinates (0.0 ... 1.0) relative to canvas width/height.
    public var xPercent: Double
    public var yPercent: Double
    public var fontSize: Double
    public var colorHex: String
    public var showTitle: Bool
    public var customTitle: String
    public var showUnit: Bool
    public var unitPlacement: UnitPlacement
    public var speedAlignment: SpeedAlignment
    public var textShadow: Bool
    public var isLocked: Bool
    public var isHidden: Bool
    public var fontName: String?
    public var customText: String

    public init(
        id: UUID = UUID(),
        metric: RideMetricType,
        xPercent: Double = 0.5,
        yPercent: Double = 0.5,
        fontSize: Double = 36,
        colorHex: String = "#FFFFFF",
        showTitle: Bool = false,
        customTitle: String = "",
        showUnit: Bool = true,
        unitPlacement: UnitPlacement = .right,
        speedAlignment: SpeedAlignment = .center,
        textShadow: Bool = true,
        isLocked: Bool = false,
        isHidden: Bool = false,
        fontName: String? = nil,
        customText: String = "YDash"
    ) {
        self.id = id
        self.metric = metric
        self.xPercent = min(max(xPercent, 0.0), 1.0)
        self.yPercent = min(max(yPercent, 0.0), 1.0)
        self.fontSize = fontSize
        self.colorHex = colorHex
        self.showTitle = showTitle
        self.customTitle = customTitle
        self.showUnit = showUnit
        self.unitPlacement = unitPlacement
        self.speedAlignment = speedAlignment
        self.textShadow = textShadow
        self.isLocked = isLocked
        self.isHidden = isHidden
        self.fontName = fontName
        self.customText = customText
    }

    public var resolvedTitle: String {
        customTitle.isEmpty ? metric.defaultTitle : customTitle
    }

    /// Linked unit font size scales proportionally with main fontSize.
    public var linkedUnitFontSize: Double {
        max(10, (fontSize * 0.34).rounded())
    }

    public var linkedTitleFontSize: Double {
        max(10, (fontSize * 0.28).rounded())
    }

    public func duplicated() -> DashboardWidget {
        var copy = self
        copy.id = UUID()
        copy.xPercent = min(0.95, xPercent + 0.04)
        copy.yPercent = min(0.95, yPercent + 0.04)
        copy.isLocked = false
        return copy
    }
}

public struct DashboardLayout: Equatable, Codable, Sendable {
    public var name: String
    public var globalFontName: String?
    public var backgroundColorHex: String
    public var backgroundImageFilename: String?
    public var widgets: [DashboardWidget]
    public var updatedAt: Date

    public init(
        name: String = "雅迪仪表模板",
        globalFontName: String? = nil,
        backgroundColorHex: String = "#0B111E",
        backgroundImageFilename: String? = nil,
        widgets: [DashboardWidget],
        updatedAt: Date = Date()
    ) {
        self.name = name
        self.globalFontName = globalFontName
        self.backgroundColorHex = backgroundColorHex
        self.backgroundImageFilename = backgroundImageFilename
        self.widgets = widgets
        self.updatedAt = updatedAt
    }

    /// Built-in Yadea 9-widget full-featured dashboard template.
    public static func yadeaNineWidgetTemplate() -> DashboardLayout {
        DashboardLayout(
            name: "雅迪仪表模板（9组件）",
            backgroundColorHex: "#080D18",
            widgets: [
                DashboardWidget(metric: .clock, xPercent: 0.14, yPercent: 0.13, fontSize: 28, colorHex: "#E8F1FF", showTitle: false, showUnit: false),
                DashboardWidget(metric: .weather, xPercent: 0.50, yPercent: 0.13, fontSize: 22, colorHex: "#9ED0FF", showTitle: false, showUnit: false),
                DashboardWidget(metric: .battery, xPercent: 0.88, yPercent: 0.13, fontSize: 26, colorHex: "#4ADE80", showTitle: false, showUnit: true, unitPlacement: .right),
                DashboardWidget(metric: .speed, xPercent: 0.50, yPercent: 0.50, fontSize: 108, colorHex: "#22D3EE", showTitle: false, showUnit: true, unitPlacement: .bottom, speedAlignment: .center),
                DashboardWidget(metric: .tripDistance, xPercent: 0.16, yPercent: 0.50, fontSize: 30, colorHex: "#FFFFFF", showTitle: true, showUnit: true, unitPlacement: .right),
                DashboardWidget(metric: .maxSpeed, xPercent: 0.84, yPercent: 0.50, fontSize: 30, colorHex: "#FBBF24", showTitle: true, showUnit: true, unitPlacement: .right),
                DashboardWidget(metric: .avgSpeed, xPercent: 0.18, yPercent: 0.85, fontSize: 24, colorHex: "#CBD5E1", showTitle: true, showUnit: true, unitPlacement: .right),
                DashboardWidget(metric: .altitude, xPercent: 0.50, yPercent: 0.85, fontSize: 24, colorHex: "#CBD5E1", showTitle: true, showUnit: true, unitPlacement: .right),
                DashboardWidget(metric: .hardBrakeCount, xPercent: 0.82, yPercent: 0.85, fontSize: 24, colorHex: "#F87171", showTitle: true, showUnit: true, unitPlacement: .right)
            ]
        )
    }

    public static func classicSpeedTemplate() -> DashboardLayout {
        DashboardLayout(
            name: "极简速度仪表",
            backgroundColorHex: "#060912",
            widgets: [
                DashboardWidget(metric: .clock, xPercent: 0.16, yPercent: 0.15, fontSize: 30, colorHex: "#FFFFFF", showUnit: false),
                DashboardWidget(metric: .battery, xPercent: 0.86, yPercent: 0.15, fontSize: 28, colorHex: "#4ADE80", showUnit: true),
                DashboardWidget(metric: .speed, xPercent: 0.50, yPercent: 0.55, fontSize: 120, colorHex: "#38BDF8", showUnit: true, unitPlacement: .right)
            ]
        )
    }

    public static func sloganTemplate() -> DashboardLayout {
        DashboardLayout(
            name: "文字标语",
            backgroundColorHex: "#10141F",
            widgets: [
                DashboardWidget(metric: .clock, xPercent: 0.15, yPercent: 0.16, fontSize: 28, colorHex: "#CBD5E1", showUnit: false),
                DashboardWidget(metric: .customText, xPercent: 0.50, yPercent: 0.55, fontSize: 64, colorHex: "#F8FAFC", showUnit: false, customText: "一路顺风 · 安全骑行")
            ]
        )
    }

    public static func fullImageTemplate() -> DashboardLayout {
        DashboardLayout(
            name: "全屏背景图",
            backgroundColorHex: "#000000",
            widgets: [
                DashboardWidget(metric: .speed, xPercent: 0.82, yPercent: 0.80, fontSize: 72, colorHex: "#FFFFFF", showUnit: true, unitPlacement: .right, speedAlignment: .trailingFixedOnes)
            ]
        )
    }

    /// Exports full layout JSON (including title, unit placement, locked, hidden, fontName, etc.).
    public func exportJSON() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    public static func importJSON(_ data: Data) throws -> DashboardLayout {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(DashboardLayout.self, from: data)
    }
}

/// 40-step Undo/Redo stack + layout backup history.
public struct DashboardUndoStack: Sendable {
    public static let maxSteps = 40
    private var undoBuffer: [DashboardLayout] = []
    private var redoBuffer: [DashboardLayout] = []

    public init() {}

    public var canUndo: Bool { !undoBuffer.isEmpty }
    public var canRedo: Bool { !redoBuffer.isEmpty }
    public var undoCount: Int { undoBuffer.count }
    public var redoCount: Int { redoBuffer.count }

    public mutating func recordSnapshot(_ layout: DashboardLayout) {
        if undoBuffer.last == layout { return }
        undoBuffer.append(layout)
        if undoBuffer.count > Self.maxSteps {
            undoBuffer.removeFirst(undoBuffer.count - Self.maxSteps)
        }
        redoBuffer.removeAll()
    }

    public mutating func undo(current: DashboardLayout) -> DashboardLayout? {
        guard let previous = undoBuffer.popLast() else { return nil }
        redoBuffer.append(current)
        if redoBuffer.count > Self.maxSteps {
            redoBuffer.removeFirst(redoBuffer.count - Self.maxSteps)
        }
        return previous
    }

    public mutating func redo(current: DashboardLayout) -> DashboardLayout? {
        guard let next = redoBuffer.popLast() else { return nil }
        undoBuffer.append(current)
        if undoBuffer.count > Self.maxSteps {
            undoBuffer.removeFirst(undoBuffer.count - Self.maxSteps)
        }
        return next
    }
}
