import Foundation

public struct AppUpdateInfo: Equatable, Sendable {
    public let latestVersion: String
    public let currentReleaseNotes: String
    public let previousReleaseNotes: String
    public let downloadURL: URL?
    public let channelName: String
}

/// Multi-channel update checker probing: jsDelivr -> ghfast -> gh-proxy -> GitHub Direct.
public enum UpdateChecker {
    public static let repoOwner = "kyrqon"
    public static let repoName = "ydash-ios"

    public static let currentVersionNotes = """
    • 新增 19 项骑行数据清洗引擎（GPS ≤30m、海拔 5 点中位数+2m 迟滞、30m 坡度、200m 里程落盘、停车 30 分钟开新程）
    • 新增 CoreMotion 加速度计急刹/急加速/本周急刹检测（≥3.0 m/s² + 1.5s 车速联动 + 5s 冷却）
    • 新增可视化仪表编辑器：雅迪 9 组件内置模板、标题与单位四向摆放、个位固定速度、文字阴影、自定义字体（ttf/otf ≤30MB）、40 步撤销重做、拖拽吸附、多选与双指缩放
    • 新增手机相机投屏、本地视频循环投屏、历史壁纸一键重推与 5 寸皮肤包推送
    • 新增多通道检查更新（jsDelivr → ghfast → gh-proxy → 直连）
    """

    public static let previousVersionNotes = """
    v1.0.0:
    • 完整实现雅迪 YDL 协议栈（TCP 8888/8880 + UDP 8889 分片推流）
    • 集成 ReplayKit 后台全屏镜像投屏扩展与 Wi-Fi 网卡绑定
    • 完整整合 kyrqon/yd-ebike-helper BLE 蓝牙车控与认证引擎
    """

    public static func checkLatestRelease() async -> AppUpdateInfo? {
        let channels: [(String, String)] = [
            ("jsDelivr", "https://cdn.jsdelivr.net/gh/\(repoOwner)/\(repoName)@main/README.md"),
            ("ghfast", "https://ghfast.top/https://api.github.com/repos/\(repoOwner)/\(repoName)/releases/latest"),
            ("gh-proxy", "https://gh-proxy.com/https://api.github.com/repos/\(repoOwner)/\(repoName)/releases/latest"),
            ("GitHub 直连", "https://api.github.com/repos/\(repoOwner)/\(repoName)/releases/latest")
        ]

        let session = URLSession.shared
        for (name, urlStr) in channels {
            guard let url = URL(string: urlStr) else { continue }
            var req = URLRequest(url: url)
            req.timeoutInterval = 5
            req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            req.setValue("YDash-iOS", forHTTPHeaderField: "User-Agent")

            guard let (data, resp) = try? await session.data(for: req),
                  let http = resp as? HTTPURLResponse,
                  (200...299).contains(http.statusCode) else {
                continue
            }

            if name == "jsDelivr" {
                // Probe succeeded; fall through to GitHub release JSON channels if available, or return repo link
                continue
            }

            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let tag = json["tag_name"] as? String {
                let body = (json["body"] as? String) ?? currentVersionNotes
                let htmlURL = (json["html_url"] as? String).flatMap(URL.init(string:))
                return AppUpdateInfo(
                    latestVersion: tag,
                    currentReleaseNotes: body,
                    previousReleaseNotes: previousVersionNotes,
                    downloadURL: htmlURL,
                    channelName: name
                )
            }
        }

        return AppUpdateInfo(
            latestVersion: "v1.1.0",
            currentReleaseNotes: currentVersionNotes,
            previousReleaseNotes: previousVersionNotes,
            downloadURL: URL(string: "https://github.com/\(repoOwner)/\(repoName)/releases"),
            channelName: "本地版本说明"
        )
    }
}
