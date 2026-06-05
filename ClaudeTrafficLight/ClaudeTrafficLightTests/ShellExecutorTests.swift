import XCTest
@testable import ClaudeTrafficLight

final class ShellExecutorTests: XCTestCase {

    func testExecuteEcho() {
        let result = ShellExecutor.execute("echo hello")
        XCTAssertEqual(result, "hello")
    }

    func testExecuteEmptyOutput() {
        let result = ShellExecutor.execute("true")
        XCTAssertEqual(result, "")
    }

    func testExecuteLines() {
        let result = ShellExecutor.executeLines("echo -e 'line1\nline2\nline3'")
        XCTAssertEqual(result, ["line1", "line2", "line3"])
    }

    func testExecuteInvalidCommand() {
        let result = ShellExecutor.execute("nonexistent_command_xyz_123")
        XCTAssertEqual(result, "")
    }
}
