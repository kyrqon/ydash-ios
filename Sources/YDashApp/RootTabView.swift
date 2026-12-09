import SwiftUI

struct RootTabView: View {
    @EnvironmentObject private var bluetooth: BLEManager
    @EnvironmentObject private var cast: CastCoordinator

    var body: some View {
        TabView {
            CastView()
                .tabItem {
                    Label("投屏", systemImage: "tv.and.hifispeaker.fill")
                }

            WallpaperView()
                .tabItem {
                    Label("壁纸", systemImage: "photo.on.rectangle.angled")
                }

            IOSRootView()
                .tabItem {
                    Label("车控 BLE", systemImage: "bolt.car.fill")
                }

            SettingsAndLogsView()
                .tabItem {
                    Label("日志与设置", systemImage: "gearshape.2.fill")
                }
        }
        .tint(.blue)
    }
}
