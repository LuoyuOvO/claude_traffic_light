import Foundation

/// voice-notify 语音播报配置存储工具
///
/// 读写 Claude Code 会话语音播报 hook（tools/voice-notify）的总开关 ——
/// `~/.claude/hooks/voice-notify/config.json` 的 `enabled` 字段。
/// 引擎 `dispatch.py` 每次触发都重新读取该文件（`load_config`），故翻转 `enabled` 即实时生效。
/// 本类只负责 `enabled` 的读写，并保留 config 中其他字段（voice/rate/dnd 等）不被覆盖。
///
/// - author: Claude
/// - date: 2026-06-18
class VoiceNotifyConfigStore {

    // MARK: - 属性

    /// config.json 的绝对路径，便于测试时注入临时路径
    private let configPath: String

    // MARK: - 初始化

    /// 初始化 VoiceNotifyConfigStore
    ///
    /// - Parameter configPath: config.json 路径，默认为 `~/.claude/hooks/voice-notify/config.json`
    ///   （与 StatisticsService 的 `~/.claude` 定位方式一致）
    init(configPath: String = NSHomeDirectory() + "/.claude/hooks/voice-notify/config.json") {
        // 赋值 config 路径
        self.configPath = configPath
    }

    // MARK: - 公开方法

    /// 读取语音播报总开关当前是否开启
    ///
    /// 文件存在则取 `enabled` 字段（缺失该字段时默认为 `true`，对齐 `dispatch.py` DEFAULT_CONFIG）；
    /// 文件不存在或损坏则返回 `false`（视为未安装/关闭）。
    ///
    /// - Returns: `true` 表示播报开启；`false` 表示关闭或配置不可用
    var isEnabled: Bool {
        // 读取并解析 config；任何异常（文件缺失/损坏）都兜底为 false
        guard let dict = readConfigDict() else { return false }
        // enabled 字段缺失时默认 true（与引擎默认一致）
        return (dict["enabled"] as? Bool) ?? true
    }

    /// 设置语音播报总开关，并写回 config.json（保留其他字段）
    ///
    /// 文件已存在：读全量字典 → 改 `enabled` → 写回，保留 voice/rate/dnd 等字段；
    /// 文件不存在：创建仅含 `{"enabled": <on>}` 的最小 config（引擎会自补其余默认字段）。
    /// 任何 IO/解析异常都静默返回 `false`，绝不抛错崩溃。
    ///
    /// <p><b>需求来源（用户输入摘要）</b>：在「查看统计信息」菜单下新增「语音播报」开关，
    /// 打开则播报、关闭则不播报；本方法负责把开关状态落到 voice-notify config.json 的 enabled 字段，
    /// 作为单一数据源（不引入 UserDefaults 双源同步）。</p>
    ///
    /// - Parameter on: `true` 开启播报、`false` 关闭
    /// - Returns: `true` 表示写入成功；`false` 表示失败（已静默兜底，调用方可据此决定是否回滚 UI）
    @discardableResult
    func setEnabled(_ on: Bool) -> Bool {
        // 文件已存在：读全量、改 enabled、写回（保留其他字段）
        if let dict = readConfigDict() {
            // 复制一份可变字典，避免改到原对象
            var mutable = dict
            // 仅覆盖 enabled，其余字段原样保留
            mutable["enabled"] = on
            return writeConfigDict(mutable)
        }
        // 文件不存在：写最小 config（引擎 load_config 会自补默认字段）
        return writeConfigDict(["enabled": on])
    }

    // MARK: - 私有方法

    /// 读取并解析 config.json 为字典
    ///
    /// - Returns: 解析成功的字典；文件不存在/损坏/非对象类型返回 nil
    private func readConfigDict() -> [String: Any]? {
        // 文件不存在直接返回 nil
        guard FileManager.default.fileExists(atPath: configPath) else { return nil }
        // 读取文件二进制内容，失败返回 nil
        guard let data = FileManager.default.contents(atPath: configPath) else { return nil }
        // 解析 JSON 为字典，失败（损坏/非对象）返回 nil
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    /// 把字典写回 config.json（pretty 打印，key 排序稳定）
    ///
    /// 写入前会确保父目录存在（voice-notify 未部署时也能创建最小 config）。
    /// 注：JSONSerialization 不保留原始 key 顺序，输出按 sortedKeys 规范化，
    /// 功能上与原 config 等价（JSON 对象无序），仅文件排列变化。
    ///
    /// - Parameter dict: 要写入的字典
    /// - Returns: `true` 写入成功；`false` 失败（已静默兜底）
    private func writeConfigDict(_ dict: [String: Any]) -> Bool {
        // 序列化为 pretty + 排序的 JSON 数据，失败返回 false
        guard let data = try? JSONSerialization.data(
            withJSONObject: dict,
            options: [.prettyPrinted, .sortedKeys]
        ) else {
            return false
        }
        // 确保父目录存在（未部署 voice-notify 时目录可能缺失）
        let parentDir = (configPath as NSString).deletingLastPathComponent
        try? FileManager.default.createDirectory(
            atPath: parentDir,
            withIntermediateDirectories: true
        )
        // 原子创建/覆盖文件，失败返回 false
        return FileManager.default.createFile(atPath: configPath, contents: data)
    }
}
