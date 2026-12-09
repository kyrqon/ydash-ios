import Foundation

/// All 19 dashboard metrics supported by YDash custom instrument cluster.
public enum RideMetricType: String, CaseIterable, Identifiable, Codable, Sendable {
    case speed            = "speed"
    case maxSpeed         = "max_speed"
    case avgSpeed         = "avg_speed"
    case movingAvgSpeed   = "moving_avg_speed"
    case tripDistance     = "trip_distance"
    case odometer         = "odometer"
    case tripDuration     = "trip_duration"
    case movingDuration   = "moving_duration"
    case stoppedDuration  = "stopped_duration"
    case altitude         = "altitude"
    case slope            = "slope"
    case gpsAccuracy      = "gps_accuracy"
    case hardBrakeCount   = "hard_brake"
    case hardAccelCount   = "hard_accel"
    case weeklyHardBrakes = "weekly_hard_brakes"
    case clock            = "clock"
    case battery          = "battery"
    case weather          = "weather"
    case customText       = "custom_text"

    public var id: String { rawValue }

    public var defaultTitle: String {
        switch self {
        case .speed:            return "实时车速"
        case .maxSpeed:         return "最高速度"
        case .avgSpeed:         return "平均速度"
        case .movingAvgSpeed:   return "移动均速"
        case .tripDistance:     return "本次里程"
        case .odometer:         return "总里程"
        case .tripDuration:     return "行程时长"
        case .movingDuration:   return "骑行时长"
        case .stoppedDuration:  return "停车时长"
        case .altitude:         return "海拔"
        case .slope:            return "坡度"
        case .gpsAccuracy:      return "定位精度"
        case .hardBrakeCount:   return "急刹"
        case .hardAccelCount:   return "急加速"
        case .weeklyHardBrakes: return "本周急刹"
        case .clock:            return "时间"
        case .battery:          return "电量"
        case .weather:          return "天气"
        case .customText:       return "文字标语"
        }
    }

    public var defaultUnit: String {
        switch self {
        case .speed, .maxSpeed, .avgSpeed, .movingAvgSpeed: return "km/h"
        case .tripDistance, .odometer: return "km"
        case .tripDuration, .movingDuration, .stoppedDuration: return ""
        case .altitude, .gpsAccuracy: return "m"
        case .slope: return "%"
        case .hardBrakeCount, .hardAccelCount, .weeklyHardBrakes: return "次"
        case .clock, .weather, .customText: return ""
        case .battery: return "%"
        }
    }
}

/// Snapshot of all 19 cleaned ride metrics.
public struct RideTelemetrySnapshot: Equatable, Sendable {
    public var speedKmh: Double = 0
    public var maxSpeedKmh: Double = 0
    public var avgSpeedKmh: Double = 0
    public var movingAvgSpeedKmh: Double = 0
    public var tripDistanceMeters: Double = 0
    public var odometerMeters: Double = 0
    public var tripDurationSeconds: TimeInterval = 0
    public var movingDurationSeconds: TimeInterval = 0
    public var stoppedDurationSeconds: TimeInterval = 0
    public var altitudeMeters: Double = 0
    public var slopePercent: Double = 0
    public var gpsAccuracyMeters: Double = 0
    public var hardBrakeCount: Int = 0
    public var hardAccelCount: Int = 0
    public var weeklyHardBrakes: Int = 0
    public var batteryPercent: Int = 100
    public var weatherText: String = "--"
    public var now: Date = Date()

    public init() {}

    public func formattedValue(for metric: RideMetricType, customText: String = "YDash") -> String {
        switch metric {
        case .speed:
            return String(format: "%.0f", speedKmh)
        case .maxSpeed:
            return String(format: "%.1f", maxSpeedKmh)
        case .avgSpeed:
            return String(format: "%.1f", avgSpeedKmh)
        case .movingAvgSpeed:
            return String(format: "%.1f", movingAvgSpeedKmh)
        case .tripDistance:
            return String(format: "%.2f", tripDistanceMeters / 1000.0)
        case .odometer:
            return String(format: "%.1f", odometerMeters / 1000.0)
        case .tripDuration:
            return Self.formatDuration(tripDurationSeconds)
        case .movingDuration:
            return Self.formatDuration(movingDurationSeconds)
        case .stoppedDuration:
            return Self.formatDuration(stoppedDurationSeconds)
        case .altitude:
            return String(format: "%.0f", altitudeMeters)
        case .slope:
            return String(format: "%+.1f", slopePercent)
        case .gpsAccuracy:
            // Cleaned display without ± sign
            return gpsAccuracyMeters > 0 ? String(format: "%.0f", gpsAccuracyMeters) : "--"
        case .hardBrakeCount:
            return "\(hardBrakeCount)"
        case .hardAccelCount:
            return "\(hardAccelCount)"
        case .weeklyHardBrakes:
            return "\(weeklyHardBrakes)"
        case .clock:
            let fmt = DateFormatter()
            fmt.dateFormat = "HH:mm:ss"
            return fmt.string(from: now)
        case .battery:
            return "\(batteryPercent)"
        case .weather:
            return weatherText
        case .customText:
            return customText
        }
    }

    private static func formatDuration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }
}

/// Cleaned GPS sample input for pure unit-testable telemetry processing.
public struct RideLocationSample: Sendable {
    public let latitude: Double
    public let longitude: Double
    public let horizontalAccuracy: Double
    public let altitude: Double
    public let verticalAccuracy: Double
    public let speedMps: Double
    public let timestamp: Date

    public init(
        latitude: Double,
        longitude: Double,
        horizontalAccuracy: Double,
        altitude: Double,
        verticalAccuracy: Double = 10,
        speedMps: Double,
        timestamp: Date
    ) {
        self.latitude = latitude
        self.longitude = longitude
        self.horizontalAccuracy = horizontalAccuracy
        self.altitude = altitude
        self.verticalAccuracy = verticalAccuracy
        self.speedMps = speedMps
        self.timestamp = timestamp
    }
}

/// Implements all ride data-cleaning rules:
/// - GPS horizontal accuracy <= 30m only
/// - Altitude: 5-point median filter + 2m hysteresis
/// - Slope: requires >= 30m horizontal displacement
/// - Distance: segment >= 2m and dt <= 10s
/// - Max speed: confirmed across 3 consecutive frames
/// - Auto new trip after 30 minutes stopped
/// - Odometer persisted every 200m
/// - Hard brake / hard accel: accel >= 3.0 m/s² + speed delta within 1.5s, 5s cooldown, ignored below 8 km/h
public final class RideTelemetryEngine {
    public static let maxGPSAccuracyMeters: Double = 30.0
    public static let altitudeWindowSize: Int = 5
    public static let altitudeHysteresisMeters: Double = 2.0
    public static let slopeMinDistanceMeters: Double = 30.0
    public static let minSegmentDistanceMeters: Double = 2.0
    public static let maxSegmentIntervalSeconds: TimeInterval = 10.0
    public static let newTripStopThresholdSeconds: TimeInterval = 30.0 * 60.0
    public static let odometerFlushStepMeters: Double = 200.0
    public static let hardEventAccelThresholdMps2: Double = 3.0
    public static let hardEventSpeedWindowSeconds: TimeInterval = 1.5
    public static let hardEventCooldownSeconds: TimeInterval = 5.0
    public static let hardEventMinSpeedKmh: Double = 8.0
    public static let hardEventSpeedDeltaKmh: Double = 4.0

    private static let odometerKey = "ydash_odometer_meters"
    private static let weeklyBrakeKey = "ydash_weekly_hard_brakes"
    private static let weeklyBrakeWeekKey = "ydash_weekly_hard_brakes_week"

    public private(set) var snapshot = RideTelemetrySnapshot()

    private let defaults: UserDefaults
    private var lastAcceptedSample: RideLocationSample?
    private var lastMovingTime: Date?
    private var tripStartTime: Date?

    // Altitude 5-point median + 2m hysteresis
    private var altitudeWindow: [Double] = []
    private var stableAltitude: Double?

    // Slope anchor (>= 30m displacement)
    private var slopeAnchorDistance: Double = 0
    private var slopeAnchorAltitude: Double?

    // Max speed 3 consecutive frames confirmation
    private var pendingMaxSpeedFrames: [Double] = []

    // Odometer 200m persistence tracking
    private var persistedOdometerMeters: Double = 0

    // Hard brake / hard accel tracking
    private var recentSpeedHistory: [(Date, Double)] = []
    private var lastHardBrakeTime: Date?
    private var lastHardAccelTime: Date?

    public init(defaults: UserDefaults = YDashAppGroup.defaults) {
        self.defaults = defaults
        let savedOdo = defaults.double(forKey: Self.odometerKey)
        self.persistedOdometerMeters = max(0, savedOdo)
        self.snapshot.odometerMeters = self.persistedOdometerMeters
        self.snapshot.weeklyHardBrakes = loadWeeklyHardBrakes(now: Date())
    }

    public func resetTrip(now: Date = Date()) {
        tripStartTime = now
        lastMovingTime = nil
        snapshot.tripDistanceMeters = 0
        snapshot.maxSpeedKmh = 0
        snapshot.avgSpeedKmh = 0
        snapshot.movingAvgSpeedKmh = 0
        snapshot.tripDurationSeconds = 0
        snapshot.movingDurationSeconds = 0
        snapshot.stoppedDurationSeconds = 0
        snapshot.slopePercent = 0
        snapshot.hardBrakeCount = 0
        snapshot.hardAccelCount = 0
        pendingMaxSpeedFrames.removeAll()
        slopeAnchorDistance = 0
        slopeAnchorAltitude = stableAltitude
    }

    public func updateBattery(_ percent: Int) {
        snapshot.batteryPercent = max(0, min(100, percent))
    }

    public func updateWeather(_ text: String) {
        snapshot.weatherText = text
    }

    /// Processes a new GPS location sample through all cleaning rules.
    @discardableResult
    public func ingestLocation(_ sample: RideLocationSample) -> Bool {
        snapshot.now = sample.timestamp

        // 1. Accuracy filter: accept only <= 30m (and > 0)
        guard sample.horizontalAccuracy > 0, sample.horizontalAccuracy <= Self.maxGPSAccuracyMeters else {
            return false
        }
        snapshot.gpsAccuracyMeters = sample.horizontalAccuracy

        // Auto-start new trip if stopped for >= 30 minutes
        if let lastMove = lastMovingTime,
           sample.timestamp.timeIntervalSince(lastMove) >= Self.newTripStopThresholdSeconds,
           sample.speedMps * 3.6 >= 2.0 {
            resetTrip(now: sample.timestamp)
        }
        if tripStartTime == nil {
            tripStartTime = sample.timestamp
        }

        // 2. Speed cleaning
        let speedKmh = max(0, sample.speedMps * 3.6)
        snapshot.speedKmh = speedKmh
        recordSpeedHistory(speedKmh: speedKmh, at: sample.timestamp)

        // 3. Max speed: requires 3 consecutive frames exceeding current maxSpeedKmh
        if speedKmh > snapshot.maxSpeedKmh {
            pendingMaxSpeedFrames.append(speedKmh)
            if pendingMaxSpeedFrames.count >= 3 {
                if let confirmed = pendingMaxSpeedFrames.min() {
                    snapshot.maxSpeedKmh = max(snapshot.maxSpeedKmh, confirmed)
                }
                pendingMaxSpeedFrames.removeAll()
            }
        } else {
            pendingMaxSpeedFrames.removeAll()
        }

        // 4. Distance & moving/stopped durations
        if let prev = lastAcceptedSample {
            let dt = sample.timestamp.timeIntervalSince(prev.timestamp)
            if dt > 0 && dt <= Self.maxSegmentIntervalSeconds {
                let dist = Self.haversineMeters(
                    lat1: prev.latitude, lon1: prev.longitude,
                    lat2: sample.latitude, lon2: sample.longitude
                )
                if dist >= Self.minSegmentDistanceMeters {
                    snapshot.tripDistanceMeters += dist
                    snapshot.odometerMeters += dist
                    flushOdometerIfNeeded()
                }
                if speedKmh >= 1.5 {
                    snapshot.movingDurationSeconds += dt
                    lastMovingTime = sample.timestamp
                } else {
                    snapshot.stoppedDurationSeconds += dt
                }
            }
        } else if speedKmh >= 1.5 {
            lastMovingTime = sample.timestamp
        }

        if let start = tripStartTime {
            snapshot.tripDurationSeconds = max(0, sample.timestamp.timeIntervalSince(start))
        }
        if snapshot.tripDurationSeconds > 0 {
            snapshot.avgSpeedKmh = (snapshot.tripDistanceMeters / snapshot.tripDurationSeconds) * 3.6
        }
        if snapshot.movingDurationSeconds > 0 {
            snapshot.movingAvgSpeedKmh = (snapshot.tripDistanceMeters / snapshot.movingDurationSeconds) * 3.6
        }

        // 5. Altitude: 5-point median + 2m hysteresis
        if sample.verticalAccuracy >= 0 && sample.verticalAccuracy <= 50 {
            altitudeWindow.append(sample.altitude)
            if altitudeWindow.count > Self.altitudeWindowSize {
                altitudeWindow.removeFirst()
            }
            let median = Self.median(altitudeWindow)
            if let current = stableAltitude {
                if abs(median - current) >= Self.altitudeHysteresisMeters {
                    stableAltitude = median
                }
            } else {
                stableAltitude = median
                slopeAnchorAltitude = median
                slopeAnchorDistance = snapshot.tripDistanceMeters
            }
            if let alt = stableAltitude {
                snapshot.altitudeMeters = alt
                // 6. Slope: compute only when displacement >= 30m
                let deltaDist = snapshot.tripDistanceMeters - slopeAnchorDistance
                if deltaDist >= Self.slopeMinDistanceMeters, let anchorAlt = slopeAnchorAltitude {
                    let deltaAlt = alt - anchorAlt
                    snapshot.slopePercent = max(-45.0, min(45.0, (deltaAlt / deltaDist) * 100.0))
                    slopeAnchorDistance = snapshot.tripDistanceMeters
                    slopeAnchorAltitude = alt
                }
            }
        }

        lastAcceptedSample = sample
        return true
    }

    /// Processes linear acceleration magnitude (in m/s²) from CoreMotion for hard brake / hard accel detection.
    /// Rule: accel >= 3.0 m/s² + speed change within 1.5s, 5s cooldown, ignored below 8 km/h.
    public func ingestAcceleration(magnitudeMps2: Double, at timestamp: Date = Date()) {
        guard magnitudeMps2 >= Self.hardEventAccelThresholdMps2 else { return }
        guard snapshot.speedKmh >= Self.hardEventMinSpeedKmh else { return }

        pruneSpeedHistory(before: timestamp.addingTimeInterval(-Self.hardEventSpeedWindowSeconds))
        guard let earliest = recentSpeedHistory.first else { return }
        let deltaKmh = snapshot.speedKmh - earliest.1

        if deltaKmh <= -Self.hardEventSpeedDeltaKmh {
            if let last = lastHardBrakeTime, timestamp.timeIntervalSince(last) < Self.hardEventCooldownSeconds {
                return
            }
            lastHardBrakeTime = timestamp
            snapshot.hardBrakeCount += 1
            incrementWeeklyHardBrakes(now: timestamp)
        } else if deltaKmh >= Self.hardEventSpeedDeltaKmh {
            if let last = lastHardAccelTime, timestamp.timeIntervalSince(last) < Self.hardEventCooldownSeconds {
                return
            }
            lastHardAccelTime = timestamp
            snapshot.hardAccelCount += 1
        }
    }

    private func recordSpeedHistory(speedKmh: Double, at date: Date) {
        recentSpeedHistory.append((date, speedKmh))
        pruneSpeedHistory(before: date.addingTimeInterval(-Self.hardEventSpeedWindowSeconds))
    }

    private func pruneSpeedHistory(before cutoff: Date) {
        while let first = recentSpeedHistory.first, first.0 < cutoff {
            recentSpeedHistory.removeFirst()
        }
    }

    private func flushOdometerIfNeeded() {
        if snapshot.odometerMeters - persistedOdometerMeters >= Self.odometerFlushStepMeters {
            persistedOdometerMeters = snapshot.odometerMeters
            defaults.set(persistedOdometerMeters, forKey: Self.odometerKey)
        }
    }

    private func currentWeekIdentifier(for date: Date) -> String {
        let cal = Calendar(identifier: .iso8601)
        let y = cal.component(.yearForWeekOfYear, from: date)
        let w = cal.component(.weekOfYear, from: date)
        return "\(y)-W\(w)"
    }

    private func loadWeeklyHardBrakes(now: Date) -> Int {
        let week = currentWeekIdentifier(for: now)
        if defaults.string(forKey: Self.weeklyBrakeWeekKey) != week {
            defaults.set(week, forKey: Self.weeklyBrakeWeekKey)
            defaults.set(0, forKey: Self.weeklyBrakeKey)
            return 0
        }
        return defaults.integer(forKey: Self.weeklyBrakeKey)
    }

    private func incrementWeeklyHardBrakes(now: Date) {
        let count = loadWeeklyHardBrakes(now: now) + 1
        defaults.set(count, forKey: Self.weeklyBrakeKey)
        snapshot.weeklyHardBrakes = count
    }

    public static func median(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        if sorted.count % 2 == 1 {
            return sorted[mid]
        }
        return (sorted[mid - 1] + sorted[mid]) * 0.5
    }

    public static func haversineMeters(lat1: Double, lon1: Double, lat2: Double, lon2: Double) -> Double {
        let r = 6_371_000.0
        let dLat = (lat2 - lat1) * .pi / 180.0
        let dLon = (lon2 - lon1) * .pi / 180.0
        let a = sin(dLat / 2) * sin(dLat / 2)
            + cos(lat1 * .pi / 180.0) * cos(lat2 * .pi / 180.0) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * r * atan2(sqrt(a), sqrt(max(0, 1 - a)))
    }
}
