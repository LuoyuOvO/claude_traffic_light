import SwiftUI

/// 浮动指示条窗口
///
/// 包装 IndicatorBarView 的 NSPanel 容器。
/// 实现强制置顶、拖拽、位置恢复等功能。
/// 窗口始终浮动在所有应用之上，支持跨 Space 显示，
/// 并在用户拖动后自动保存位置，下次启动时恢复。
///
/// - author: Claude
/// - date: 2026-06-05
class IndicatorBarPanel: NSPanel {

    // MARK: - 属性

    /// 当前会话的唯一标识
    let sessionId: String

    /// 位置持久化存储
    private let positionStore: PositionStore

    /// 当前绑定的会话数据
    private var currentSession: ClaudeSession

    /// 点击指示条弹出的 Popover 实例
    private var popover: NSPopover?

    // MARK: - 初始化

    /// 创建浮动指示条窗口
    ///
    /// 根据会话名称长度估算窗口宽度，创建浮动面板并配置各项属性。
    /// 若 PositionStore 中有该会话的已保存位置，则恢复到该位置。
    ///
    /// <p><b>需求来源（用户输入摘要）</b>：创建 NSPanel 容器实现强制置顶、拖拽、位置恢复。</p>
    ///
    /// - Parameters:
    ///   - session: 要显示的 Claude 会话
    ///   - positionStore: 位置持久化存储实例
    init(session: ClaudeSession, positionStore: PositionStore) {
        // 保存会话标识和依赖
        self.sessionId = session.id
        self.positionStore = positionStore
        self.currentSession = session

        // 使用 NSString.boundingRect 精确计算文本宽度，避免中文字符/等宽字体估算偏差
        let font = NSFont.systemFont(ofSize: 12, weight: .medium)
        let textWidth = (session.sessionName as NSString).boundingRect(
            with: NSSize(width: .greatestFiniteMagnitude, height: AppConstants.indicatorHeight),
            options: .usesLineFragmentOrigin,
            attributes: [.font: font],
            context: nil
        ).width
        // 最终宽度 = 文本宽度 + 状态圆点 + 内边距 + 安全余量，最小 180pt
        let estimatedWidth: CGFloat = max(180, textWidth + AppConstants.dotSize + AppConstants.indicatorPadding * 2 + 100)
        // 创建初始 frame
        let frame = NSRect(
            x: 0, y: 0,
            width: estimatedWidth,
            height: AppConstants.indicatorHeight
        )

        // 调用父类初始化，使用非激活面板样式
        super.init(
            contentRect: frame,
            styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        // 配置窗口层级：始终浮动在最前面
        self.level = .floating
        self.isFloatingPanel = true
        // 允许通过拖拽窗口背景移动
        self.isMovableByWindowBackground = true
        // 跨 Space 和全屏辅助显示
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        // 隐藏标题栏视觉效果
        self.titlebarAppearsTransparent = true
        self.titleVisibility = .hidden
        // 透明背景以支持圆角外观
        self.backgroundColor = .clear
        self.isOpaque = false
        // 启用窗口阴影
        self.hasShadow = true
        // 关闭时不释放窗口对象
        self.isReleasedWhenClosed = false

        // 创建 SwiftUI 视图并嵌入 NSHostingView
        let view = IndicatorBarView(session: session)
        let hosting = NSHostingView(rootView: view)
        hosting.frame = frame
        hosting.autoresizingMask = [.width, .height]
        self.contentView = hosting

        // 尝试恢复上次保存的窗口位置
        if let savedPosition = positionStore.load(for: session.id) {
            self.setFrameOrigin(savedPosition)
        }

        // 监听窗口移动事件，自动保存位置
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(windowDidMove),
            name: NSWindow.didMoveNotification,
            object: self
        )
    }

    // MARK: - 公开方法

    /// 更新窗口中显示的会话数据
    ///
    /// 替换当前 contentView 为新会话数据的 IndicatorBarView，
    /// 保持窗口尺寸和位置不变。
    ///
    /// - Parameter session: 新的会话数据
    func update(with session: ClaudeSession) {
        // 更新当前会话引用
        self.currentSession = session
        // 重新创建 SwiftUI 视图
        let view = IndicatorBarView(session: session)
        let hosting = NSHostingView(rootView: view)
        hosting.frame = self.contentView?.frame ?? .zero
        hosting.autoresizingMask = [.width, .height]
        self.contentView = hosting
    }

    /// 将窗口定位到屏幕右侧
    ///
    /// 根据给定的 Y 轴偏移量，将窗口放置在主屏幕可视区域的右侧边缘。
    /// 多个指示条可通过不同的 yOffset 实现垂直排列。
    ///
    /// - Parameter yOffset: 从屏幕顶部开始的垂直偏移量
    func positionAtScreenRight(yOffset: CGFloat) {
        // 获取主屏幕的可视区域（排除 Dock 和菜单栏）
        guard let screen = NSScreen.main else { return }
        let screenFrame = screen.visibleFrame
        // 计算右侧 X 坐标（留 16pt 边距）
        let x = screenFrame.maxX - self.frame.width - 16
        // 计算 Y 坐标（从顶部偏移）
        let y = screenFrame.maxY - yOffset - self.frame.height
        self.setFrameOrigin(NSPoint(x: x, y: y))
    }

    // MARK: - 事件响应

    /// 鼠标点击事件处理
    ///
    /// 点击指示条时切换 Popover 的显示/隐藏状态。
    ///
    /// - Parameter event: 鼠标事件
    override func mouseDown(with event: NSEvent) {
        togglePopover()
    }

    // MARK: - 私有方法

    /// 切换 Popover 显示状态
    ///
    /// 若 Popover 已显示则关闭；否则创建新的 NSPopover 并展示 SessionDetailView。
    /// Popover 使用 transient 行为，点击外部区域自动关闭。
    private func togglePopover() {
        // 如果 Popover 已经显示，则关闭
        if let popover = self.popover, popover.isShown {
            popover.performClose(nil)
            return
        }

        // 创建新的 Popover
        let newPopover = NSPopover()
        newPopover.contentSize = NSSize(width: 260, height: 220)
        newPopover.behavior = .transient
        // 强制暗色外观，确保白色文字可见
        newPopover.appearance = NSAppearance(named: .darkAqua)
        // 嵌入 SessionDetailView 作为内容
        newPopover.contentViewController = NSHostingController(
            rootView: SessionDetailView(session: currentSession) {
                // 隐藏指示条回调
                self.orderOut(nil)
            }
        )
        // 相对于当前窗口内容区域定位 Popover
        if let contentView = self.contentView {
            newPopover.show(relativeTo: contentView.bounds, of: contentView, preferredEdge: .minY)
        }
        self.popover = newPopover
    }

    /// 窗口移动回调
    ///
    /// 当用户拖动窗口后触发，将新位置持久化保存。
    @objc private func windowDidMove() {
        positionStore.save(position: self.frame.origin, for: sessionId)
    }
}
