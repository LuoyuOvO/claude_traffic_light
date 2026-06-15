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
