import SwiftUI

/// 会话详情 Popover 内容
///
/// 点击指示条时弹出的详情面板，展示会话状态、工作目录、运行时长、
/// PID 及子进程信息，并提供"切换到窗口"和"隐藏指示条"操作按钮。
/// 运行时长通过 Timer 每秒自动刷新，显示实时值。
/// "切换到窗口"按钮会沿 claude 进程的父进程链向上查找宿主应用
/// （终端 Terminal/iTerm2/Warp 或 IDE VS Code/IDEA/Cursor 等），
/// 激活其窗口使其获得焦点。
///
/// <p><b>需求来源（用户输入摘要）</b>：点击按钮应激活 claude 所在的宿主应用窗口，
/// 终端打开就切换到终端窗口，IDE 打开就切换到 IDE 窗口。</p>
///
/// - author: Claude
/// - date: 2026-06-05
struct SessionDetailView: View {

    /// 要展示的会话数据
    let session: ClaudeSession

    /// 隐藏指示条的回调
    var onClose: (() -> Void)?

    /// 定时器发布源，每秒触发一次以刷新运行时长
    private let timerPublisher = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    /// 当前刷新触发标记，每次 Timer 触发时递增以强制刷新视图
    @State private var refreshTick: Int = 0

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

            // 运行时长（使用 _ = refreshTick 触发实时刷新）
            DetailRow(label: "运行时长", value: { _ = refreshTick; return session.formattedDuration }())
            // CPU 使用率（实时刷新）
            DetailRow(label: "CPU", value: { _ = refreshTick; return String(format: "%.1f%%", session.cpuUsage) }())
            // 进程 ID
            DetailRow(label: "PID", value: "\(session.pid)")
            // 子进程列表
            DetailRow(label: "子进程", value: session.childProcesses.isEmpty ? "无" : session.childProcesses.joined(separator: ", "))

            Divider().background(Color.gray.opacity(0.3))

            // 底部操作按钮
            HStack {
                // 激活 claude 宿主应用窗口（终端/IDE）
                Button("切换到窗口") { activateHostApplication() }
                    .buttonStyle(.borderless)
                    .foregroundColor(.cyan)
                // 在项目工作目录打开终端窗口
                Button("打开终端") { openTerminalAtWorkingDirectory() }
                    .buttonStyle(.borderless)
                    .foregroundColor(.cyan)
            }
        }
        .padding(12)
        .frame(width: 260)
        // 监听定时器，每秒递增 refreshTick 触发视图刷新
        .onReceive(timerPublisher) { _ in
            refreshTick += 1
        }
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

    /// 在项目工作目录打开终端窗口
    ///
    /// 直接使用 macOS 自带 Terminal.app，通过 Process 调用 osascript
    /// 打开新窗口并 cd 到工作目录。使用临时脚本文件避免引号嵌套转义问题。
    /// Terminal.app 在所有 macOS 上都可用，无需检测。
    private func openTerminalAtWorkingDirectory() {
        let dir = session.workingDirectory
        // 将 AppleScript 写入临时文件，避免复杂的引号转义
        let script = """
        tell application "Terminal"
            do script "cd \(dir)"
            activate
        end tell
        """
        // 使用 Process 直接执行 osascript，通过 stdin 传入脚本
        let process = Process()
        let pipe = Pipe()
        // 将脚本内容通过 stdin 管道传给 osascript
        let scriptData = script.data(using: .utf8) ?? Data()
        pipe.fileHandleForWriting.write(scriptData)
        try? pipe.fileHandleForWriting.close()

        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.standardInput = pipe
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
    }

    /// 激活 claude 进程所在的宿主应用窗口
    ///
    /// 从 claude 进程沿父进程链向上查找宿主应用的 .app bundle 路径，
    /// 提取应用名称后通过 osascript (AppleScript) 激活该应用窗口。
    /// AppleScript 的 `tell application "X" to activate` 是 macOS 上
    /// 最强力的应用激活方式，能突破普通 NSWorkspace API 的限制。
    ///
    /// 不隐藏 ClaudeTrafficLight 自身：浮动面板 level=.floating
    /// 会始终在顶层显示，宿主应用窗口出现在面板下方。
    ///
    /// 支持终端（Terminal、iTerm2、Warp、Alacritty、Kitty 等）
    /// 和 IDE（VS Code、IntelliJ IDEA、Cursor、Claude Desktop 等）。
    /// 如果找不到宿主应用，兜底在 Finder 中打开工作目录。
    private func activateHostApplication() {
        // 沿父进程链查找宿主应用的 .app 路径
        guard let appPath = findHostAppPath() else {
            // 兜底：无法找到宿主应用，打开 Finder 显示工作目录
            openWorkingDirectory()
            return
        }

        // 从 .app 路径提取应用名称（如 Terminal.app → Terminal）
        let appName = URL(fileURLWithPath: appPath).deletingPathExtension().lastPathComponent

        // 使用 AppleScript activate 命令：macOS 上最可靠的应用激活方式
        // 例如: osascript -e 'tell application "Terminal" to activate'
        _ = ShellExecutor.execute("osascript -e 'tell application \"\(appName)\" to activate'")
    }

    /// 沿父进程链查找 claude 宿主应用的 .app bundle 路径
    ///
    /// 逐级获取父进程的可执行路径，当路径包含 ".app/" 标记时提取 bundle 路径。
    ///
    /// - Returns: 宿主应用的 .app 路径（如 "/Applications/iTerm.app"），找不到返回 nil
    private func findHostAppPath() -> String? {
        // 从 claude 进程 PID 开始向上遍历
        var currentPid = session.pid
        var depth = 0

        // 最多向上查找 20 层父进程，防止无限循环
        while depth < 20 {
            depth += 1

            // 获取当前进程的父进程 PID
            let ppidStr = ShellExecutor.execute("ps -p \(currentPid) -o ppid=")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            // 解析父 PID，无效则停止
            guard let ppid = Int32(ppidStr), ppid > 0 else { break }

            // 获取父进程的完整可执行路径（ps -o command= 给出完整路径）
            let command = ShellExecutor.execute("ps -p \(ppid) -o command=")

            // 检查路径是否包含 ".app/"，识别 macOS 应用程序
            if let appPath = extractAppPath(from: command) {
                return appPath
            }

            // 到达 launchd (PID 1) 停止
            if ppid <= 1 { break }
            // 继续向上一级父进程查找
            currentPid = ppid
        }

        return nil
    }

    /// 从进程命令路径中提取 .app bundle 路径
    ///
    /// 输入: "/System/Applications/Utilities/Terminal.app/Contents/MacOS/Terminal"
    /// 输出: "/System/Applications/Utilities/Terminal.app"
    ///
    /// - Parameter command: 进程的完整可执行路径
    /// - Returns: .app bundle 的完整路径，不包含 .app 则返回 nil
    private func extractAppPath(from command: String) -> String? {
        // 在路径中查找 ".app/" 标记
        guard let range = command.range(of: ".app/") else { return nil }
        // 截取到 ".app" 结尾（offsetBy: 3 = "app" 三个字符，从 "." 之后算起正好到 "p"）
        let appEndIndex = command.index(range.lowerBound, offsetBy: 3)
        return String(command[command.startIndex...appEndIndex])
    }
}
