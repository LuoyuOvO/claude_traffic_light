# 会话语音播报 Hooks

监听 Claude Code 与 Cursor 的会话状态，在「任务完成」「等待输入/选择」「权限请求」时用 macOS `say` 语音播报。

## 快速开始

```bash
# 1. 部署引擎到 ~/.claude/hooks/voice-notify/
bash tools/voice-notify/install.sh

# 2. 跑测试
cd tools/voice-notify && python3 -m unittest tests.test_dispatch -v

# 3. 接入 hooks（见 docs/superpowers/specs/2026-06-16-session-voice-notify-design.md §6）
#    编辑 ~/.claude/settings.json（Stop / Notification / PreToolUse）与 ~/.cursor/hooks.json（stop）
```

## 配置（~/.claude/hooks/voice-notify/config.json）

| 字段 | 说明 |
|---|---|
| `enabled` | 总开关 |
| `voice` | macOS 语音名（中文用 Tingting） |
| `rate` | 语速 |
| `interrupt` | 新播报是否打断旧播报 |
| `dnd` | 勿扰时段（跨午夜支持） |
| `debounce_seconds` | 同会话同文本去重窗口 |
| `stop_phrase` / `input_phrase` | 完成话术 / 等待输入话术前缀 |

## 播报规则

| 场景 | 文本 |
|---|---|
| 任务完成 | `stop_phrase`（默认「我已经完成」） |
| AI 提问/等你输入 | `input_phrase` + AI 末段提问摘要 |
| AI 让你选择（AskUserQuestion） | 「需要你选择：…选项：…」 |
| 权限请求 / idle ≥60s | 直接播报 Notification 的 message |

## 排障

- 听不到声音：终端跑 `say -v Tingting test` 确认系统语音可用；检查 `config.enabled` 与勿扰时段。
- Cursor 不播报：Cursor hooks 是 beta，查 Settings→Hooks 与 Output→Hooks 通道；`stop` 偶发不触发属已知限制。
- 会话被卡住：不可能——引擎任何异常都 `exit 0`；若仍异常，临时把对应 hooks 配置移除即可恢复。
- 想完全关闭：`config.json` 设 `"enabled": false`，或移除 hooks 配置。

## 手动验证清单

- [ ] Claude Code：任务完成 → 听到「我已经完成」
- [ ] Claude Code：AI 反问 → 听到「需要你的输入：…」
- [ ] Claude Code：权限请求 → 听到 Notification message
- [ ] Claude Code：AskUserQuestion → PreToolUse 时序已实测（见验证记录）
- [ ] Cursor：任务完成 → 听到播报
- [ ] 坏输入 / 空 transcript → 不崩、`exit=0`
- [ ] 防抖：连续同事件 → 不刷屏

## 验证记录

- 单元测试：42/42 通过（`python3 -m unittest tests.test_dispatch -v`）。
- 冒烟测试：completion / question / 坏输入 / 空 stdin 路径均 `exit=0` 无 Traceback。
- 配置合并：~/.claude/settings.json（Stop/Notification/PreToolUse，保留 MemPalace+GitNexus）与 ~/.cursor/hooks.json（stop）已接入，JSON 校验通过，已备份为 `*.bak.voice-notify`。
- **端到端验证（待用户）**：hooks 在会话启动时快照，需在新会话或 `/hooks` review 后生效；请在 Claude Code / Cursor 中按上方「手动验证清单」实测，重点确认 PreToolUse(AskUserQuestion) 是否在选择 UI 弹出前播报——若时序不符，移除 PreToolUse(AskUserQuestion) 段，退化为仅 Stop 统一判定。
