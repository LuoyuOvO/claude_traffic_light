#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""会话语音播报 hooks 核心引擎。

Claude Code / Cursor 的 hook 事件触发本脚本，按事件类型解析出要播报的
文本，再用 macOS `say` 异步播报。任何异常都静默 exit 0，绝不阻断会话。
"""

import json
import os
import re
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
    # 代码块被删后会留下空行，折叠连续空行为单个换行
    text = re.sub(r"\n{2,}", "\n", text)
    return text.strip()
