# -*- coding: utf-8 -*-
"""dispatch.py 单元测试。运行：cd tools/voice-notify && python3 -m unittest tests.test_dispatch -v"""

import json
import os
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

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


class TestSpeakAsyncPkillSync(unittest.TestCase):
    """speak_async：interrupt 时 pkill 必须用 subprocess.run 同步执行且先于 say。

    回归保护：早期实现把 pkill 与 say 都用异步 Popen 并发启动，pkill -f "say -v <voice>"
    按命令行模糊匹配，会误杀同一次调用刚 fork 的新 say（returncode=-15 哑火 bug，表现
    为「直接 say 能出声、经引擎触发却静音」）。修复后 pkill 改为同步 subprocess.run；
    若有人改回 Popen，下列断言会失败（m_run.call_count 归零、m_popen.call_count 变 2）。
    """

    def test_interrupt_uses_synchronous_run_for_pkill(self):
        # interrupt=True：pkill 经同步 subprocess.run、新 say 经 Popen
        with patch("dispatch.subprocess.run") as m_run, patch("dispatch.subprocess.Popen") as m_popen:
            dispatch.speak_async("文本", {"interrupt": True, "voice": "Tingting", "rate": 190})
        # 回归点1：pkill 经同步 run（若改回 Popen 此处为 0）
        self.assertEqual(m_run.call_count, 1)
        run_cmd = m_run.call_args[0][0]
        self.assertEqual(run_cmd[0], "pkill")
        self.assertIn("say -v Tingting", run_cmd)
        # 回归点2：新 say 经 Popen（若 pkill 也用 Popen，此处为 2）
        self.assertEqual(m_popen.call_count, 1)
        self.assertEqual(m_popen.call_args[0][0][0], "say")

    def test_no_interrupt_skips_pkill(self):
        # interrupt=False：不 pkill，仅 say
        with patch("dispatch.subprocess.run") as m_run, patch("dispatch.subprocess.Popen") as m_popen:
            dispatch.speak_async("文本", {"interrupt": False, "voice": "Tingting", "rate": 190})
        self.assertEqual(m_run.call_count, 0)
        self.assertEqual(m_popen.call_count, 1)

    def test_empty_text_does_nothing(self):
        # 空文本：既不 pkill 也不 say
        with patch("dispatch.subprocess.run") as m_run, patch("dispatch.subprocess.Popen") as m_popen:
            dispatch.speak_async("", {"interrupt": True})
        self.assertEqual(m_run.call_count, 0)
        self.assertEqual(m_popen.call_count, 0)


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


class TestSecurityHardening(unittest.TestCase):
    """安全加固：非 list options 不逐字符误迭代；session_id 路径遍历被中和。"""

    def setUp(self):
        # 隔离 state 目录，避免污染真实 state
        self._tmp = tempfile.TemporaryDirectory()
        dispatch.STATE_DIR = self._tmp.name

    def tearDown(self):
        self._tmp.cleanup()

    def test_format_questions_non_list_options(self):
        # options 为字符串时不应逐字符当选项，应无选项输出
        questions = [{"question": "选哪个？", "options": "ABCD"}]
        out = dispatch.format_questions(questions)
        self.assertIn("需要你选择", out)
        self.assertIn("选哪个", out)
        # 不应把 A/B/C/D 当作选项逐字列出
        self.assertNotIn("选项", out)

    def test_is_duplicate_session_id_path_traversal(self):
        # 含 ../ 的 session_id 不应逃出 state 目录
        evil = "../../etc/pwned"
        dispatch.is_duplicate(evil, "text", 3)
        # state 目录内只有 sanitize 后的安全文件名，目录外无写入
        files = os.listdir(self._tmp.name)
        self.assertEqual(len(files), 1)
        self.assertTrue(files[0].endswith(".json"))
        self.assertNotIn("/", files[0])
        self.assertNotIn("..", files[0])


if __name__ == "__main__":
    unittest.main()
