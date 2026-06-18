# 会话语音播报 Hooks 实现计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 实现一个 Python 引擎 `dispatch.py`，在 Claude Code / Cursor 会话「任务完成」与「等待交互」时用 macOS `say` 语音播报，全局覆盖所有项目。

**Architecture:** 单一 Python 引擎 `dispatch.py`（纯函数 + main 入口），Claude Code 与 Cursor 的 hooks 配置各自指向它并传事件参数（`stop` / `notification` / `pretool`）。引擎读取 stdin JSON → 按 `transcript_path` 解析 AI 最后发言 → 启发式判定完成/提问 → 异步 `say` 播报 → `exit 0`（绝不阻断会话）。源码存仓库 `tools/voice-notify/`，`install.sh` 部署到 `~/.claude/hooks/voice-notify/`。

**Tech Stack:** Python 3（标准库 only：`json/os/sys/time/re/hashlib/subprocess`）、macOS `say`、unittest。

---

## 文件结构

仓库内（版本管理）：
- `tools/voice-notify/dispatch.py` — 核心引擎（模块级纯函数 + `main()` 入口，既可执行也可被 import 测试）
- `tools/voice-notify/config.json` — 默认配置
- `tools/voice-notify/install.sh` — 部署脚本（拷贝到 `~/.claude/hooks/voice-notify/`、`chmod +x`、提示写入 hooks 配置）
- `tools/voice-notify/README.md` — 使用 / 排障 / 手动验证清单
- `tools/voice-notify/tests/__init__.py` — 测试包标记
- `tools/voice-notify/tests/test_dispatch.py` — 单元测试
- `tools/voice-notify/tests/fixtures/*.jsonl` — 模拟 transcript

部署目标（运行时，不提交）：
- `~/.claude/hooks/voice-notify/{dispatch.py,config.json,state/}`
- `~/.claude/settings.json`（新增 `hooks` 段）
- `~/.cursor/hooks.json`（新增 `stop`）

---

## Task 1: 项目骨架与默认配置

**Files:**
- Create: `tools/voice-notify/dispatch.py`
- Create: `tools/voice-notify/config.json`
- Create: `tools/voice-notify/tests/__init__.py`
- Create: `tools/voice-notify/tests/test_dispatch.py`

- [ ] **Step 1: 创建 dispatch.py 骨架（含 shebang、DEFAULT_CONFIG、load_config）**

`tools/voice-notify/dispatch.py`:
```python
#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""会话语音播报 hooks 核心引擎。

Claude Code / Cursor 的 hook 事件触发本脚本，按事件类型解析出要播报的
文本，再用 macOS `say` 异步播报。任何异常都静默 exit 0，绝不阻断会话。
"""

import json
import os
import sys

# 脚本所在目录（部署后为 ~/.claude/hooks/voice-notify/）
_BASE_DIR = os.path.dirname(os.path.abspath(__file__))
CONFIG_PATH = os.path.join(_BASE_DIR, "config.json")
STATE_DIR = os.path.join(_BASE_DIR, "state")

# 默认配置：缺失字段会被用户 config.json 覆盖
DEFAULT_CONFIG = {
    "enabled": True,          # 总开关
    "voice": "Tingting",      # macOS 中文语音
    "rate": 190,              # 语速（words-per-minute）
    "interrupt": True,        # 新播报打断旧播报
    "dnd": {"enabled": False, "start": "22:00", "end": "08:00"},  # 勿扰时段
    "debounce_seconds": 3,    # 同会话同文本去重窗口
    "stop_phrase": "我已经完成",
    "input_phrase": "需要你的输入：",
}


def load_config():
    """加载配置；用户 config.json 覆盖默认值，读取失败则用默认值。"""
    cfg = dict(DEFAULT_CONFIG)
    try:
        with open(CONFIG_PATH, "r", encoding="utf-8") as f:
            user_cfg = json.load(f)
        cfg.update(user_cfg)
    except Exception:
        # 配置缺失或损坏，静默用默认值
        pass
    return cfg
```

`tools/voice-notify/config.json`:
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

`tools/voice-notify/tests/__init__.py`:
```python
# 测试包标记，内容留空
```

- [ ] **Step 2: 写 load_config 的失败测试**

`tools/voice-notify/tests/test_dispatch.py`:
```python
# -*- coding: utf-8 -*-
"""dispatch.py 单元测试。运行：cd tools/voice-notify && python3 -m unittest tests.test_dispatch -v"""

import json
import os
import sys
import tempfile
import unittest

# 让测试能 import 同级目录的 dispatch
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import dispatch


class TestLoadConfig(unittest.TestCase):
    """load_config：默认值 + 用户覆盖 + 读取失败兜底。"""

    def test_returns_defaults_when_no_override(self):
        # 临时把 CONFIG_PATH 指向不存在的文件
        with tempfile.TemporaryDirectory() as d:
            dispatch.CONFIG_PATH = os.path.join(d, "missing.json")
            cfg = dispatch.load_config()
            self.assertEqual(cfg["voice"], "Tingting")
            self.assertTrue(cfg["enabled"])
            self.assertEqual(cfg["stop_phrase"], "我已经完成")

    def test_user_config_overrides_defaults(self):
        with tempfile.TemporaryDirectory() as d:
            path = os.path.join(d, "config.json")
            with open(path, "w", encoding="utf-8") as f:
                json.dump({"voice": "Sinji", "rate": 220}, f)
            dispatch.CONFIG_PATH = path
            cfg = dispatch.load_config()
            self.assertEqual(cfg["voice"], "Sinji")
            self.assertEqual(cfg["rate"], 220)
            # 未覆盖字段保留默认
            self.assertEqual(cfg["stop_phrase"], "我已经完成")


if __name__ == "__main__":
    unittest.main()
```

- [ ] **Step 3: 运行测试验证通过**

Run: `cd tools/voice-notify && python3 -m unittest tests.test_dispatch -v`
Expected: `OK`（2 个 TestLoadConfig 用例通过）

- [ ] **Step 4: 提交**

```bash
git add tools/voice-notify/dispatch.py tools/voice-notify/config.json tools/voice-notify/tests/__init__.py tools/voice-notify/tests/test_dispatch.py
git commit -m "feat(voice-notify): 项目骨架与默认配置加载

Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

## Task 2: extract_plain_text（剥除代码块/工具调用）

**Files:**
- Modify: `tools/voice-notify/dispatch.py`（新增 `extract_plain_text` + `import re`）
- Test: `tools/voice-notify/tests/test_dispatch.py`

- [ ] **Step 1: 在 dispatch.py 顶部 import 区加 `import re`**

将 `import json` / `import os` / `import sys` 那段替换为：
```python
import json
import os
import re
import sys
```

- [ ] **Step 2: 写失败测试**

在 `test_dispatch.py` 末尾（`if __name__` 之前）追加：
```python
class TestExtractPlainText(unittest.TestCase):
    """extract_plain_text：从 content 提取纯文本，剥除代码块与工具调用。"""

    def test_string_content(self):
        self.assertEqual(dispatch.extract_plain_text("hello"), "hello")

    def test_list_text_blocks(self):
        content = [{"type": "text", "text": "第一段"}, {"type": "text", "text": "第二段"}]
        self.assertEqual(dispatch.extract_plain_text(content), "第一段\n第二段")

    def test_ignores_tool_use_blocks(self):
        content = [
            {"type": "text", "text": "我来执行"},
            {"type": "tool_use", "name": "Bash", "input": {}},
        ]
        self.assertEqual(dispatch.extract_plain_text(content), "我来执行")

    def test_strips_code_fences(self):
        content = [{"type": "text", "text": "代码如下：\n```python\nprint(1)\n```\n完成"}]
        self.assertEqual(dispatch.extract_plain_text(content), "代码如下：\n完成")

    def test_strips_inline_code(self):
        content = [{"type": "text", "text": "用 `say` 命令"}]
        self.assertEqual(dispatch.extract_plain_text(content), "用  命令")

    def test_empty(self):
        self.assertEqual(dispatch.extract_plain_text([]), "")
        self.assertEqual(dispatch.extract_plain_text(None), "")
```

- [ ] **Step 3: 运行测试验证失败**

Run: `cd tools/voice-notify && python3 -m unittest tests.test_dispatch.TestExtractPlainText -v`
Expected: FAIL（`AttributeError: module 'dispatch' has no attribute 'extract_plain_text'`）

- [ ] **Step 4: 实现 extract_plain_text**

在 `dispatch.py` 的 `load_config` 函数之后追加：
```python
def extract_plain_text(content):
    """从 message.content 提取纯文本，剥除 ```代码块```、行内 `code` 与工具调用块。

    content 可能是 str，也可能是 block 列表（含 type=text/tool_use/tool_result 等）。
    """
    # 字符串内容直接用
    if isinstance(content, str):
        text = content
    elif isinstance(content, list):
        parts = []
        for block in content:
            if isinstance(block, dict):
                # 仅保留 text block，忽略 tool_use / tool_result
                if block.get("type") == "text":
                    parts.append(block.get("text", ""))
            elif isinstance(block, str):
                parts.append(block)
        text = "\n".join(parts)
    else:
        return ""
    # 剥除三引号代码块
    text = re.sub(r"```[\s\S]*?```", "", text)
    # 剥除行内代码
    text = re.sub(r"`[^`]*`", "", text)
    return text.strip()
```

- [ ] **Step 5: 运行测试验证通过**

Run: `cd tools/voice-notify && python3 -m unittest tests.test_dispatch.TestExtractPlainText -v`
Expected: `OK`（6 个用例通过）

- [ ] **Step 6: 提交**

```bash
git add tools/voice-notify/dispatch.py tools/voice-notify/tests/test_dispatch.py
git commit -m "feat(voice-notify): extract_plain_text 提取纯文本并剥除代码块

Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

## Task 3: analyze_last_assistant（解析 transcript）

**Files:**
- Modify: `tools/voice-notify/dispatch.py`（新增 `analyze_last_assistant`）
- Create: `tools/voice-notify/tests/fixtures/transcript_question.jsonl`
- Create: `tools/voice-notify/tests/fixtures/transcript_completed.jsonl`
- Create: `tools/voice-notify/tests/fixtures/transcript_empty.jsonl`
- Test: `tools/voice-notify/tests/test_dispatch.py`

- [ ] **Step 1: 创建 fixture 文件**

`tools/voice-notify/tests/fixtures/transcript_completed.jsonl`（最后一条 assistant 为陈述）:
```jsonl
{"type":"user","message":{"role":"user","content":"改好登录页"}}
{"type":"assistant","message":{"role":"assistant","content":[{"type":"text","text":"好的，我来改。"}]}}
{"type":"assistant","message":{"role":"assistant","content":[{"type":"text","text":"已完成登录页修改，按钮已居中。"}]}}
```

`tools/voice-notify/tests/fixtures/transcript_question.jsonl`（最后一条 assistant 为提问）:
```jsonl
{"type":"user","message":{"role":"user","content":"加个暗色模式"}}
{"type":"assistant","message":{"role":"assistant","content":[{"type":"text","text":"好的。"}]}}
{"type":"assistant","message":{"role":"assistant","content":[{"type":"text","text":"你希望暗色模式的默认主题用哪个？石墨黑还是深空灰？"}]}}
```

`tools/voice-notify/tests/fixtures/transcript_empty.jsonl`（空文件）:
```jsonl
```
（文件为空，无内容）

- [ ] **Step 2: 写失败测试**

在 `test_dispatch.py` 追加：
```python
class TestAnalyzeLastAssistant(unittest.TestCase):
    """analyze_last_assistant：读取 transcript，返回最后 assistant 纯文本。"""

    FIXTURES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures")

    def test_question_fixture(self):
        path = os.path.join(self.FIXTURES, "transcript_question.jsonl")
        text = dispatch.analyze_last_assistant(path)
        self.assertIsNotNone(text)
        self.assertIn("暗色模式", text)

    def test_completed_fixture(self):
        path = os.path.join(self.FIXTURES, "transcript_completed.jsonl")
        text = dispatch.analyze_last_assistant(path)
        self.assertIsNotNone(text)
        self.assertIn("已完成", text)

    def test_empty_fixture_returns_none(self):
        path = os.path.join(self.FIXTURES, "transcript_empty.jsonl")
        self.assertIsNone(dispatch.analyze_last_assistant(path))

    def test_missing_file_returns_none(self):
        self.assertIsNone(dispatch.analyze_last_assistant("/no/such/file.jsonl"))

    def test_none_path_returns_none(self):
        self.assertIsNone(dispatch.analyze_last_assistant(None))
```

- [ ] **Step 3: 运行测试验证失败**

Run: `cd tools/voice-notify && python3 -m unittest tests.test_dispatch.TestAnalyzeLastAssistant -v`
Expected: FAIL（`AttributeError: module 'dispatch' has no attribute 'analyze_last_assistant'`）

- [ ] **Step 4: 实现 analyze_last_assistant**

在 `dispatch.py` 的 `extract_plain_text` 之后追加：
```python
def analyze_last_assistant(transcript_path, tail_lines=50):
    """读取 transcript jsonl，返回最后一条 assistant 消息的纯文本。

    transcript 是每行一个 JSON 的对话记录。倒序扫描末尾 tail_lines 行，
    取首个 type==assistant 且含可读文本的条目。任何异常返回 None（兜底）。
    """
    if not transcript_path or not os.path.exists(transcript_path):
        return None
    try:
        with open(transcript_path, "r", encoding="utf-8") as f:
            lines = f.readlines()[-tail_lines:]
    except Exception:
        return None
    # 倒序找最后一条 assistant 消息
    for line in reversed(lines):
        line = line.strip()
        if not line:
            continue
        try:
            obj = json.loads(line)
        except Exception:
            continue
        if obj.get("type") == "assistant":
            content = obj.get("message", {}).get("content", [])
            text = extract_plain_text(content)
            if text:
                return text
    return None
```

- [ ] **Step 5: 运行测试验证通过**

Run: `cd tools/voice-notify && python3 -m unittest tests.test_dispatch.TestAnalyzeLastAssistant -v`
Expected: `OK`（5 个用例通过）

- [ ] **Step 6: 提交**

```bash
git add tools/voice-notify/dispatch.py tools/voice-notify/tests/test_dispatch.py tools/voice-notify/tests/fixtures/
git commit -m "feat(voice-notify): analyze_last_assistant 解析 transcript 末尾发言

Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

## Task 4: looks_like_question（启发式提问判定）

**Files:**
- Modify: `tools/voice-notify/dispatch.py`（新增 `QUESTION_HINTS` + `looks_like_question`）
- Test: `tools/voice-notify/tests/test_dispatch.py`

- [ ] **Step 1: 写失败测试**

在 `test_dispatch.py` 追加：
```python
class TestLooksLikeQuestion(unittest.TestCase):
    """looks_like_question：启发式判断文本末尾是否在提问。"""

    def test_chinese_question_mark(self):
        self.assertTrue(dispatch.looks_like_question("你选哪个方案？"))

    def test_question_hint_words(self):
        self.assertTrue(dispatch.looks_like_question("请确认是否继续执行"))
        self.assertTrue(dispatch.looks_like_question("要不要我顺便加上日志"))
        self.assertTrue(dispatch.looks_like_question("你希望用哪种风格"))

    def test_plain_statement(self):
        self.assertFalse(dispatch.looks_like_question("已完成登录页修改，按钮已居中。"))
        self.assertFalse(dispatch.looks_like_question("代码已提交。"))

    def test_hint_only_at_tail(self):
        # 提问词在开头、末尾是陈述 → 不算提问
        self.assertFalse(dispatch.looks_like_question("请问这个词" + "。" * 250 + "不过算了，已完成。"))

    def test_empty(self):
        self.assertFalse(dispatch.looks_like_question(""))
        self.assertFalse(dispatch.looks_like_question(None))
```

- [ ] **Step 2: 运行测试验证失败**

Run: `cd tools/voice-notify && python3 -m unittest tests.test_dispatch.TestLooksLikeQuestion -v`
Expected: FAIL（`AttributeError`）

- [ ] **Step 3: 实现 QUESTION_HINTS + looks_like_question**

在 `dispatch.py` 的 `DEFAULT_CONFIG` 之后、`load_config` 之前插入：
```python
# 提问/等待交互的启发式关键词（命中其一即视为提问）
QUESTION_HINTS = (
    "？", "?", "请选择", "请确认", "请问", "是否",
    "要不要", "你希望", "哪个", "选哪个", "选哪一个",
)
```

在 `analyze_last_assistant` 之后追加：
```python
def looks_like_question(text):
    """启发式判断文本是否在提问/等待交互。

    只检查末尾 200 字符（提问通常落在结尾）。诚实声明：非 100% 准确，
    误判为「提问」顶多多播报一次，误判为「完成」顶多少一次提醒，可接受。
    """
    if not text:
        return False
    tail = text[-200:]
    return any(hint in tail for hint in QUESTION_HINTS)
```

- [ ] **Step 4: 运行测试验证通过**

Run: `cd tools/voice-notify && python3 -m unittest tests.test_dispatch.TestLooksLikeQuestion -v`
Expected: `OK`（5 个用例通过）

- [ ] **Step 5: 提交**

```bash
git add tools/voice-notify/dispatch.py tools/voice-notify/tests/test_dispatch.py
git commit -m "feat(voice-notify): looks_like_question 启发式提问判定

Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

## Task 5: summarize（末段截断摘要）

**Files:**
- Modify: `tools/voice-notify/dispatch.py`（新增 `summarize`）
- Test: `tools/voice-notify/tests/test_dispatch.py`

- [ ] **Step 1: 写失败测试**

在 `test_dispatch.py` 追加：
```python
class TestSummarize(unittest.TestCase):
    """summarize：取末段、压缩空白、截断到 max_len。"""

    def test_takes_last_segment(self):
        text = "第一行废话。\n第二行废话。\n你希望用哪个方案？"
        self.assertIn("你希望用哪个方案", dispatch.summarize(text, 80))

    def test_truncates_long_text(self):
        text = "前缀" + "长" * 200 + "你选哪个？"
        out = dispatch.summarize(text, 80)
        self.assertLessEqual(len(out), 80)

    def test_collapses_whitespace(self):
        text = "请   确认\n   是否   继续"
        out = dispatch.summarize(text, 80)
        self.assertNotIn("\n", out)
        self.assertNotIn("  ", out)

    def test_empty(self):
        self.assertEqual(dispatch.summarize(""), "")
```

- [ ] **Step 2: 运行测试验证失败**

Run: `cd tools/voice-notify && python3 -m unittest tests.test_dispatch.TestSummarize -v`
Expected: FAIL（`AttributeError`）

- [ ] **Step 3: 实现 summarize**

在 `looks_like_question` 之后追加：
```python
def summarize(text, max_len=80):
    """把长文本压缩成可播报的短摘要：取最后一个非空段、合并空白、截断到末尾 max_len 字。"""
    if not text:
        return ""
    # 取最后一个非空段（提问通常在末尾）
    segments = [s.strip() for s in text.split("\n") if s.strip()]
    seg = segments[-1] if segments else text
    # 合并多余空白
    seg = re.sub(r"\s+", " ", seg)
    # 截断到末尾 max_len 字（提问词常落在末尾）
    if len(seg) > max_len:
        seg = seg[-max_len:]
    return seg
```

- [ ] **Step 4: 运行测试验证通过**

Run: `cd tools/voice-notify && python3 -m unittest tests.test_dispatch.TestSummarize -v`
Expected: `OK`（4 个用例通过）

- [ ] **Step 5: 提交**

```bash
git add tools/voice-notify/dispatch.py tools/voice-notify/tests/test_dispatch.py
git commit -m "feat(voice-notify): summarize 末段截断摘要

Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

## Task 6: format_questions（AskUserQuestion 结构化提取）

**Files:**
- Modify: `tools/voice-notify/dispatch.py`（新增 `format_questions`）
- Test: `tools/voice-notify/tests/test_dispatch.py`

- [ ] **Step 1: 写失败测试**

在 `test_dispatch.py` 追加：
```python
class TestFormatQuestions(unittest.TestCase):
    """format_questions：把 AskUserQuestion 的 questions 转成播报文本。"""

    def test_single_question_with_options(self):
        questions = [{
            "question": "用哪种暗色主题？",
            "options": [{"label": "石墨黑"}, {"label": "深空灰"}],
        }]
        out = dispatch.format_questions(questions)
        self.assertIn("需要你选择", out)
        self.assertIn("用哪种暗色主题", out)
        self.assertIn("石墨黑", out)
        self.assertIn("深空灰", out)

    def test_empty_questions(self):
        self.assertEqual(dispatch.format_questions([]), "")
        self.assertEqual(dispatch.format_questions(None), "")

    def test_truncates_to_four_options(self):
        questions = [{
            "question": "选一个",
            "options": [{"label": "A"}, {"label": "B"}, {"label": "C"},
                        {"label": "D"}, {"label": "E"}],
        }]
        out = dispatch.format_questions(questions)
        self.assertIn("A", out)
        self.assertNotIn("E", out)  # 第5个被截断
```

- [ ] **Step 2: 运行测试验证失败**

Run: `cd tools/voice-notify && python3 -m unittest tests.test_dispatch.TestFormatQuestions -v`
Expected: FAIL（`AttributeError`）

- [ ] **Step 3: 实现 format_questions**

在 `summarize` 之后追加：
```python
def format_questions(questions):
    """把 AskUserQuestion 的 tool_input.questions 转成播报文本。

    只取第一个问题（避免播报过长），最多列 4 个选项标签。
    """
    if not questions:
        return ""
    q = questions[0]
    question = q.get("question", "") if isinstance(q, dict) else str(q)
    # 提取选项标签，最多 4 个
    opts = q.get("options", []) if isinstance(q, dict) else []
    labels = []
    for opt in opts[:4]:
        if isinstance(opt, dict):
            labels.append(opt.get("label", ""))
        else:
            labels.append(str(opt))
    text = "需要你选择：" + question
    opt_text = "、".join(l for l in labels if l)
    if opt_text:
        text += "。选项：" + opt_text
    return text
```

- [ ] **Step 4: 运行测试验证通过**

Run: `cd tools/voice-notify && python3 -m unittest tests.test_dispatch.TestFormatQuestions -v`
Expected: `OK`（3 个用例通过）

- [ ] **Step 5: 提交**

```bash
git add tools/voice-notify/dispatch.py tools/voice-notify/tests/test_dispatch.py
git commit -m "feat(voice-notify): format_questions 结构化提取 AskUserQuestion

Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

## Task 7: in_dnd_window（勿扰时段）

**Files:**
- Modify: `tools/voice-notify/dispatch.py`（新增 `import time` + `in_dnd_window`）
- Test: `tools/voice-notify/tests/test_dispatch.py`

- [ ] **Step 1: import 区加 `import time`**

替换 import 区为：
```python
import json
import os
import re
import sys
import time
```

- [ ] **Step 2: 写失败测试**

在 `test_dispatch.py` 追加：
```python
class TestInDndWindow(unittest.TestCase):
    """in_dnd_window：跨午夜勿扰时段判定。"""

    def test_disabled_returns_false(self):
        cfg = {"dnd": {"enabled": False, "start": "22:00", "end": "08:00"}}
        self.assertFalse(dispatch.in_dnd_window(cfg))

    def test_cross_midnight_inside(self):
        # 23:00 落在 22:00-08:00 内
        cfg = {"dnd": {"enabled": True, "start": "22:00", "end": "08:00"}}
        with patch_time("23:00"):
            self.assertTrue(dispatch.in_dnd_window(cfg))
        with patch_time("03:00"):
            self.assertTrue(dispatch.in_dnd_window(cfg))

    def test_cross_midnight_outside(self):
        cfg = {"dnd": {"enabled": True, "start": "22:00", "end": "08:00"}}
        with patch_time("10:00"):
            self.assertFalse(dispatch.in_dnd_window(cfg))

    def test_same_day_window(self):
        cfg = {"dnd": {"enabled": True, "start": "12:00", "end": "14:00"}}
        with patch_time("13:00"):
            self.assertTrue(dispatch.in_dnd_window(cfg))
        with patch_time("15:00"):
            self.assertFalse(dispatch.in_dnd_window(cfg))


class _FakeTime:
    """临时替换 time.strftime，让 in_dnd_window 测试可控制「当前时间」。"""
    def __init__(self, hhmm):
        self._hhmm = hhmm
        self._orig = time.strftime

    def __enter__(self):
        time.strftime = lambda fmt, *a: self._hhmm
        return self

    def __exit__(self, *a):
        time.strftime = self._orig


def patch_time(hhmm):
    return _FakeTime(hhmm)
```

- [ ] **Step 3: 运行测试验证失败**

Run: `cd tools/voice-notify && python3 -m unittest tests.test_dispatch.TestInDndWindow -v`
Expected: FAIL（`AttributeError: module 'dispatch' has no attribute 'in_dnd_window'`）

- [ ] **Step 4: 实现 in_dnd_window**

在 `format_questions` 之后追加：
```python
def in_dnd_window(cfg):
    """判断当前时间是否落在勿扰（do-not-disturb）时段内。

    支持跨午夜时段（如 22:00-08:00）。用 HH:MM 字符串比较即可满足精度需求。
    """
    dnd = cfg.get("dnd", {})
    if not dnd.get("enabled"):
        return False
    now = time.strftime("%H:%M")
    start = dnd.get("start", "22:00")
    end = dnd.get("end", "08:00")
    if start <= end:
        # 同日窗口，如 12:00-14:00
        return start <= now < end
    else:
        # 跨午夜窗口，如 22:00-08:00
        return now >= start or now < end
```

- [ ] **Step 5: 运行测试验证通过**

Run: `cd tools/voice-notify && python3 -m unittest tests.test_dispatch.TestInDndWindow -v`
Expected: `OK`（4 个用例通过）

- [ ] **Step 6: 提交**

```bash
git add tools/voice-notify/dispatch.py tools/voice-notify/tests/test_dispatch.py
git commit -m "feat(voice-notify): in_dnd_window 跨午夜勿扰时段判定

Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

## Task 8: is_duplicate（防抖去重）

**Files:**
- Modify: `tools/voice-notify/dispatch.py`（新增 `import hashlib` + `is_duplicate`）
- Test: `tools/voice-notify/tests/test_dispatch.py`

- [ ] **Step 1: import 区加 `import hashlib`**

替换 import 区为：
```python
import hashlib
import json
import os
import re
import sys
import time
```

- [ ] **Step 2: 写失败测试**

在 `test_dispatch.py` 追加：
```python
class TestIsDuplicate(unittest.TestCase):
    """is_duplicate：同会话同文本 within 秒内重复返回 True，并写入 state。"""

    def setUp(self):
        # 每个用例用独立临时 state 目录，互不干扰
        self._tmp = tempfile.TemporaryDirectory()
        dispatch.STATE_DIR = self._tmp.name

    def tearDown(self):
        self._tmp.cleanup()

    def test_first_call_not_duplicate(self):
        self.assertFalse(dispatch.is_duplicate("sess1", "我已经完成", 3))

    def test_same_text_within_window_is_duplicate(self):
        dispatch.is_duplicate("sess1", "我已经完成", 3)
        self.assertTrue(dispatch.is_duplicate("sess1", "我已经完成", 3))

    def test_different_text_not_duplicate(self):
        dispatch.is_duplicate("sess1", "我已经完成", 3)
        self.assertFalse(dispatch.is_duplicate("sess1", "需要你的输入：X", 3))

    def test_different_session_not_duplicate(self):
        dispatch.is_duplicate("sess1", "我已经完成", 3)
        self.assertFalse(dispatch.is_duplicate("sess2", "我已经完成", 3))

    def test_none_session_not_duplicate(self):
        self.assertFalse(dispatch.is_duplicate(None, "text", 3))
```

- [ ] **Step 3: 运行测试验证失败**

Run: `cd tools/voice-notify && python3 -m unittest tests.test_dispatch.TestIsDuplicate -v`
Expected: FAIL（`AttributeError: module 'dispatch' has no attribute 'is_duplicate'`）

- [ ] **Step 4: 实现 is_duplicate**

在 `in_dnd_window` 之后追加：
```python
def is_duplicate(session_id, text, within):
    """防抖：同会话、同文本、within 秒内重复则返回 True，否则记录并返回 False。

    state 文件 state/<session_id>.json 存上次播报的文本哈希与时间戳。
    """
    if not session_id:
        return False
    try:
        os.makedirs(STATE_DIR, exist_ok=True)
    except Exception:
        return False
    state_file = os.path.join(STATE_DIR, str(session_id) + ".json")
    text_hash = hashlib.sha1(text.encode("utf-8")).hexdigest()
    now = time.time()
    # 读上次记录
    try:
        with open(state_file, "r", encoding="utf-8") as f:
            prev = json.load(f)
        if prev.get("text_hash") == text_hash and (now - prev.get("ts", 0)) < within:
            return True
    except Exception:
        pass
    # 写本次记录（失败也无所谓，最多防抖失效）
    try:
        with open(state_file, "w", encoding="utf-8") as f:
            json.dump({"text_hash": text_hash, "ts": now}, f)
    except Exception:
        pass
    return False
```

- [ ] **Step 5: 运行测试验证通过**

Run: `cd tools/voice-notify && python3 -m unittest tests.test_dispatch.TestIsDuplicate -v`
Expected: `OK`（5 个用例通过）

- [ ] **Step 6: 提交**

```bash
git add tools/voice-notify/dispatch.py tools/voice-notify/tests/test_dispatch.py
git commit -m "feat(voice-notify): is_duplicate 同会话防抖去重

Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

## Task 9: build_say_command + speak_async（异步播报）

**Files:**
- Modify: `tools/voice-notify/dispatch.py`（新增 `import subprocess` + `build_say_command` + `speak_async`）
- Test: `tools/voice-notify/tests/test_dispatch.py`

- [ ] **Step 1: import 区加 `import subprocess`**

替换 import 区为：
```python
import hashlib
import json
import os
import re
import subprocess
import sys
import time
```

- [ ] **Step 2: 写失败测试（只测 build_say_command 的纯逻辑，speak_async 涉及真实进程不单测）**

在 `test_dispatch.py` 追加：
```python
class TestBuildSayCommand(unittest.TestCase):
    """build_say_command：按配置构造 say 命令参数列表。"""

    def test_basic(self):
        cfg = {"voice": "Tingting", "rate": 190}
        cmd = dispatch.build_say_command("我已经完成", cfg)
        self.assertEqual(cmd[0], "say")
        self.assertIn("-v", cmd)
        self.assertEqual(cmd[cmd.index("-v") + 1], "Tingting")
        self.assertIn("-r", cmd)
        self.assertEqual(cmd[cmd.index("-r") + 1], "190")
        self.assertEqual(cmd[-1], "我已经完成")

    def test_without_voice_and_rate(self):
        cfg = {}
        cmd = dispatch.build_say_command("hi", cfg)
        self.assertEqual(cmd, ["say", "hi"])
```

- [ ] **Step 3: 运行测试验证失败**

Run: `cd tools/voice-notify && python3 -m unittest tests.test_dispatch.TestBuildSayCommand -v`
Expected: FAIL（`AttributeError: module 'dispatch' has no attribute 'build_say_command'`）

- [ ] **Step 4: 实现 build_say_command + speak_async**

在 `is_duplicate` 之后追加：
```python
def build_say_command(text, cfg):
    """按配置构造 `say` 命令的参数列表（纯函数，便于测试）。"""
    cmd = ["say"]
    if cfg.get("voice"):
        cmd += ["-v", str(cfg["voice"])]
    if cfg.get("rate"):
        cmd += ["-r", str(cfg["rate"])]
    cmd.append(text)
    return cmd


def speak_async(text, cfg):
    """异步调用 say 播报，不阻塞 hook；可选先打断上一句正在播放的 say。"""
    if not text:
        return
    # 打断正在播放的同语音 say，避免排队堆积
    if cfg.get("interrupt"):
        subprocess.Popen(
            ["pkill", "-f", "say -v " + str(cfg.get("voice", "Tingting"))],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )
    cmd = build_say_command(text, cfg)
    # 后台执行，stdout/stderr 丢弃，不等待
    subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
```

- [ ] **Step 5: 运行测试验证通过**

Run: `cd tools/voice-notify && python3 -m unittest tests.test_dispatch.TestBuildSayCommand -v`
Expected: `OK`（2 个用例通过）

- [ ] **Step 6: 全量回归**

Run: `cd tools/voice-notify && python3 -m unittest tests.test_dispatch -v`
Expected: 全部用例（Task 1-9）`OK`

- [ ] **Step 7: 提交**

```bash
git add tools/voice-notify/dispatch.py tools/voice-notify/tests/test_dispatch.py
git commit -m "feat(voice-notify): build_say_command + speak_async 异步播报

Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

## Task 10: resolve_text（事件调度整合）

**Files:**
- Modify: `tools/voice-notify/dispatch.py`（新增 `resolve_text`）
- Test: `tools/voice-notify/tests/test_dispatch.py`

- [ ] **Step 1: 写失败测试**

在 `test_dispatch.py` 追加：
```python
class TestResolveText(unittest.TestCase):
    """resolve_text：按事件类型调度出播报文本。"""

    FIXTURES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures")
    CFG = dispatch.DEFAULT_CONFIG

    def test_notification_uses_message(self):
        data = {"message": "Claude needs your permission to use Bash"}
        self.assertEqual(
            dispatch.resolve_text("notification", data, self.CFG),
            "Claude needs your permission to use Bash",
        )

    def test_pretool_uses_questions(self):
        data = {"tool_input": {"questions": [{"question": "选A？", "options": [{"label": "A"}]}]}}
        out = dispatch.resolve_text("pretool", data, self.CFG)
        self.assertIn("需要你选择", out)
        self.assertIn("选A", out)

    def test_stop_completed_returns_stop_phrase(self):
        data = {"transcript_path": os.path.join(self.FIXTURES, "transcript_completed.jsonl")}
        self.assertEqual(dispatch.resolve_text("stop", data, self.CFG), "我已经完成")

    def test_stop_question_returns_input_phrase_plus_summary(self):
        data = {"transcript_path": os.path.join(self.FIXTURES, "transcript_question.jsonl")}
        out = dispatch.resolve_text("stop", data, self.CFG)
        self.assertTrue(out.startswith("需要你的输入："))
        self.assertIn("暗色模式", out)

    def test_stop_missing_transcript_fallback(self):
        data = {"transcript_path": "/no/such.jsonl"}
        self.assertEqual(dispatch.resolve_text("stop", data, self.CFG), "我已经完成")

    def test_unknown_event_returns_none(self):
        self.assertIsNone(dispatch.resolve_text("???", {}, self.CFG))
```

- [ ] **Step 2: 运行测试验证失败**

Run: `cd tools/voice-notify && python3 -m unittest tests.test_dispatch.TestResolveText -v`
Expected: FAIL（`AttributeError: module 'dispatch' has no attribute 'resolve_text'`）

- [ ] **Step 3: 实现 resolve_text**

在 `speak_async` 之后追加：
```python
def resolve_text(event, data, cfg):
    """按事件类型解析出要播报的文本；无内容返回 None。"""
    if event == "notification":
        # Claude Code Notification：直接播报 message（权限请求 / idle 等待）
        return data.get("message")

    if event == "pretool":
        # Claude Code PreToolUse(AskUserQuestion)：结构化提取问题与选项
        tool_input = data.get("tool_input", {})
        return format_questions(tool_input.get("questions", []))

    if event == "stop":
        # Claude Code Stop / Cursor stop：读 transcript 判定完成 vs 提问
        transcript_path = data.get("transcript_path")
        text = analyze_last_assistant(transcript_path)
        if text is None:
            # 解析失败兜底：视为完成
            return cfg.get("stop_phrase", "我已经完成")
        if looks_like_question(text):
            return cfg.get("input_phrase", "需要你的输入：") + summarize(text, 80)
        return cfg.get("stop_phrase", "我已经完成")

    return None
```

- [ ] **Step 4: 运行测试验证通过**

Run: `cd tools/voice-notify && python3 -m unittest tests.test_dispatch.TestResolveText -v`
Expected: `OK`（6 个用例通过）

- [ ] **Step 5: 提交**

```bash
git add tools/voice-notify/dispatch.py tools/voice-notify/tests/test_dispatch.py
git commit -m "feat(voice-notify): resolve_text 事件调度整合

Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

## Task 11: main 入口（try/except 兜底，绝不阻断）

**Files:**
- Modify: `tools/voice-notify/dispatch.py`（新增 `main` + `__main__` 守卫）

- [ ] **Step 1: 实现 main + __main__**

在 `dispatch.py` 末尾追加：
```python
def main():
    """入口：从 stdin 读 hook JSON、按 argv[1] 事件调度、异步播报。

    任何异常都静默 exit 0 —— 本脚本绝不能阻断 Claude Code / Cursor 会话
    （尤其 Claude Code 的 Stop hook 若 exit 2 会让 agent 继续跑）。
    """
    try:
        try:
            data = json.load(sys.stdin)
        except Exception:
            # stdin 不是合法 JSON，静默退出
            sys.exit(0)
        if len(sys.argv) < 2:
            sys.exit(0)
        event = sys.argv[1]

        cfg = load_config()
        # 总开关 / 勿扰时段 → 静默
        if not cfg.get("enabled", True) or in_dnd_window(cfg):
            sys.exit(0)

        text = resolve_text(event, data, cfg)
        if not text:
            sys.exit(0)

        # session_id（Claude Code）或 conversation_id（Cursor）
        session_id = data.get("session_id") or data.get("conversation_id") or "default"
        if is_duplicate(session_id, text, cfg.get("debounce_seconds", 3)):
            sys.exit(0)

        speak_async(text, cfg)
    except Exception:
        # 兜底：任何未预期异常都不阻断会话
        pass
    sys.exit(0)


if __name__ == "__main__":
    main()
```

- [ ] **Step 2: 手动冒烟测试（completion 路径）**

Run:
```bash
cd tools/voice-notify && echo '{"transcript_path":"'$(pwd)'/tests/fixtures/transcript_completed.jsonl"}' | python3 dispatch.py stop; echo "exit=$?"
```
Expected: 听到「我已经完成」语音；终端输出 `exit=0`

- [ ] **Step 3: 手动冒烟测试（question 路径）**

Run:
```bash
cd tools/voice-notify && echo '{"transcript_path":"'$(pwd)'/tests/fixtures/transcript_question.jsonl"}' | python3 dispatch.py stop; echo "exit=$?"
```
Expected: 听到「需要你的输入：…暗色模式…」语音；`exit=0`

- [ ] **Step 4: 手动冒烟测试（坏输入不崩）**

Run:
```bash
cd tools/voice-notify && echo 'not json' | python3 dispatch.py stop; echo "exit=$?"
cd tools/voice-notify && python3 dispatch.py < /dev/null; echo "exit=$?"
```
Expected: 两次都 `exit=0`，无 Traceback

- [ ] **Step 5: 全量回归**

Run: `cd tools/voice-notify && python3 -m unittest tests.test_dispatch -v`
Expected: 全部用例 `OK`

- [ ] **Step 6: 提交**

```bash
git add tools/voice-notify/dispatch.py
git commit -m "feat(voice-notify): main 入口与 try/except 兜底

Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

## Task 12: install.sh 部署脚本

**Files:**
- Create: `tools/voice-notify/install.sh`

- [ ] **Step 1: 编写 install.sh**

`tools/voice-notify/install.sh`:
```bash
#!/usr/bin/env bash
# 部署会话语音播报 hooks 到 ~/.claude/hooks/voice-notify/ 并设置可执行权限。
# 用法：bash tools/voice-notify/install.sh
set -euo pipefail

# 源目录（本脚本所在目录）
SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# 部署目标
DEST_DIR="$HOME/.claude/hooks/voice-notify"

echo "==> 部署目录: $DEST_DIR"
mkdir -p "$DEST_DIR/state"

# 拷贝引擎与配置（配置仅在不存在时拷贝，避免覆盖用户已改的 config）
cp "$SRC_DIR/dispatch.py" "$DEST_DIR/dispatch.py"
if [ ! -f "$DEST_DIR/config.json" ]; then
  cp "$SRC_DIR/config.json" "$DEST_DIR/config.json"
  echo "==> 已生成默认 config.json（可按需编辑）"
else
  echo "==> 检测到已有 config.json，保留你的配置"
fi

chmod +x "$DEST_DIR/dispatch.py"
echo "==> dispatch.py 已设为可执行"
echo ""
echo "部署完成。接下来请手动编辑以下两个文件接入 hooks（见 README.md）："
echo "  - ~/.claude/settings.json   (Claude Code: Stop / Notification / PreToolUse)"
echo "  - ~/.cursor/hooks.json      (Cursor: stop)"
echo ""
echo "引擎绝对路径: $DEST_DIR/dispatch.py"
```

- [ ] **Step 2: 赋予可执行权限并冒烟运行**

Run:
```bash
chmod +x tools/voice-notify/install.sh
bash tools/voice-notify/install.sh
ls -la ~/.claude/hooks/voice-notify/
```
Expected: 看到 `dispatch.py`、`config.json`、`state/` 目录，`dispatch.py` 有 `x` 权限

- [ ] **Step 3: 验证部署后的引擎可独立运行**

Run:
```bash
echo '{"transcript_path":"'"$PWD"'/tools/voice-notify/tests/fixtures/transcript_completed.jsonl"}' | ~/.claude/hooks/voice-notify/dispatch.py stop; echo "exit=$?"
```
Expected: 听到「我已经完成」；`exit=0`

- [ ] **Step 4: 提交**

```bash
git add tools/voice-notify/install.sh
git commit -m "feat(voice-notify): install.sh 部署脚本

Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

## Task 13: 接入 Claude Code hooks 配置

**Files:**
- Modify: `~/.claude/settings.json`（手动/脚本新增 `hooks` 段）

> 注意：`~/.claude/settings.json` 在用户主目录、不在仓库内。本任务需谨慎，先备份。

- [ ] **Step 1: 备份现有 settings.json**

Run: `cp ~/.claude/settings.json ~/.claude/settings.json.bak.$(date +%Y%m%d)`
Expected: 备份文件生成

- [ ] **Step 2: 确认引擎绝对路径**

Run: `echo "$HOME/.claude/hooks/voice-notify/dispatch.py"`
Expected: 输出如 `/Users/luoyu/.claude/hooks/voice-notify/dispatch.py`

- [ ] **Step 3: 合并 hooks 段进 settings.json**

把引擎绝对路径填入下面的 `__DISPATCH__`，再合并到 `~/.claude/settings.json`（保留原有字段，仅新增/追加 `hooks`）：
```json
{
  "hooks": {
    "Stop": [
      { "hooks": [{ "type": "command", "command": "__DISPATCH__ stop" }] }
    ],
    "Notification": [
      { "hooks": [{ "type": "command", "command": "__DISPATCH__ notification" }] }
    ],
    "PreToolUse": [
      { "matcher": "AskUserQuestion",
        "hooks": [{ "type": "command", "command": "__DISPATCH__ pretool" }] }
    ]
  }
}
```
合并后用 `python3 -m json.tool ~/.claude/settings.json` 校验 JSON 合法。

- [ ] **Step 4: 用 /hooks 校验注册**

在新的 Claude Code 会话运行 `/hooks`，确认 Stop / Notification / PreToolUse(AskUserQuestion) 三条已注册、路径正确。

- [ ] **Step 5: 端到端验证（Claude Code）**

- 触发完成：让 Claude 跑一个小任务（如「列出当前目录文件」），回合结束 → 听到「我已经完成」。
- 触发提问：让 Claude 反问（如「你想要简体还是繁体注释？」）→ 听到「需要你的输入：…」。
- 触发 Notification：让 Claude 执行一个需批准的命令（非 allowlist），权限弹窗出现 → 听到对应 message。

Expected: 三种场景均有语音；任何场景 Claude 会话不被阻断。

- [ ] **Step 6: 记录验证结果到 README**

在 `tools/voice-notify/README.md`（Task 15 创建）的「验证记录」追加实测结论。

---

## Task 14: 接入 Cursor hooks 配置

**Files:**
- Modify: `~/.cursor/hooks.json`

- [ ] **Step 1: 备份现有 hooks.json**

Run: `cp ~/.cursor/hooks.json ~/.cursor/hooks.json.bak.$(date +%Y%m%d)`
Expected: 备份生成（该文件当前是空骨架）

- [ ] **Step 2: 写入 stop hook**

把 `__DISPATCH__` 替换为引擎绝对路径，写入 `~/.cursor/hooks.json`：
```json
{
  "version": 1,
  "hooks": {
    "stop": [
      { "command": "__DISPATCH__ stop" }
    ]
  }
}
```
校验：`python3 -m json.tool ~/.cursor/hooks.json`

- [ ] **Step 3: 端到端验证（Cursor）**

在 Cursor Agent Chat 跑一个任务，完成后 → 听到「我已经完成」或「需要你的输入：…」。
若 `stop` 未触发（Cursor hooks beta 偶发问题），查看 Cursor Settings → Hooks 面板与 Output → Hooks 通道排查；必要时记录为已知限制。

- [ ] **Step 4: PreToolUse(AskUserQuestion) 时序实测（关键不确定项）**

本项在 Claude Code 侧验证：触发一次 AskUserQuestion（如让 Claude 用 AskUserQuestion 问你一个问题），观察语音是否在**选择 UI 弹出前**响起。
- 若弹出前响起 → 保留 `pretool` 分支。
- 若时序不对或未触发 → 在 `~/.claude/settings.json` 删除 `PreToolUse(AskUserQuestion)` 段，并在 README 记录「退化为仅 Stop 统一判定」。

---

## Task 15: README 与手动验证清单

**Files:**
- Create: `tools/voice-notify/README.md`

- [ ] **Step 1: 编写 README**

`tools/voice-notify/README.md`:
```markdown
# 会话语音播报 Hooks

监听 Claude Code 与 Cursor 的会话状态，在「任务完成」「等待输入/选择」「权限请求」时用 macOS `say` 语音播报。

## 快速开始

```bash
# 1. 部署引擎到 ~/.claude/hooks/voice-notify/
bash tools/voice-notify/install.sh

# 2. 跑测试
cd tools/voice-notify && python3 -m unittest tests.test_dispatch -v

# 3. 按 docs/superpowers/specs/2026-06-16-session-voice-notify-design.md
#    编辑 ~/.claude/settings.json 与 ~/.cursor/hooks.json 接入 hooks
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
- 会话被卡住：不可能——引擎任何异常都 `exit 0`；若仍异常，临时把 `~/.claude/settings.json` 的 `hooks` 段移除即可恢复。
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

（实施时填写 Task 13/14 的端到端结果与 PreToolUse 时序结论）
```

- [ ] **Step 2: 提交**

```bash
git add tools/voice-notify/README.md
git commit -m "docs(voice-notify): README 使用与排障指南

Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

## 完成标准（Definition of Done）

- [ ] `python3 -m unittest tests.test_dispatch -v` 全绿
- [ ] `install.sh` 部署后引擎可独立运行、`exit=0`
- [ ] Claude Code 三个 hook 场景端到端验证通过
- [ ] Cursor `stop` 场景验证通过（或记录 beta 限制）
- [ ] PreToolUse(AskUserQuestion) 时序结论已记录（保留或退化）
- [ ] README 验证记录已填写
- [ ] 更新 GitNexus 索引：`npx gitnexus analyze`

---

## 自检（spec 覆盖核对）

| spec 章节 | 实现任务 |
|---|---|
| §3 架构（Python 引擎） | Task 1-11 |
| §4 事件映射（Stop/Notification/PreToolUse/Cursor stop） | Task 10、13、14 |
| §5.1 dispatch.py 核心逻辑 | Task 1-11 |
| §5.2 config.json | Task 1 |
| §5.3 防抖 state | Task 8 |
| §6 配置示例 | Task 13、14 |
| §7 约束（exit 0 / 不返回 followup / 防 say 阻塞） | Task 9、11 |
| §8 错误处理（兜底 exit 0） | Task 3、8、11 + Task 11 冒烟测试 |
| §9 测试策略 | Task 1-11 单测 + Task 11/13/14 端到端 |
| §10 文件落点 | Task 1、12、15 |
| §4 待实测项（PreToolUse 时序） | Task 14 Step 4 |

无占位符；函数命名跨任务一致（`extract_plain_text` / `analyze_last_assistant` / `looks_like_question` / `summarize` / `format_questions` / `in_dnd_window` / `is_duplicate` / `build_say_command` / `speak_async` / `resolve_text` / `main`）。