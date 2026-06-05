import Foundation

/// Claude 会话数据模型
///
/// 表示一个被监控的 Claude Code 会话，包含进程信息、状态、位置等数据。
///
/// - author: Claude
/// - date: 2026-06-05
struct ClaudeSession: Identifiable, Equatable {

    // MARK: - 标识
    let id: String

    // MARK: - 进程信息
    let pid: Int32
    let sessionName: String
    let workingDirectory: String

    // MARK: - 状态
    var status: SessionStatus
    var childProcesses: [String]
    var cpuUsage: Double
    var statusChangedAt: Date
    var windowPosition: NSPoint?

    // MARK: - 计算属性

    /// 当前状态已持续时长
    var runningDuration: TimeInterval {
        return Date().timeIntervalSince(statusChangedAt)
    }

    /// 格式化的运行时长字符串（HH:MM:SS）
    var formattedDuration: String {
        let duration = Int(runningDuration)
        let hours = duration / 3600
        let minutes = (duration % 3600) / 60
        let seconds = duration % 60
        return String(format: "%02d:%02d:%02d", hours, minutes, seconds)
    }

    // MARK: - 初始化

    /// 创建会话实例
    init(
        pid: Int32,
        sessionName: String,
        workingDirectory: String,
        status: SessionStatus = .waiting
    ) {
        self.id = "claude-\(pid)"
        self.pid = pid
        self.sessionName = sessionName
        self.workingDirectory = workingDirectory
        self.status = status
        self.childProcesses = []
        self.cpuUsage = 0.0
        self.statusChangedAt = Date()
        self.windowPosition = nil
    }

    // MARK: - Equatable

    /// 判断两个会话是否相等（基于 id 和 status）
    static func == (lhs: ClaudeSession, rhs: ClaudeSession) -> Bool {
        return lhs.id == rhs.id && lhs.status == rhs.status
    }
}
