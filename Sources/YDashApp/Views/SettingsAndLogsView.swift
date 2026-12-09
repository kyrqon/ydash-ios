import SwiftUI

struct SettingsAndLogsView: View {
    @EnvironmentObject private var cast: CastCoordinator
    @EnvironmentObject private var bluetooth: BLEManager
    @State private var isCheckingUpdate = false
    @State private var updateInfo: AppUpdateInfo?
    @State private var showsUpdateSheet = false

    var body: some View {
        NavigationStack {
            List {
                Section("车机网络配置") {
                    HStack {
                        Text("车机 IP")
                        Spacer()
                        TextField("192.168.7.1", text: $cast.settings.host)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.decimalPad)
                            .autocorrectionDisabled()
                    }
                    Toggle("投屏/壁纸强制走 Wi-Fi 网卡", isOn: $cast.settings.bindWiFiOnly)
                }

                Section {
                    if cast.logs.isEmpty {
                        Text("暂无投屏/壁纸日志")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(cast.logs.prefix(40)) { entry in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(formatTime(entry.timestamp))
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                                Text(entry.message)
                                    .font(.caption.monospaced())
                                    .textSelection(.enabled)
                            }
                        }
                    }
                } header: {
                    HStack {
                        Text("YDL 投屏协议日志")
                        Spacer()
                        if !cast.logs.isEmpty {
                            Button("清空") {
                                cast.clearLogs()
                            }
                            .font(.caption)
                        }
                    }
                }

                Section("版本与更新") {
                    LabeledContent("项目名称", value: "YDash (iOS)")
                    LabeledContent("投屏协议", value: "YDL (TCP 8888/8880 + UDP 8889)")
                    LabeledContent("蓝牙车控", value: "集成 yd-ebike-helper BLE 引擎")

                    Button {
                        isCheckingUpdate = true
                        Task {
                            let info = await UpdateChecker.checkLatestRelease()
                            isCheckingUpdate = false
                            updateInfo = info
                            showsUpdateSheet = true
                        }
                    } label: {
                        HStack {
                            Label("多通道检查更新 / 版本说明", systemImage: "arrow.triangle.2.circlepath")
                            Spacer()
                            if isCheckingUpdate {
                                ProgressView()
                            }
                        }
                    }

                    Link("YDash GitHub 仓库", destination: URL(string: "https://github.com/kyrqon/ydash-ios")!)
                    Link("原 BLE 开源项目 kyrqon/yd-ebike-helper", destination: URL(string: "https://github.com/kyrqon/yd-ebike-helper")!)
                }
            }
            .navigationTitle("日志与设置")
            .sheet(isPresented: $showsUpdateSheet) {
                NavigationStack {
                    List {
                        if let info = updateInfo {
                            Section("最新版本：\(info.latestVersion)（通道：\(info.channelName)）") {
                                if let url = info.downloadURL {
                                    Link("前往系统浏览器下载 Release", destination: url)
                                }
                            }
                            Section("本次更新") {
                                Text(info.currentReleaseNotes)
                                    .font(.footnote)
                            }
                            Section("此前版本") {
                                Text(info.previousReleaseNotes)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .navigationTitle("版本信息")
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("关闭") { showsUpdateSheet = false }
                        }
                    }
                }
            }
        }
    }

    private func formatTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: date)
    }
}
