# anatomy.md

> Auto-maintained by OpenWolf. Last scanned: 2026-06-05T09:50:24.260Z
> Files: 20 tracked | Anatomy hits: 0 | Misses: 0

## ClaudeTrafficLight/

- `.gitignore` — Git ignore rules (~27 tok)
- `Package.swift` — swift-tools-version: 5.9 (~131 tok)
- `README.md` — Project documentation (~180 tok)

## ClaudeTrafficLight/ClaudeTrafficLight/

- `Info.plist` (~186 tok)

## ClaudeTrafficLight/ClaudeTrafficLight/App/

- `AppDelegate.swift` — / 应用生命周期代理 (~1904 tok)
- `ClaudeTrafficLightApp.swift` — / 应用入口 (~90 tok)

## ClaudeTrafficLight/ClaudeTrafficLight/Models/

- `ClaudeSession.swift` — / Claude 会话数据模型 (~436 tok)
- `SessionStatus.swift` — / Claude 会话状态枚举 (~371 tok)

## ClaudeTrafficLight/ClaudeTrafficLight/Services/

- `ProcessMonitor.swift` — / Claude 进程扫描原始数据 (~1741 tok)
- `SessionManager.swift` — / 会话状态变化事件 (~1972 tok)

## ClaudeTrafficLight/ClaudeTrafficLight/Utils/

- `Constants.swift` — / 全局常量定义 (~333 tok)
- `PositionStore.swift` — / 指示条位置持久化工具 (~665 tok)
- `ShellExecutor.swift` — / Shell 命令执行器 (~319 tok)

## ClaudeTrafficLight/ClaudeTrafficLight/Views/

- `IndicatorBarPanel.swift` — / 浮动指示条窗口 (~1430 tok)
- `IndicatorBarView.swift` — / 状态指示条 SwiftUI 视图 (~711 tok)
- `SessionDetailView.swift` — / 会话详情 Popover 内容 (~1041 tok)
- `StatusBarIcon.swift` — / 菜单栏图标管理器 (~1254 tok)

## ClaudeTrafficLight/ClaudeTrafficLightTests/

- `ProcessMonitorTests.swift` — Class: ProcessMonitorTests (~495 tok)
- `SessionManagerTests.swift` — Class: SessionManagerTests (~1328 tok)
- `ShellExecutorTests.swift` — Class: ShellExecutorTests (~185 tok)
