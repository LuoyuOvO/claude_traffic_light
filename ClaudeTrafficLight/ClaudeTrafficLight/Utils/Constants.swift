import AppKit

/// 全局常量定义
///
/// 集中管理应用中使用的所有常量，包括颜色、尺寸、轮询间隔等。
///
/// - author: Claude
/// - date: 2026-06-05
enum AppConstants {

    // MARK: - 进程扫描

    /// 进程扫描轮询间隔（秒）
    static let pollInterval: TimeInterval = 5.0

    /// 判定 RUNNING 状态的 CPU 阈值（%）
    static let runningCPUThreshold: Double = 3.0

    /// 状态切换防抖周期数（需要连续 N 个周期才切换）
    static let statusDebounceCount: Int = 2

    // MARK: - 指示条 UI

    /// 指示条高度
    static let indicatorHeight: CGFloat = 32

    /// 指示条圆角
    static let indicatorCornerRadius: CGFloat = 8

    /// 指示条内边距
    static let indicatorPadding: CGFloat = 12

    /// 状态圆点大小
    static let dotSize: CGFloat = 12

    /// 多指示条间距
    static let indicatorSpacing: CGFloat = 8

    // MARK: - 动画

    /// RUNNING 状态脉冲周期（秒）
    static let runningPulseDuration: TimeInterval = 1.5

    /// WAITING 状态脉冲周期（秒）
    static let waitingPulseDuration: TimeInterval = 1.0

    // MARK: - UserDefaults Keys

    enum UserDefaultsKeys {
        static let indicatorPositions = "indicatorPositions"
        static let launchAtLogin = "launchAtLogin"
        static let notificationsEnabled = "notificationsEnabled"
        static let pollInterval = "pollInterval"
        static let showStatusBarIcon = "showStatusBarIcon"
    }
}
