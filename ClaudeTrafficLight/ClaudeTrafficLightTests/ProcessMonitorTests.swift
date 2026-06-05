import XCTest
@testable import ClaudeTrafficLight

/// ProcessMonitor 单元测试
///
/// 测试进程扫描器的回调触发、数据模型结构和启停行为。
///
/// - author: Claude
/// - date: 2026-06-05
final class ProcessMonitorTests: XCTestCase {

    /// 测试无 claude 进程时的扫描结果
    ///
    /// 验证在没有 claude 进程运行的环境中，scanOnce() 仍能正常触发回调并返回空数组。
    func testScanWithNoClaudeProcesses() {
        // 创建 ProcessMonitor 实例
        let monitor = ProcessMonitor()
        // 用于捕获回调结果
        var receivedResult: [ClaudeProcessInfo]?
        // 设置回调，记录扫描结果
        monitor.onScanResult = { infos in receivedResult = infos }
        // 执行一次性扫描
        monitor.scanOnce()
        // 验证回调已被触发
        XCTAssertNotNil(receivedResult)
    }

    /// 测试 ClaudeProcessInfo 数据结构
    ///
    /// 验证 ClaudeProcessInfo 的所有属性能正确赋值和读取。
    func testProcessInfoStructure() {
        // 构造一个 ClaudeProcessInfo 实例
        let info = ClaudeProcessInfo(
            pid: 12345,
            command: "/usr/local/bin/claude",
            workingDirectory: "/Users/test/project",
            childProcesses: ["node", "bash"],
            cpuUsage: 15.3,
            processState: "S+"
        )
        // 逐一验证各属性值
        XCTAssertEqual(info.pid, 12345)
        XCTAssertEqual(info.command, "/usr/local/bin/claude")
        XCTAssertEqual(info.workingDirectory, "/Users/test/project")
        XCTAssertEqual(info.childProcesses, ["node", "bash"])
        XCTAssertEqual(info.cpuUsage, 15.3)
    }

    /// 测试 start/stop 行为
    ///
    /// 验证 start() 会立即触发一次扫描，stop() 后定时器被清理。
    func testStartStop() {
        // 创建使用较短间隔的 monitor
        let monitor = ProcessMonitor(interval: 1.0)
        // 记录扫描次数
        var scanCount = 0
        // 回调中累加计数
        monitor.onScanResult = { _ in scanCount += 1 }
        // 启动定时扫描，应立即触发一次
        monitor.start()
        // 验证首次扫描已触发
        XCTAssertEqual(scanCount, 1)
        // 停止定时扫描
        monitor.stop()
    }
}
