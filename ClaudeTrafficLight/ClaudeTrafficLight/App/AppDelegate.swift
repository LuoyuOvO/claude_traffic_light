import AppKit
import UserNotifications

/// 应用生命周期代理
///
/// 作为全局协调中心，串联 ProcessMonitor、SessionManager、
/// IndicatorBarPanel 和 StatusBarIcon 各模块。
/// 负责监听进程扫描结果、管理会话面板的生命周期、
/// 发送系统通知以及响应菜单栏的全部显示/隐藏操作。
///
/// <p><b>需求来源（用户输入摘要）</b>：
/// 创建 StatusBarIcon（菜单栏图标含菜单）和 AppDelegate（全局协调器），
/// 串联 ProcessMonitor → SessionManager → Panel/StatusBarIcon 的数据流。</p>
///
/// - author: Claude
/// - date: 2026-06-05
class AppDelegate: NSObject, NSApplicationDelegate {

    // MARK: - 核心模块

    /// 进程扫描器，定时采集 claude 进程信息
    private let processMonitor = ProcessMonitor()

    /// 会话管理器，维护会话列表并检测状态变化
    private let sessionManager = SessionManager()

    /// 位置持久化存储，保存/恢复指示条窗口位置
    private let positionStore = PositionStore()

    /// 菜单栏图标，显示会话概要和操作菜单
    private let statusBarIcon = StatusBarIcon()

    /// 活跃的浮动指示条面板，key 为 sessionId
    private var panels: [String: IndicatorBarPanel] = [:]

    // MARK: - 应用生命周期

    /// 应用启动完成回调
    ///
    /// 配置数据流管道：ProcessMonitor → SessionManager → Panel/StatusBarIcon，
    /// 注册通知监听，启动定时进程扫描。
    ///
    /// - Parameter notification: 应用启动通知
    func applicationDidFinishLaunching(_ notification: Notification) {
        // 请求通知权限（仅在 App Bundle 环境下可用，SPM 直接运行时跳过）
        requestNotificationPermission()

        // 配置进程扫描结果回调：将扫描数据传递给 SessionManager
        processMonitor.onScanResult = { [weak self] processInfos in
            self?.sessionManager.update(processInfos: processInfos)
        }

        // 配置会话变化回调：处理面板的增删改和状态栏更新
        sessionManager.onSessionsChanged = { [weak self] sessions, events in
            self?.handleSessionChanges(sessions: sessions, events: events)
        }

        // 注册菜单栏"全部显示"通知监听
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(showAllPanels),
            name: .showAllIndicators,
            object: nil
        )
        // 注册菜单栏"全部隐藏"通知监听
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(hideAllPanels),
            name: .hideAllIndicators,
            object: nil
        )

        // 启动定时进程扫描
        processMonitor.start()
    }

    /// 应用即将退出回调
    ///
    /// 停止进程扫描定时器，释放资源。
    ///
    /// - Parameter notification: 应用退出通知
    func applicationWillTerminate(_ notification: Notification) {
        processMonitor.stop()
    }

    /// 支持安全的状态恢复
    ///
    /// - Parameter app: 应用实例
    /// - Returns: 始终返回 true
    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        return true
    }

    // MARK: - 会话变化处理

    /// 处理会话列表变化事件
    ///
    /// 根据事件类型（新增、移除、状态变化）分别创建、关闭或更新面板，
    /// 并在状态变化时发送系统通知。最后更新菜单栏统计信息。
    ///
    /// - Parameters:
    ///   - sessions: 当前所有会话的数组
    ///   - events: 本次触发的变化事件数组
    private func handleSessionChanges(sessions: [ClaudeSession], events: [SessionChangeEvent]) {
        // 遍历每个事件，分别处理
        for event in events {
            switch event {
            case .added(let session):
                // 新增会话：创建浮动面板
                addPanel(for: session)
            case .removed(let session):
                // 移除会话：关闭面板并清理
                removePanel(for: session.id)
            case .statusChanged(let session, _):
                // 状态变化：更新面板显示，必要时发送通知
                updatePanel(for: session)
                sendNotificationIfNeeded(for: session, event: event)
            }
        }
        // 更新菜单栏统计信息
        statusBarIcon.updateSummary(sessions: sessions)
    }

    /// 为新增会话创建浮动面板
    ///
    /// 创建 IndicatorBarPanel 并设置初始位置。
    /// 若 PositionStore 中无已保存位置，则按序排列在屏幕右侧。
    ///
    /// - Parameter session: 新增的会话数据
    private func addPanel(for session: ClaudeSession) {
        // 创建面板
        let panel = IndicatorBarPanel(session: session, positionStore: positionStore)

        // 若无已保存位置，自动排列在屏幕右侧
        if positionStore.load(for: session.id) == nil {
            // 根据已有面板数量计算垂直偏移
            let yOffset = CGFloat(panels.count) * (
                AppConstants.indicatorHeight + AppConstants.indicatorSpacing
            )
            panel.positionAtScreenRight(yOffset: yOffset)
        }

        // 显示面板
        panel.orderFront(nil)
        // 加入管理字典
        panels[session.id] = panel
    }

    /// 移除会话面板
    ///
    /// 关闭窗口、从管理字典中移除、删除已保存的位置数据。
    ///
    /// - Parameter sessionId: 要移除的会话 ID
    private func removePanel(for sessionId: String) {
        // 关闭面板窗口
        panels[sessionId]?.close()
        // 从字典中移除
        panels.removeValue(forKey: sessionId)
        // 删除位置持久化记录
        positionStore.remove(for: sessionId)
    }

    /// 更新会话面板的显示内容
    ///
    /// 将最新会话数据传递给面板进行 UI 刷新。
    ///
    /// - Parameter session: 更新后的会话数据
    private func updatePanel(for session: ClaudeSession) {
        panels[session.id]?.update(with: session)
    }

    // MARK: - 系统通知

    /// 安全请求通知权限
    ///
    /// 检查是否运行在 App Bundle 中（有 bundleIdentifier），
    /// 若是则请求通知权限；否则跳过（SPM swift run 环境不支持）。
    private func requestNotificationPermission() {
        // SPM 环境下无 bundleIdentifier，调用 UNUserNotificationCenter 会崩溃
        guard Bundle.main.bundleIdentifier != nil else {
            print("非 App Bundle 环境，跳过通知权限请求")
            return
        }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, error in
            if let error = error {
                print("通知权限请求失败: \(error)")
            }
        }
    }

    /// 在关键状态变化时发送系统通知
    ///
    /// 当会话从运行中变为空闲（任务完成）或从运行中变为等待（需要确认）时，
    /// 发送 macOS 用户通知中心通知。
    ///
    /// - Parameters:
    ///   - session: 状态变化的会话
    ///   - event: 包含旧状态的事件对象
    private func sendNotificationIfNeeded(for session: ClaudeSession, event: SessionChangeEvent) {
        // 提取旧状态
        guard case .statusChanged(_, let oldStatus) = event else { return }

        // 根据状态转换类型确定通知内容
        let title: String
        let body: String

        switch (oldStatus, session.status) {
        case (.running, .idle):
            // 从运行中变为空闲：任务完成
            title = "任务完成 ✅"
            body = "\(session.sessionName) 任务执行完毕"
        case (.running, .waiting):
            // 从运行中变为等待：需要确认
            title = "需要确认 ⚠️"
            body = "\(session.sessionName) 正在等待你的输入"
        default:
            // 其他状态转换不发送通知
            return
        }

        // 构建通知内容
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        // 创建即时通知请求（无延迟触发）
        let request = UNNotificationRequest(
            identifier: session.id,
            content: content,
            trigger: nil
        )
        // 提交到通知中心（仅在 App Bundle 环境下可用）
        guard Bundle.main.bundleIdentifier != nil else { return }
        UNUserNotificationCenter.current().add(request)
    }

    // MARK: - 菜单栏操作响应

    /// 显示所有浮动面板
    ///
    /// 响应菜单栏"全部显示"操作，将所有面板置于前台。
    @objc private func showAllPanels() {
        for panel in panels.values {
            panel.orderFront(nil)
        }
    }

    /// 隐藏所有浮动面板
    ///
    /// 响应菜单栏"全部隐藏"操作，将所有面板移出视图。
    @objc private func hideAllPanels() {
        for panel in panels.values {
            panel.orderOut(nil)
        }
    }
}
