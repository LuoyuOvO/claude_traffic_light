import SwiftUI

/// 应用入口
///
/// 初始化核心模块（ProcessMonitor、SessionManager），
/// 管理应用生命周期。
///
/// - author: Claude
/// - date: 2026-06-05
@main
struct ClaudeTrafficLightApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}
