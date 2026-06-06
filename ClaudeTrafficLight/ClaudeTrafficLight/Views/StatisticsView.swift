import SwiftUI

// MARK: - 统计分析主视图

/// 统计分析主视图
///
/// 原生 SwiftUI 实现的 Claude & Cursor 统计分析仪表盘。
/// 包含三个标签页：概览、排行榜、会话列表。
/// 数据通过 StatisticsService 直接解析本机 JSONL 会话文件和环境配置，
/// 不依赖任何外部服务。支持按来源（全部/Claude/Cursor）筛选数据。
///
/// <p><b>需求来源（用户输入摘要）</b>：
/// 概览 Top 20、每日趋势 Skill/MCP 分开展示、排行榜切换数据源有效、
/// 点击会话展示详细信息（工具调用时间线）。</p>
///
/// - author: Claude
/// - date: 2026-06-06
struct StatisticsView: View {

    // MARK: - UI 状态

    /// 当前选中的标签页索引
    @State private var selectedTab = 0

    /// 是否正在加载数据
    @State private var isLoading = true

    /// 数据源筛选（"all", "claude", "cursor"）
    @State private var sourceFilter = "all"

    // MARK: - 数据（统一存储在 allStats 中）

    /// 全量统计数据
    @State private var allStats: AllStatistics?

    // MARK: - 计算属性（向后兼容现有视图）

    /// 全局概览
    private var overview: OverviewResponse? { allStats?.overview }
    /// 技能统计
    private var skillStats: SkillStatsResponse? { allStats?.skills }
    /// MCP 统计
    private var mcpStats: McpStatsResponse? { allStats?.mcps }
    /// 规则统计
    private var ruleStats: RuleStatsResponse? { allStats?.rules }
    /// 时间线
    private var timeline: [TimelineItem] { allStats?.timeline ?? [] }
    /// 会话列表
    private var sessions: [SessionListItem] { allStats?.sessions ?? [] }
    /// 合并排行
    private var combinedRanked: [RankedWithSource] { allStats?.combinedRanked ?? [] }

    /// 会话搜索关键字
    @State private var searchText = ""

    /// 选中的会话 ID（用于详情展示）
    @State private var selectedSessionId: String?

    // MARK: - 视图主体

    /// 构建统计分析主视图
    var body: some View {
        Group {
            if isLoading {
                loadingView
            } else {
                contentView
            }
        }
        .frame(minWidth: 820, minHeight: 540)
        .task { await loadAllData() }
    }

    // MARK: - 加载状态

    /// 加载中占位视图
    private var loadingView: some View {
        VStack(spacing: 12) {
            ProgressView().scaleEffect(1.2)
            Text("正在加载统计数据...")
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 主内容视图

    /// 标签页主内容
    private var contentView: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()
            TabView(selection: $selectedTab) {
                overviewTab
                    .tabItem { Label("概览", systemImage: "chart.pie") }
                    .tag(0)
                rankingsTab
                    .tabItem { Label("排行榜", systemImage: "trophy") }
                    .tag(1)
                sessionsTab
                    .tabItem { Label("会话", systemImage: "message") }
                    .tag(2)
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 8)
        }
    }

    /// 顶部标题栏
    private var headerBar: some View {
        HStack {
            Text("Claude & Cursor 统计分析")
                .font(.system(size: 14, weight: .semibold))
            Spacer()
            // 日期范围
            if let range = overview?.dateRange {
                Text(formatDateRange(range))
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }
            // 刷新按钮
            Button(action: { Task { await loadAllData() } }) {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .help("刷新数据")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    // MARK: - 概览标签页

    /// 概览标签页：统计卡片 + Top 20 排行 + 每日趋势（Skill/MCP 分离）
    private var overviewTab: some View {
        ScrollView {
            VStack(spacing: 20) {
                overviewCards
                distributionSection
                if !timeline.isEmpty {
                    timelineSection
                }
            }
            .padding(20)
        }
    }

    /// 概览统计卡片（4 列网格）
    private var overviewCards: some View {
        LazyVGrid(columns: [
            GridItem(.flexible(), spacing: 12),
            GridItem(.flexible(), spacing: 12),
            GridItem(.flexible(), spacing: 12),
            GridItem(.flexible(), spacing: 12)
        ], spacing: 12) {
            StatCard(title: "总会话数", value: "\(overview?.totalSessions ?? 0)",
                      subtitle: "Claude: \(overview?.claudeSessions ?? 0) | Cursor: \(overview?.cursorSessions ?? 0)",
                      icon: "laptopcomputer", color: .purple)
            StatCard(title: "调用总数", value: "\(overview?.totalToolCalls ?? 0)",
                      subtitle: "Skill: \(overview?.callsByType?["skill"] ?? 0) | MCP: \(overview?.callsByType?["mcp"] ?? 0)",
                      icon: "bolt", color: .blue)
            StatCard(title: "可用 Skills", value: "\(skillStats?.totalAvailable ?? 0)",
                      subtitle: "已用: \(skillStats?.ranked.count ?? 0) | 未用: \(skillStats?.neverUsed.count ?? 0)",
                      icon: "sparkles", color: .green)
            StatCard(title: "MCP Servers", value: "\(mcpStats?.totalAvailable ?? 0)",
                      subtitle: "已用: \(mcpStats?.ranked.count ?? 0) | 未用: \(mcpStats?.neverUsed.count ?? 0)",
                      icon: "plug", color: .orange)
        }
    }

    /// Top 20 调用排行（合并 Skill + MCP，区分 Claude/Cursor 来源）
    private var distributionSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Top 20 调用排行")
                .font(.system(size: 13, weight: .semibold))

            // 图例说明
            HStack(spacing: 4) {
                Text("🔮 Claude")
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
                Text("  ")
                Text("💠 Cursor")
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
                Text("  |  ")
                Text("💡 Skill")
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
                Text("  ")
                Text("🔗 MCP")
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
            }

            let maxCount = combinedRanked.first?.count ?? 1

            ForEach(Array(combinedRanked.prefix(20).enumerated()), id: \.element.id) { index, item in
                HStack(spacing: 8) {
                    // 排名编号
                    Text("\(index + 1)")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundColor(.secondary)
                        .frame(width: 24, alignment: .trailing)

                    // 来源图标（Claude 🔮 / Cursor 💠 / Both 同时显示）
                    if item.source == "both" {
                        Text("🔮💠")
                            .font(.system(size: 9))
                    } else {
                        Text(item.source == "claude" ? "🔮" : "💠")
                            .font(.system(size: 11))
                    }

                    // 类型图标
                    Text(item.type == "skill" ? "💡" : "🔗")
                        .font(.system(size: 10))

                    // 工具名称
                    Text(item.name)
                        .font(.system(size: 11, design: .monospaced))
                        .lineLimit(1)
                        .frame(width: 190, alignment: .leading)

                    // 横向柱状条
                    GeometryReader { geo in
                        let ratio = CGFloat(item.count) / CGFloat(max(maxCount, 1))
                        RoundedRectangle(cornerRadius: 3)
                            .fill(item.type == "skill" ? Color.green.opacity(0.7) : Color.orange.opacity(0.7))
                            .frame(width: geo.size.width * ratio, height: 16)
                    }
                    .frame(height: 16)

                    // 调用次数
                    Text("\(item.count)")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .frame(width: 40, alignment: .trailing)
                }
                .frame(height: 22)
            }
        }
        .padding(16)
        .background(Color(nsColor: .controlBackgroundColor))
        .cornerRadius(8)
    }

    /// 每日调用趋势 — Skill 和 MCP 左右并排展示
    private var timelineSection: some View {
        HStack(alignment: .top, spacing: 16) {
            let recent = Array(timeline.suffix(14))

            // Skill 趋势
            if recent.contains(where: { $0.skill > 0 }) {
                timelineSubChart(
                    title: "💡 每日 Skill 调用（近 14 天）",
                    items: recent,
                    value: { $0.skill },
                    color: .green
                )
            }

            // MCP 趋势
            if recent.contains(where: { $0.mcp > 0 }) {
                timelineSubChart(
                    title: "🔗 每日 MCP 调用（近 14 天）",
                    items: recent,
                    value: { $0.mcp },
                    color: .orange
                )
            }
        }
    }

    /// 单类趋势子图
    private func timelineSubChart(
        title: String,
        items: [TimelineItem],
        value: @escaping (TimelineItem) -> Int,
        color: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))

            let maxVal = items.map(value).max() ?? 1

            HStack(alignment: .bottom, spacing: 4) {
                ForEach(items) { item in
                    let v = value(item)
                    VStack(spacing: 2) {
                        // 数值
                        Text("\(v)")
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundColor(.secondary)
                        // 柱状条
                        RoundedRectangle(cornerRadius: 2)
                            .fill(color.opacity(0.8))
                            .frame(height: CGFloat(max(v, 1)) / CGFloat(max(maxVal, 1)) * 80)
                        // 日期
                        Text(formatShortDate(item.date))
                            .font(.system(size: 7, design: .monospaced))
                            .foregroundColor(.secondary)
                            .rotationEffect(.degrees(-45))
                    }
                    .frame(width: 30)
                }
            }
            .frame(height: 120)
        }
        .padding(16)
        .background(Color(nsColor: .controlBackgroundColor))
        .cornerRadius(8)
    }

    // MARK: - 排行榜标签页

    /// 排行榜标签页：数据源筛选 + 三列排行
    private var rankingsTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                sourceFilterPicker
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)

            HStack(alignment: .top, spacing: 16) {
                rankingColumn(title: "💡 Top Skills",
                              items: skillStats?.ranked ?? [],
                              neverUsed: skillStats?.neverUsed ?? [],
                              color: .green)
                rankingColumn(title: "🔗 Top MCPs",
                              items: mcpStats?.ranked ?? [],
                              neverUsed: mcpStats?.neverUsed ?? [],
                              color: .orange)
                rankingColumn(title: "📐 Top Rules",
                              items: ruleStats?.ranked ?? [],
                              neverUsed: ruleStats?.neverUsed ?? [],
                              color: .red)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
    }

    /// 数据源分段选择器
    private var sourceFilterPicker: some View {
        HStack(spacing: 8) {
            Text("数据源：")
                .font(.system(size: 12))
                .foregroundColor(.secondary)
            Picker("", selection: $sourceFilter) {
                Text("全部").tag("all")
                Text("Claude").tag("claude")
                Text("Cursor").tag("cursor")
            }
            .pickerStyle(.segmented)
            .frame(width: 240)
            // 切换时重新加载过滤数据
            .onChange(of: sourceFilter) { _ in
                Task { await applySourceFilter() }
            }
        }
    }

    /// 单列排行视图
    private func rankingColumn(title: String, items: [RankedItem], neverUsed: [String], color: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))

            let maxCount = items.first?.count ?? 1
            ForEach(Array(items.prefix(20).enumerated()), id: \.element.id) { index, item in
                HStack(spacing: 6) {
                    Text(item.name)
                        .font(.system(size: 10, design: .monospaced))
                        .lineLimit(1)
                        .frame(width: 140, alignment: .leading)
                    let ratio = CGFloat(item.count) / CGFloat(max(maxCount, 1))
                    RoundedRectangle(cornerRadius: 2)
                        .fill(color.opacity(0.7))
                        .frame(width: 100 * ratio, height: 14)
                    Spacer()
                    Text("\(item.count)")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .frame(width: 30, alignment: .trailing)
                }
                .frame(height: 20)
            }

            if !neverUsed.isEmpty {
                Divider()
                Text("❌ 从未使用 (\(neverUsed.count))")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.red.opacity(0.8))
                ForEach(neverUsed.prefix(10), id: \.self) { name in
                    Text("  ❌ \(name)")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(.red.opacity(0.6))
                        .lineLimit(1)
                }
                if neverUsed.count > 10 {
                    Text("  ... 还有 \(neverUsed.count - 10) 个")
                        .font(.system(size: 10))
                        .foregroundColor(.red.opacity(0.5))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor))
        .cornerRadius(8)
    }

    // MARK: - 会话标签页

    /// 会话标签页：左侧列表 + 右侧详情
    private var sessionsTab: some View {
        HStack(spacing: 0) {
            // 左侧：搜索 + 列表
            VStack(spacing: 0) {
                // 搜索栏
                HStack {
                    TextField("搜索项目名...", text: $searchText)
                        .textFieldStyle(.roundedBorder)
                    Picker("", selection: $sourceFilter) {
                        Text("全部").tag("all")
                        Text("Claude").tag("claude")
                        Text("Cursor").tag("cursor")
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 180)
                    .onChange(of: sourceFilter) { _ in
                        Task { await applySourceFilter() }
                    }
                }
                .padding(8)
                .background(Color(nsColor: .controlBackgroundColor))

                Divider()

                // 会话列表
                List(filteredSessions, selection: $selectedSessionId) { session in
                    SessionRowView(session: session)
                        .tag(session.id)
                }
                .listStyle(.sidebar)
            }
            .frame(minWidth: 320, maxWidth: 400)

            Divider()

            // 右侧：会话详情
            if let sid = selectedSessionId,
               let session = filteredSessions.first(where: { $0.id == sid }) {
                StatisticsSessionDetail(session: session)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.system(size: 32))
                        .foregroundColor(.secondary)
                    Text("选择一个会话查看详情")
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    /// 根据搜索关键字过滤后的会话列表（数据已由 service 按来源过滤）
    private var filteredSessions: [SessionListItem] {
        if searchText.isEmpty {
            return sessions
        }
        return sessions.filter {
            $0.project.localizedCaseInsensitiveContains(searchText) ||
            ($0.cwd ?? "").localizedCaseInsensitiveContains(searchText)
        }
    }

    // MARK: - 数据加载

    /// 首次加载全部数据
    func loadAllData() async {
        isLoading = true
        let data = await StatisticsService.shared.loadAll()
        applyDataAndResetSelection(data)
        isLoading = false
    }

    /// 按 sourceFilter 重新加载过滤数据
    func applySourceFilter() async {
        let data = await StatisticsService.shared.loadFiltered(source: sourceFilter)
        applyDataAndResetSelection(data)
    }

    /// 将统计数据写入 @State，并清空选中会话（防止旧选中指向不存在的数据）
    private func applyDataAndResetSelection(_ data: AllStatistics) {
        self.allStats = data
        // 清空会话选择，避免选中的 ID 在新数据中不存在
        if let sid = selectedSessionId {
            let stillExists = data.sessions.contains { $0.id == sid }
            if !stillExists {
                selectedSessionId = nil
            }
        }
    }

    private func formatDateRange(_ range: DateRangeResponse) -> String {
        "\(formatShortDate(range.start)) ~ \(formatShortDate(range.end))"
    }

    private func formatShortDate(_ isoDate: String) -> String {
        if isoDate.count >= 10 {
            let s = isoDate.index(isoDate.startIndex, offsetBy: 5)
            let e = isoDate.index(isoDate.startIndex, offsetBy: 10)
            return String(isoDate[s..<e])
        }
        return isoDate
    }
}

// MARK: - 统计卡片

/// 统计卡片子视图
struct StatCard: View {
    let title: String
    let value: String
    let subtitle: String
    let icon: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: icon).foregroundColor(color)
                Text(title).font(.system(size: 11)).foregroundColor(.secondary)
            }
            Text(value).font(.system(size: 24, weight: .bold, design: .rounded))
            Text(subtitle).font(.system(size: 10)).foregroundColor(.secondary).lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(color.opacity(0.08))
        .cornerRadius(8)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(color.opacity(0.2), lineWidth: 1))
    }
}

// MARK: - 会话列表行

/// 会话列表行视图
struct SessionRowView: View {
    let session: SessionListItem

    var body: some View {
        HStack(spacing: 10) {
            // 来源圆点
            Circle()
                .fill(session.source == "claude" ? Color.purple : Color.green)
                .frame(width: 8, height: 8)

            // 项目信息
            VStack(alignment: .leading, spacing: 2) {
                Text(session.project)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                if let cwd = session.cwd {
                    Text(cwd.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            Spacer()

            // 右侧统计
            VStack(alignment: .trailing, spacing: 2) {
                Text(formatDate(session.startTime))
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
                HStack(spacing: 6) {
                    if let s = session.skillCount, s > 0 {
                        Text("💡\(s)").font(.system(size: 10, design: .monospaced)).foregroundColor(.green)
                    }
                    if let m = session.mcpCount, m > 0 {
                        Text("🔗\(m)").font(.system(size: 10, design: .monospaced)).foregroundColor(.orange)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func formatDate(_ isoDate: String?) -> String {
        guard let d = isoDate, d.count >= 16 else { return "-" }
        let s = d.index(d.startIndex, offsetBy: 5)
        let e = d.index(d.startIndex, offsetBy: 16)
        return String(d[s..<e]).replacingOccurrences(of: "T", with: " ")
    }
}

// MARK: - 会话详情视图

/// 统计会话详情右侧面板
///
/// 展示选中会话的元信息和工具调用时间线。
struct StatisticsSessionDetail: View {
    let session: SessionListItem

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // 标题
                HStack {
                    Circle()
                        .fill(session.source == "claude" ? Color.purple : Color.green)
                        .frame(width: 10, height: 10)
                    Text(session.project)
                        .font(.system(size: 16, weight: .semibold))
                }

                // 元信息
                Group {
                    DetailRow(label: "来源", value: session.source == "claude" ? "Claude" : "Cursor")
                    if let cwd = session.cwd {
                        DetailRow(label: "工作目录", value: cwd.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                    }
                    DetailRow(label: "开始时间", value: session.startTime?.replacingOccurrences(of: "T", with: " ").replacingOccurrences(of: "Z", with: "") ?? "-")
                    DetailRow(label: "调用总数", value: "\(session.toolCallCount ?? 0)")
                    HStack(spacing: 12) {
                        Text("💡 Skill: \(session.skillCount ?? 0)").foregroundColor(.green)
                        Text("🔗 MCP: \(session.mcpCount ?? 0)").foregroundColor(.orange)
                    }
                    .font(.system(size: 12))
                }

                Divider()

                // 工具调用时间线
                Text("工具调用时间线")
                    .font(.system(size: 13, weight: .semibold))

                if let calls = session.toolCalls, !calls.isEmpty {
                    ForEach(calls) { call in
                        HStack(spacing: 10) {
                            // 类型图标
                            Text(call.type == "skill" ? "💡" : "🔗")
                                .font(.system(size: 12))

                            // 时间
                            Text(call.timestamp?.replacingOccurrences(of: "T", with: " ").replacingOccurrences(of: "Z", with: "").prefix(19) ?? "—")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(.secondary)
                                .frame(width: 140, alignment: .leading)

                            // 名称
                            Text(call.detail)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(call.type == "skill" ? .green : .orange)
                                .lineLimit(1)
                        }
                        .padding(.vertical, 3)
                    }
                } else {
                    Text("无 Skill/MCP 调用")
                        .foregroundColor(.secondary)
                        .font(.system(size: 12))
                }
            }
            .padding(20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

/// 详情行（标签 + 值）
struct DetailRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .top) {
            Text(label + ":")
                .font(.system(size: 12))
                .foregroundColor(.secondary)
                .frame(width: 70, alignment: .trailing)
            Text(value)
                .font(.system(size: 12, design: .monospaced))
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }
}
