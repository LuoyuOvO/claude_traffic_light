# 会话语音播报 Hooks 设计文档

- **日期**: 2026-06-16
- **状态**: 已批准（方案 A），待实现
- **作者**: brainstorming 会话产出
- **分支**: `feat/session-voice-notify`

---

## 1. 背景与目标

为 **Claude Code** 与 **Cursor** 两类 AI 编码会话新增语音播报能力，解放注意力：当 AI 在后台跑长任务时，用户无需一直盯屏。

### 用户原始需求

> 「新增一个 hooks，监听 cursor 和 claude code 的会话，会话执行任务完成需要语音通知我『我已经完成』；如果任务等待用户交互（如输入或选择），则播报内容。」

### 已确认的三个决策

| 决策点 | 选择 |
|---|---|
| 「等待交互」播报内容 | **智能播报 AI 的实际提问**（解析 transcript，播报 AI 在问什么 / 要选什么） |
| 播报引擎 | **macOS `say` 命令**（系统自带、零依赖、中文用 Tingting 语音） |
| 作用范围 | **全局所有项目**（配置到 `~/.claude` + `~/.cursor`，脚本放 `~/.claude/hooks/voice-notify/`） |

---

## 2. 现状调研结论

Claude Code 与 Cursor 是**两套独立的 hooks 系统**，需分别配置，但都满足「执行命令、stdin 喂 JSON、可拿到对话记录」的前提。

| 维度 | Claude Code | Cursor |
|---|---|---|
| 配置文件 | `~/.claude/settings.json` 的 `hooks` 字段 | `~/.cursor/hooks.json` |
| 结构 | `hooks.EventName[].hooks[].command` | `{version:1, hooks:{EventName:[{command:...}]}}` |
| 任务完成事件 | `Stop`（主 agent 回合结束）/ `SubagentStop` | `stop`（`status: completed/aborted/error`） |
| 等待交互事件 | `Notification`（含 `message`，覆盖**权限请求**与 **idle ≥ 60s**） | **无** Notification 类事件 |
| 能否读对话内容 | ✅ `transcript_path` 指向 `.jsonl` | ✅ 同样有 `transcript_path` |
| 成熟度 | 稳定 | **beta**，偶发不稳定 |

### 关键技术事实

1. 两类工具的 hook 均能通过 stdin JSON 拿到 `transcript_path`，指向 `.jsonl`（每行一个 JSON 的完整对话记录），可读取 AI 最后一条发言。
2. 「AI 提问/等你回答」在两类工具中本质上都是**一次回合结束**，故「等待交互」主要靠 `Stop`/`stop` 配合读取 transcript 判定；`Notification`（仅 Claude Code）是补充。
3. macOS `say -v Tingting "<文本>"` 可零依赖播报中文，支持 `-r`（语速）、`-v`（语音）。

---

## 3. 架构设计（方案 A：单一 Python 引擎）

```
┌─────────────────┐         ┌─────────────────┐
│  Claude Code    │         │     Cursor      │
│  3 个 hook 事件 │         │  1 个 hook 事件 │
└────────┬────────┘         └────────┬────────┘
         │ stdin=JSON                │ stdin=JSON
         ▼                           ▼
   ┌───────────────────────────────────────────┐
   │  ~/.claude/hooks/voice-notify/            │
   │  ┌─────────────────────────────────────┐  │
   │  │  dispatch.py  (核心引擎, python3)   │  │
   │  │  ① 读 config.json(开关/语音/语速)   │  │
   │  │  ② 按事件取文本:                    │  │
   │  │     notification → message          │  │
   │  │     pretool(AskUser) → 问题+选项    │  │
   │  │     stop → 解析 transcript          │  │
   │  │  ③ 防抖(同会话<3s跳过)              │  │
   │  │  ④ 异步 say 播报 + exit 0           │  │
   │  └─────────────────────────────────────┘  │
   │  config.json   state/   (防抖锁)          │
   └───────────────────────────────────────────┘
                     │
                     ▼
            macOS `say`(后台, Tingting 中文)
```

**核心思想**：一个引擎、两类入口、共享 transcript 解析逻辑。

**为什么是 Python**：jsonl 嵌套解析 + 启发式判断 + 文本摘要用 bash/jq 极笨拙；python3 在 macOS 开箱即用（`/usr/bin/python3`）。已否决「纯 bash+jq」（方案 B，可读性差）与「每事件独立脚本」（方案 C，逻辑重复）。

---

## 4. 事件 → 播报 映射（核心）

| 需求场景 | Claude Code 事件 | Cursor 事件 | 文本来源 |
|---|---|---|---|
| **任务完成** → "我已经完成" | `Stop` | `stop` | 读 transcript 最后 assistant 文本，判定**非提问** → 固定话术 |
| **AI 提问/等你输入**（纯文本提问） | `Stop` | `stop` | 同上，判定**是提问** → 播报提问摘要 |
| **AI 让你选择**（AskUserQuestion） | `PreToolUse` (matcher=`AskUserQuestion`) | `stop` 内判定¹ | `tool_input.questions` 结构化提取 |
| **权限请求 / idle 等待** | `Notification` | （无对应事件） | `message` 字段 |

> ¹ Cursor 没有 Notification / AskUserQuestion 专用事件，统一在 `stop` 里靠读 transcript 判定完成 vs 提问。

### ⚠️ 待实测的不确定项

`PreToolUse(AskUserQuestion)` 是否在「选择 UI 弹出前」触发。按官方文档「runs before processing the tool call」，而 AskUserQuestion 的 processing 就是渲染选择 UI，理论上应在 UI 弹出前——**但未实测**。

- 落地时先验证该时序。
- **若时序不对**：退化为「仅在 `Stop` 时读 transcript 统一判定」，放弃 `PreToolUse(AskUserQuestion)` 分支（AskUserQuestion 的提问内容会被 `Stop` 分支在用户选择后捕获，体验略降但功能不丢）。

---

## 5. 组件设计

### 5.1 `dispatch.py`（核心引擎，可执行）

**入口约定**：`dispatch.py <event>`，其中 `<event>` ∈ {`stop`, `notification`, `pretool`}。stdin 为 hook 注入的 JSON。

**核心流程**（伪代码）：

```python
def main():
    data = json.load(sys.stdin)           # 两类工具 stdin 都是 JSON
    event = sys.argv[1]                   # stop / notification / pretool
    cfg   = load_config()                 # 开关/语音/语速/勿扰时段

    # ① 总开关 / 勿扰时段 → 静默退出
    if not cfg.enabled or in_dnd_window(cfg):
        exit(0)

    # ② 按事件解析出要播报的文本
    text = resolve_text(event, data, cfg)
    if not text:
        exit(0)

    # ③ 防抖：同会话 < debounce_seconds 内重复 → 跳过
    session_id = data.get("session_id") or data.get("conversation_id")
    if is_duplicate(session_id, text, within=cfg.debounce_seconds):
        exit(0)

    # ④ 异步播报（先打断旧 say），立即返回
    speak_async(text, cfg)                # nohup say ... &
    exit(0)                               # ★ 绝不 exit 2
```

**`resolve_text` 分支**：

```python
def resolve_text(event, data, cfg):
    if event == "notification":
        return data.get("message")                          # Claude Code Notification

    if event == "pretool":                                  # PreToolUse(AskUserQuestion)
        return format_questions(data["tool_input"]["questions"])
        # → "需要你选择：<问题>。选项：A ...；B ..."

    if event == "stop":
        text = analyze_last_assistant(data.get("transcript_path"))
        if text is None:
            return "我已经完成"                              # 解析失败兜底
        if looks_like_question(text):
            return "需要你的输入：" + summarize(text, max_len=80)
        return "我已经完成"
    return None
```

**`analyze_last_assistant`**（transcript 解析，防御式）：

```python
def analyze_last_assistant(transcript_path):
    if not transcript_path or not os.path.exists(transcript_path):
        return None
    try:
        with open(transcript_path) as f:
            lines = f.readlines()[-50:]                     # 取末尾若干行
        # 倒序找最后一条 type==assistant
        for line in reversed(lines):
            obj = json.loads(line)
            if obj.get("type") == "assistant":
                content = obj.get("message", {}).get("content", [])
                # content 可能是 str 或 list[text/tool_use blocks]
                return extract_plain_text(content)          # 剥除代码块/工具调用
    except Exception:
        return None                                          # 任何异常 → 兜底
    return None
```

**`looks_like_question`**（启发式，诚实声明：非 100% 准确）：

```python
QUESTION_HINTS = ("？", "?", "请选择", "请确认", "请问", "是否",
                  "要不要", "你希望", "哪个", "选哪个", "选哪一个")

def looks_like_question(text):
    tail = text.strip()[-120:]                               # 只看末尾
    return any(h in tail for h in QUESTION_HINTS)
```

### 5.2 `config.json`

```json
{
  "enabled": true,
  "voice": "Tingting",
  "rate": 190,
  "interrupt": true,
  "dnd": { "enabled": false, "start": "22:00", "end": "08:00" },
  "debounce_seconds": 3,
  "stop_phrase": "我已经完成",
  "input_phrase": "需要你的输入："
}
```

### 5.3 防抖状态 `state/<session>.json`

```json
{ "text_hash": "<sha1 of text>", "ts": 1718500000.0 }
```

播报前检查：同 `session_id` 且 `text_hash` 相同且距上次 < `debounce_seconds` → 跳过。

---

## 6. 配置示例

### 6.1 Claude Code（`~/.claude/settings.json`，新增 `hooks` 段）

```json
{
  "hooks": {
    "Stop": [
      { "hooks": [{ "type": "command",
        "command": "/Users/luoyu/.claude/hooks/voice-notify/dispatch.py stop" }] }
    ],
    "Notification": [
      { "hooks": [{ "type": "command",
        "command": "/Users/luoyu/.claude/hooks/voice-notify/dispatch.py notification" }] }
    ],
    "PreToolUse": [
      { "matcher": "AskUserQuestion",
        "hooks": [{ "type": "command",
          "command": "/Users/luoyu/.claude/hooks/voice-notify/dispatch.py pretool" }] }
    ]
  }
}
```

### 6.2 Cursor（`~/.cursor/hooks.json`）

```json
{
  "version": 1,
  "hooks": {
    "stop": [
      { "command": "/Users/luoyu/.claude/hooks/voice-notify/dispatch.py stop" }
    ]
  }
}
```

> 用**绝对路径**（非 `~`），避免两类工具对 `~` 展开不一致。脚本需 `chmod +x dispatch.py`。

---

## 7. 关键约束与风险

| # | 约束/风险 | 应对 |
|---|---|---|
| 1 | Claude Code `Stop` 若 `exit 2` 会「阻止停止」让 Claude 继续跑 | 引擎用 try/except 兜底，**任何异常都 `exit 0`** |
| 2 | Cursor `stop` 的 `followup_message` 会触发循环（loop_limit 默认 5） | **不返回** `followup_message`，仅播报 |
| 3 | Cursor hooks 仍 beta，`stop` 偶发不触发 | 备选 `afterAgentResponse`（会每次回复都播报，更复杂，暂不采用） |
| 4 | transcript 格式依赖 Anthropic/Cursor 实现 | 防御式解析，失败即 fallback 固定话术，不报错 |
| 5 | 提问判定是启发式 | 可能误判；可接受（误判为完成顶多少一次提醒） |
| 6 | 隐私：播报会「念出」代码/敏感内容 | `config.enabled` 总开关 + 勿扰时段 |
| 7 | `say` 阻塞 | 全部异步后台执行，并先 `pkill say` 打断上一句 |
| 8 | 并发：同事件多 hook 并行 | 防抖靠 `state/<session>.json` 去重 |

---

## 8. 错误处理

- **解析失败**（transcript 不存在/为空/JSON 损坏）→ 返回 `None` → `stop` 事件播报兜底「我已经完成」。
- **`say` 不可用**（极端情况）→ 静默失败，不影响会话。
- **任何未捕获异常** → `try/except` 包裹 `main()`，统一 `exit 0`，绝不让 hook 报错阻断会话。
- **超时**：`say` 后台执行不阻塞 hook；dispatch.py 自身应在 1s 内返回（仅解析 + 派发）。

---

## 9. 测试策略

### 单元测试（`tests/`）

- `analyze_last_assistant`：喂模拟 jsonl，断言提取最后 assistant 文本。
- `looks_like_question`：多组样例（提问/陈述/混合）断言。
- `summarize`：超长文本截断、代码块剥除。
- `format_questions`：AskUserQuestion tool_input 结构化提取。

### 手动验证

**Claude Code**：
1. 跑完一个任务 → 听到「我已经完成」。
2. 让 AI 反问 → 听到提问摘要。
3. 触发权限请求（如执行需批准的命令）→ 听到 Notification `message`。
4. 用 AskUserQuestion → **验证 PreToolUse 时序**（关键不确定项）。

**Cursor**：
1. 跑完任务 → 听到对应播报。
2. 让 AI 反问 → 听到提问。
3. 多次连续触发 → 验证防抖不刷屏。

### 边界用例

- transcript 不存在 / 为空 / 非法 JSON。
- 超长 assistant 文本（> 10k 字）。
- 勿扰时段内静默。
- `config.enabled = false` 静默。

---

## 10. 文件落点

```
~/.claude/hooks/voice-notify/
├── dispatch.py          # 核心引擎（可执行，python3）
├── config.json          # 配置
├── state/               # 防抖锁（运行时生成，不提交）
└── README.md            # 使用 / 排障说明
```

仓库内变更：
- 新增本 spec：`docs/superpowers/specs/2026-06-16-session-voice-notify-design.md`
- 后续实现计划：`docs/superpowers/plans/2026-06-16-session-voice-notify-plan.md`
- 可选：把脚本源码也存一份到仓库（如 `tools/voice-notify/`）便于版本管理与团队共享，再软链/拷贝到 `~/.claude/hooks/voice-notify/`。

---

## 11. 实施步骤（概要，详见 plan）

1. 创建 `~/.claude/hooks/voice-notify/` 目录结构。
2. 实现 `dispatch.py`（引擎）+ `config.json`（默认配置）。
3. 编写单元测试 + 模拟 jsonl fixtures。
4. `chmod +x dispatch.py`，本地手动验证各事件。
5. 实测 `PreToolUse(AskUserQuestion)` 时序，按结果保留/裁剪该分支。
6. 写入 `~/.claude/settings.json` 与 `~/.cursor/hooks.json`。
7. 端到端验证（Claude Code + Cursor）。
8. 写 README / 排障指南。

---

## 12. 待实测 / 后续可选

- **待实测**：PreToolUse(AskUserQuestion) 时序（见 §4）。
- **后续可选**：
  - 额外覆盖 `SubagentStop`（子 agent 完成播报，可能噪音过大，默认不开）。
  - 提问模式「只说固定话术」开关（隐私场景）。
  - 不同事件用不同语音/音调区分。