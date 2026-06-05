import Foundation

/// Claude 进程扫描原始数据
///
/// 封装单个 claude 进程的扫描结果，包含 PID、命令行、工作目录、子进程列表和 CPU 占用。
/// 命名为 ClaudeProcessInfo 以避免与 Foundation.ProcessInfo (NSProcessInfo) 冲突。
///
/// - author: Claude
/// - date: 2026-06-05
struct ClaudeProcessInfo {
    /// 进程 ID
    let pid: Int32
    /// 进程完整命令行
    let command: String
    /// 进程工作目录路径
    let workingDirectory: String
    /// 子进程名称列表
    let childProcesses: [String]
    /// CPU 占用百分比
    let cpuUsage: Double
    /// 进程状态标记（如 S+, R+, S, R）
    let processState: String
}

/// 进程扫描器
///
/// 定时扫描系统中所有 claude 相关进程，采集 PID、子进程、CPU 等信息。
/// 支持定时轮询和一次性扫描两种模式，通过 onScanResult 回调输出结果。
///
/// - author: Claude
/// - date: 2026-06-05
class ProcessMonitor {

    // MARK: - 属性

    /// 扫描结果回调，每次扫描完成后触发
    var onScanResult: (([ClaudeProcessInfo]) -> Void)?

    /// 定时器实例
    private var timer: Timer?

    /// 扫描间隔（秒）
    private let interval: TimeInterval

    // MARK: - 初始化

    /// 初始化进程扫描器
    ///
    /// - Parameter interval: 扫描间隔，默认使用 AppConstants.pollInterval
    init(interval: TimeInterval = AppConstants.pollInterval) {
        // 使用传入或默认的轮询间隔
        self.interval = interval
    }

    // MARK: - 公开方法

    /// 启动定时扫描
    ///
    /// 首次立即执行一次扫描，随后按 interval 周期持续扫描。
    /// 重复调用 start() 不会创建多个定时器。
    func start() {
        // 如果定时器已存在，避免重复创建
        guard timer == nil else { return }
        // 立即执行首次扫描
        scan()
        // 创建定时器，周期性触发扫描
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.scan()
        }
        // 将定时器加入 RunLoop 的 common 模式，确保在滚动等操作时仍能触发
        if let timer = timer {
            RunLoop.current.add(timer, forMode: .common)
        }
    }

    /// 停止定时扫描
    ///
    /// 使定时器失效并释放引用。
    func stop() {
        // 使定时器失效
        timer?.invalidate()
        // 释放定时器引用
        timer = nil
    }

    /// 执行一次扫描（不依赖定时器）
    ///
    /// 用于需要立即获取进程快照的场景。
    func scanOnce() {
        // 直接调用内部扫描方法
        scan()
    }

    // MARK: - 私有方法

    /// 执行扫描并将结果通过回调输出
    private func scan() {
        // 发现所有 claude 相关进程
        let processInfos: [ClaudeProcessInfo] = discoverClaudeProcesses()
        // 通过回调通知外部
        onScanResult?(processInfos)
    }

    /// 发现系统中所有 claude 相关进程
    ///
    /// - Returns: ProcessInfo 数组，每个元素对应一个 claude 进程的完整信息
    private func discoverClaudeProcesses() -> [ClaudeProcessInfo] {
        // 查找所有 claude 进程的 PID
        let claudePids = findClaudePids()
        // 如果没有找到 claude 进程，直接返回空数组
        guard !claudePids.isEmpty else { return [] }

        // 遍历每个 PID，采集详细信息
        var results: [ClaudeProcessInfo] = []
        for pid in claudePids {
            // 获取进程完整命令行
            let command = getProcessCommand(pid)
            // 获取进程工作目录
            let cwd = getProcessWorkingDirectory(pid)
            // 获取子进程列表
            let children = getChildProcesses(pid)
            // 获取 CPU 占用
            let cpu = getProcessCPU(pid)
            // 获取进程状态（S+ 等待输入，R+ 正在运行）
            let state = getProcessState(pid)
            // 组装 ProcessInfo 并加入结果数组
            results.append(ClaudeProcessInfo(
                pid: pid,
                command: command,
                workingDirectory: cwd,
                childProcesses: children,
                cpuUsage: cpu,
                processState: state
            ))
        }
        return results
    }

    /// 查找所有 claude 进程的 PID
    ///
    /// 使用 ps 列出所有进程名为 "claude" 的进程，
    /// 排除 ClaudeTrafficLight 自身。
    /// 不使用 pgrep，因为 pgrep 在无 TTY 环境（如 swift run）
    /// 中会遗漏部分进程。
    ///
    /// - Returns: claude 进程的 PID 数组
    private func findClaudePids() -> [Int32] {
        // 使用 ps 匹配精确进程名，排除 ClaudeTrafficLight
        let output = ShellExecutor.execute(
            "ps -eo pid,comm | awk '$2 == \"claude\" {print $1}'"
        )
        // 输出为空说明没有找到
        guard !output.isEmpty else { return [] }

        // 逐行解析 PID
        var pids: [Int32] = []
        for line in output.components(separatedBy: "\n") {
            let pidStr = line.trimmingCharacters(in: .whitespaces)
            guard let pid = Int32(pidStr) else { continue }
            pids.append(pid)
        }
        return pids
    }

    /// 获取指定进程的完整命令行
    ///
    /// - Parameter pid: 目标进程 ID
    /// - Returns: 进程命令行字符串
    private func getProcessCommand(_ pid: Int32) -> String {
        // 通过 ps 命令获取进程的 command 字段
        return ShellExecutor.execute("ps -p \(pid) -o command=")
    }

    /// 获取指定进程的工作目录
    ///
    /// 通过 lsof 精确匹配 cwd 条目获取进程工作目录。
    /// lsof 输出中 cwd 条目格式为 "ncwd\n/path"，使用 grep '^ncwd' 匹配后
    /// 取下一行的 "n/path" 条目，确保获取的是真正的 cwd 而非随机文件路径。
    ///
    /// - Parameter pid: 目标进程 ID
    /// - Returns: 工作目录路径字符串
    private func getProcessWorkingDirectory(_ pid: Int32) -> String {
        // 方案 1：通过 lsof 精确匹配 cwd 描述符条目
        // lsof -Fn 输出中 cwd 的行为 "ncwd\n" 后跟 "n/path\n"
        // 使用 awk 在匹配到 cwd 后取下一行的 n 前缀字段
        let output = ShellExecutor.execute(
            "lsof -p \(pid) -Fn 2>/dev/null | awk '/^ncwd/{getline; if(/^n/) print substr($0,2); exit}'"
        )
        if !output.isEmpty {
            return output.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        // 方案 2 兜底：使用 /proc 文件系统（Linux）或 lsof 旧方式（macOS）
        // 优先尝试 lsof 的 -Fn 加 cwd 过滤
        let fallback = ShellExecutor.execute(
            "lsof -p \(pid) -Fn 2>/dev/null | grep '^n/' | head -1"
        )
        if fallback.hasPrefix("n") {
            return String(fallback.dropFirst())
        }
        return fallback
    }

    /// 获取指定进程的子进程名称列表
    ///
    /// 使用 ps + awk 方式查找子进程，避免 pgrep 在无 TTY 环境下遗漏进程。
    /// 通过 ps -eo ppid,pid,comm 列出所有进程，再用 awk 筛选 ppid 匹配的行。
    ///
    /// - Parameter pid: 目标进程 ID
    /// - Returns: 子进程名称数组
    private func getChildProcesses(_ pid: Int32) -> [String] {
        // 使用 ps 列出所有进程的 ppid,pid,comm，awk 筛选父进程为指定 PID 的子进程
        let output = ShellExecutor.execute(
            "ps -eo ppid,pid,comm | awk -v ppid=\"\(pid)\" '$1 == ppid {print $2}'"
        )
        // 无子进程则返回空数组
        guard !output.isEmpty else { return [] }

        // 遍历每个子进程 PID，获取其名称
        var children: [String] = []
        for childPidStr in output.components(separatedBy: "\n") {
            // 将子进程 PID 字符串转换为 Int32
            guard let childPid = Int32(childPidStr.trimmingCharacters(in: .whitespaces)) else { continue }
            // 获取子进程的 comm（命令名称）
            let name = ShellExecutor.execute("ps -p \(childPid) -o comm=")
            // 仅添加非空名称
            if !name.isEmpty { children.append(name) }
        }
        return children
    }

    /// 获取指定进程的 CPU 占用百分比
    ///
    /// - Parameter pid: 目标进程 ID
    /// - Returns: CPU 占用百分比，解析失败返回 0.0
    private func getProcessCPU(_ pid: Int32) -> Double {
        // 通过 ps 命令获取进程的 %cpu 字段
        let output = ShellExecutor.execute("ps -p \(pid) -o %cpu=")
        // 将输出转换为 Double，失败则返回 0.0
        return Double(output.trimmingCharacters(in: .whitespaces)) ?? 0.0
    }

    /// 获取指定进程的状态标记
    ///
    /// 通过 ps 获取进程的 stat 字段：
    /// - S+ / S : Sleeping（等待输入/事件）
    /// - R+ / R : Running（正在执行）
    /// - Z : Zombie（已退出）
    ///
    /// - Parameter pid: 目标进程 ID
    /// - Returns: 进程状态字符串，获取失败返回空字符串
    private func getProcessState(_ pid: Int32) -> String {
        return ShellExecutor.execute("ps -p \(pid) -o stat=")
    }
}
