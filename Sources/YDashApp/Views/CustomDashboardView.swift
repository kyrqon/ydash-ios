import SwiftUI

struct CustomDashboardView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var cast: CastCoordinator
    @StateObject private var speedManager = SpeedLocationManager()

    @State private var headline: String = "YDash Ride"
    @State private var now: Date = Date()
    @State private var renderTimer: Timer?

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                dashboardCanvas
                    .frame(height: 210)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
                    )
                    .padding(.horizontal)

                Form {
                    Section("仪表内容") {
                        TextField("底部标语", text: $headline)
                        HStack {
                            Text("当前 GPS 速度")
                            Spacer()
                            Text("\(Int(speedManager.speedKmh.rounded())) km/h")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        HStack {
                            Text("手机电量")
                            Spacer()
                            Text("\(speedManager.batteryLevel)%")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }

                    Section {
                        Button {
                            if cast.isLocalCasting {
                                stopDashboardCast()
                            } else {
                                startDashboardCast()
                            }
                        } label: {
                            Label(
                                cast.isLocalCasting ? "停止仪表推流（已发 \(cast.localSentFrames) 帧）" : "开始推送自定义仪表到车机",
                                systemImage: cast.isLocalCasting ? "stop.fill" : "play.fill"
                            )
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(cast.isLocalCasting ? .red : .blue)
                    }
                }
            }
            .navigationTitle("自定义仪表")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") {
                        stopDashboardCast()
                        dismiss()
                    }
                }
            }
            .onAppear {
                speedManager.start()
            }
            .onDisappear {
                stopDashboardCast()
                speedManager.stop()
            }
        }
    }

    private var dashboardCanvas: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.05, green: 0.08, blue: 0.14), Color.black],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            VStack(spacing: 8) {
                HStack {
                    Text(timeString(now))
                        .font(.system(size: 26, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.92))
                    Spacer()
                    HStack(spacing: 6) {
                        Image(systemName: "battery.100")
                            .foregroundStyle(.green)
                        Text("\(speedManager.batteryLevel)%")
                            .font(.system(size: 22, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white.opacity(0.9))
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 16)

                Spacer()

                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(Int(speedManager.speedKmh.rounded()))")
                        .font(.system(size: 92, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.cyan)
                    Text("km/h")
                        .font(.system(size: 24, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.75))
                }

                Spacer()

                Text(headline)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(.white.opacity(0.65))
                    .padding(.bottom, 14)
            }
        }
    }

    private func startDashboardCast() {
        cast.startLocalCastSession()
        renderTimer?.invalidate()
        renderTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in
            Task { @MainActor in
                self.now = Date()
                let size = self.cast.resolvedLocalSize()
                let renderer = ImageRenderer(
                    content: self.dashboardCanvas
                        .frame(width: CGFloat(size.width), height: CGFloat(size.height))
                )
                renderer.scale = 1.0
                if let cgImage = renderer.cgImage {
                    self.cast.pushLocalCGImage(cgImage)
                }
            }
        }
    }

    private func stopDashboardCast() {
        renderTimer?.invalidate()
        renderTimer = nil
        cast.stopLocalCastSession()
    }

    private func timeString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: date)
    }
}
