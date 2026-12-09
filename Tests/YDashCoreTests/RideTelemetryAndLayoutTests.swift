import XCTest
@testable import YDashCore

final class RideTelemetryAndLayoutTests: XCTestCase {
    func testGPSAccuracyFilterRejectsOver30m() {
        let suite = UserDefaults(suiteName: "test.ydash.\(UUID().uuidString)")!
        let engine = RideTelemetryEngine(defaults: suite)
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)

        let bad = RideLocationSample(latitude: 31.23, longitude: 121.47, horizontalAccuracy: 35.0, altitude: 10, speedMps: 5, timestamp: t0)
        XCTAssertFalse(engine.ingestLocation(bad))

        let good = RideLocationSample(latitude: 31.23, longitude: 121.47, horizontalAccuracy: 12.0, altitude: 10, speedMps: 5, timestamp: t0)
        XCTAssertTrue(engine.ingestLocation(good))
        XCTAssertEqual(engine.snapshot.gpsAccuracyMeters, 12.0)
        XCTAssertEqual(engine.snapshot.formattedValue(for: .gpsAccuracy), "12")
    }

    func testMaxSpeedRequiresThreeConsecutiveFrames() {
        let suite = UserDefaults(suiteName: "test.ydash.\(UUID().uuidString)")!
        let engine = RideTelemetryEngine(defaults: suite)
        let base = Date(timeIntervalSince1970: 1_700_000_000)

        // Single spike should NOT set maxSpeedKmh
        engine.ingestLocation(RideLocationSample(latitude: 31.23, longitude: 121.47, horizontalAccuracy: 5, altitude: 10, speedMps: 20, timestamp: base))
        XCTAssertEqual(engine.snapshot.maxSpeedKmh, 0)

        // 3 consecutive frames at 10 m/s (36 km/h) confirm max speed
        for i in 1...3 {
            engine.ingestLocation(RideLocationSample(
                latitude: 31.23 + Double(i) * 0.0001,
                longitude: 121.47,
                horizontalAccuracy: 5,
                altitude: 10,
                speedMps: 10,
                timestamp: base.addingTimeInterval(Double(i))
            ))
        }
        XCTAssertEqual(engine.snapshot.maxSpeedKmh, 36.0, accuracy: 0.1)
    }

    func testHardBrakeDetectionAndCooldown() {
        let suite = UserDefaults(suiteName: "test.ydash.\(UUID().uuidString)")!
        let engine = RideTelemetryEngine(defaults: suite)
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)

        // Moving at 25 km/h then drop to 15 km/h within 1.0s
        engine.ingestLocation(RideLocationSample(latitude: 31.23, longitude: 121.47, horizontalAccuracy: 5, altitude: 10, speedMps: 25.0 / 3.6, timestamp: t0))
        engine.ingestLocation(RideLocationSample(latitude: 31.2301, longitude: 121.47, horizontalAccuracy: 5, altitude: 10, speedMps: 15.0 / 3.6, timestamp: t0.addingTimeInterval(1.0)))

        // Trigger >= 3.0 m/s²
        engine.ingestAcceleration(magnitudeMps2: 3.5, at: t0.addingTimeInterval(1.0))
        XCTAssertEqual(engine.snapshot.hardBrakeCount, 1)
        XCTAssertEqual(engine.snapshot.weeklyHardBrakes, 1)

        // Within 5s cooldown -> ignored
        engine.ingestAcceleration(magnitudeMps2: 4.0, at: t0.addingTimeInterval(3.0))
        XCTAssertEqual(engine.snapshot.hardBrakeCount, 1)
    }

    func testDashboardLayoutFullFieldRoundTripAndUndo40Steps() throws {
        let original = DashboardLayout.yadeaNineWidgetTemplate()
        XCTAssertEqual(original.widgets.count, 9)

        let json = try original.exportJSON()
        let decoded = try DashboardLayout.importJSON(json)
        XCTAssertEqual(decoded.widgets.count, 9)
        XCTAssertEqual(decoded.name, original.name)

        var stack = DashboardUndoStack()
        var current = original
        for i in 1...45 {
            stack.recordSnapshot(current)
            current.name = "Step \(i)"
        }
        XCTAssertEqual(stack.undoCount, 40)
        let undone = stack.undo(current: current)
        XCTAssertEqual(undone?.name, "Step 44")
    }
}
