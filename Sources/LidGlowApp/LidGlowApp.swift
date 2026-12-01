import AppKit
import SwiftUI

@main
struct LidGlowApp: App {
    @StateObject private var controller = LightController()

    init() {
        // 只在菜单栏显示，不在 Dock 里出现图标
        NSApplication.shared.setActivationPolicy(.accessory)
    }

    var body: some Scene {
        // 顶部入口：快速切换
        MenuBarExtra {
            PanelView()
                .environmentObject(controller)
        } label: {
            Image(systemName: controller.menuIcon)
        }
        .menuBarExtraStyle(.window)

        // 设置窗口
        Settings {
            SettingsView()
                .environmentObject(controller)
        }
    }
}
