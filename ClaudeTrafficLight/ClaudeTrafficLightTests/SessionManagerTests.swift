import XCTest
@testable import ClaudeTrafficLight

final class SessionManagerTests: XCTestCase {

    // MARK: - 新增会话

    /// 测试新增会话时正确触发 .added 事件并维护会话列表
    func testAddSession() {
        let manager = SessionManager(debounceCount: 1)
        var receivedEvents: [SessionChangeEvent] = []
        manager.onSessionsChanged = { _, events in receivedEvents = events }

        // 添加一个无子进程、低 CPU 的会话
        let processInfo = ClaudeProcessInfo(
            pid: 12345,
            command: "claude",
            workingDirectory: "/Users/test/my-project",
            childProcesses: [],
            cpuUsage: 0.0
        )
        manager.update(processInfos: [processInfo])

        // 验证会话列表
        XCTAssertEqual(manager.sessions.count, 1)
        XCTAssertEqual(manager.sessions[0].pid, 12345)
        XCTAssertEqual(manager.sessions[0].sessionName, "claude-my-project")

        // 验证事件类型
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
            cpuUsage: 0.0
        )
        manager.update(processInfos: [processInfo])
        XCTAssertEqual(manager.sessions.count, 1)

        // 移除会话
        var receivedEvents: [SessionChangeEvent] = []
        manager.onSessionsChanged = { _, events in receivedEvents = events }
        manager.update(processInfos: [])

        // 验证会话列表清空
        XCTAssertEqual(manager.sessions.count, 0)
        XCTAssertEqual(receivedEvents.count, 1)
        if case .removed = receivedEvents[0] {
            // 期望 .removed 事件
        } else {
            XCTFail("Expected .removed event")
        }
    }

    // MARK: - 状态变化

    /// 测试状态从 waiting 变为 running 时触发 .statusChanged 事件
    func testStatusChange() {
        let manager = SessionManager(debounceCount: 1)
        var receivedEvents: [SessionChangeEvent] = []
        manager.onSessionsChanged = { _, events in receivedEvents = events }

        // 初始状态：无子进程，低 CPU -> waiting
        let info1 = ClaudeProcessInfo(
            pid: 12345,
            command: "claude",
            workingDirectory: "/Users/test/proj",
            childProcesses: [],
            cpuUsage: 0.0
        )
        manager.update(processInfos: [info1])

        // 清空事件，准备检测状态变化
        receivedEvents = []

        // 更新状态：有子进程，高 CPU -> running
        let info2 = ClaudeProcessInfo(
            pid: 12345,
            command: "claude",
            workingDirectory: "/Users/test/proj",
            childProcesses: ["node"],
            cpuUsage: 10.0
        )
        manager.update(processInfos: [info2])

        // 验证状态已变更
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

        // 第一次更新：添加会话（产生 .added 事件）
        let info1 = ClaudeProcessInfo(
            pid: 12345,
            command: "claude",
            workingDirectory: "/Users/test/proj",
            childProcesses: [],
            cpuUsage: 0.0
        )
        manager.update(processInfos: [info1])
        XCTAssertEqual(eventCount, 1) // .added

        // 第二次更新：状态变化但防抖未满足（第 1 次）
        let info2 = ClaudeProcessInfo(
            pid: 12345,
            command: "claude",
            workingDirectory: "/Users/test/proj",
            childProcesses: ["node"],
            cpuUsage: 10.0
        )
        manager.update(processInfos: [info2])
        XCTAssertEqual(eventCount, 1) // 防抖未通过，无新事件

        // 第三次更新：同样的状态变化（第 2 次），防抖通过
        manager.update(processInfos: [info2])
        XCTAssertEqual(eventCount, 2) // 防抖通过，.statusChanged 事件触发
    }

    // MARK: - 会话名称提取

    /// 测试从工作目录路径正确提取会话名称
    func testSessionNameExtraction() {
        let manager = SessionManager(debounceCount: 1)
        let info = ClaudeProcessInfo(
            pid: 111,
            command: "claude",
            workingDirectory: "/Users/luoyu/WS/my/work/api-service",
            childProcesses: [],
            cpuUsage: 0.0
        )
        manager.update(processInfos: [info])

        // 验证从路径末尾提取的会话名称
        XCTAssertEqual(manager.sessions[0].sessionName, "claude-api-service")
    }
}
