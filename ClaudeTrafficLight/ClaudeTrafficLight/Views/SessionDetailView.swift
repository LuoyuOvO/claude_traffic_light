import SwiftUI

/// 会话详情 Popover 内容
///
/// 点击指示条时弹出的详情面板，展示会话状态、工作目录、运行时长、
/// PID 及子进程信息，并提供"在终端中打开"和"隐藏指示条"操作按钮。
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
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // 会话名称标题
            Text(session.sessionName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.white)

            Divider().background(Color.gray.opacity(0.3))

            // 状态行（带颜色圆点）
            DetailRow(label: "状态", value: session.status.rawValue, color: session.status.dotColor)

            // 工作目录（可点击打开 Finder）
            DetailClickableRow(label: "工作目录", value: abbreviatePath(session.workingDirectory)) {
                openWorkingDirectory()
            }

            // 运行时长
            DetailRow(label: "运行时长", value: session.formattedDuration)
            // 进程 ID
            DetailRow(label: "PID", value: "\(session.pid)")
            // 子进程列表
            DetailRow(label: "子进程", value: session.childProcesses.isEmpty ? "无" : session.childProcesses.joined(separator: ", "))

            Divider().background(Color.gray.opacity(0.3))

            // 底部操作按钮
            HStack {
                Button("在终端中打开") { openWorkingDirectory() }
                    .buttonStyle(.borderless)
                    .foregroundColor(.cyan)
                Spacer()
                Button("隐藏指示条") { onClose?() }
                    .buttonStyle(.borderless)
                    .foregroundColor(.gray)
            }
        }
        .padding(12)
        .frame(width: 260)
    }

    // MARK: - 子视图

    /// 普通详情行（不可点击）
    struct DetailRow: View {
        let label: String
        var value: String = ""
        var color: NSColor? = nil

        var body: some View {
            HStack {
                Text(label + ":")
                    .font(.system(size: 11))
                    .foregroundColor(.gray)
                    .frame(width: 56, alignment: .trailing)
                if let color = color {
                    Circle().fill(Color(nsColor: color)).frame(width: 8, height: 8)
                    Text(value)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.white)
                } else {
                    Text(value)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.white)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        }
    }

    /// 可点击的详情行（用于工作目录，点击打开 Finder）
    struct DetailClickableRow: View {
        let label: String
        let value: String
        let action: () -> Void

        var body: some View {
            HStack {
                Text(label + ":")
                    .font(.system(size: 11))
                    .foregroundColor(.gray)
                    .frame(width: 56, alignment: .trailing)
                Button(action: action) {
                    Text(value)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.cyan)
                        .underline()
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - 私有方法

    /// 路径缩写（~ 替换主目录）
    private func abbreviatePath(_ path: String) -> String {
        return path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
    }

    /// 在 Finder 中打开工作目录
    private func openWorkingDirectory() {
        let url = URL(fileURLWithPath: session.workingDirectory)
        NSWorkspace.shared.open(url)
    }
}
