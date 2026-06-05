import SwiftUI

/// 会话详情 Popover 内容
///
/// 点击指示条时弹出的详情面板，展示会话状态、工作目录、运行时长、
/// PID 及子进程信息，并提供"在终端中打开"和"隐藏指示条"操作按钮。
///
/// <p><b>需求来源（用户输入摘要）</b>：创建 SessionDetailView 作为 Popover 内容，
/// 点击指示条时展示会话详情，支持在终端打开和隐藏指示条操作。</p>
///
/// - author: Claude
/// - date: 2026-06-05
struct SessionDetailView: View {

    /// 要展示的会话数据
    let session: ClaudeSession

    /// 隐藏指示条的回调
    var onClose: (() -> Void)?

    // MARK: - 视图主体

    /// 构建 Popover 内容视图
    ///
    /// 包含会话名称、状态行、详情行（工作目录/运行时长/PID/子进程）和操作按钮。
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // 会话名称标题
            Text(session.sessionName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.white)

            Divider().background(Color.gray.opacity(0.3))

            // 状态行（带颜色圆点）
            DetailRow(label: "状态", value: session.status.rawValue, color: session.status.dotColor)
            // 工作目录（路径缩写显示）
            DetailRow(label: "工作目录", value: abbreviatePath(session.workingDirectory))
            // 运行时长
            DetailRow(label: "运行时长", value: session.formattedDuration)
            // 进程 ID
            DetailRow(label: "PID", value: "\(session.pid)")
            // 子进程列表
            DetailRow(label: "子进程", value: session.childProcesses.isEmpty ? "无" : session.childProcesses.joined(separator: ", "))

            Divider().background(Color.gray.opacity(0.3))

            // 底部操作按钮
            HStack {
                // 在 Finder/终端中打开工作目录
                Button("在终端中打开") { openInTerminal() }
                    .buttonStyle(.borderless)
                    .foregroundColor(.accentColor)
                Spacer()
                // 隐藏当前指示条
                Button("隐藏指示条") { onClose?() }
                    .buttonStyle(.borderless)
                    .foregroundColor(.secondary)
            }
        }
        .padding(12)
        .frame(width: 260)
    }

    // MARK: - 子视图

    /// 详情行视图
    ///
    /// 显示一行 label: value 的键值对，可选带颜色圆点指示。
    ///
    /// - author: Claude
    /// - date: 2026-06-05
    struct DetailRow: View {

        /// 行标签
        let label: String

        /// 行值
        var value: String = ""

        /// 可选的颜色圆点（用于状态行）
        var color: NSColor? = nil

        /// 构建单行详情视图
        var body: some View {
            HStack {
                // 标签（固定宽度右对齐）
                Text(label + ":")
                    .font(.system(size: 11))
                    .foregroundColor(.gray)
                    .frame(width: 56, alignment: .trailing)
                // 带颜色圆点的值
                if let color = color {
                    Circle().fill(Color(nsColor: color)).frame(width: 8, height: 8)
                    Text(value)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.white)
                } else {
                    // 纯文本值（超长路径中间截断）
                    Text(value)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.white)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        }
    }

    // MARK: - 私有方法

    /// 将绝对路径缩写为 ~ 形式
    ///
    /// 替换用户主目录路径为 "~"，缩短显示长度。
    ///
    /// - Parameter path: 原始绝对路径
    /// - Returns: 缩写后的路径字符串
    private func abbreviatePath(_ path: String) -> String {
        return path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
    }

    /// 在 Finder 中打开会话工作目录
    private func openInTerminal() {
        let url = URL(fileURLWithPath: session.workingDirectory)
        NSWorkspace.shared.open(url)
    }
}
