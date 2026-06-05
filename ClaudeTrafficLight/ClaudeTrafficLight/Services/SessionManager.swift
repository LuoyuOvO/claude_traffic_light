import Foundation

/// 会话状态变化事件
enum SessionChangeEvent {
    case added(ClaudeSession)
    case removed(ClaudeSession)
    case statusChanged(ClaudeSession, oldStatus: SessionStatus)
}

/// 会话状态管理器
///
/// 接收 ProcessMonitor 的原始数据，维护会话列表，
/// 检测状态变化并分发事件给 UI 层。
///
/// - author: Claude
/// - date: 2026-06-05
class SessionManager {

    /// 会话变化回调，参数为当前全部会话列表和本次变化事件数组
    var onSessionsChanged: (([ClaudeSession], [SessionChangeEvent]) -> Void)?

    /// 当前维护的会话列表
    private(set) var sessions: [ClaudeSession] = []

    /// 待确认的状态变更记录：[sessionId: (目标状态, 已连续出现次数)]
    private var pendingStatusChanges: [String: (SessionStatus, Int)] = [:]

    /// 防抖所需连续确认次数
    private let debounceCount: Int

    /// 初始化会话管理器
    ///
    /// - Parameter debounceCount: 状态切换需要连续确认的周期数，默认取 AppConstants 中的值
    init(debounceCount: Int = AppConstants.statusDebounceCount) {
        self.debounceCount = debounceCount
    }

    /// 根据最新扫描到的进程信息更新会话列表
    ///
    /// 处理新增、移除和状态变化检测，通过防抖机制过滤瞬时抖动。
    ///
    /// - Parameter processInfos: 本次扫描到的 ClaudeProcessInfo 数组
    func update(processInfos: [ClaudeProcessInfo]) {
        // 用于收集本次更新产生的所有事件
        var events: [SessionChangeEvent] = []

        // 将 ClaudeProcessInfo 转换为原始计算的会话（状态为瞬时计算值）
        let rawSessions = processInfos.map { info -> ClaudeSession in
            // 从工作目录和 PID 提取唯一会话名称
            let name = extractSessionName(from: info.workingDirectory, pid: info.pid)
            var session = ClaudeSession(
                pid: info.pid,
                sessionName: name,
                workingDirectory: info.workingDirectory
            )
            session.childProcesses = info.childProcesses
            session.cpuUsage = info.cpuUsage
            // 根据进程状态、子进程和 CPU 判定瞬时状态
            session.status = determineStatus(
                processState: info.processState,
                childProcesses: info.childProcesses,
                cpuUsage: info.cpuUsage
            )
            return session
        }

        // 检测新增会话：在旧列表中不存在的会话
        let existingIds = Set(sessions.map { $0.id })
        for session in rawSessions where !existingIds.contains(session.id) {
            events.append(.added(session))
        }

        // 检测移除会话：在新列表中不存在的会话
        let newIds = Set(rawSessions.map { $0.id })
        for session in sessions where !newIds.contains(session.id) {
            events.append(.removed(session))
            // 移除该会话的待确认状态变更记录
            pendingStatusChanges.removeValue(forKey: session.id)
        }

        // 检测状态变化（含防抖逻辑），比较已确认状态与瞬时计算状态
        for rawSession in rawSessions {
            if let confirmedSession = sessions.first(where: { $0.id == rawSession.id }) {
                // 用已确认的旧会话状态与瞬时计算的新状态做防抖比较
                if let event = checkStatusChange(old: confirmedSession, new: rawSession) {
                    events.append(event)
                }
            }
        }

        // 合并新旧会话数据：保留已确认状态和窗口位置
        var updatedSessions: [ClaudeSession] = []
        for rawSession in rawSessions {
            var session = rawSession
            if let old = sessions.first(where: { $0.id == session.id }) {
                // 保留已确认的状态（未被防抖确认的状态变更不生效）
                session.status = old.status
                session.statusChangedAt = old.statusChangedAt
                // 保留已有的窗口位置
                session.windowPosition = old.windowPosition
            }
            updatedSessions.append(session)
        }

        // 应用防抖确认后的状态变更
        for event in events {
            if case .statusChanged(let confirmedSession, _) = event {
                if let index = updatedSessions.firstIndex(where: { $0.id == confirmedSession.id }) {
                    updatedSessions[index].status = confirmedSession.status
                    updatedSessions[index].statusChangedAt = confirmedSession.statusChangedAt
                }
            }
        }

        sessions = updatedSessions

        // 存在事件时触发回调
        if !events.isEmpty {
            onSessionsChanged?(sessions, events)
        }
    }

    /// 更新指定会话的窗口位置
    ///
    /// - Parameters:
    ///   - sessionId: 目标会话 ID
    ///   - position: 新的窗口坐标
    func updatePosition(sessionId: String, position: NSPoint) {
        // 根据 ID 查找会话并更新位置
        if let index = sessions.firstIndex(where: { $0.id == sessionId }) {
            sessions[index].windowPosition = position
        }
    }

    /// 根据子进程列表和 CPU 使用率判定会话状态
    ///
    /// - Parameters:
    /// 根据进程状态和 CPU 判定会话状态
    ///
    /// 判定优先级：
    /// 1. R / R+（Running）→ RUNNING
    /// 2. S / S+（Sleeping）且 CPU > 3% → RUNNING（正在推理生成，因 I/O 等待显示为 S）
    /// 3. S / S+（Sleeping）且 CPU ≤ 3% → WAITING（真正等待用户输入）
    /// 4. 兜底：CPU > 阈值 → RUNNING
    ///
    /// - Parameters:
    ///   - processState: 进程 stat 字段（如 S+, R+）
    ///   - childProcesses: 子进程名称数组
    ///   - cpuUsage: CPU 使用率百分比
    /// - Returns: 判定出的会话状态
    private func determineStatus(processState: String, childProcesses: [String], cpuUsage: Double) -> SessionStatus {
        let state = processState.trimmingCharacters(in: .whitespaces)

        // 进程 Running → RUNNING
        if state.hasPrefix("R") {
            return .running
        }

        // 进程 Sleeping 但 CPU 超阈值 → RUNNING
        // Claude Code 推理时因 I/O 等待常显示为 S+，但 CPU 仍然较高
        if state.hasPrefix("S") && cpuUsage > AppConstants.runningCPUThreshold {
            return .running
        }

        // 进程 Sleeping 且 CPU 低 → WAITING
        if state.hasPrefix("S") {
            return .waiting
        }

        // 兜底：CPU 高占用 → RUNNING
        if cpuUsage > AppConstants.runningCPUThreshold {
            return .running
        }

        return .waiting
    }

    /// 检查会话状态变化，实现防抖逻辑
    ///
    /// 连续 debounceCount 次检测到同一状态变化才确认生效，
    /// 避免瞬时抖动导致 UI 闪烁。
    ///
    /// - Parameters:
    ///   - old: 旧会话快照
    ///   - new: 新会话快照
    /// - Returns: 确认后的状态变化事件，未确认返回 nil
    private func checkStatusChange(old: ClaudeSession, new: ClaudeSession) -> SessionChangeEvent? {
        // 状态未变化则无需处理
        guard new.status != old.status else { return nil }

        // 检查是否已有待确认的同方向状态变更
        if let pending = pendingStatusChanges[new.id], pending.0 == new.status {
            // 同方向，累加计数
            let newCount = pending.1 + 1
            if newCount >= debounceCount {
                // 达到防抖阈值，确认状态变更
                pendingStatusChanges.removeValue(forKey: new.id)
                var confirmedSession = new
                confirmedSession.statusChangedAt = Date()
                return .statusChanged(confirmedSession, oldStatus: old.status)
            } else {
                // 未达阈值，继续等待
                pendingStatusChanges[new.id] = (new.status, newCount)
                return nil
            }
        } else {
            // 新方向或首次检测，初始化计数为 1
            if debounceCount <= 1 {
                // 防抖阈值为 1，首次检测即确认
                var confirmedSession = new
                confirmedSession.statusChangedAt = Date()
                return .statusChanged(confirmedSession, oldStatus: old.status)
            } else {
                pendingStatusChanges[new.id] = (new.status, 1)
                return nil
            }
        }
    }

    /// 从工作目录路径和 PID 中提取会话名称
    ///
    /// 取路径最后一个目录组件作为基础名称，附加 PID 后缀确保唯一性。
    /// 例如：`/Users/test/my-project` PID 24443 -> `claude-my-project (24443)`
    /// 即使两个会话在同一目录下运行，PID 不同也能区分。
    ///
    /// - Parameters:
    ///   - path: 工作目录完整路径
    ///   - pid: 进程 ID，用于后缀区分同名会话
    /// - Returns: 格式化的唯一会话名称
    private func extractSessionName(from path: String, pid: Int32) -> String {
        // 按路径分隔符拆分，取最后一个组件
        let components = path.split(separator: "/")
        if let last = components.last {
            return "claude-\(last) (\(pid))"
        }
        // 路径为空或无效时使用 PID 作为兜底
        return "claude-\(pid)"
    }
}
