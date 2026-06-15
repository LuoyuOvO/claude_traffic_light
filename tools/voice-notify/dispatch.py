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
