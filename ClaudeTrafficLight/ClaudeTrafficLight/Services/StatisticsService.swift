import Foundation

// MARK: - API 响应数据模型

/// 全局概览响应数据
///
/// 包含会话总数、工具调用统计、日期范围等信息。
struct OverviewResponse: Codable {
    /// 总会话数（Claude + Cursor）
    let totalSessions: Int
    /// Claude 会话数
    let claudeSessions: Int
    /// Cursor 会话数
    let cursorSessions: Int
    /// Skill/MCP 调用总数
    let totalToolCalls: Int
    /// 按类型分组的调用数（skill, mcp）
    let callsByType: [String: Int]?
    /// 数据日期范围
    let dateRange: DateRangeResponse?
}

/// 日期范围
struct DateRangeResponse: Codable {
    /// 起始日期（ISO 8601 字符串）
    let start: String
    /// 结束日期（ISO 8601 字符串）
    let end: String
}

/// 排行项
///
/// 表示一个工具（Skill/MCP/Rule）及其调用次数。
struct RankedItem: Codable, Identifiable {
    /// 工具名称
    let name: String
    /// 调用/命中次数
    let count: Int
    /// Identifiable 协议要求
    var id: String { name }
}

/// 技能统计响应数据
struct SkillStatsResponse: Codable {
    /// 排行列表（按调用次数降序）
    let ranked: [RankedItem]
    /// 从未使用的技能列表
    let neverUsed: [String]
    /// 可用技能总数
    let totalAvailable: Int
}

/// MCP 统计响应数据
struct McpStatsResponse: Codable {
    /// 排行列表（按调用次数降序）
    let ranked: [RankedItem]
    /// 从未使用的 MCP Server 列表
    let neverUsed: [String]
    /// 可用 MCP Server 总数
    let totalAvailable: Int
}

/// 规则统计响应数据
struct RuleStatsResponse: Codable {
    /// 排行列表（按命中次数降序）
    let ranked: [RankedItem]
    /// 从未触发的规则列表
    let neverUsed: [String]
    /// 可用规则总数
    let totalAvailable: Int
}

/// 时间线数据项
///
/// 每条记录代表一天的聚合数据。
struct TimelineItem: Codable, Identifiable {
    /// 日期（YYYY-MM-DD 格式）
    let date: String
    /// 当日 Skill 调用数
    let skill: Int
    /// 当日 MCP 调用数
    let mcp: Int
    /// 当日总调用数
    let total: Int
    /// Identifiable 协议要求
    var id: String { date }
}

/// 会话列表项
///
/// 表示一个 Claude 或 Cursor 会话的摘要信息，含工具调用详情。
/// id 使用 "source-sessionId" 格式确保跨来源唯一。
struct SessionListItem: Codable, Identifiable {
    /// 会话唯一标识
    let sessionId: String
    /// 数据来源（"claude" 或 "cursor"）
    let source: String
    /// 项目名称
    let project: String
    /// 工作目录路径
    let cwd: String?
    /// 会话开始时间（ISO 8601）
    let startTime: String?
    /// 工具调用总数
    let toolCallCount: Int?
    /// Skill 调用数
    let skillCount: Int?
    /// MCP 调用数
    let mcpCount: Int?
    /// 匹配到的规则列表
    let matchedRules: [String]?
    /// 工具调用详情列表（展开用）
    let toolCalls: [ToolCallDetail]?
    /// 唯一标识（来源前缀确保跨 Claude/Cursor 不重复）
    var id: String { "\(source)-\(sessionId)" }
}

/// 工具调用详情
///
/// 记录一次具体的 Skill 或 MCP 调用信息。
struct ToolCallDetail: Codable, Identifiable {
    /// 调用类型（skill / mcp）
    let type: String
    /// 显示用名称
    let detail: String
    /// 调用时间（ISO 8601，可能为空）
    let timestamp: String?
    /// Identifiable 协议要求
    var id: String { "\(type)-\(detail)-\(timestamp ?? "")" }
}

/// 排行项（带来源标记）
///
/// 合并 Skill/MCP 排行时使用，记录每个工具的调用次数和所属来源。
struct RankedWithSource: Identifiable {
    /// 工具名称
    let name: String
    /// 调用次数
    let count: Int
    /// 类型（"skill" / "mcp"）
    let type: String
    /// 来源（"claude" / "cursor" / "both"）
    let source: String
    /// Identifiable 协议要求
    var id: String { "\(type)-\(name)" }
}

// MARK: - 聚合结果

/// 全量统计数据打包
///
/// 一次解析返回的所有聚合结果，供 StatisticsView 直接使用。
struct AllStatistics {
    let overview: OverviewResponse
    let skills: SkillStatsResponse
    let mcps: McpStatsResponse
    let rules: RuleStatsResponse
    let timeline: [TimelineItem]
    let sessions: [SessionListItem]
    /// 合并 Skill+MCP 的排行（含来源标记）
    let combinedRanked: [RankedWithSource]
}

// MARK: - 内部解析模型

/// 解析后的会话数据（内部使用）
private struct ParsedSession {
    /// 数据来源
    let source: String
    /// 文件路径
    let filePath: String
    /// 会话 ID
    var sessionId: String
    /// 项目名称
    var project: String
    /// 工作目录
    var cwd: String?
    /// 开始时间
    var startTime: Date?
    /// 工具调用列表（已过滤 builtin）
    var toolCalls: [ParsedToolCall]
    /// 助手文本（供规则匹配）
    var assistantTexts: [String]
}

/// 解析后的工具调用
private struct ParsedToolCall {
    /// 类型：skill / mcp
    let type: String
    /// 原始工具名
    let name: String
    /// 显示用名称
    let detail: String
    /// Skill 名称
    let skillName: String?
    /// MCP Server 名
    let mcpServer: String?
    /// MCP Tool 名
    let mcpTool: String?
    /// 时间戳
    let timestamp: Date?
}

/// 扫描到的环境信息
private struct ScannedEnvironment {
    /// Claude 可用 Skills
    var claudeSkills: [String] = []
    /// Cursor 可用 Skills
    var cursorSkills: [String] = []
    /// Claude MCP Servers
    var claudeMcps: [String] = []
    /// Cursor MCP Servers
    var cursorMcps: [String] = []
    /// Claude Rules
    var claudeRules: [String] = []
    /// Cursor Rules
    var cursorRules: [String] = []

    /// 所有去重后的 Skills
    var allSkills: [String] {
        Array(Set(claudeSkills + cursorSkills)).sorted()
    }
    /// 所有去重后的 MCP Servers
    var allMcps: [String] {
        Array(Set(claudeMcps + cursorMcps)).sorted()
    }
    /// 所有 Rules
    var allRules: [String] {
        (claudeRules + cursorRules).sorted()
    }
}

// MARK: - StatisticsService

/// 统计分析服务
///
/// 直接解析本机 Claude Code 和 Cursor IDE 的 JSONL 会话文件，
/// 扫描 Skills/MCP/Rules 环境配置，在本地完成数据聚合。
/// 不依赖任何外部服务，所有计算均在进程内完成。
///
/// <p><b>需求来源（用户输入摘要）</b>：
/// 统计分析功能由 Swift 原生代码自行完成，不依赖外部 Node.js 服务启动。</p>
///
/// - author: Claude
/// - date: 2026-06-06
class StatisticsService {

    // MARK: - 单例

    /// 共享单例
    static let shared = StatisticsService()

    // MARK: - 缓存

    /// 解析后的会话数据缓存
    private var cachedSessions: [ParsedSession]?

    /// 环境信息缓存
    private var cachedEnv: ScannedEnvironment?

    // MARK: - 日期格式化

    /// ISO 8601 日期解析器
    private let isoFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    /// ISO 8601 日期序列化器
    private let isoWriter = ISO8601DateFormatter()

    /// 日期分组格式化器
    private let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    // MARK: - 初始化

    private init() {}

    // MARK: - 公开 API

    /// 一次性加载所有统计数据
    ///
    /// 解析所有 JSONL 会话文件、扫描环境配置、聚合统计数据。
    /// 结果会被缓存，后续调用直接返回缓存。
    ///
    /// - Returns: 包含所有聚合结果的 AllStatistics
    func loadAll() async -> AllStatistics {
        // 如果有缓存，直接返回
        if let sessions = cachedSessions, let env = cachedEnv {
            return buildAllStatistics(sessions: sessions, env: env)
        }

        // 解析所有会话 + 扫描环境
        let sessions = parseAllSessions()
        let env = scanEnvironment()

        // 缓存
        cachedSessions = sessions
        cachedEnv = env

        return buildAllStatistics(sessions: sessions, env: env)
    }

    /// 清除缓存并重新加载
    ///
    /// 清空解析缓存，下次调用 loadAll() 会重新扫描文件系统。
    func refreshData() async -> AllStatistics {
        cachedSessions = nil
        cachedEnv = nil
        return await loadAll()
    }

    /// 按数据源过滤的统计数据
    ///
    /// 复用已缓存的解析结果，仅重新聚合指定来源的数据。
    /// 同时过滤环境信息，确保只显示该来源的 Skills/MCPs/Rules。
    ///
    /// - Parameter source: "all" / "claude" / "cursor"
    /// - Returns: 过滤后的聚合结果
    func loadFiltered(source: String) async -> AllStatistics {
        guard let allSessions = cachedSessions, let env = cachedEnv else {
            return await loadAll()
        }

        // 按来源过滤会话
        let filtered: [ParsedSession]
        // 按来源过滤环境
        var filteredEnv = ScannedEnvironment()

        switch source {
        case "claude":
            filtered = allSessions.filter { $0.source == "claude" }
            filteredEnv.claudeSkills = env.claudeSkills
            filteredEnv.claudeMcps = env.claudeMcps
            filteredEnv.claudeRules = env.claudeRules
        case "cursor":
            filtered = allSessions.filter { $0.source == "cursor" }
            filteredEnv.cursorSkills = env.cursorSkills
            filteredEnv.cursorMcps = env.cursorMcps
            filteredEnv.cursorRules = env.cursorRules
        default:
            filtered = allSessions
            filteredEnv = env
        }

        return buildAllStatistics(sessions: filtered, env: filteredEnv)
    }

    // MARK: - 聚合入口

    /// 根据解析后的数据构建所有统计结果
    private func buildAllStatistics(sessions: [ParsedSession], env: ScannedEnvironment) -> AllStatistics {
        return AllStatistics(
            overview: buildOverview(sessions: sessions),
            skills: buildSkillStats(sessions: sessions, env: env),
            mcps: buildMcpStats(sessions: sessions, env: env),
            rules: buildRuleStats(env: env),
            timeline: buildTimeline(sessions: sessions),
            sessions: buildSessionList(sessions: sessions),
            combinedRanked: buildCombinedRanked(sessions: sessions)
        )
    }

    // MARK: - 会话解析

    /// 解析所有来源的会话（自动去重）
    private func parseAllSessions() -> [ParsedSession] {
        let claude = parseClaudeSessions()
        let cursor = parseCursorSessions()
        // 合并后按 source+sessionId 去重，保留工具调用数更多的副本
        return deduplicateSessions(claude + cursor)
    }

    /// 按 (source, sessionId) 去重
    ///
    /// Cursor 可能将同一会话复制到多个项目目录下，
    /// 保留 toolCalls 更多的副本以确保数据完整性。
    private func deduplicateSessions(_ sessions: [ParsedSession]) -> [ParsedSession] {
        var seen = Set<String>()
        return sessions
            .sorted { $0.toolCalls.count > $1.toolCalls.count }
            .filter { seen.insert("\($0.source)-\($0.sessionId)").inserted }
    }

    // MARK: - Claude 会话解析

    /// 解析所有 Claude Code 会话
    ///
    /// 递归扫描 `~/.claude/projects/` 下的所有 JSONL 文件，
    /// 包括 `subagents/` 子目录中的文件。
    private func parseClaudeSessions() -> [ParsedSession] {
        let projectsDir = NSHomeDirectory() + "/.claude/projects"
        let fm = FileManager.default

        guard let projectDirs = try? fm.contentsOfDirectory(atPath: projectsDir) else {
            return []
        }

        var sessions: [ParsedSession] = []

        for projectDir in projectDirs {
            // 跳过隐藏目录
            guard !projectDir.hasPrefix(".") else { continue }
            let projectPath = projectsDir + "/" + projectDir

            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: projectPath, isDirectory: &isDir), isDir.boolValue else { continue }

            // 递归遍历所有 JSONL 文件（含 subagents/ 子目录）
            guard let enumerator = fm.enumerator(atPath: projectPath) else { continue }

            for case let relativePath as String in enumerator {
                guard relativePath.hasSuffix(".jsonl") else { continue }
                let filePath = projectPath + "/" + relativePath
                if let session = parseClaudeSession(filePath: filePath) {
                    sessions.append(session)
                }
            }
        }

        return sessions
    }

    /// 解析单个 Claude JSONL 会话文件
    ///
    /// 逐行读取 JSON，提取：
    /// - cwd（从含 cwd 字段的行获取）
    /// - timestamp（从含 timestamp 字段的行获取最早时间）
    /// - tool_use 调用（Skill → skill, mcp__ → mcp, 其他跳过）
    private func parseClaudeSession(filePath: String) -> ParsedSession? {
        guard let content = try? String(contentsOfFile: filePath, encoding: .utf8) else { return nil }
        guard !content.isEmpty else { return nil }

        let sessionId = URL(fileURLWithPath: filePath).deletingPathExtension().lastPathComponent

        var session = ParsedSession(
            source: "claude",
            filePath: filePath,
            sessionId: sessionId,
            project: "",
            cwd: nil,
            startTime: nil,
            toolCalls: [],
            assistantTexts: []
        )

        let lines = content.components(separatedBy: .newlines)

        for line in lines {
            guard !line.isEmpty else { continue }
            guard let data = line.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                continue
            }

            let type = json["type"] as? String ?? ""

            // 提取 cwd（多种行类型都可能携带）
            if session.cwd == nil, let cwd = json["cwd"] as? String, !cwd.isEmpty {
                session.cwd = cwd
                session.project = URL(fileURLWithPath: cwd).lastPathComponent
            }

            // 提取最早时间戳
            if session.startTime == nil, let ts = json["timestamp"] as? String,
               let date = isoFormatter.date(from: ts) {
                session.startTime = date
            }

            // 处理 assistant 消息
            if type == "assistant" {
                parseClaudeAssistantMessage(json, into: &session)
            }
        }

        // 如果未从文件中提取到 cwd，沿父目录向上查找项目名
        if session.cwd == nil {
            session.project = findProjectName(fromFile: filePath)
        }

        return session
    }

    /// 解析 Claude assistant 消息中的 tool_use 块
    private func parseClaudeAssistantMessage(_ json: [String: Any], into session: inout ParsedSession) {
        guard let message = json["message"] as? [String: Any],
              let contentArray = message["content"] as? [[String: Any]] else {
            return
        }

        // 提取时间戳
        let timestampStr = json["timestamp"] as? String
        let timestamp = timestampStr.flatMap { isoFormatter.date(from: $0) }

        for item in contentArray {
            let itemType = item["type"] as? String ?? ""

            if itemType == "tool_use" {
                let name = item["name"] as? String ?? ""
                let input = item["input"] as? [String: Any] ?? [:]

                // 分类工具调用
                if name == "Skill" {
                    // Skill 调用
                    let skillName = input["skill"] as? String ?? ""
                    session.toolCalls.append(ParsedToolCall(
                        type: "skill", name: name, detail: skillName,
                        skillName: skillName, mcpServer: nil, mcpTool: nil,
                        timestamp: timestamp
                    ))
                } else if name.hasPrefix("mcp__") {
                    // MCP 调用：mcp__server__tool
                    let parts = name.components(separatedBy: "__")
                    let server = parts.count > 1 ? parts[1] : ""
                    let tool = parts.count > 2 ? parts[2...].joined(separator: "__") : ""
                    let detail = "\(server)/\(tool)"
                    session.toolCalls.append(ParsedToolCall(
                        type: "mcp", name: name, detail: detail,
                        skillName: nil, mcpServer: server, mcpTool: tool,
                        timestamp: timestamp
                    ))
                }
                // builtin 类型直接跳过（Read, Bash, Edit, Write 等）

            } else if itemType == "text" {
                // 提取助手文本
                if let text = item["text"] as? String, !text.isEmpty {
                    session.assistantTexts.append(text)
                }
            }
        }
    }

    // MARK: - Cursor 会话解析

    /// 解析所有 Cursor IDE 会话
    ///
    /// 递归扫描 `~/.cursor/projects/*/agent-transcripts/` 下的所有 JSONL 文件，
    /// 支持 1~3 层嵌套（如 `agent-transcripts/<uuid>/<uuid>.jsonl`,
    /// `agent-transcripts/<uuid>/subagents/<uuid>.jsonl`），
    /// 提取 MCP 调用（call_mcp_tool / CallMcpTool / fetch_mcp_resource）和 Skill 读取。
    private func parseCursorSessions() -> [ParsedSession] {
        let projectsDir = NSHomeDirectory() + "/.cursor/projects"
        let fm = FileManager.default

        guard let projectDirs = try? fm.contentsOfDirectory(atPath: projectsDir) else {
            return []
        }

        var sessions: [ParsedSession] = []

        for projectDir in projectDirs {
            guard !projectDir.hasPrefix(".") else { continue }
            let transcriptsPath = projectsDir + "/" + projectDir + "/agent-transcripts"

            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: transcriptsPath, isDirectory: &isDir), isDir.boolValue else { continue }

            // 递归遍历所有 .jsonl 文件（支持子目录嵌套如 subagents/）
            guard let enumerator = fm.enumerator(atPath: transcriptsPath) else { continue }

            for case let relativePath as String in enumerator {
                guard relativePath.hasSuffix(".jsonl") else { continue }

                // 接受 agent-transcripts/ 下所有层级的 .jsonl 文件
                // 包括：<uuid>/<uuid>.jsonl 和 <uuid>/subagents/<uuid>.jsonl
                let filePath = transcriptsPath + "/" + relativePath

                if let session = parseCursorSession(filePath: filePath, projectDir: projectDir) {
                    sessions.append(session)
                }
            }
        }

        return sessions
    }

    /// 解析单个 Cursor JSONL 会话文件
    ///
    /// Cursor 使用 `role`（而非 `type`）标识消息类型。
    /// MCP 调用通过 call_mcp_tool / CallMcpTool 封装，无直接 mcp__ 前缀。
    /// 无时间戳字段，使用文件修改时间作为会话时间。
    private func parseCursorSession(filePath: String, projectDir: String) -> ParsedSession? {
        guard let content = try? String(contentsOfFile: filePath, encoding: .utf8) else { return nil }
        guard !content.isEmpty else { return nil }

        let sessionId = URL(fileURLWithPath: filePath).deletingPathExtension().lastPathComponent

        // 使用文件修改时间作为会话时间（Cursor 无 timestamp 字段）
        let fm = FileManager.default
        let attrs = try? fm.attributesOfItem(atPath: filePath)
        let startTime = attrs?[.modificationDate] as? Date

        var session = ParsedSession(
            source: "cursor",
            filePath: filePath,
            sessionId: sessionId,
            project: decodeProjectName(from: projectDir),
            cwd: nil,
            startTime: startTime,
            toolCalls: [],
            assistantTexts: []
        )

        let lines = content.components(separatedBy: .newlines)

        for line in lines {
            guard !line.isEmpty else { continue }
            guard let data = line.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                continue
            }

            // Cursor 使用 role 字段
            let role = json["role"] as? String ?? ""

            if role == "assistant" {
                parseCursorAssistantMessage(json, into: &session)
            }
        }

        return session
    }

    /// 解析 Cursor assistant 消息中的 MCP 调用和 Skill 使用
    ///
    /// Cursor 通过两种方式使用 Skill：
    /// 1. `Read` 工具读取 `SKILL.md` 文件（主要方式，共 183+ 次）
    /// 2. MCP 调用：call_mcp_tool / CallMcpTool / fetch_mcp_resource
    private func parseCursorAssistantMessage(_ json: [String: Any], into session: inout ParsedSession) {
        guard let message = json["message"] as? [String: Any],
              let contentArray = message["content"] as? [[String: Any]] else {
            return
        }

        for item in contentArray {
            let itemType = item["type"] as? String ?? ""
            guard itemType == "tool_use" else { continue }

            let name = item["name"] as? String ?? ""
            let input = item["input"] as? [String: Any] ?? [:]

            // Skill 使用：Read SKILL.md 文件
            if name == "Read" || name == "read" {
                let path = input["path"] as? String ?? ""
                if path.hasSuffix("SKILL.md"),
                   (path.contains("/skills/") || path.contains("/skills-cursor/")) {
                    let skillName = extractSkillName(fromPath: path)
                    session.toolCalls.append(ParsedToolCall(
                        type: "skill", name: name, detail: skillName,
                        skillName: skillName, mcpServer: nil, mcpTool: nil,
                        timestamp: nil
                    ))
                }
                continue
            }

            // call_mcp_tool / CallMcpTool
            if name == "call_mcp_tool" || name == "CallMcpTool" {
                let rawServer = input["server"] as? String ?? ""
                let toolName = input["toolName"] as? String ?? ""
                let server = rawServer.replacingOccurrences(
                    of: "^(user-|cursor-)", with: "", options: .regularExpression
                )
                let detail = "\(server)/\(toolName)"
                session.toolCalls.append(ParsedToolCall(
                    type: "mcp", name: name, detail: detail,
                    skillName: nil, mcpServer: server, mcpTool: toolName,
                    timestamp: nil
                ))
            }
            // fetch_mcp_resource
            else if name == "fetch_mcp_resource" {
                let rawServer = input["server"] as? String ?? ""
                let uri = input["uri"] as? String ?? ""
                let server = rawServer.replacingOccurrences(
                    of: "^(user-|cursor-)", with: "", options: .regularExpression
                )
                let detail = "resource:\(server)/\(uri)"
                session.toolCalls.append(ParsedToolCall(
                    type: "mcp", name: name, detail: detail,
                    skillName: nil, mcpServer: server, mcpTool: "resource",
                    timestamp: nil
                ))
            }
            // 其他工具（Shell, Grep, Glob 等）为 builtin，跳过
        }
    }

    // MARK: - 环境扫描

    /// 扫描本机 Skills、MCP Servers、Rules 配置
    private func scanEnvironment() -> ScannedEnvironment {
        var env = ScannedEnvironment()

        // Claude Skills
        env.claudeSkills = scanSkillDirectory(NSHomeDirectory() + "/.claude/skills")
        // Cursor Skills
        env.cursorSkills = scanSkillDirectory(NSHomeDirectory() + "/.cursor/skills")
            + scanSkillDirectory(NSHomeDirectory() + "/.cursor/skills-cursor")

        // Claude MCP（两个配置文件）
        env.claudeMcps = scanMcpServers(NSHomeDirectory() + "/.claude/.mcp.json")
            + scanMcpServers(NSHomeDirectory() + "/.claude/settings.json")
        // Cursor MCP
        env.cursorMcps = scanMcpServers(NSHomeDirectory() + "/.cursor/mcp.json")

        // Claude Rules
        env.claudeRules = scanRuleFiles(NSHomeDirectory() + "/.claude/rules", extension: ".md")
        // Cursor Rules
        env.cursorRules = scanRuleFiles(NSHomeDirectory() + "/.cursor/rules", extension: ".mdc")

        return env
    }

    /// 扫描 Skills 目录
    ///
    /// 列出指定目录下所有子目录（含符号链接），以目录名作为 Skill 名。
    private func scanSkillDirectory(_ path: String) -> [String] {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(atPath: path) else { return [] }

        var skills: [String] = []
        for entry in entries {
            // 跳过隐藏文件
            guard !entry.hasPrefix(".") else { continue }
            let fullPath = (path as NSString).appendingPathComponent(entry)
            var isDir: ObjCBool = false
            // 目录或符号链接到目录均可
            if fm.fileExists(atPath: fullPath, isDirectory: &isDir), isDir.boolValue {
                skills.append(entry)
            }
        }

        return skills.sorted()
    }

    /// 扫描 MCP 配置文件中的 server 名称
    ///
    /// 解析 JSON 中的 `mcpServers` 字段，返回所有 server 名称。
    private func scanMcpServers(_ configPath: String) -> [String] {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: configPath)),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let servers = json["mcpServers"] as? [String: Any] else {
            return []
        }
        return Array(servers.keys).sorted()
    }

    /// 扫描 Rules 目录下的文件名
    ///
    /// 列出指定扩展名的文件，去掉扩展名作为 Rule 名。
    private func scanRuleFiles(_ dirPath: String, extension ext: String) -> [String] {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(atPath: dirPath) else { return [] }

        return entries
            .filter { $0.hasSuffix(ext) && !$0.hasPrefix(".") }
            .map { ($0 as NSString).deletingPathExtension }
            .sorted()
    }

    // MARK: - 聚合计算

    /// 构建合并的 Skill+MCP 排行（按来源区分）
    ///
    /// 统计每个工具在不同来源（Claude / Cursor）的调用次数，
    /// 如果只有一个来源有调用则标记为该来源，两个来源都有则标记为 both。
    private func buildCombinedRanked(sessions: [ParsedSession]) -> [RankedWithSource] {
        // 按名称+来源统计 Skill 调用
        var skillCounts: [String: (claude: Int, cursor: Int)] = [:]
        // 按名称+来源统计 MCP 调用
        var mcpCounts: [String: (claude: Int, cursor: Int)] = [:]

        for session in sessions {
            let src = session.source
            for call in session.toolCalls {
                if call.type == "skill", let name = call.skillName {
                    var entry = skillCounts[name] ?? (0, 0)
                    if src == "claude" { entry.claude += 1 } else { entry.cursor += 1 }
                    skillCounts[name] = entry
                } else if call.type == "mcp" {
                    var entry = mcpCounts[call.detail] ?? (0, 0)
                    if src == "claude" { entry.claude += 1 } else { entry.cursor += 1 }
                    mcpCounts[call.detail] = entry
                }
            }
        }

        var result: [RankedWithSource] = []

        for (name, counts) in skillCounts {
            let total = counts.claude + counts.cursor
            let source: String = {
                if counts.claude > 0 && counts.cursor > 0 { return "both" }
                if counts.claude > 0 { return "claude" }
                return "cursor"
            }()
            result.append(RankedWithSource(name: name, count: total, type: "skill", source: source))
        }

        for (name, counts) in mcpCounts {
            let total = counts.claude + counts.cursor
            let source: String = {
                if counts.claude > 0 && counts.cursor > 0 { return "both" }
                if counts.claude > 0 { return "claude" }
                return "cursor"
            }()
            result.append(RankedWithSource(name: name, count: total, type: "mcp", source: source))
        }

        return result.sorted { $0.count > $1.count }
    }

    /// 构建全局概览
    private func buildOverview(sessions: [ParsedSession]) -> OverviewResponse {
        let claudeCount = sessions.filter { $0.source == "claude" }.count
        let cursorCount = sessions.filter { $0.source == "cursor" }.count

        let allCalls = sessions.flatMap { $0.toolCalls }
        let skillCount = allCalls.filter { $0.type == "skill" }.count
        let mcpCount = allCalls.filter { $0.type == "mcp" }.count

        // 日期范围
        let dates = sessions.compactMap { $0.startTime }
        let dateRange: DateRangeResponse?
        if let minDate = dates.min(), let maxDate = dates.max() {
            dateRange = DateRangeResponse(
                start: isoWriter.string(from: minDate),
                end: isoWriter.string(from: maxDate)
            )
        } else {
            dateRange = nil
        }

        return OverviewResponse(
            totalSessions: sessions.count,
            claudeSessions: claudeCount,
            cursorSessions: cursorCount,
            totalToolCalls: skillCount + mcpCount,
            callsByType: ["skill": skillCount, "mcp": mcpCount],
            dateRange: dateRange
        )
    }

    /// 构建技能排行统计
    private func buildSkillStats(sessions: [ParsedSession], env: ScannedEnvironment) -> SkillStatsResponse {
        // 统计每个 Skill 的调用次数
        var counts: [String: Int] = [:]
        for call in sessions.flatMap({ $0.toolCalls }).filter({ $0.type == "skill" }) {
            if let name = call.skillName {
                counts[name, default: 0] += 1
            }
        }

        // 按次数降序排列
        let ranked = counts.map { RankedItem(name: $0.key, count: $0.value) }
            .sorted { $0.count > $1.count }

        // 找出从未使用的 Skills
        let usedSkills = Set(counts.keys)
        let allAvailable = Set(env.allSkills)
        let neverUsed = allAvailable.subtracting(usedSkills).sorted()

        return SkillStatsResponse(
            ranked: ranked,
            neverUsed: Array(neverUsed),
            totalAvailable: allAvailable.count
        )
    }

    /// 构建 MCP 排行统计
    private func buildMcpStats(sessions: [ParsedSession], env: ScannedEnvironment) -> McpStatsResponse {
        // 统计每个 MCP 工具的调用次数
        var counts: [String: Int] = [:]
        for call in sessions.flatMap({ $0.toolCalls }).filter({ $0.type == "mcp" }) {
            counts[call.detail, default: 0] += 1
        }

        // 按次数降序排列
        let ranked = counts.map { RankedItem(name: $0.key, count: $0.value) }
            .sorted { $0.count > $1.count }

        // 找出从未使用的 MCP Servers
        let usedServers = Set(sessions.flatMap({ $0.toolCalls })
            .filter { $0.type == "mcp" }
            .compactMap { $0.mcpServer })
        let allServers = Set(env.allMcps)
        let neverUsed = allServers.subtracting(usedServers).sorted()

        return McpStatsResponse(
            ranked: ranked,
            neverUsed: Array(neverUsed),
            totalAvailable: allServers.count
        )
    }

    /// 构建规则统计
    ///
    /// 当前版本仅列出可用规则，不做关键词内容匹配。
    private func buildRuleStats(env: ScannedEnvironment) -> RuleStatsResponse {
        return RuleStatsResponse(
            ranked: [],
            neverUsed: env.allRules,
            totalAvailable: env.allRules.count
        )
    }

    /// 构建每日调用时间线
    private func buildTimeline(sessions: [ParsedSession]) -> [TimelineItem] {
        let allCalls = sessions.flatMap { $0.toolCalls }

        // 按日期分组统计
        var dayMap: [String: (skill: Int, mcp: Int)] = [:]
        for call in allCalls {
            guard let ts = call.timestamp else { continue }
            let dateStr = dayFormatter.string(from: ts)
            var entry = dayMap[dateStr] ?? (skill: 0, mcp: 0)
            if call.type == "skill" {
                entry.skill += 1
            } else {
                entry.mcp += 1
            }
            dayMap[dateStr] = entry
        }

        // 转为排序数组
        return dayMap.map { date, counts in
            TimelineItem(
                date: date,
                skill: counts.skill,
                mcp: counts.mcp,
                total: counts.skill + counts.mcp
            )
        }.sorted { $0.date < $1.date }
    }

    /// 构建会话列表（含工具调用详情）
    private func buildSessionList(sessions: [ParsedSession]) -> [SessionListItem] {
        return sessions.map { session in
            let skills = session.toolCalls.filter { $0.type == "skill" }
            let mcps = session.toolCalls.filter { $0.type == "mcp" }

            // 构建工具调用详情列表
            let callDetails = session.toolCalls.map { call in
                ToolCallDetail(
                    type: call.type,
                    detail: call.detail,
                    timestamp: call.timestamp.map { isoWriter.string(from: $0) }
                )
            }

            return SessionListItem(
                sessionId: session.sessionId,
                source: session.source,
                project: session.project,
                cwd: session.cwd,
                startTime: session.startTime.map { isoWriter.string(from: $0) },
                toolCallCount: session.toolCalls.count,
                skillCount: skills.count,
                mcpCount: mcps.count,
                matchedRules: nil,
                toolCalls: callDetails
            )
        }.sorted { ($0.startTime ?? "") > ($1.startTime ?? "") }
    }

    // MARK: - 辅助方法

    /// 从 SKILL.md 文件路径提取技能名
    ///
    /// `/Users/luoyu/.claude/skills/docx/SKILL.md` → `docx`
    /// `/Users/luoyu/.cursor/skills/superpowers/skills/brainstorming/SKILL.md` → `brainstorming`
    private func extractSkillName(fromPath path: String) -> String {
        // 去掉 "/SKILL.md" 后缀，取最后一个路径组件
        let withoutSuffix = path.replacingOccurrences(of: "/SKILL.md", with: "")
        return URL(fileURLWithPath: withoutSuffix).lastPathComponent
    }

    /// 沿文件路径向上查找项目名
    ///
    /// subagent 文件路径如 `<project-dir>/<uuid>/subagents/agent-xxx.jsonl`，
    /// 父目录 `subagents` 不含项目信息，需向上查找到项目目录。
    /// 项目目录以 `-` 前缀（Claude）或不含 `.` 开头（Cursor）。
    private func findProjectName(fromFile filePath: String) -> String {
        let url = URL(fileURLWithPath: filePath)
        // 向上遍历父目录，找到以 "-" 开头的目录（Claude 项目目录）
        var current = url.deletingLastPathComponent()
        for _ in 0..<5 { // 最多上查 5 层
            let dirName = current.lastPathComponent
            if dirName.hasPrefix("-") {
                return decodeProjectName(from: dirName)
            }
            // 如果已经是 projects/ 目录，停止
            if dirName == "projects" { break }
            // 向上
            let parent = current.deletingLastPathComponent()
            if parent == current { break }
            current = parent
        }
        // 兜底：用当前文件名（去掉扩展名）
        return url.deletingPathExtension().lastPathComponent
    }

    /// 从项目目录名解码项目名
    ///
    /// Claude: `-Users-luoyu-WS-my-project` → 取路径最后一段
    /// Cursor: `1776068295717` → 保持原样
    private func decodeProjectName(from dirName: String) -> String {
        if dirName.hasPrefix("-") {
            // Claude 风格：路径中 / 替换为 -
            // 还原为路径，取最后一段作为项目名
            let path = "/" + dirName.dropFirst().replacingOccurrences(of: "-", with: "/")
            return URL(fileURLWithPath: path).lastPathComponent
        }
        // Cursor 风格：数字 ID
        return dirName
    }
}
