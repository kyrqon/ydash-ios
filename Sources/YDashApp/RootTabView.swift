import SwiftUI
import UIKit

enum YDashTab: Int, CaseIterable, Identifiable {
    case cast = 0
    case wallpaper = 1
    case ble = 2
    case settings = 3

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .cast: return "投屏"
        case .wallpaper: return "壁纸"
        case .ble: return "车控"
        case .settings: return "设置"
        }
    }

    var systemImage: String {
        switch self {
        case .cast: return "tv.and.hifispeaker.fill"
        case .wallpaper: return "photo.on.rectangle.angled"
        case .ble: return "bolt.car.fill"
        case .settings: return "gearshape.2.fill"
        }
    }
}

struct RootTabView: View {
    @EnvironmentObject private var bluetooth: BLEManager
    @EnvironmentObject private var cast: CastCoordinator
    @State private var selectedTab: YDashTab = .cast

    var body: some View {
        TabView(selection: $selectedTab) {
            CastView()
                .tag(YDashTab.cast)
                .toolbar(.hidden, for: .tabBar)

            WallpaperView()
                .tag(YDashTab.wallpaper)
                .toolbar(.hidden, for: .tabBar)

            IOSRootView()
                .tag(YDashTab.ble)
                .toolbar(.hidden, for: .tabBar)

            SettingsAndLogsView()
                .tag(YDashTab.settings)
                .toolbar(.hidden, for: .tabBar)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            LiquidGlassTabBar(selectedTab: $selectedTab)
                .padding(.horizontal, 18)
                .padding(.top, 6)
                .padding(.bottom, 6)
        }
        .tint(.blue)
    }
}

/// Floating Liquid Glass capsule tab bar with specular refraction border,
/// translucent backdrop blur, and spring-animated glass droplet selection indicator.
private struct LiquidGlassTabBar: View {
    @Binding var selectedTab: YDashTab
    @Namespace private var dropletNamespace
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 4) {
            ForEach(YDashTab.allCases) { tab in
                tabButton(for: tab)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 6)
        .background {
            ZStack {
                // Real-time frosted backdrop blur
                Capsule(style: .continuous)
                    .fill(.ultraThinMaterial)

                // Subtle liquid tint layer
                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: colorScheme == .dark
                                ? [Color.white.opacity(0.14), Color.white.opacity(0.04)]
                                : [Color.white.opacity(0.55), Color.white.opacity(0.18)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                // Top specular inner highlight
                Capsule(style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(colorScheme == .dark ? 0.48 : 0.90),
                                Color.white.opacity(colorScheme == .dark ? 0.10 : 0.25),
                                Color.white.opacity(colorScheme == .dark ? 0.24 : 0.60)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.0
                    )
            }
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.42 : 0.14), radius: 18, x: 0, y: 10)
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.20 : 0.05), radius: 4, x: 0, y: 2)
        }
    }

    @ViewBuilder
    private func tabButton(for tab: YDashTab) -> some View {
        let isSelected = (selectedTab == tab)
        Button {
            if selectedTab != tab {
                let impact = UIImpactFeedbackGenerator(style: .light)
                impact.impactOccurred()
                withAnimation(.spring(response: 0.34, dampingFraction: 0.76)) {
                    selectedTab = tab
                }
            }
        } label: {
            VStack(spacing: 3) {
                Image(systemName: tab.systemImage)
                    .font(.system(size: 18, weight: isSelected ? .semibold : .regular))
                    .symbolEffect(.bounce, value: isSelected)
                Text(tab.title)
                    .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
            }
            .foregroundStyle(isSelected ? Color.blue : Color.primary.opacity(0.68))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background {
                if isSelected {
                    ZStack {
                        Capsule(style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: colorScheme == .dark
                                        ? [Color.blue.opacity(0.32), Color.cyan.opacity(0.16)]
                                        : [Color.white.opacity(0.85), Color.blue.opacity(0.12)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                        Capsule(style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(colorScheme == .dark ? 0.45 : 0.95),
                                        Color.blue.opacity(0.22)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 0.8
                            )
                    }
                    .shadow(color: Color.blue.opacity(colorScheme == .dark ? 0.25 : 0.14), radius: 8, x: 0, y: 3)
                    .matchedGeometryEffect(id: "liquid_glass_droplet", in: dropletNamespace)
                }
            }
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
