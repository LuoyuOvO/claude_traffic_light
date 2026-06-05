# Claude Traffic Light 🚦

macOS 原生桌面常驻工具，实时监控 Claude Code 会话状态。

## 功能

- 🟢 **IDLE** — 无任务时显示绿色
- 🔴 **RUNNING** — 执行任务时显示红色（呼吸动画）
- 🟡 **WAITING** — 等待输入时显示黄色（脉冲动画）
- 支持多个 Claude 会话，每个会话独立浮动指示条
- 指示条可自由拖拽，位置自动记忆
- 强制置顶，全屏应用也不遮挡
- 点击指示条查看会话详情
- 状态变化时推送系统通知
- 菜单栏图标提供全局操作入口
- 支持开机自启

## 系统要求

- macOS 13.0+ (Ventura)
- Xcode 15+

## 构建

```bash
cd ClaudeTrafficLight
swift build
```

## 运行

```bash
swift run
```

## 测试

```bash
swift test
```

## 技术栈

- Swift 5.9+ / SwiftUI / AppKit
- NSPanel（浮动窗口）
- 进程树监控（pgrep/ps/lsof）
- 零第三方依赖

## 工作原理

应用每 2 秒扫描系统中所有 `claude` 进程：

| 条件 | 状态 |
|------|------|
| 有活跃子进程 (node, bash...) | 🔴 RUNNING |
| 无子进程，CPU > 5% | 🔴 RUNNING |
| 无子进程，CPU ≈ 0 | 🟡 WAITING |
| 进程消失 | 移除指示条 |
