import AppKit
import ServiceManagement

/// 菜单栏图标管理器
///
/// 在系统菜单栏右侧显示交通灯图标，提供会话概要、
/// 全部显示/隐藏、开机自启、退出等菜单项。
/// 通过 updateSummary 方法接收最新会话数据并更新菜单显示。
///
/// - author: Claude
/// - date: 2026-06-05
class StatusBarIcon {

    // MARK: - 属性

    /// 系统菜单栏状态项
    private let statusItem: NSStatusItem

    /// 右键/点击弹出菜单
    private let menu: NSMenu

    /// 会话总数菜单项
    private let summaryItem: NSMenuItem

    /// 运行中会话数菜单项
    private let runningItem: NSMenuItem

    /// 等待中会话数菜单项
    private let waitingItem: NSMenuItem

    // MARK: - 初始化

    /// 创建菜单栏图标管理器
    ///
    /// 配置交通灯图标、会话统计区和操作菜单项。
    /// 菜单包含：会话概要、全部显示/隐藏、开机自启开关、退出按钮。
    init() {
        // 创建正方形尺寸的状态栏项
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        // 创建菜单
        self.menu = NSMenu()

        // 设置图标为系统交通灯符号
        if let button = statusItem.button {
            button.image = NSImage(
                systemSymbolName: "trafficlight",
                accessibilityDescription: "Claude Traffic Light"
            )
            button.image?.size = NSSize(width: 18, height: 18)
        }

        // 应用标题（不可点击，仅展示）
        let titleItem = NSMenuItem(
            title: "Claude Traffic Light",
            action: nil,
            keyEquivalent: ""
        )
        titleItem.isEnabled = false
        menu.addItem(titleItem)
        // 分隔线
        menu.addItem(NSMenuItem.separator())

        // 会话总数菜单项（不可点击，仅展示统计信息）
        summaryItem = NSMenuItem(title: "当前会话: 0", action: nil, keyEquivalent: "")
        summaryItem.isEnabled = false
        menu.addItem(summaryItem)

        // 运行中会话数菜单项
        runningItem = NSMenuItem(title: "运行中: 0", action: nil, keyEquivalent: "")
        runningItem.isEnabled = false
        menu.addItem(runningItem)

        // 等待中会话数菜单项
        waitingItem = NSMenuItem(title: "等待: 0", action: nil, keyEquivalent: "")
        waitingItem.isEnabled = false
        menu.addItem(waitingItem)

        // 分隔线
        menu.addItem(NSMenuItem.separator())

        // 全部显示按钮，发送通知给 AppDelegate
        menu.addItem(
            NSMenuItem(title: "全部显示", action: #selector(showAll), keyEquivalent: "")
        )
        // 全部隐藏按钮，发送通知给 AppDelegate
        menu.addItem(
            NSMenuItem(title: "全部隐藏", action: #selector(hideAll), keyEquivalent: "")
        )

        // 开机自启开关（将在 Task 11 中完善实现）
        let launchItem = NSMenuItem(
            title: "开机自启",
            action: #selector(toggleLaunchAtLogin),
            keyEquivalent: ""
        )
        launchItem.state = .off
        menu.addItem(launchItem)

        // 分隔线和退出按钮
        menu.addItem(NSMenuItem.separator())
        menu.addItem(
            NSMenuItem(title: "退出", action: #selector(quitApp), keyEquivalent: "q")
        )

        // 将菜单绑定到状态栏项
        statusItem.menu = menu
    }

    // MARK: - 公开方法

    /// 根据最新会话列表更新菜单栏统计信息
    ///
    /// 统计运行中和等待中的会话数量，更新菜单项标题和工具提示。
    ///
    /// - Parameter sessions: 当前所有会话的数组
    func updateSummary(sessions: [ClaudeSession]) {
        // 统计运行中的会话数
        let running = sessions.filter { $0.status == .running }.count
        // 统计等待中的会话数
        let waiting = sessions.filter { $0.status == .waiting }.count
        // 更新菜单项标题
        summaryItem.title = "当前会话: \(sessions.count)"
        runningItem.title = "运行中: \(running)"
        waitingItem.title = "等待: \(waiting)"
        // 更新鼠标悬停提示
        statusItem.button?.toolTip = "Claude Traffic Light — \(sessions.count) 个会话"
    }

    // MARK: - 菜单动作

    /// 发送全部显示通知
    ///
    /// AppDelegate 监听此通知后将所有浮动指示条窗口置于前台。
    @objc private func showAll() {
        NotificationCenter.default.post(name: .showAllIndicators, object: nil)
    }

    /// 发送全部隐藏通知
    ///
    /// AppDelegate 监听此通知后将所有浮动指示条窗口隐藏。
    @objc private func hideAll() {
        NotificationCenter.default.post(name: .hideAllIndicators, object: nil)
    }

    /// 切换开机自启设置
    ///
    /// 使用 SMAppService 注册或取消开机自启。
    /// 根据当前注册状态切换菜单项的勾选状态。
    @objc private func toggleLaunchAtLogin() {
        guard let menuItem = menu.items.first(where: { $0.action == #selector(toggleLaunchAtLogin) }) else { return }
        if SMAppService.mainApp.status == .enabled {
            try? SMAppService.mainApp.unregister()
            menuItem.state = .off
        } else {
            try? SMAppService.mainApp.register()
            menuItem.state = .on
        }
    }

    /// 退出应用
    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}

// MARK: - 通知名扩展

extension Notification.Name {
    /// 全部显示指示条通知
    static let showAllIndicators = Notification.Name("showAllIndicators")
    /// 全部隐藏指示条通知
    static let hideAllIndicators = Notification.Name("hideAllIndicators")
}
