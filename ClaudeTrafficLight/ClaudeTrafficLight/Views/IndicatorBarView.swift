import SwiftUI

/// 状态指示条 SwiftUI 视图
///
/// 显示一个会话的状态：圆点 + 会话名称 + 状态标签。
/// 支持三种状态的视觉切换和脉冲动画。
///
/// - author: Claude
/// - date: 2026-06-05
struct IndicatorBarView: View {

    /// 当前绑定的 Claude 会话
    let session: ClaudeSession

    /// 视图主体
    var body: some View {
        HStack(spacing: 8) {
            // 状态圆点（带脉冲动画）
            statusDot

            // 会话名称（等宽字体，单行截断）
            Text(session.sessionName)
                .font(.system(size: 12, design: .monospaced))
                .foregroundColor(Color(nsColor: .textColor))
                .lineLimit(1)

            Spacer()

            // 状态标签文字
            Text(session.status.displayText)
                .font(.system(size: 11))
                .foregroundColor(Color(nsColor: session.status.dotColor))
        }
        .padding(.horizontal, AppConstants.indicatorPadding)
        .padding(.vertical, 6)
        // 半透明深色背景
        .background(
            RoundedRectangle(cornerRadius: AppConstants.indicatorCornerRadius)
                .fill(Color(nsColor: NSColor(white: 0.1, alpha: 0.85)))
        )
        // 边框描边
        .overlay(
            RoundedRectangle(cornerRadius: AppConstants.indicatorCornerRadius)
                .stroke(Color(nsColor: NSColor(white: 0.2, alpha: 0.5)), lineWidth: 1)
        )
        .frame(height: AppConstants.indicatorHeight)
    }

    /// 状态圆点视图
    ///
    /// 包含颜色填充、发光阴影和脉冲动画修饰器。
    @ViewBuilder
    private var statusDot: some View {
        let color = session.status.dotColor
        Circle()
            .fill(Color(nsColor: color))
            .frame(width: AppConstants.dotSize, height: AppConstants.dotSize)
            .shadow(color: Color(nsColor: color).opacity(0.6), radius: 6, x: 0, y: 0)
            .modifier(PulseModifier(
                isActive: session.status.pulseDuration != nil,
                duration: session.status.pulseDuration ?? 1.0
            ))
    }
}

/// 脉冲动画修饰器
///
/// 当 isActive 为 true 时，对应用视图施加循环缩放脉冲动画；
/// 否则保持静态。用于 RUNNING 和 WAITING 状态的圆点视觉效果。
///
/// - note: `@State` 在 `ViewModifier` 中需要 macOS 13+，本项目已满足。
struct PulseModifier: ViewModifier {

    /// 是否激活动画
    let isActive: Bool

    /// 单次脉冲周期（秒）
    let duration: TimeInterval

    // 动画驱动状态
    @State private var isPulsing = false

    /// 修饰器主体
    func body(content: Content) -> some View {
        if isActive {
            content
                .scaleEffect(isPulsing ? 1.15 : 1.0)
                .animation(
                    .easeInOut(duration: duration).repeatForever(autoreverses: true),
                    value: isPulsing
                )
                .onAppear { isPulsing = true }
        } else {
            content
        }
    }
}
