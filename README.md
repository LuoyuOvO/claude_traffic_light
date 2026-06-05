# 🚦 Claude Traffic Light

> macOS 菜单栏应用，实时监控所有 Claude Code 会话的运行状态。

![Platform](https://img.shields.io/badge/platform-macOS%2013%2B-blue)
![Swift](https://img.shields.io/badge/Swift-5.9-orange)
![License](https://img.shields.io/badge/license-MIT-green)

## 功能概览

Claude Traffic Light 在 macOS 菜单栏中显示一个交通灯图标，并通过**浮动指示条**实时展示每个 Claude Code 会话的状态：

| 指示灯 | 状态 | 含义 |
|--------|------|------|
| 🔴 红灯 | RUNNING | Claude 正在推理生成中 |
| 🟢 绿灯 | WAITING | 等待用户输入，空闲中 |

## 核心功能

### 浮动指示条

- 每检测到一个新的 Claude Code 会话，自动在屏幕右侧创建浮动指示条
- 指示条显示**会话名称（含 PID）**和**实时状态灯**
- 红灯带脉冲动画表示正在推理，绿灯稳定表示等待输入
- 支持**自由拖拽**定位，位置自动保存、重启恢复
- 始终浮动在所有窗口之上，跨 Space 可见

### Popover 详情面板

点击指示条弹出详情面板，展示：

- **状态** — 当前运行/等待状态
- **工作目录** — 可点击打开 Finder
- **运行时长** — 实时每秒刷新
- **CPU 使用率** — 实时每秒刷新
- **PID / 子进程列表**
- **「切换到窗口」** — 一键激活 Claude 所在的终端/IDE 窗口
- **「隐藏指示条」** — 隐藏当前指示条

### 菜单栏图标

系统菜单栏显示交通灯图标 `🚦`，下拉菜单包含：

- 会话总数 / 运行中 / 等待中的统计
- **全部显示** / **全部隐藏** 指示条
- **开机自启** 开关
- 退出应用

### 状态判定逻辑

通过 2 秒周期的进程扫描，结合以下信息判定会话状态：

1. **进程 stat 字段** — `R/R+`（Running）→ 红灯
2. **CPU 使用率** — `S/S+`（Sleeping）但 CPU > 3% → 红灯（推理中的 I/O 等待）
3. **CPU 低于阈值** — `S/S+` 且 CPU ≤ 3% → 绿灯（真正空闲）
4. **防抖机制** — 状态切换需连续 2 个扫描周期确认，避免 UI 闪烁

### 系统通知

- **任务完成** ✅ — 会话从 RUNNING 变为 IDLE 时发送通知
- 不对 WAITING 状态发送通知，避免打扰

## 项目结构

```
ClaudeTrafficLight/
├── ClaudeTrafficLight/
│   ├── App/
│   │   ├── ClaudeTrafficLightApp.swift   # 应用入口（@main）
│   │   └── AppDelegate.swift             # 生命周期代理，全局协调器
│   ├── Models/
│   │   ├── ClaudeSession.swift           # 会话数据模型
│   │   └── SessionStatus.swift           # 状态枚举（灯色、动画）
│   ├── Services/
│   │   ├── ProcessMonitor.swift          # 进程扫描器（ps/lsof）
│   │   └── SessionManager.swift          # 会话管理 + 防抖状态机
│   ├── Views/
│   │   ├── IndicatorBarView.swift        # SwiftUI 指示条视图
│   │   ├── IndicatorBarPanel.swift       # NSPanel 浮动窗口容器
│   │   ├── SessionDetailView.swift       # Popover 详情面板
│   │   └── StatusBarIcon.swift           # 菜单栏图标 + 菜单
│   ├── Utils/
│   │   ├── Constants.swift               # 全局常量（阈值、尺寸、动画）
│   │   ├── PositionStore.swift           # 窗口位置持久化（UserDefaults）
│   │   └── ShellExecutor.swift           # Shell 命令执行器
│   └── Info.plist
├── ClaudeTrafficLightTests/              # 单元测试
└── Package.swift                         # SPM 配置
```

## 数据流

```
ProcessMonitor (每2秒扫描)
  │  ps -eo pid,comm → 查找 claude 进程
  │  ps -o stat= / %cpu= → 采集状态和 CPU
  │  lsof -Fn | awk cwd → 获取工作目录
  │  ps -eo ppid,pid,comm → 查找子进程
  ▼
SessionManager (防抖状态机)
  │  determineStatus() → 红/绿灯判定
  │  checkStatusChange() → 连续2次确认才切换
  │  extractSessionName() → claude-{目录名} ({PID})
  ▼
AppDelegate (全局协调)
  │  新增会话 → 创建 IndicatorBarPanel
  │  状态变化 → 更新面板 + 发通知
  │  移除会话 → 销毁面板
  ▼
UI 层
  ├── IndicatorBarPanel (浮动指示条)
  ├── SessionDetailView (Popover 详情)
  └── StatusBarIcon (菜单栏统计)
```

## 安装

### 方式一：下载 DMG

1. 从 [Releases](https://github.com/LuoyuOvO/claude_traffic_light/releases) 下载最新 `ClaudeTrafficLight.dmg`
2. 双击打开 DMG
3. 将 `ClaudeTrafficLight.app` 拖到 `Applications` 文件夹
4. 首次打开：右键点击 → **打开**（绕过 Gatekeeper）

### 方式二：从源码构建

```bash
git clone https://github.com/LuoyuOvO/claude_traffic_light.git
cd claude_traffic_light/ClaudeTrafficLight

# 编译 Release 版本
swift build -c release

# 打包为 .app（需要执行打包脚本或手动创建 bundle）
```

## 配置项

| 参数 | 默认值 | 说明 |
|------|--------|------|
| 进程扫描间隔 | 2.0 秒 | 多久扫描一次 claude 进程 |
| RUNNING CPU 阈值 | 3.0% | Sleeping 进程 CPU 超过此值判定为 RUNNING |
| 状态防抖次数 | 2 次 | 连续 N 个扫描周期确认才切换状态 |
| 指示条高度 | 32 pt | 浮动指示条高度 |
| 指示条间距 | 8 pt | 多个指示条之间的间距 |

## 系统要求

- macOS 13.0 (Ventura) 及以上
- 已安装并运行 Claude Code CLI

## License

MIT
