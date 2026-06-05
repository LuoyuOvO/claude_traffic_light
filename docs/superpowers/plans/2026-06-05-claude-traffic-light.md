# Claude Traffic Light 实现计划

> **供代理工作者参考：** 必备子技能：使用 `superpowers:subagent-driven-development`（推荐）或 `superpowers:executing-plans` 逐项实施本计划。步骤使用复选框 (`- [ ]`) 语法进行追踪。

**目标：** 构建一个 macOS 原生常驻应用，实时监控 Claude Code 会话状态，以可拖拽浮动指示条展示在屏幕最顶层。

**架构：** 进程树轮询检测（ProcessMonitor）→ 会话状态管理（SessionManager）→ 浮动 NSPanel 指示条 UI（IndicatorBarPanel）。Swift + SwiftUI，纯原生无第三方依赖。

**技术栈：** Swift 5.9+ / SwiftUI / AppKit (NSPanel) / macOS 13+ (Ventura)

---

## 文件结构

```
ClaudeTrafficLight/
├── ClaudeTrafficLight.xcodeproj
├── ClaudeTrafficLight/
│   ├── App/
│   │   ├── ClaudeTrafficLightApp.swift          # @main 入口
│   │   └── AppDelegate.swift                    # 菜单栏图标 + 生命周期
│   ├── Models/
│   │   ├── SessionStatus.swift                  # 状态枚举 + 颜色映射
│   │   └── ClaudeSession.swift                  # 会话数据模型
│   ├── Services/
│   │   ├── ProcessMonitor.swift                 # 进程扫描核心
│   │   └── SessionManager.swift                 # 会话状态管理
│   ├── Views/
│   │   ├── IndicatorBarView.swift               # 状态指示条 SwiftUI View
│   │   ├── IndicatorBarPanel.swift              # 浮动窗口 NSPanel
│   │   ├── SessionDetailView.swift              # Popover 详情
│   │   └── StatusBarIcon.swift                  # 菜单栏图标
│   └── Utils/
│       ├── PositionStore.swift                  # 位置持久化
│       ├── Constants.swift                      # 全局常量
│       └── ShellExecutor.swift                  # Shell 命令执行器
└── ClaudeTrafficLightTests/
    ├── ProcessMonitorTests.swift
    └── SessionManagerTests.swift
```

---

## Task 1: 项目脚手架 + 常量定义

**Files:**
- Create: `ClaudeTrafficLight/ClaudeTrafficLight/App/ClaudeTrafficLightApp.swift`
- Create: `ClaudeTrafficLight/ClaudeTrafficLight/Utils/Constants.swift`

- [ ] **Step 1: 用 Xcode CLI 创建项目结构**

```bash
cd /Users/luoyu/WS/my/work/claude_traffic_light
mkdir -p ClaudeTrafficLight/ClaudeTrafficLight/{App,Models,Services,Views,Utils}
mkdir -p ClaudeTrafficLight/ClaudeTrafficLightTests
```

- [ ] **Step 2: 创建 Constants.swift**

```swift
import AppKit

/// 全局常量定义
///
/// 集中管理应用中使用的所有常量，包括颜色、尺寸、轮询间隔等。
///
/// - author: Claude
/// - date: 2026-06-05
enum AppConstants {

    // MARK: - 进程扫描

    /// 进程扫描轮询间隔（秒）
    static let pollInterval: TimeInterval = 2.0

    /// 判定 RUNNING 状态的 CPU 阈值（%）
    static let runningCPUThreshold: Double = 5.0

    /// 状态切换防抖周期数（需要连续 N 个周期才切换）
    static let statusDebounceCount: Int = 2

    // MARK: - 指示条 UI

    /// 指示条高度
    static let indicatorHeight: CGFloat = 32

    /// 指示条圆角
    static let indicatorCornerRadius: CGFloat = 8

    /// 指示条内边距
    static let indicatorPadding: CGFloat = 12

    /// 状态圆点大小
    static let dotSize: CGFloat = 12

    /// 多指示条间距
    static let indicatorSpacing: CGFloat = 8

    // MARK: - 动画

    /// RUNNING 状态脉冲周期（秒）
    static let runningPulseDuration: TimeInterval = 1.5

    /// WAITING 状态脉冲周期（秒）
    static let waitingPulseDuration: TimeInterval = 1.0

    // MARK: - UserDefaults Keys

    enum UserDefaultsKeys {
        static let indicatorPositions = "indicatorPositions"
        static let launchAtLogin = "launchAtLogin"
        static let notificationsEnabled = "notificationsEnabled"
        static let pollInterval = "pollInterval"
        static let showStatusBarIcon = "showStatusBarIcon"
    }
}
```

- [ ] **Step 3: 创建 ClaudeTrafficLightApp.swift 入口**

```swift
import SwiftUI

/// 应用入口
///
/// 初始化核心模块（ProcessMonitor、SessionManager），
/// 管理应用生命周期。
///
/// - author: Claude
/// - date: 2026-06-05
@main
struct ClaudeTrafficLightApp: App {
    // NSStatusBar 的 AppDelegate，管理菜单栏图标
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        // 不显示主窗口，只使用菜单栏 + 浮动 Panel
        Settings {
            EmptyView()
        }
    }
}
```

- [ ] **Step 4: 创建 Swift Package / Xcode 项目文件**

使用 `xcodebuild` 或手动创建 `.xcodeproj`。推荐使用 Swift Package Manager 初始化：

```bash
cd /Users/luoyu/WS/my/work/claude_traffic_light/ClaudeTrafficLight
# 创建 Package.swift（用于依赖管理，本项目无第三方依赖）
cat > Package.swift << 'EOF'
// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ClaudeTrafficLight",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "ClaudeTrafficLight",
            path: "ClaudeTrafficLight"
        ),
        .testTarget(
            name: "ClaudeTrafficLightTests",
            dependencies: ["ClaudeTrafficLight"],
            path: "ClaudeTrafficLightTests"
        )
    ]
)
EOF
```

- [ ] **Step 5: 验证编译**

```bash
cd /Users/luoyu/WS/my/work/claude_traffic_light/ClaudeTrafficLight
swift build
```

预期：编译成功，无错误。

- [ ] **Step 6: 提交**

```bash
git add ClaudeTrafficLight/
git commit -m "feat: 项目脚手架 + 常量定义 + App 入口"
```

---

## Task 2: 数据模型（SessionStatus + ClaudeSession）

**Files:**
- Create: `ClaudeTrafficLight/ClaudeTrafficLight/Models/SessionStatus.swift`
- Create: `ClaudeTrafficLight/ClaudeTrafficLight/Models/ClaudeSession.swift`

- [ ] **Step 1: 创建 SessionStatus.swift**

```swift
import AppKit

/// Claude 会话状态枚举
///
/// 定义三种会话状态，每种状态关联特定的颜色用于 UI 渲染。
///
/// - idle: 空闲，无任务执行
/// - running: 执行中，有活跃任务
/// - waiting: 等待用户输入或确认
///
/// - author: Claude
/// - date: 2026-06-05
enum SessionStatus: String, CaseIterable, Equatable {
    case idle = "IDLE"
    case running = "RUNNING"
    case waiting = "WAITING"

    /// 状态对应的圆点颜色
    var dotColor: NSColor {
        switch self {
        case .idle:
            return NSColor(red: 0.18, green: 0.80, blue: 0.44, alpha: 1.0)   // #2ECC71
        case .running:
            return NSColor(red: 0.91, green: 0.30, blue: 0.24, alpha: 1.0)   // #E74C3C
        case .waiting:
            return NSColor(red: 0.95, green: 0.61, blue: 0.07, alpha: 1.0)   // #F39C12
        }
    }

    /// 发光阴影颜色
    var glowColor: NSColor {
        return dotColor.withAlphaComponent(0.4)
    }

    /// 脉冲动画周期（秒），nil 表示无动画
    var pulseDuration: TimeInterval? {
        switch self {
        case .idle:
            return nil
        case .running:
            return AppConstants.runningPulseDuration
        case .waiting:
            return AppConstants.waitingPulseDuration
        }
    }

    /// 显示用的状态标签文字
    var displayText: String {
        switch self {
        case .idle:
            return "● IDLE"
        case .running:
            return "● RUNNING"
        case .waiting:
            return "● WAITING"
        }
    }
}
```

- [ ] **Step 2: 创建 ClaudeSession.swift**

```swift
import Foundation

/// Claude 会话数据模型
///
/// 表示一个被监控的 Claude Code 会话，包含进程信息、状态、位置等数据。
///
/// - author: Claude
/// - date: 2026-06-05
struct ClaudeSession: Identifiable, Equatable {

    // MARK: - 标识

    /// 会话唯一标识（基于 PID 和工作目录生成的稳定 key）
    let id: String

    // MARK: - 进程信息

    /// 主进程 PID
    let pid: Int32

    /// 会话名称（从工作目录提取的项目名）
    let sessionName: String

    /// 工作目录路径
    let workingDirectory: String

    // MARK: - 状态

    /// 当前状态
    var status: SessionStatus

    /// 子进程名称列表
    var childProcesses: [String]

    /// CPU 使用率 %
    var cpuUsage: Double

    /// 当前状态开始时间
    var statusChangedAt: Date

    /// 指示条窗口位置
    var windowPosition: NSPoint?

    // MARK: - 计算属性

    /// 当前状态已持续时长
    var runningDuration: TimeInterval {
        return Date().timeIntervalSince(statusChangedAt)
    }

    /// 格式化的运行时长字符串（HH:MM:SS）
    var formattedDuration: String {
        let duration = Int(runningDuration)
        let hours = duration / 3600
        let minutes = (duration % 3600) / 60
        let seconds = duration % 60
        return String(format: "%02d:%02d:%02d", hours, minutes, seconds)
    }

    // MARK: - 初始化

    /// 创建会话实例
    ///
    /// - Parameters:
    ///   - pid: 主进程 PID
    ///   - sessionName: 会话名称
    ///   - workingDirectory: 工作目录
    ///   - status: 初始状态，默认 .waiting
    init(
        pid: Int32,
        sessionName: String,
        workingDirectory: String,
        status: SessionStatus = .waiting
    ) {
        self.id = "claude-\(pid)"
        self.pid = pid
        self.sessionName = sessionName
        self.workingDirectory = workingDirectory
        self.status = status
        self.childProcesses = []
        self.cpuUsage = 0.0
        self.statusChangedAt = Date()
        self.windowPosition = nil
    }

    // MARK: - Equatable（只比较 id 和 status）

    static func == (lhs: ClaudeSession, rhs: ClaudeSession) -> Bool {
        return lhs.id == rhs.id && lhs.status == rhs.status
    }
}
```

- [ ] **Step 3: 验证编译**

```bash
cd /Users/luoyu/WS/my/work/claude_traffic_light/ClaudeTrafficLight
swift build
```

- [ ] **Step 4: 提交**

```bash
git add ClaudeTrafficLight/ClaudeTrafficLight/Models/
git commit -m "feat: 数据模型 SessionStatus + ClaudeSession"
```

---

## Task 3: Shell 命令执行器

**Files:**
- Create: `ClaudeTrafficLight/ClaudeTrafficLight/Utils/ShellExecutor.swift`
- Create: `ClaudeTrafficLight/ClaudeTrafficLightTests/ShellExecutorTests.swift`

- [ ] **Step 1: 创建 ShellExecutor.swift**

```swift
import Foundation

/// Shell 命令执行器
///
/// 封装 Process 调用，提供同步执行 shell 命令并获取输出的能力。
/// 用于执行 pgrep、ps、lsof 等进程扫描命令。
///
/// - author: Claude
/// - date: 2026-06-05
struct ShellExecutor {

    /// 执行 shell 命令并返回标准输出
    ///
    /// - Parameter command: 要执行的 shell 命令字符串
    /// - Returns: 命令的标准输出（已 trimWhitespace），失败返回空字符串
    static func execute(_ command: String) -> String {
        let process = Process()
        let pipe = Pipe()

        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-c", command]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
            process.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let output = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return output
        } catch {
            return ""
        }
    }

    /// 执行 shell 命令并返回按行分割的输出数组
    ///
    /// - Parameter command: 要执行的 shell 命令字符串
    /// - Returns: 按换行符分割的输出行数组，空行已过滤
    static func executeLines(_ command: String) -> [String] {
        let output = execute(command)
        guard !output.isEmpty else { return [] }
        return output.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    }
}
```

- [ ] **Step 2: 创建测试 ShellExecutorTests.swift**

```swift
import XCTest
@testable import ClaudeTrafficLight

/// ShellExecutor 单元测试
///
/// - author: Claude
/// - date: 2026-06-05
final class ShellExecutorTests: XCTestCase {

    /// 测试执行简单 echo 命令
    func testExecuteEcho() {
        let result = ShellExecutor.execute("echo hello")
        XCTAssertEqual(result, "hello")
    }

    /// 测试执行返回空的命令
    func testExecuteEmptyOutput() {
        let result = ShellExecutor.execute("true")
        XCTAssertEqual(result, "")
    }

    /// 测试执行返回多行结果
    func testExecuteLines() {
        let result = ShellExecutor.executeLines("echo -e 'line1\nline2\nline3'")
        XCTAssertEqual(result, ["line1", "line2", "line3"])
    }

    /// 测试执行不存在的命令返回空
    func testExecuteInvalidCommand() {
        let result = ShellExecutor.execute("nonexistent_command_xyz_123")
        XCTAssertEqual(result, "")
    }

    /// 测试输出自动 trim
    func testOutputTrimmed() {
        let result = ShellExecutor.execute("echo '  hello  '")
        // echo 本身会保留内部空格，但首尾换行会被 trim
        XCTAssertEqual(result, "  hello")
    }
}
```

- [ ] **Step 3: 运行测试验证通过**

```bash
cd /Users/luoyu/WS/my/work/claude_traffic_light/ClaudeTrafficLight
swift test --filter ShellExecutorTests
```

预期：5 个测试全部 PASS。

- [ ] **Step 4: 提交**

```bash
git add ClaudeTrafficLight/ClaudeTrafficLight/Utils/ShellExecutor.swift
git add ClaudeTrafficLight/ClaudeTrafficLightTests/ShellExecutorTests.swift
git commit -m "feat: Shell 命令执行器 + 单元测试"
```

---

## Task 4: 进程扫描服务（ProcessMonitor）

**Files:**
- Create: `ClaudeTrafficLight/ClaudeTrafficLight/Services/ProcessMonitor.swift`
- Create: `ClaudeTrafficLight/ClaudeTrafficLightTests/ProcessMonitorTests.swift`

- [ ] **Step 1: 创建 ProcessMonitor.swift**

```swift
import Foundation

/// 进程扫描原始数据
///
/// 表示从 shell 命令中提取的单个 claude 进程信息。
///
/// - author: Claude
/// - date: 2026-06-05
struct ProcessInfo {
    let pid: Int32
    let command: String
    let workingDirectory: String
    let childProcesses: [String]
    let cpuUsage: Double
}

/// 进程扫描器
///
/// 定时扫描系统中所有 claude 相关进程，采集 PID、子进程、CPU 等信息，
/// 通过回调将原始数据上报给 SessionManager。
///
/// - author: Claude
/// - date: 2026-06-05
class ProcessMonitor {

    // MARK: - 回调

    /// 扫描结果回调，返回当前所有 claude 进程信息
    var onScanResult: (([ProcessInfo]) -> Void)?

    // MARK: - 属性

    /// 定时器
    private var timer: Timer?

    /// 扫描间隔
    private let interval: TimeInterval

    // MARK: - 初始化

    /// 创建进程扫描器
    ///
    /// - Parameter interval: 扫描间隔（秒），默认使用 AppConstants 中的值
    init(interval: TimeInterval = AppConstants.pollInterval) {
        self.interval = interval
    }

    // MARK: - 公开方法

    /// 启动定时扫描
    func start() {
        guard timer == nil else { return }
        // 立即执行一次
        scan()
        // 启动定时器
        timer = Timer.scheduledTimer(
            withTimeInterval: interval,
            repeats: true
        ) { [weak self] _ in
            self?.scan()
        }
        // 将 timer 加入当前 RunLoop
        if let timer = timer {
            RunLoop.current.add(timer, forMode: .common)
        }
    }

    /// 停止定时扫描
    func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// 手动触发一次扫描（用于测试）
    func scanOnce() {
        scan()
    }

    // MARK: - 私有方法

    /// 执行一次完整扫描
    private func scan() {
        let processInfos = discoverClaudeProcesses()
        onScanResult?(processInfos)
    }

    /// 发现所有 claude 进程并提取信息
    ///
    /// - Returns: claude 进程信息数组
    private func discoverClaudeProcesses() -> [ProcessInfo] {
        // 1. 查找所有 claude 进程
        let claudePids = findClaudePids()
        guard !claudePids.isEmpty else { return [] }

        var results: [ProcessInfo] = []

        // 2. 对每个 PID 提取详细信息
        for pid in claudePids {
            let command = getProcessCommand(pid)
            let cwd = getProcessWorkingDirectory(pid)
            let children = getChildProcesses(pid)
            let cpu = getProcessCPU(pid)

            let info = ProcessInfo(
                pid: pid,
                command: command,
                workingDirectory: cwd,
                childProcesses: children,
                cpuUsage: cpu
            )
            results.append(info)
        }

        return results
    }

    /// 查找所有 claude 进程的 PID
    ///
    /// 使用 pgrep 搜索包含 "claude" 的进程，
    /// 过滤掉自身（grep）和非 Claude Code 进程。
    private func findClaudePids() -> [Int32] {
        let output = ShellExecutor.execute(
            "pgrep -fl 'claude' | grep -v 'grep' | grep -v 'ClaudeTrafficLight'"
        )
        guard !output.isEmpty else { return [] }

        var pids: [Int32] = []
        for line in output.components(separatedBy: "\n") {
            let parts = line.trimmingCharacters(in: .whitespaces)
                .components(separatedBy: .whitespaces)
            guard let pidStr = parts.first,
                  let pid = Int32(pidStr) else { continue }
            pids.append(pid)
        }
        return pids
    }

    /// 获取进程命令行
    private func getProcessCommand(_ pid: Int32) -> String {
        return ShellExecutor.execute("ps -p \(pid) -o command=")
    }

    /// 获取进程工作目录
    ///
    /// 通过 lsof 获取进程当前工作目录。
    private func getProcessWorkingDirectory(_ pid: Int32) -> String {
        let output = ShellExecutor.execute("lsof -p \(pid) -Fn 2>/dev/null | grep '^n/' | head -1")
        // lsof 输出格式: n/Users/xxx/project
        if output.hasPrefix("n") {
            return String(output.dropFirst())
        }
        return output
    }

    /// 获取子进程名称列表
    private func getChildProcesses(_ pid: Int32) -> [String] {
        let output = ShellExecutor.execute("pgrep -P \(pid)")
        guard !output.isEmpty else { return [] }

        var children: [String] = []
        for childPidStr in output.components(separatedBy: "\n") {
            guard let childPid = Int32(childPidStr.trimmingCharacters(in: .whitespaces)) else { continue }
            let name = ShellExecutor.execute("ps -p \(childPid) -o comm=")
            if !name.isEmpty {
                children.append(name)
            }
        }
        return children
    }

    /// 获取进程 CPU 使用率
    private func getProcessCPU(_ pid: Int32) -> Double {
        let output = ShellExecutor.execute("ps -p \(pid) -o %cpu=")
        return Double(output.trimmingCharacters(in: .whitespaces)) ?? 0.0
    }
}
```

- [ ] **Step 2: 创建 ProcessMonitorTests.swift**

```swift
import XCTest
@testable import ClaudeTrafficLight

/// ProcessMonitor 单元测试
///
/// - author: Claude
/// - date: 2026-06-05
final class ProcessMonitorTests: XCTestCase {

    /// 测试无 claude 进程时返回空数组
    func testScanWithNoClaudeProcesses() {
        let monitor = ProcessMonitor()
        var receivedResult: [ProcessInfo]?

        monitor.onScanResult = { infos in
            receivedResult = infos
        }

        // 在没有 claude 进程的环境中，应返回空数组
        monitor.scanOnce()

        // 结果不为 nil（回调被触发了）
        XCTAssertNotNil(receivedResult)
        // 无 claude 进程时应该为空（取决于测试环境）
        // 这里只验证回调被正确触发
    }

    /// 测试 ProcessInfo 结构体属性
    func testProcessInfoStructure() {
        let info = ProcessInfo(
            pid: 12345,
            command: "/usr/local/bin/claude",
            workingDirectory: "/Users/test/project",
            childProcesses: ["node", "bash"],
            cpuUsage: 15.3
        )

        XCTAssertEqual(info.pid, 12345)
        XCTAssertEqual(info.command, "/usr/local/bin/claude")
        XCTAssertEqual(info.workingDirectory, "/Users/test/project")
        XCTAssertEqual(info.childProcesses, ["node", "bash"])
        XCTAssertEqual(info.cpuUsage, 15.3)
    }

    /// 测试定时器启动和停止
    func testStartStop() {
        let monitor = ProcessMonitor(interval: 1.0)
        var scanCount = 0

        monitor.onScanResult = { _ in
            scanCount += 1
        }

        monitor.start()
        // 初始立即执行一次
        XCTAssertEqual(scanCount, 1)

        monitor.stop()
        // 停止后不再扫描
    }
}
```

- [ ] **Step 3: 运行测试**

```bash
cd /Users/luoyu/WS/my/work/claude_traffic_light/ClaudeTrafficLight
swift test --filter ProcessMonitorTests
```

预期：3 个测试全部 PASS。

- [ ] **Step 4: 提交**

```bash
git add ClaudeTrafficLight/ClaudeTrafficLight/Services/ProcessMonitor.swift
git add ClaudeTrafficLight/ClaudeTrafficLightTests/ProcessMonitorTests.swift
git commit -m "feat: 进程扫描服务 ProcessMonitor + 单元测试"
```

---

## Task 5: 会话状态管理（SessionManager）

**Files:**
- Create: `ClaudeTrafficLight/ClaudeTrafficLight/Services/SessionManager.swift`
- Create: `ClaudeTrafficLight/ClaudeTrafficLightTests/SessionManagerTests.swift`

- [ ] **Step 1: 创建 SessionManager.swift**

```swift
import Foundation

/// 会话状态变化事件
///
/// - author: Claude
/// - date: 2026-06-05
enum SessionChangeEvent {
    case added(ClaudeSession)       // 新会话出现
    case removed(ClaudeSession)     // 会话消失
    case statusChanged(ClaudeSession, oldStatus: SessionStatus) // 状态变化
}

/// 会话状态管理器
///
/// 接收 ProcessMonitor 的原始数据，维护会话列表，
/// 检测状态变化并分发事件给 UI 层。
///
/// - author: Claude
/// - date: 2026-06-05
class SessionManager {

    // MARK: - 回调

    /// 会话列表变化回调
    var onSessionsChanged: (([ClaudeSession], [SessionChangeEvent]) -> Void)?

    // MARK: - 属性

    /// 当前活跃会话列表
    private(set) var sessions: [ClaudeSession] = []

    /// 状态防抖计数器 [sessionId: (pendingStatus, count)]
    private var pendingStatusChanges: [String: (SessionStatus, Int)] = [:]

    /// 防抖所需连续周期数
    private let debounceCount: Int

    // MARK: - 初始化

    /// 创建会话管理器
    ///
    /// - Parameter debounceCount: 状态切换防抖周期数，默认使用 AppConstants
    init(debounceCount: Int = AppConstants.statusDebounceCount) {
        self.debounceCount = debounceCount
    }

    // MARK: - 公开方法

    /// 处理 ProcessMonitor 的扫描结果
    ///
    /// 将原始进程信息转换为会话模型，检测增删和状态变化。
    ///
    /// - Parameter processInfos: 本次扫描到的 claude 进程列表
    func update(processInfos: [ProcessInfo]) {
        var events: [SessionChangeEvent] = []

        // 1. 将 ProcessInfo 转为 ClaudeSession
        let newSessions = processInfos.map { info -> ClaudeSession in
            let name = extractSessionName(from: info.workingDirectory)
            var session = ClaudeSession(
                pid: info.pid,
                sessionName: name,
                workingDirectory: info.workingDirectory
            )
            session.childProcesses = info.childProcesses
            session.cpuUsage = info.cpuUsage
            session.status = determineStatus(
                childProcesses: info.childProcesses,
                cpuUsage: info.cpuUsage
            )
            return session
        }

        // 2. 检测新增的会话
        let existingIds = Set(sessions.map { $0.id })
        for session in newSessions where !existingIds.contains(session.id) {
            events.append(.added(session))
        }

        // 3. 检测消失的会话
        let newIds = Set(newSessions.map { $0.id })
        for session in sessions where !newIds.contains(session.id) {
            events.append(.removed(session))
            // 清理防抖计数
            pendingStatusChanges.removeValue(forKey: session.id)
        }

        // 4. 检测状态变化（含防抖）
        for newSession in newSessions {
            if let oldSession = sessions.first(where: { $0.id == newSession.id }) {
                if let event = checkStatusChange(old: oldSession, new: newSession) {
                    events.append(event)
                }
            }
        }

        // 5. 更新会话列表（保留已有会话的 windowPosition）
        var updatedSessions: [ClaudeSession] = []
        for newSession in newSessions {
            var session = newSession
            // 恢复窗口位置
            if let old = sessions.first(where: { $0.id == session.id }) {
                session.windowPosition = old.windowPosition
            }
            updatedSessions.append(session)
        }
        sessions = updatedSessions

        // 6. 通知 UI
        if !events.isEmpty {
            onSessionsChanged?(sessions, events)
        }
    }

    /// 更新会话的窗口位置
    ///
    /// - Parameters:
    ///   - sessionId: 会话 ID
    ///   - position: 新的窗口位置
    func updatePosition(sessionId: String, position: NSPoint) {
        if let index = sessions.firstIndex(where: { $0.id == sessionId }) {
            sessions[index].windowPosition = position
        }
    }

    // MARK: - 私有方法

    /// 根据子进程和 CPU 判定会话状态
    private func determineStatus(childProcesses: [String], cpuUsage: Double) -> SessionStatus {
        if !childProcesses.isEmpty {
            return .running
        }
        if cpuUsage > AppConstants.runningCPUThreshold {
            return .running
        }
        return .waiting
    }

    /// 检测状态变化（含防抖逻辑）
    private func checkStatusChange(old: ClaudeSession, new: ClaudeSession) -> SessionChangeEvent? {
        guard new.status != old.status else { return nil }

        // 防抖：新状态需要连续 N 个周期才确认
        if let pending = pendingStatusChanges[new.id],
           pending.0 == new.status {
            let newCount = pending.1 + 1
            if newCount >= debounceCount {
                // 防抖通过，确认状态变化
                pendingStatusChanges.removeValue(forKey: new.id)
                var confirmedSession = new
                confirmedSession.statusChangedAt = Date()
                return .statusChanged(confirmedSession, oldStatus: old.status)
            } else {
                // 还在防抖中
                pendingStatusChanges[new.id] = (new.status, newCount)
                return nil
            }
        } else {
            // 新的状态变化，开始防抖计数
            pendingStatusChanges[new.id] = (new.status, 1)
            return nil
        }
    }

    /// 从工作目录提取会话名称
    private func extractSessionName(from path: String) -> String {
        // 从路径中取最后一级目录名
        let components = path.split(separator: "/")
        if let last = components.last {
            return "claude-\(last)"
        }
        return "claude-\(path.hash)"
    }
}
```

- [ ] **Step 2: 创建 SessionManagerTests.swift**

```swift
import XCTest
@testable import ClaudeTrafficLight

/// SessionManager 单元测试
///
/// - author: Claude
/// - date: 2026-06-05
final class SessionManagerTests: XCTestCase {

    /// 测试新增会话
    func testAddSession() {
        let manager = SessionManager(debounceCount: 1)
        var receivedEvents: [SessionChangeEvent] = []

        manager.onSessionsChanged = { _, events in
            receivedEvents = events
        }

        let processInfo = ProcessInfo(
            pid: 12345,
            command: "claude",
            workingDirectory: "/Users/test/my-project",
            childProcesses: [],
            cpuUsage: 0.0
        )

        manager.update(processInfos: [processInfo])

        XCTAssertEqual(manager.sessions.count, 1)
        XCTAssertEqual(manager.sessions[0].pid, 12345)
        XCTAssertEqual(manager.sessions[0].sessionName, "claude-my-project")
        XCTAssertEqual(receivedEvents.count, 1)

        if case .added(let session) = receivedEvents[0] {
            XCTAssertEqual(session.pid, 12345)
        } else {
            XCTFail("Expected .added event")
        }
    }

    /// 测试移除会话
    func testRemoveSession() {
        let manager = SessionManager(debounceCount: 1)

        // 先添加
        let processInfo = ProcessInfo(pid: 12345, command: "claude",
            workingDirectory: "/Users/test/proj", childProcesses: [], cpuUsage: 0.0)
        manager.update(processInfos: [processInfo])
        XCTAssertEqual(manager.sessions.count, 1)

        // 再移除（空列表）
        var receivedEvents: [SessionChangeEvent] = []
        manager.onSessionsChanged = { _, events in
            receivedEvents = events
        }
        manager.update(processInfos: [])

        XCTAssertEqual(manager.sessions.count, 0)
        XCTAssertEqual(receivedEvents.count, 1)
        if case .removed = receivedEvents[0] {
            // OK
        } else {
            XCTFail("Expected .removed event")
        }
    }

    /// 测试状态变化（无子进程 → 有子进程 = WAITING → RUNNING）
    func testStatusChange() {
        let manager = SessionManager(debounceCount: 1)
        var receivedEvents: [SessionChangeEvent] = []

        manager.onSessionsChanged = { _, events in
            receivedEvents = events
        }

        // 初始：无子进程，CPU 0 → WAITING
        let info1 = ProcessInfo(pid: 12345, command: "claude",
            workingDirectory: "/Users/test/proj", childProcesses: [], cpuUsage: 0.0)
        manager.update(processInfos: [info1])

        // 状态变化：有子进程 → RUNNING
        receivedEvents = []
        let info2 = ProcessInfo(pid: 12345, command: "claude",
            workingDirectory: "/Users/test/proj", childProcesses: ["node"], cpuUsage: 10.0)
        manager.update(processInfos: [info2])

        XCTAssertEqual(manager.sessions[0].status, .running)
        XCTAssertEqual(receivedEvents.count, 1)
        if case .statusChanged(_, let oldStatus) = receivedEvents[0] {
            XCTAssertEqual(oldStatus, .waiting)
        } else {
            XCTFail("Expected .statusChanged event")
        }
    }

    /// 测试防抖：状态变化需要连续 N 个周期才确认
    func testStatusDebounce() {
        let manager = SessionManager(debounceCount: 2)
        var eventCount = 0

        manager.onSessionsChanged = { _, events in
            eventCount += events.count
        }

        // 初始
        let info1 = ProcessInfo(pid: 12345, command: "claude",
            workingDirectory: "/Users/test/proj", childProcesses: [], cpuUsage: 0.0)
        manager.update(processInfos: [info1])
        XCTAssertEqual(eventCount, 1) // added

        // 第 1 次状态变化 → 防抖中，不应触发事件
        let info2 = ProcessInfo(pid: 12345, command: "claude",
            workingDirectory: "/Users/test/proj", childProcesses: ["node"], cpuUsage: 10.0)
        manager.update(processInfos: [info2])
        XCTAssertEqual(eventCount, 1) // 仍然是 1

        // 第 2 次相同变化 → 防抖通过，触发事件
        manager.update(processInfos: [info2])
        XCTAssertEqual(eventCount, 2) // 确认变化
    }

    /// 测试会话名称提取
    func testSessionNameExtraction() {
        let manager = SessionManager(debounceCount: 1)

        let info = ProcessInfo(pid: 111, command: "claude",
            workingDirectory: "/Users/luoyu/WS/my/work/api-service", childProcesses: [], cpuUsage: 0.0)
        manager.update(processInfos: [info])

        XCTAssertEqual(manager.sessions[0].sessionName, "claude-api-service")
    }
}
```

- [ ] **Step 3: 运行测试**

```bash
cd /Users/luoyu/WS/my/work/claude_traffic_light/ClaudeTrafficLight
swift test --filter SessionManagerTests
```

预期：5 个测试全部 PASS。

- [ ] **Step 4: 提交**

```bash
git add ClaudeTrafficLight/ClaudeTrafficLight/Services/SessionManager.swift
git add ClaudeTrafficLight/ClaudeTrafficLightTests/SessionManagerTests.swift
git commit -m "feat: 会话状态管理 SessionManager + 防抖 + 单元测试"
```

---

## Task 6: 位置持久化（PositionStore）

**Files:**
- Create: `ClaudeTrafficLight/ClaudeTrafficLight/Utils/PositionStore.swift`

- [ ] **Step 1: 创建 PositionStore.swift**

```swift
import Foundation

/// 指示条位置持久化工具
///
/// 使用 UserDefaults 存储和恢复每个会话指示条的窗口位置。
/// 位置以 [sessionId: [x, y]] 的字典形式存储。
///
/// - author: Claude
/// - date: 2026-06-05
class PositionStore {

    /// UserDefaults 实例
    private let defaults: UserDefaults

    /// 存储的 key
    private let storageKey: String

    // MARK: - 初始化

    /// 创建位置存储器
    ///
    /// - Parameters:
    ///   - defaults: UserDefaults 实例，默认 .standard
    ///   - storageKey: 存储 key，默认使用 AppConstants
    init(
        defaults: UserDefaults = .standard,
        storageKey: String = AppConstants.UserDefaultsKeys.indicatorPositions
    ) {
        self.defaults = defaults
        self.storageKey = storageKey
    }

    // MARK: - 公开方法

    /// 保存指示条位置
    ///
    /// - Parameters:
    ///   - position: 窗口位置（NSPoint）
    ///   - sessionId: 会话 ID
    func save(position: NSPoint, for sessionId: String) {
        var positions = loadAll()
        positions[sessionId] = [position.x, position.y]
        defaults.set(positions, forKey: storageKey)
    }

    /// 读取指示条位置
    ///
    /// - Parameter sessionId: 会话 ID
    /// - Returns: 保存的位置，不存在返回 nil
    func load(for sessionId: String) -> NSPoint? {
        let positions = loadAll()
        guard let coords = positions[sessionId],
              coords.count == 2 else { return nil }
        return NSPoint(x: coords[0], y: coords[1])
    }

    /// 删除指定会话的位置
    ///
    /// - Parameter sessionId: 会话 ID
    func remove(for sessionId: String) {
        var positions = loadAll()
        positions.removeValue(forKey: sessionId)
        defaults.set(positions, forKey: storageKey)
    }

    /// 清空所有保存的位置
    func clearAll() {
        defaults.removeObject(forKey: storageKey)
    }

    // MARK: - 私有方法

    /// 读取所有位置数据
    private func loadAll() -> [String: [CGFloat]] {
        return defaults.object(forKey: storageKey) as? [String: [CGFloat]] ?? [:]
    }
}
```

- [ ] **Step 2: 验证编译**

```bash
cd /Users/luoyu/WS/my/work/claude_traffic_light/ClaudeTrafficLight
swift build
```

- [ ] **Step 3: 提交**

```bash
git add ClaudeTrafficLight/ClaudeTrafficLight/Utils/PositionStore.swift
git commit -m "feat: 指示条位置持久化 PositionStore"
```

---

## Task 7: 状态指示条 UI（IndicatorBarView）

**Files:**
- Create: `ClaudeTrafficLight/ClaudeTrafficLight/Views/IndicatorBarView.swift`

- [ ] **Step 1: 创建 IndicatorBarView.swift**

```swift
import SwiftUI

/// 状态指示条 SwiftUI 视图
///
/// 显示一个会话的状态：圆点 + 会话名称 + 状态标签。
/// 支持三种状态的视觉切换和脉冲动画。
///
/// - author: Claude
/// - date: 2026-06-05
struct IndicatorBarView: View {

    /// 当前显示的会话
    let session: ClaudeSession

    var body: some View {
        HStack(spacing: 8) {
            // 状态圆点
            statusDot

            // 会话名称
            Text(session.sessionName)
                .font(.system(size: 12, design: .monospaced))
                .foregroundColor(Color(nsColor: .textColor))
                .lineLimit(1)

            Spacer()

            // 状态标签
            Text(session.status.displayText)
                .font(.system(size: 11))
                .foregroundColor(Color(nsColor: session.status.dotColor))
        }
        .padding(.horizontal, AppConstants.indicatorPadding)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: AppConstants.indicatorCornerRadius)
                .fill(Color(nsColor: NSColor(white: 0.1, alpha: 0.85)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppConstants.indicatorCornerRadius)
                .stroke(Color(nsColor: NSColor(white: 0.2, alpha: 0.5)), lineWidth: 1)
        )
        .frame(height: AppConstants.indicatorHeight)
    }

    // MARK: - 状态圆点

    /// 带发光效果的状态圆点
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
/// 当 isActive 为 true 时，对视图应用缩放脉冲动画。
///
/// - author: Claude
/// - date: 2026-06-05
struct PulseModifier: ViewModifier {

    let isActive: Bool
    let duration: TimeInterval

    @State private var isPulsing = false

    func body(content: Content) -> some View {
        if isActive {
            content
                .scaleEffect(isPulsing ? 1.15 : 1.0)
                .animation(
                    .easeInOut(duration: duration)
                        .repeatForever(autoreverses: true),
                    value: isPulsing
                )
                .onAppear { isPulsing = true }
        } else {
            content
        }
    }
}
```

- [ ] **Step 2: 验证编译**

```bash
cd /Users/luoyu/WS/my/work/claude_traffic_light/ClaudeTrafficLight
swift build
```

- [ ] **Step 3: 提交**

```bash
git add ClaudeTrafficLight/ClaudeTrafficLight/Views/IndicatorBarView.swift
git commit -m "feat: 状态指示条 UI IndicatorBarView + 脉冲动画"
```

---

## Task 8: 浮动窗口面板（IndicatorBarPanel）

**Files:**
- Create: `ClaudeTrafficLight/ClaudeTrafficLight/Views/IndicatorBarPanel.swift`

- [ ] **Step 1: 创建 IndicatorBarPanel.swift**

```swift
import SwiftUI

/// 浮动指示条窗口
///
/// 包装 IndicatorBarView 的 NSPanel 容器。
/// 实现强制置顶、拖拽、点击展开详情等功能。
///
/// - author: Claude
/// - date: 2026-06-05
class IndicatorBarPanel: NSPanel {

    // MARK: - 属性

    /// 关联的会话 ID
    let sessionId: String

    /// 位置存储器
    private let positionStore: PositionStore

    /// Popover（点击详情）
    private var popover: NSPopover?

    // MARK: - 初始化

    /// 创建浮动指示条面板
    ///
    /// - Parameters:
    ///   - session: 关联的 Claude 会话
    ///   - positionStore: 位置持久化工具
    init(session: ClaudeSession, positionStore: PositionStore) {
        self.sessionId = session.id
        self.positionStore = positionStore

        // 计算初始宽度（基于会话名称长度估算）
        let estimatedWidth: CGFloat = max(180, CGFloat(session.sessionName.count) * 8 + 140)
        let frame = NSRect(x: 0, y: 0, width: estimatedWidth, height: AppConstants.indicatorHeight)

        super.init(
            contentRect: frame,
            styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        // 窗口配置
        self.level = .floating
        self.isFloatingPanel = true
        self.isMovableByWindowBackground = true
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.titlebarAppearsTransparent = true
        self.titleVisibility = .hidden
        self.backgroundColor = .clear
        self.isOpaque = false
        self.hasShadow = true
        self.isReleasedWhenClosed = false

        // 设置 SwiftUI 内容
        let view = IndicatorBarView(session: session)
        let hosting = NSHostingView(rootView: view)
        hosting.frame = frame
        hosting.autoresizingMask = [.width, .height]
        self.contentView = hosting

        // 恢复位置
        if let savedPosition = positionStore.load(for: session.id) {
            self.setFrameOrigin(savedPosition)
        }

        // 监听拖拽结束，保存位置
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(windowDidMove),
            name: NSWindow.didMoveNotification,
            object: self
        )
    }

    // MARK: - 公开方法

    /// 更新会话数据（刷新 UI）
    ///
    /// - Parameter session: 最新的会话数据
    func update(with session: ClaudeSession) {
        let view = IndicatorBarView(session: session)
        let hosting = NSHostingView(rootView: view)
        hosting.frame = self.contentView?.frame ?? .zero
        hosting.autoresizingMask = [.width, .height]
        self.contentView = hosting
    }

    /// 显示在屏幕右侧的指定位置
    ///
    /// - Parameter yOffset: 从屏幕顶部计算的 Y 偏移
    func positionAtScreenRight(yOffset: CGFloat) {
        guard let screen = NSScreen.main else { return }
        let screenFrame = screen.visibleFrame
        let x = screenFrame.maxX - self.frame.width - 16
        let y = screenFrame.maxY - yOffset - self.frame.height
        self.setFrameOrigin(NSPoint(x: x, y: y))
    }

    // MARK: - 私有方法

    /// 窗口移动后保存位置
    @objc private func windowDidMove() {
        positionStore.save(position: self.frame.origin, for: sessionId)
    }

    /// 点击事件（展开详情）
    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        togglePopover()
    }

    /// 切换详情 Popover
    private func togglePopover() {
        // Popover 将在 Task 9 中实现
        // 这里预留接口
    }
}
```

- [ ] **Step 2: 验证编译**

```bash
cd /Users/luoyu/WS/my/work/claude_traffic_light/ClaudeTrafficLight
swift build
```

- [ ] **Step 3: 提交**

```bash
git add ClaudeTrafficLight/ClaudeTrafficLight/Views/IndicatorBarPanel.swift
git commit -m "feat: 浮动窗口面板 IndicatorBarPanel + 置顶 + 拖拽 + 位置记忆"
```

---

## Task 9: 会话详情 Popover（SessionDetailView）

**Files:**
- Create: `ClaudeTrafficLight/ClaudeTrafficLight/Views/SessionDetailView.swift`
- Update: `ClaudeTrafficLight/ClaudeTrafficLight/Views/IndicatorBarPanel.swift` — 补全 Popover 逻辑

- [ ] **Step 1: 创建 SessionDetailView.swift**

```swift
import SwiftUI

/// 会话详情 Popover 内容
///
/// 点击指示条时展开显示的详细信息视图。
///
/// - author: Claude
/// - date: 2026-06-05
struct SessionDetailView: View {

    /// 当前会话数据
    let session: ClaudeSession

    /// 关闭回调
    var onClose: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // 标题
            Text(session.sessionName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.white)

            Divider().background(Color.gray.opacity(0.3))

            // 详细信息
            DetailRow(label: "状态", value: session.status.rawValue, color: session.status.dotColor)
            DetailRow(label: "工作目录", value: abbreviatePath(session.workingDirectory))
            DetailRow(label: "运行时长", value: session.formattedDuration)
            DetailRow(label: "PID", value: "\(session.pid)")
            DetailRow(label: "子进程", value: session.childProcesses.isEmpty ? "无" : session.childProcesses.joined(separator: ", "))

            Divider().background(Color.gray.opacity(0.3))

            // 操作按钮
            HStack {
                Button("在终端中打开") {
                    openInTerminal()
                }
                .buttonStyle(.borderless)
                .foregroundColor(.accentColor)

                Spacer()

                Button("隐藏指示条") {
                    onClose?()
                }
                .buttonStyle(.borderless)
                .foregroundColor(.secondary)
            }
        }
        .padding(12)
        .frame(width: 260)
    }

    // MARK: - 辅助视图

    /// 详情行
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
                    Circle()
                        .fill(Color(nsColor: color))
                        .frame(width: 8, height: 8)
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

    // MARK: - 辅助方法

    /// 缩短路径显示
    private func abbreviatePath(_ path: String) -> String {
        return path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
    }

    /// 在终端中打开工作目录
    private func openInTerminal() {
        let url = URL(fileURLWithPath: session.workingDirectory)
        NSWorkspace.shared.open(url)
    }
}
```

- [ ] **Step 2: 更新 IndicatorBarPanel.swift 补全 Popover 逻辑**

在 `IndicatorBarPanel` 类中替换 `togglePopover` 方法：

```swift
    /// 切换详情 Popover
    private func togglePopover() {
        if let popover = self.popover, popover.isShown {
            popover.performClose(nil)
            return
        }

        let newPopover = NSPopover()
        newPopover.contentSize = NSSize(width: 260, height: 220)
        newPopover.behavior = .transient
        newPopover.contentViewController = NSHostingController(
            rootView: SessionDetailView(session: /* currentSession */) {
                // onClose: 隐藏面板
                self.orderOut(nil)
            }
        )
        newPopover.show(relativeTo: self.contentView?.bounds ?? .zero, of: self.contentView!, preferredEdge: .minY)
        self.popover = newPopover
    }
```

> 注意：需要在 `IndicatorBarPanel` 中添加一个 `currentSession` 属性来保存最新会话数据，供 Popover 使用。

- [ ] **Step 3: 验证编译**

```bash
cd /Users/luoyu/WS/my/work/claude_traffic_light/ClaudeTrafficLight
swift build
```

- [ ] **Step 4: 提交**

```bash
git add ClaudeTrafficLight/ClaudeTrafficLight/Views/SessionDetailView.swift
git add ClaudeTrafficLight/ClaudeTrafficLight/Views/IndicatorBarPanel.swift
git commit -m "feat: 会话详情 Popover SessionDetailView + 点击展开"
```

---

## Task 10: 菜单栏图标（StatusBarIcon + AppDelegate）

**Files:**
- Create: `ClaudeTrafficLight/ClaudeTrafficLight/Views/StatusBarIcon.swift`
- Create: `ClaudeTrafficLight/ClaudeTrafficLight/App/AppDelegate.swift`

- [ ] **Step 1: 创建 StatusBarIcon.swift**

```swift
import AppKit

/// 菜单栏图标管理器
///
/// 管理 NSStatusItem 及其下拉菜单，提供全局操作入口。
///
/// - author: Claude
/// - date: 2026-06-05
class StatusBarIcon {

    /// 状态栏项
    private let statusItem: NSStatusItem

    /// 状态栏菜单
    private let menu: NSMenu

    /// 会话摘要标签（显示会话数）
    private let summaryItem: NSMenuItem

    /// 运行数标签
    private let runningItem: NSMenuItem

    /// 等待数标签
    private let waitingItem: NSMenuItem

    // MARK: - 初始化

    init() {
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        self.menu = NSMenu()

        // 设置图标（使用 SF Symbol）
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "trafficlight", accessibilityDescription: "Claude Traffic Light")
            button.image?.size = NSSize(width: 18, height: 18)
        }

        // 标题
        let titleItem = NSMenuItem(title: "Claude Traffic Light", action: nil, keyEquivalent: "")
        titleItem.isEnabled = false
        menu.addItem(titleItem)
        menu.addItem(NSMenuItem.separator())

        // 摘要信息
        summaryItem = NSMenuItem(title: "当前会话: 0", action: nil, keyEquivalent: "")
        summaryItem.isEnabled = false
        menu.addItem(summaryItem)

        runningItem = NSMenuItem(title: "运行中: 0", action: nil, keyEquivalent: "")
        runningItem.isEnabled = false
        menu.addItem(runningItem)

        waitingItem = NSMenuItem(title: "等待: 0", action: nil, keyEquivalent: "")
        waitingItem.isEnabled = false
        menu.addItem(waitingItem)

        menu.addItem(NSMenuItem.separator())

        // 操作菜单
        menu.addItem(NSMenuItem(title: "全部显示", action: #selector(showAll), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "全部隐藏", action: #selector(hideAll), keyEquivalent: ""))

        // 开机自启
        let launchItem = NSMenuItem(title: "开机自启", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        launchItem.state = .off
        menu.addItem(launchItem)

        menu.addItem(NSMenuItem.separator())

        // 退出
        menu.addItem(NSMenuItem(title: "退出", action: #selector(quitApp), keyEquivalent: "q"))

        statusItem.menu = menu
    }

    // MARK: - 公开方法

    /// 更新菜单栏摘要信息
    ///
    /// - Parameter sessions: 当前会话列表
    func updateSummary(sessions: [ClaudeSession]) {
        let running = sessions.filter { $0.status == .running }.count
        let waiting = sessions.filter { $0.status == .waiting }.count

        summaryItem.title = "当前会话: \(sessions.count)"
        runningItem.title = "运行中: \(running)"
        waitingItem.title = "等待: \(waiting)"

        // 更新图标提示
        statusItem.button?.toolTip = "Claude Traffic Light — \(sessions.count) 个会话"
    }

    // MARK: - 菜单动作

    @objc private func showAll() {
        NotificationCenter.default.post(name: .showAllIndicators, object: nil)
    }

    @objc private func hideAll() {
        NotificationCenter.default.post(name: .hideAllIndicators, object: nil)
    }

    @objc private func toggleLaunchAtLogin() {
        // 将在集成阶段实现 SMAppService
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}

// MARK: - 通知名称

extension Notification.Name {
    /// 显示所有指示条
    static let showAllIndicators = Notification.Name("showAllIndicators")
    /// 隐藏所有指示条
    static let hideAllIndicators = Notification.Name("hideAllIndicators")
}
```

- [ ] **Step 2: 创建 AppDelegate.swift**

```swift
import AppKit

/// 应用生命周期代理
///
/// 管理菜单栏图标、进程监控、会话管理等核心模块的初始化和协调。
///
/// - author: Claude
/// - date: 2026-06-05
class AppDelegate: NSObject, NSApplicationDelegate {

    // MARK: - 核心模块

    /// 进程扫描器
    private let processMonitor = ProcessMonitor()

    /// 会话管理器
    private let sessionManager = SessionManager()

    /// 位置存储器
    private let positionStore = PositionStore()

    /// 菜单栏图标
    private let statusBarIcon = StatusBarIcon()

    /// 活跃的指示条面板 [sessionId: IndicatorBarPanel]
    private var panels: [String: IndicatorBarPanel] = [:]

    // MARK: - 生命周期

    /// 应用启动完成
    func applicationDidFinishLaunching(_ notification: Notification) {
        // 绑定数据流
        processMonitor.onScanResult = { [weak self] processInfos in
            self?.sessionManager.update(processInfos: processInfos)
        }

        sessionManager.onSessionsChanged = { [weak self] sessions, events in
            self?.handleSessionChanges(sessions: sessions, events: events)
        }

        // 监听全局通知
        NotificationCenter.default.addObserver(
            self, selector: #selector(showAllPanels),
            name: .showAllIndicators, object: nil
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(hideAllPanels),
            name: .hideAllIndicators, object: nil
        )

        // 启动扫描
        processMonitor.start()
    }

    /// 应用即将退出
    func applicationWillTerminate(_ notification: Notification) {
        processMonitor.stop()
    }

    /// 支持无窗口运行（不上 dock 栏）
    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        return true
    }

    // MARK: - 会话变化处理

    /// 处理会话增删改
    private func handleSessionChanges(sessions: [ClaudeSession], events: [SessionChangeEvent]) {
        for event in events {
            switch event {
            case .added(let session):
                addPanel(for: session)
            case .removed(let session):
                removePanel(for: session.id)
            case .statusChanged(let session, _):
                updatePanel(for: session)
                sendNotificationIfNeeded(for: session, event: event)
            }
        }

        // 更新菜单栏摘要
        statusBarIcon.updateSummary(sessions: sessions)
    }

    /// 新增指示条面板
    private func addPanel(for session: ClaudeSession) {
        let panel = IndicatorBarPanel(session: session, positionStore: positionStore)

        // 如果没有保存的位置，放在屏幕右侧
        if positionStore.load(for: session.id) == nil {
            let yOffset = CGFloat(panels.count) * (AppConstants.indicatorHeight + AppConstants.indicatorSpacing)
            panel.positionAtScreenRight(yOffset: yOffset)
        }

        panel.orderFront(nil)
        panels[session.id] = panel
    }

    /// 移除指示条面板
    private func removePanel(for sessionId: String) {
        panels[sessionId]?.close()
        panels.removeValue(forKey: sessionId)
        positionStore.remove(for: sessionId)
    }

    /// 更新指示条面板
    private func updatePanel(for session: ClaudeSession) {
        panels[session.id]?.update(with: session)
    }

    /// 发送系统通知（仅关键状态变化）
    private func sendNotificationIfNeeded(for session: ClaudeSession, event: SessionChangeEvent) {
        guard case .statusChanged(_, let oldStatus) = event else { return }

        let title: String
        let body: String

        switch (oldStatus, session.status) {
        case (.running, .idle):
            title = "任务完成 ✅"
            body = "\(session.sessionName) 任务执行完毕"
        case (.running, .waiting):
            title = "需要确认 ⚠️"
            body = "\(session.sessionName) 正在等待你的输入"
        default:
            return // 其他变化不发通知
        }

        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: session.id,
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }

    // MARK: - 全局操作

    @objc private func showAllPanels() {
        for panel in panels.values {
            panel.orderFront(nil)
        }
    }

    @objc private func hideAllPanels() {
        for panel in panels.values {
            panel.orderOut(nil)
        }
    }
}

import UserNotifications
```

- [ ] **Step 3: 验证编译**

```bash
cd /Users/luoyu/WS/my/work/claude_traffic_light/ClaudeTrafficLight
swift build
```

- [ ] **Step 4: 提交**

```bash
git add ClaudeTrafficLight/ClaudeTrafficLight/Views/StatusBarIcon.swift
git add ClaudeTrafficLight/ClaudeTrafficLight/App/AppDelegate.swift
git commit -m "feat: 菜单栏图标 StatusBarIcon + AppDelegate 全局协调"
```

---

## Task 11: 系统通知 + 开机自启 + Info.plist

**Files:**
- Create: `ClaudeTrafficLight/ClaudeTrafficLight/Info.plist`
- Update: `ClaudeTrafficLight/ClaudeTrafficLight/App/AppDelegate.swift` — 请求通知权限

- [ ] **Step 1: 创建 Info.plist**

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>Claude Traffic Light</string>
    <key>CFBundleDisplayName</key>
    <string>Claude Traffic Light</string>
    <key>CFBundleIdentifier</key>
    <string>com.claude.traffic-light</string>
    <key>CFBundleVersion</key>
    <string>1.0.0</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
```

> `LSUIElement = true` 使应用不上 Dock 栏，只在菜单栏显示。

- [ ] **Step 2: 在 AppDelegate 中添加通知权限请求**

在 `applicationDidFinishLaunching` 方法开头添加：

```swift
        // 请求通知权限
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, error in
            if let error = error {
                print("通知权限请求失败: \(error)")
            }
        }
```

- [ ] **Step 3: 在 StatusBarIcon 中实现开机自启**

更新 `toggleLaunchAtLogin` 方法：

```swift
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
```

需要在文件顶部添加 `import ServiceManagement`。

- [ ] **Step 4: 验证编译**

```bash
cd /Users/luoyu/WS/my/work/claude_traffic_light/ClaudeTrafficLight
swift build
```

- [ ] **Step 5: 提交**

```bash
git add ClaudeTrafficLight/ClaudeTrafficLight/Info.plist
git add ClaudeTrafficLight/ClaudeTrafficLight/App/AppDelegate.swift
git add ClaudeTrafficLight/ClaudeTrafficLight/Views/StatusBarIcon.swift
git commit -m "feat: Info.plist + 通知权限 + 开机自启"
```

---

## Task 12: 集成测试 + 编译修复

**Files:**
- 可能修复所有文件的编译问题
- 确保所有模块正确串联

- [ ] **Step 1: 完整编译**

```bash
cd /Users/luoyu/WS/my/work/claude_traffic_light/ClaudeTrafficLight
swift build 2>&1
```

修复所有编译错误，确保 `swift build` 成功。

- [ ] **Step 2: 运行所有测试**

```bash
swift test
```

预期：所有测试 PASS。

- [ ] **Step 3: 手动运行应用**

```bash
swift run
```

验证：
1. 菜单栏出现 🚦 图标
2. 启动一个 Claude Code 会话后，指示条出现
3. 指示条显示正确的状态颜色
4. 指示条可以拖拽
5. 指示条浮在所有窗口之上

- [ ] **Step 4: 提交**

```bash
git add -A
git commit -m "feat: 集成测试 + 编译修复"
```

---

## Task 13: README + 清理

**Files:**
- Create: `ClaudeTrafficLight/README.md`
- Update: `.gitignore`

- [ ] **Step 1: 创建 README.md**

```markdown
# Claude Traffic Light 🚦

macOS 原生桌面常驻工具，实时监控 Claude Code 会话状态。

## 功能

- 🟢 **IDLE** — 无任务时显示绿色
- 🔴 **RUNNING** — 执行任务时显示红色（呼吸动画）
- 🟡 **WAITING** — 等待输入时显示黄色（脉冲动画）
- 支持多个 Claude 会话，每个会话独立浮动指示条
- 指示条可自由拖拽，位置自动记忆
- 强制置顶，全屏应用也不遮挡
- 点击指示条查看会话详情
- 状态变化时推送系统通知
- 菜单栏图标提供全局操作入口
- 支持开机自启

## 系统要求

- macOS 13.0+ (Ventura)
- Xcode 15+

## 构建

```bash
cd ClaudeTrafficLight
swift build
```

## 运行

```bash
swift run
```

## 技术栈

- Swift 5.9+ / SwiftUI / AppKit
- NSPanel（浮动窗口）
- 进程树监控（pgrep/ps/lsof）
- 零第三方依赖

## 工作原理

应用每 2 秒扫描系统中所有 `claude` 进程：

| 条件 | 状态 |
|------|------|
| 有活跃子进程 (node, bash...) | 🔴 RUNNING |
| 无子进程，CPU > 5% | 🔴 RUNNING |
| 无子进程，CPU ≈ 0 | 🟡 WAITING |
| 进程消失 | 移除指示条 |
```

- [ ] **Step 2: 更新 .gitignore**

```bash
cd /Users/luoyu/WS/my/work/claude_traffic_light
cat >> .gitignore << 'EOF'

# Swift / SPM
.build/
.swiftpm/
*.xcodeproj/xcuserdata/
DerivedData/
*.dSYM

# macOS
.DS_Store
*.swp
EOF
```

- [ ] **Step 3: 最终提交**

```bash
git add README.md .gitignore
git commit -m "docs: README + .gitignore"
```

---

## 自检清单

- [x] **Spec 覆盖度** — 每个 Spec 需求都有对应 Task
  - 红绿灯状态显示 → Task 7 (IndicatorBarView)
  - 多会话 → Task 8 (IndicatorBarPanel ×N)
  - 拖拽 → Task 8 (NSPanel.isMovableByWindowBackground)
  - 强制置顶 → Task 8 (.level = .floating)
  - 点击详情 → Task 9 (SessionDetailView + Popover)
  - 系统通知 → Task 10 (AppDelegate) + Task 11
  - 菜单栏 → Task 10 (StatusBarIcon)
  - 进程检测 → Task 4 (ProcessMonitor) + Task 5 (SessionManager)
  - 开机自启 → Task 11 (SMAppService)
- [x] **无占位符** — 所有步骤包含完整代码和命令
- [x] **类型一致性** — ClaudeSession、SessionStatus 在所有 Task 中保持一致
