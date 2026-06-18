import AppKit
import ServiceManagement
import SwiftUI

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

    /// 统计分析窗口引用（弱引用，窗口关闭后自动释放）
    private weak var statisticsWindow: NSWindow?

    /// voice-notify 语音播报配置存储（读写总开关 config.json 的 enabled）
    private let voiceConfigStore = VoiceNotifyConfigStore()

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

        // 设置图标为手绘交通灯（trafficlight SF Symbol 在当前系统不可用，手动绘制）
        if let button = statusItem.button {
            button.image = Self.trafficLightImage()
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

        // 查看统计信息按钮，打开原生 SwiftUI 统计分析窗口
        let statsItem = NSMenuItem(title: "查看统计信息", action: #selector(openStatistics), keyEquivalent: "")
        statsItem.target = self
        menu.addItem(statsItem)

        // 语音播报开关（控制 voice-notify 会话播报总开关），紧跟「查看统计信息」之后
        let voiceItem = NSMenuItem(title: "语音播报", action: #selector(toggleVoiceNotify), keyEquivalent: "")
        voiceItem.target = self
        // 初始勾选状态从 config.json 的 enabled 读取（单一数据源）
        voiceItem.state = voiceConfigStore.isEnabled ? .on : .off
        menu.addItem(voiceItem)

        // 全部显示按钮，发送通知给 AppDelegate
        let showAllItem = NSMenuItem(title: "全部显示", action: #selector(showAll), keyEquivalent: "")
        showAllItem.target = self
        menu.addItem(showAllItem)
        // 全部隐藏按钮，发送通知给 AppDelegate
        let hideAllItem = NSMenuItem(title: "全部隐藏", action: #selector(hideAll), keyEquivalent: "")
        hideAllItem.target = self
        menu.addItem(hideAllItem)

        // 开机自启开关
        let launchItem = NSMenuItem(
            title: "开机自启",
            action: #selector(toggleLaunchAtLogin),
            keyEquivalent: ""
        )
        launchItem.target = self
        launchItem.state = .off
        menu.addItem(launchItem)

        // 分隔线和退出按钮
        menu.addItem(NSMenuItem.separator())
        let quitItem = NSMenuItem(title: "退出", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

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

    /// 打开统计分析窗口
    ///
    /// 使用原生 SwiftUI 创建统计仪表盘窗口。
    /// 若窗口已存在且可见，则直接前置；否则创建新窗口。
    /// 窗口标题为"统计分析"，支持关闭、缩放和最小化。
    @objc private func openStatistics() {
        // 若窗口已存在且可见，直接前置
        if let window = statisticsWindow, window.isVisible {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        // 创建 SwiftUI 统计视图
        let statsView = StatisticsView()
        let hostingController = NSHostingController(rootView: statsView)

        // 创建原生窗口
        let window = NSWindow(contentViewController: hostingController)
        window.title = "📊 统计分析"
        window.styleMask = [.titled, .closable, .resizable, .miniaturizable]
        window.setContentSize(NSSize(width: 900, height: 600))
        window.center()
        window.setFrameAutosaveName("StatisticsWindow")
        window.minSize = NSSize(width: 700, height: 450)

        // 显示窗口并激活应用
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        // 保存窗口引用
        statisticsWindow = window
    }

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

    /// 切换语音播报开关
    ///
    /// 翻转 voice-notify config.json 的 enabled 字段（单一数据源），
    /// 引擎下次触发即实时生效。写入失败则不翻转菜单勾选状态，保持 UI 与磁盘一致。
    ///
    /// <p><b>需求来源（用户输入摘要）</b>：在「查看统计信息」下方新增语音播报开关，
    /// 打开则播报、关闭则不播报；本 action 把开关翻转落到 voice-notify config.json。</p>
    @objc private func toggleVoiceNotify() {
        // 取到语音播报菜单项（通过 action 反查，与 toggleLaunchAtLogin 同款写法）
        guard let menuItem = menu.items.first(where: { $0.action == #selector(toggleVoiceNotify) }) else { return }
        // 目标值 = 当前状态取反
        let target = !voiceConfigStore.isEnabled
        // 写回 config.json，仅当成功才翻转勾选状态
        if voiceConfigStore.setEnabled(target) {
            menuItem.state = target ? .on : .off
        }
    }

    /// 退出应用
    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    // MARK: - 图标绘制

    /// 手动绘制交通灯图标
    ///
    /// trafficlight SF Symbol 在部分 macOS 版本不可用，
    /// 使用 NSBezierPath 手动绘制红黄绿三色交通灯图标。
    ///
    /// - Returns: 18x18 像素的交通灯 NSImage
    private static func trafficLightImage() -> NSImage {
        let size: CGFloat = 18
        let image = NSImage(size: NSSize(width: size, height: size))
        image.lockFocus()

        // 深色圆角背景
        let bg = NSBezierPath(roundedRect: NSRect(x: 0.5, y: 0.5, width: 17, height: 17), xRadius: 4, yRadius: 4)
        NSColor(white: 0.15, alpha: 1.0).setFill()
        bg.fill()

        // 三个灯：红(上)、黄(中)、绿(下)
        let dotSize: CGFloat = 4
        let centerX: CGFloat = 9
        let positions: [(y: CGFloat, color: NSColor)] = [
            (12.5, .systemRed),
            (7.0,  .systemYellow),
            (1.5,  .systemGreen),
        ]
        for pos in positions {
            let dot = NSBezierPath(ovalIn: NSRect(
                x: centerX - dotSize / 2,
                y: pos.y,
                width: dotSize,
                height: dotSize
            ))
            pos.color.setFill()
            dot.fill()
        }

        image.unlockFocus()
        return image
    }
}

// MARK: - 通知名扩展

extension Notification.Name {
    /// 全部显示指示条通知
    static let showAllIndicators = Notification.Name("showAllIndicators")
    /// 全部隐藏指示条通知
    static let hideAllIndicators = Notification.Name("hideAllIndicators")
}
