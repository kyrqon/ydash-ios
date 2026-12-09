import SwiftUI
import ReplayKit
import PhotosUI
import UniformTypeIdentifiers

struct CastView: View {
    @EnvironmentObject private var cast: CastCoordinator
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var showsCustomDashboard = false
    @State private var showsVideoImporter = false

    private var broadcastExtensionBundleID: String {
        let base = Bundle.main.bundleIdentifier ?? "com.ydash.app"
        return "\(base).broadcast"
    }

    var body: some View {
        NavigationStack {
            List {
                statusSection
                castSourceSection
                canvasSettingsSection
                streamQualitySection
            }
            .navigationTitle("YDash 投屏")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        cast.probeDashboard()
                    } label: {
                        if cast.isProbing {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                    .accessibilityLabel("探测车机")
                }
            }
            .sheet(isPresented: $showsCustomDashboard) {
                CustomDashboardView()
                    .environmentObject(cast)
            }
            .fileImporter(
                isPresented: $showsVideoImporter,
                allowedContentTypes: [.movie, .mpeg4Movie, .quickTimeMovie],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let url = urls.first {
                    let didAccess = url.startAccessingSecurityScopedResource()
                    let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("ydash_cast_video.\(url.pathExtension)")
                    try? FileManager.default.removeItem(at: tempURL)
                    if (try? FileManager.default.copyItem(at: url, to: tempURL)) != nil {
                        cast.startVideoCast(url: tempURL)
                    }
                    if didAccess { url.stopAccessingSecurityScopedResource() }
                }
            }
            .onChange(of: selectedPhotoItem) { newItem in
                guard let newItem else { return }
                Task {
                    if let data = try? await newItem.loadTransferable(type: Data.self),
                       let image = UIImage(data: data) {
                        cast.startStaticImageCast(image)
                    }
                }
            }
        }
    }

    private var statusSection: some View {
        Section {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(cast.isDashboardOnline ? Color.green.opacity(0.15) : Color.orange.opacity(0.15))
                    Image(systemName: cast.isDashboardOnline ? "wifi" : "wifi.exclamationmark")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(cast.isDashboardOnline ? .green : .orange)
                }
                .frame(width: 50, height: 50)

                VStack(alignment: .leading, spacing: 4) {
                    Text(cast.isDashboardOnline ? "仪表在线" : "等待车机热点")
                        .font(.headline)
                    Text("目标 \(cast.settings.host) · TCP 8888 / UDP 8889")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                    if cast.broadcastTelemetry.isActive {
                        Text("录屏扩展：\(cast.broadcastTelemetry.statusText) · \(cast.broadcastTelemetry.sentFrames) 帧")
                            .font(.caption)
                            .foregroundStyle(.blue)
                    } else if cast.isLocalCasting {
                        Text("本地推流：\(cast.localCastStatus) · \(cast.localSentFrames) 帧")
                            .font(.caption)
                            .foregroundStyle(.blue)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 4)

            if !cast.isDashboardOnline {
                Text("请先在系统「设置 → Wi-Fi」连接雅迪车机热点（形如 AP YD……），再点右上角刷新探测。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("车机状态")
        }
    }

    private var castSourceSection: some View {
        Section {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("手机全屏镜像（推荐导航用）")
                        .font(.body.weight(.medium))
                    Text("通过 ReplayKit 广播扩展推流，切到高德/百度地图后仍在后台运行。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                BroadcastPickerRepresentable(preferredExtension: broadcastExtensionBundleID)
                    .frame(width: 48, height: 48)
            }
            .padding(.vertical, 4)

            Button {
                showsCustomDashboard = true
            } label: {
                Label("自定义数字仪表（19 项数据 / 模板 / 编辑器）", systemImage: "speedometer")
            }

            HStack {
                Button {
                    cast.startCameraCast(front: false)
                } label: {
                    Label("手机相机投屏", systemImage: "camera")
                }
                Spacer()
                if cast.cameraManager.isRunning {
                    Button("切换镜头") {
                        cast.cameraManager.switchCamera()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                Label("投屏本地图片", systemImage: "photo")
            }

            Button {
                showsVideoImporter = true
            } label: {
                Label("投屏本地视频（循环播放）", systemImage: "film")
            }

            if cast.isLocalCasting {
                Button(role: .destructive) {
                    cast.stopLocalCastSession()
                } label: {
                    Label("停止当前投屏", systemImage: "stop.circle.fill")
                }
            }
        } header: {
            Text("投屏来源")
        }
    }

    private var canvasSettingsSection: some View {
        Section {
            Toggle("自动协商画布（0x20 推荐开启）", isOn: $cast.settings.autoNegotiate)

            Picker("车机屏幕档位", selection: $cast.settings.preset) {
                ForEach(YDLCanvasPreset.allCases) { preset in
                    Text(preset.rawValue).tag(preset)
                }
            }

            if cast.settings.preset == .custom {
                Stepper("宽度：\(cast.settings.customWidth) px", value: $cast.settings.customWidth, in: 320...1920, step: 16)
                Stepper("高度：\(cast.settings.customHeight) px", value: $cast.settings.customHeight, in: 240...1080, step: 16)
            }

            Picker("填充方式", selection: $cast.settings.fillMode) {
                ForEach(YDLFillMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }

            Picker("画面旋转", selection: $cast.settings.rotation) {
                ForEach(YDLRotation.allCases) { rot in
                    Text(rot.title).tag(rot)
                }
            }
        } header: {
            Text("画布与方向（实时生效）")
        }
    }

    private var streamQualitySection: some View {
        Section {
            Stepper("目标帧率：\(cast.settings.targetFPS) FPS", value: $cast.settings.targetFPS, in: 5...30, step: 1)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("JPEG 压缩质量")
                    Spacer()
                    Text("\(Int(cast.settings.jpegQuality * 100))%")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Slider(value: $cast.settings.jpegQuality, in: 0.30...0.90, step: 0.05)
            }

            Toggle("仅走 Wi-Fi 网卡（允许 4G/5G 同时导航）", isOn: $cast.settings.bindWiFiOnly)
        } header: {
            Text("编码与网络")
        } footer: {
            Text("iOS ReplayKit 扩展内存上限 50MB，推荐 15~20 FPS 与 60%~70% 质量以兼顾流畅与稳定。")
        }
    }
}

private struct BroadcastPickerRepresentable: UIViewRepresentable {
    let preferredExtension: String

    func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
        let picker = RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 48, height: 48))
        picker.preferredExtension = preferredExtension
        picker.showsMicrophoneButton = false
        for subview in picker.subviews {
            if let button = subview as? UIButton {
                button.imageView?.tintColor = .systemBlue
            }
        }
        return picker
    }

    func updateUIView(_ uiView: RPSystemBroadcastPickerView, context: Context) {
        uiView.preferredExtension = preferredExtension
    }
}
