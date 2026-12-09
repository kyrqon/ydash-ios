import Foundation
import CoreLocation
import CoreMotion
import UIKit

/// Live ride sensor manager combining CoreLocation (GPS) + CoreMotion (accelerometer) + wttr.in weather.
@MainActor
final class SpeedLocationManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var snapshot: RideTelemetrySnapshot
    @Published var authorizationStatus: CLAuthorizationStatus = .notDetermined

    var speedKmh: Double { snapshot.speedKmh }
    var batteryLevel: Int { snapshot.batteryPercent }

    private let engine = RideTelemetryEngine()
    private let locationManager = CLLocationManager()
    private let motionManager = CMMotionManager()
    private var batteryObserver: NSObjectProtocol?
    private var lastWeatherFetch: Date?

    override init() {
        self.snapshot = RideTelemetrySnapshot()
        super.init()
        self.snapshot = engine.snapshot
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        locationManager.activityType = .automotiveNavigation
        authorizationStatus = locationManager.authorizationStatus

        UIDevice.current.isBatteryMonitoringEnabled = true
        updateBattery()
        batteryObserver = NotificationCenter.default.addObserver(
            forName: UIDevice.batteryLevelDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.updateBattery()
            }
        }
    }

    deinit {
        if let batteryObserver {
            NotificationCenter.default.removeObserver(batteryObserver)
        }
        motionManager.stopDeviceMotionUpdates()
    }

    func start() {
        if locationManager.authorizationStatus == .notDetermined {
            locationManager.requestWhenInUseAuthorization()
        }
        locationManager.startUpdatingLocation()
        startAccelerometer()
    }

    func stop() {
        locationManager.stopUpdatingLocation()
        motionManager.stopDeviceMotionUpdates()
    }

    func resetTrip() {
        engine.resetTrip()
        snapshot = engine.snapshot
    }

    private func startAccelerometer() {
        guard motionManager.isDeviceMotionAvailable else { return }
        motionManager.deviceMotionUpdateInterval = 0.1
        motionManager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let self, let ua = motion?.userAcceleration else { return }
            // Convert userAcceleration from g to m/s²
            let magG = sqrt(ua.x * ua.x + ua.y * ua.y + ua.z * ua.z)
            let magMps2 = magG * 9.80665
            self.engine.ingestAcceleration(magnitudeMps2: magMps2, at: Date())
            self.snapshot = self.engine.snapshot
        }
    }

    private func updateBattery() {
        let level = UIDevice.current.batteryLevel
        let pct = level >= 0 ? Int((level * 100).rounded()) : 100
        engine.updateBattery(pct)
        snapshot = engine.snapshot
    }

    private func maybeFetchWeather(lat: Double, lon: Double) {
        if let last = lastWeatherFetch, Date().timeIntervalSince(last) < 600 { return }
        lastWeatherFetch = Date()
        let urlString = String(format: "https://wttr.in/%.4f,%.4f?format=j1&lang=zh-cn", lat, lon)
        guard let url = URL(string: urlString) else { return }
        Task {
            var req = URLRequest(url: url)
            req.timeoutInterval = 8
            req.setValue("Mozilla/5.0 (iPhone; iOS) YDash", forHTTPHeaderField: "User-Agent")
            guard let (data, _) = try? await URLSession.shared.data(for: req),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let current = (json["current_condition"] as? [[String: Any]])?.first,
                  let tempC = current["temp_C"] as? String else {
                return
            }
            let desc = ((current["lang_zh-cn"] as? [[String: Any]])?.first?["value"] as? String)
                ?? ((current["weatherDesc"] as? [[String: Any]])?.first?["value"] as? String)
                ?? ""
            let text = desc.isEmpty ? "\(tempC)°C" : "\(desc) \(tempC)°C"
            self.engine.updateWeather(text)
            self.snapshot = self.engine.snapshot
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorizationStatus = status
            if status == .authorizedWhenInUse || status == .authorizedAlways {
                manager.startUpdatingLocation()
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        let sample = RideLocationSample(
            latitude: latest.coordinate.latitude,
            longitude: latest.coordinate.longitude,
            horizontalAccuracy: latest.horizontalAccuracy,
            altitude: latest.altitude,
            verticalAccuracy: latest.verticalAccuracy,
            speedMps: max(0, latest.speed),
            timestamp: latest.timestamp
        )
        Task { @MainActor in
            if self.engine.ingestLocation(sample) {
                self.snapshot = self.engine.snapshot
                self.maybeFetchWeather(lat: sample.latitude, lon: sample.longitude)
            }
        }
    }
}
