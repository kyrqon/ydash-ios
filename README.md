# YDash (iOS)

**YDash** 是一款面向雅迪智能电动车的开源 iOS 全能驾驶舱应用，将 **Wi-Fi 仪表投屏 / 壁纸推送（YDL 协议）** 与 **[yd-ebike-helper](https://github.com/kyrqon/yd-ebike-helper) 蓝牙（BLE）车控调试引擎** 整合在同一应用中。

## 核心功能

### 1. Wi-Fi 仪表投屏（TCP `8888` + UDP `8889`）
- **全屏镜像投屏（ReplayKit Broadcast Upload Extension）**：开启后切到高德地图、百度地图等任意 App 仍可在后台持续投屏；针对 iOS 扩展 50MB 内存上限做了 `autoreleasepool` + 非缓存 `CIContext` + 帧率节流优化。
- **双网卡路由优化**：支持强制将投屏流量绑定到 Wi-Fi（连接无外网的 `192.168.7.1` 车机热点），同时保持 4G/5G 蜂窝网络用于实时导航。
- **自定义数字仪表**：使用 CoreLocation 实时获取 GPS 车速，叠加电子时钟、电量与自定义标语，离屏渲染推送到车机。
- **本地图片投屏**：支持从相册选图并实时保活推流。
- **画布与方向实时调节**：支持 5 寸（800×400）、6 寸（1280×640）、7 寸（1024×600）、`0x20` 自动画布协商、等比留黑边 / 裁剪铺满 / 拉伸铺满、0°/90°/180°/270° 旋转。

### 2. 固定壁纸推送（TCP `8880`）
- 从相册选图并按 5 / 6 / 7 寸档位裁切预览。
- 自动自适应压缩至 ≤ 128 KiB JPEG，走 `0x10 → 0x11 → 0x12 → 0x13` 状态机分片上传并等待车机确认生效。

### 3. BLE 蓝牙车控与调试（集成 `yd-ebike-helper`）
- 完整保留 `kyrqon/yd-ebike-helper` 的核心功能：蓝牙扫描、广播 MAC 解析与绑定、V2 握手认证、雅迪账号令牌管理、动力锁管理、音量控制、调试/还原、自定义 HEX 指令与实时 BLE 日志。

## 工程结构

```text
YDash/
├── project.yml                         # XcodeGen 工程声明（主 App + YDashBroadcast 扩展）
├── Package.swift                       # YDashCore 库与单元测试（支持 swift test）
├── .github/workflows/build-ios-ipa.yml # GitHub Actions 自动跑测试并编译无签名 IPA
├── docs/YDL-PROTOCOL.md                # YDL 通信协议字节级文档
├── Sources/
│   ├── YDashCore/
│   │   ├── YDL/                        # YDL 帧编解码、CRC16、TCP/UDP 推流、壁纸上传、低内存 JPEG 编码
│   │   └── BLE/                        # 整合自 yd-ebike-helper 的蓝牙协议与管理模块
│   ├── YDashApp/                       # SwiftUI 主界面（投屏 / 壁纸 / 车控 BLE / 日志与设置）
│   └── YDashBroadcast/                 # ReplayKit 录屏广播扩展（独立进程）
└── Tests/YDashCoreTests/               # YDL 协议测试 + BLE 协议测试
```

## 编译与安装

### 方式一：GitHub Actions 自动构建（推荐，无需 Mac）
1. 将本仓库推送到你的 GitHub；
2. 进入仓库 **Actions** 页面，运行 **Build YDash iOS IPA**；
3. 构建完成后下载 `YDash-ios-unsigned-ipa` 产物（内含主 App 与 `YDashBroadcast.appex`）；
4. 使用 AltStore / SideStore / Sideloadly / 爱思助手 / 巨魔（TrollStore）签名安装到 iPhone。

### 方式二：在 macOS 上使用 Xcode 本地构建
```bash
brew install xcodegen
xcodegen generate
open YDash.xcodeproj
```
在 Xcode 中为 `YDash` 和 `YDashBroadcast` 两个 Target 配置相同的开发者 Team（并确保两者拥有一致的 App Group `group.com.ydash.shared`），即可真机运行。

## 运行单元测试
```bash
swift test
```

## 致谢与声明
- BLE 车控与认证模块整合自开源项目 [kyrqon/yd-ebike-helper](https://github.com/kyrqon/yd-ebike-helper)。
- 本项目仅供个人学习、技术研究与自用调试，请勿在骑行过程中操作手机。
