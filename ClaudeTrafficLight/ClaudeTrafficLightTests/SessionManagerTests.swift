import XCTest
@testable import ClaudeTrafficLight

final class SessionManagerTests: XCTestCase {

    // MARK: - 新增会话

    /// 测试新增会话时正确触发 .added 事件并维护会话列表
    func testAddSession() {
        let manager = SessionManager(debounceCount: 1)
        var receivedEvents: [SessionChangeEvent] = []
        manager.onSessionsChanged = { _, events in receivedEvents = events }

        // 添加一个 Sleeping 状态的会话
        let processInfo = ClaudeProcessInfo(
            pid: 12345,
            command: "claude",
            workingDirectory: "/Users/test/my-project",
            childProcesses: [],
            cpuUsage: 0.0,
            processState: "S+"
        )
        manager.update(processInfos: [processInfo])

        XCTAssertEqual(manager.sessions.count, 1)
        XCTAssertEqual(manager.sessions[0].pid, 12345)
        XCTAssertEqual(manager.sessions[0].sessionName, "claude-my-project (12345)")

        XCTAssertEqual(receivedEvents.count, 1)
        if case .added(let session) = receivedEvents[0] {
            XCTAssertEqual(session.pid, 12345)
        } else {
            XCTFail("Expected .added event")
        }
    }

    // MARK: - 移除会话

    /// 测试会话消失时正确触发 .removed 事件并清空列表
    func testRemoveSession() {
        let manager = SessionManager(debounceCount: 1)
        let processInfo = ClaudeProcessInfo(
            pid: 12345,
            command: "claude",
            workingDirectory: "/Users/test/proj",
            childProcesses: [],
            cpuUsage: 0.0,
            processState: "S+"
        )
        manager.update(processInfos: [processInfo])
        XCTAssertEqual(manager.sessions.count, 1)

        var receivedEvents: [SessionChangeEvent] = []
        manager.onSessionsChanged = { _, events in receivedEvents = events }
        manager.update(processInfos: [])

        XCTAssertEqual(manager.sessions.count, 0)
        XCTAssertEqual(receivedEvents.count, 1)
        if case .removed = receivedEvents[0] {
            // OK
        } else {
            XCTFail("Expected .removed event")
        }
    }

    // MARK: - 状态变化（基于进程 stat 字段）

    /// 测试状态从 waiting (S+) 变为 running (R+) 时触发 .statusChanged
    func testStatusChange() {
        let manager = SessionManager(debounceCount: 1)
        var receivedEvents: [SessionChangeEvent] = []
        manager.onSessionsChanged = { _, events in receivedEvents = events }

        // 初始：Sleeping + 低 CPU → waiting
        let info1 = ClaudeProcessInfo(
            pid: 12345, command: "claude",
            workingDirectory: "/Users/test/proj",
            childProcesses: ["node"], cpuUsage: 0.4,
            processState: "S+"
        )
        manager.update(processInfos: [info1])
        XCTAssertEqual(manager.sessions[0].status, .waiting)

        receivedEvents = []

        // 变化：Running (R+) → running
        let info2 = ClaudeProcessInfo(
            pid: 12345, command: "claude",
            workingDirectory: "/Users/test/proj",
            childProcesses: ["node"], cpuUsage: 50.0,
            processState: "R+"
        )
        manager.update(processInfos: [info2])

        XCTAssertEqual(manager.sessions[0].status, .running)
        XCTAssertEqual(receivedEvents.count, 1)
        if case .statusChanged(_, let oldStatus) = receivedEvents[0] {
            XCTAssertEqual(oldStatus, .waiting)
        } else {
            XCTFail("Expected .statusChanged event")
        }
    }

    // MARK: - 防抖机制

    /// 测试防抖：状态变化需连续 debounceCount 次才确认
    func testStatusDebounce() {
        let manager = SessionManager(debounceCount: 2)
        var eventCount = 0
        manager.onSessionsChanged = { _, events in eventCount += events.count }

        let info1 = ClaudeProcessInfo(
            pid: 12345, command: "claude",
            workingDirectory: "/Users/test/proj",
            childProcesses: [], cpuUsage: 0.0,
            processState: "S+"
        )
        manager.update(processInfos: [info1])
        XCTAssertEqual(eventCount, 1) // .added

        // 状态变化但防抖未满足
        let info2 = ClaudeProcessInfo(
            pid: 12345, command: "claude",
            workingDirectory: "/Users/test/proj",
            childProcesses: ["node"], cpuUsage: 10.0,
            processState: "R+"
        )
        manager.update(processInfos: [info2])
        XCTAssertEqual(eventCount, 1) // 防抖中

        // 同样变化第二次，防抖通过
        manager.update(processInfos: [info2])
        XCTAssertEqual(eventCount, 2)
    }

    // MARK: - 进程状态判定优先级

    /// 测试 S+ + 高 CPU（如正在推理）判定为 running
    func testSleepingWithHighCPUIsRunning() {
        let manager = SessionManager(debounceCount: 1)
        let info = ClaudeProcessInfo(
            pid: 12345, command: "claude",
            workingDirectory: "/Users/test/proj",
            childProcesses: ["node", "npm", "python"],
            cpuUsage: 12.0,
            processState: "S+"
        )
        manager.update(processInfos: [info])
        XCTAssertEqual(manager.sessions[0].status, .running)
    }

    /// 测试 S+ + 低 CPU（如空闲等待输入）判定为 waiting
    func testSleepingWithLowCPUIsWaiting() {
        let manager = SessionManager(debounceCount: 1)
        let info = ClaudeProcessInfo(
            pid: 12345, command: "claude",
            workingDirectory: "/Users/test/proj",
            childProcesses: ["node", "npm"],
            cpuUsage: 0.4,
            processState: "S+"
        )
        manager.update(processInfos: [info])
        XCTAssertEqual(manager.sessions[0].status, .waiting)
    }

    /// 测试 R+ 状态即使无子进程也判定为 running
    func testRunningWithoutChildrenIsRunning() {
        let manager = SessionManager(debounceCount: 1)
        let info = ClaudeProcessInfo(
            pid: 12345, command: "claude",
            workingDirectory: "/Users/test/proj",
            childProcesses: [],
            cpuUsage: 1.0,
            processState: "R+"
        )
        manager.update(processInfos: [info])
        XCTAssertEqual(manager.sessions[0].status, .running)
    }

    // MARK: - 会话名称提取

    /// 测试从工作目录路径正确提取会话名称
    func testSessionNameExtraction() {
        let manager = SessionManager(debounceCount: 1)
        let info = ClaudeProcessInfo(
            pid: 111, command: "claude",
            workingDirectory: "/Users/luoyu/WS/my/work/api-service",
            childProcesses: [], cpuUsage: 0.0,
            processState: "S+"
        )
        manager.update(processInfos: [info])
        XCTAssertEqual(manager.sessions[0].sessionName, "claude-api-service (111)")
    }
}
