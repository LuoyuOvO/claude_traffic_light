import XCTest
@testable import ClaudeTrafficLight

final class VoiceNotifyConfigStoreTests: XCTestCase {

    // MARK: - 测试夹具

    /// 每个测试用例独立的临时目录路径（隔离各用例，避免互相干扰）
    private var tempDir: String!
    /// 每个测试用例独立的 config.json 路径
    private var configPath: String!

    override func setUp() {
        super.setUp()
        // 在系统临时目录下建唯一子目录，隔离各用例
        tempDir = NSTemporaryDirectory() + "VoiceNotifyConfigStoreTests-\(UUID().uuidString)/"
        configPath = tempDir + "config.json"
        try? FileManager.default.createDirectory(atPath: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        // 清理临时目录
        try? FileManager.default.removeItem(atPath: tempDir)
        tempDir = nil
        configPath = nil
        super.tearDown()
    }

    /// 写入一份完整 config.json（带其他字段），模拟 voice-notify 已部署的配置
    private func writeFullConfig(enabled: Bool) {
        let json: [String: Any] = [
            "enabled": enabled,
            "voice": "Tingting",
            "rate": 190,
            "interrupt": true,
            "debounce_seconds": 3,
        ]
        let data = try! JSONSerialization.data(withJSONObject: json, options: [])
        FileManager.default.createFile(atPath: configPath, contents: data)
    }

    // MARK: - isEnabled 读取

    /// 文件存在且 enabled=true → 返回 true
    func testIsEnabledTrueWhenConfigEnabled() {
        writeFullConfig(enabled: true)
        let store = VoiceNotifyConfigStore(configPath: configPath)
        XCTAssertTrue(store.isEnabled)
    }

    /// 文件存在且 enabled=false → 返回 false
    func testIsEnabledFalseWhenConfigDisabled() {
        writeFullConfig(enabled: false)
        let store = VoiceNotifyConfigStore(configPath: configPath)
        XCTAssertFalse(store.isEnabled)
    }

    /// 文件不存在（voice-notify 未部署）→ 返回 false
    func testIsEnabledFalseWhenConfigMissing() {
        let store = VoiceNotifyConfigStore(configPath: configPath)
        XCTAssertFalse(store.isEnabled)
    }

    /// config.json 损坏（非法 JSON）→ 返回 false，不崩
    func testIsEnabledFalseWhenConfigCorrupt() {
        FileManager.default.createFile(atPath: configPath, contents: "{not json".data(using: .utf8)!)
        let store = VoiceNotifyConfigStore(configPath: configPath)
        XCTAssertFalse(store.isEnabled)
    }

    /// enabled 字段缺失 → 默认 true（对齐 dispatch.py DEFAULT_CONFIG）
    func testIsEnabledDefaultsTrueWhenFieldMissing() {
        FileManager.default.createFile(
            atPath: configPath,
            contents: "{\"voice\":\"Tingting\"}".data(using: .utf8)!
        )
        let store = VoiceNotifyConfigStore(configPath: configPath)
        XCTAssertTrue(store.isEnabled)
    }

    // MARK: - setEnabled 写入

    /// setEnabled 翻转 enabled 后，isEnabled 反映新值
    func testSetEnabledFlipsValue() {
        writeFullConfig(enabled: true)
        let store = VoiceNotifyConfigStore(configPath: configPath)
        XCTAssertTrue(store.setEnabled(false))
        XCTAssertFalse(store.isEnabled)
    }

    /// setEnabled 保留其他字段（voice/rate/interrupt 等不被覆盖）
    func testSetEnabledPreservesOtherFields() {
        writeFullConfig(enabled: true)
        let store = VoiceNotifyConfigStore(configPath: configPath)
        _ = store.setEnabled(false)

        // 读回 config.json，验证其他字段仍在、enabled 已翻转
        let data = FileManager.default.contents(atPath: configPath)!
        let dict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        XCTAssertEqual(dict?["enabled"] as? Bool, false)
        XCTAssertEqual(dict?["voice"] as? String, "Tingting")
        XCTAssertEqual(dict?["rate"] as? Int, 190)
        XCTAssertEqual(dict?["interrupt"] as? Bool, true)
    }

    /// 文件不存在时 setEnabled(true) 创建 {"enabled":true}
    func testSetEnabledCreatesMinimalConfigWhenMissing() {
        let store = VoiceNotifyConfigStore(configPath: configPath)
        XCTAssertTrue(store.setEnabled(true))
        // 文件被创建，且 isEnabled 读回 true
        XCTAssertTrue(FileManager.default.fileExists(atPath: configPath))
        XCTAssertTrue(store.isEnabled)
    }
}
