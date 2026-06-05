import AppKit

/// Claude 会话状态枚举
///
/// 定义三种会话状态，每种状态关联特定的颜色用于 UI 渲染。
///
/// - idle: 空闲，无任务执行
/// - running: 执行中，有活跃任务
/// - waiting: 等待用户输入或确认
///
/// - author: Claude
/// - date: 2026-06-05
enum SessionStatus: String, CaseIterable, Equatable {
    case idle = "IDLE"
    case running = "RUNNING"
    case waiting = "WAITING"

    /// 状态对应的圆点颜色
    var dotColor: NSColor {
        switch self {
        case .idle:
            return NSColor(red: 0.18, green: 0.80, blue: 0.44, alpha: 1.0)   // #2ECC71
        case .running:
            return NSColor(red: 0.91, green: 0.30, blue: 0.24, alpha: 1.0)   // #E74C3C
        case .waiting:
            return NSColor(red: 0.18, green: 0.80, blue: 0.44, alpha: 1.0)   // #2ECC71 绿色
        }
    }

    /// 发光阴影颜色
    var glowColor: NSColor {
        return dotColor.withAlphaComponent(0.4)
    }

    /// 脉冲动画周期（秒），nil 表示无动画
    var pulseDuration: TimeInterval? {
        switch self {
        case .idle:
            return nil
        case .running:
            return AppConstants.runningPulseDuration
        case .waiting:
            return AppConstants.waitingPulseDuration
        }
    }

    /// 显示用的状态标签文字
    var displayText: String {
        switch self {
        case .idle:
            return "● IDLE"
        case .running:
            return "● RUNNING"
        case .waiting:
            return "● WAITING"
        }
    }
}
