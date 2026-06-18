#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""会话语音播报 hooks 核心引擎。

Claude Code / Cursor 的 hook 事件触发本脚本，按事件类型解析出要播报的
文本，再用 macOS `say` 异步播报。任何异常都静默 exit 0，绝不阻断会话。
"""

import hashlib
import json
import os
import re
import subprocess
import sys
import time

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

# 提问/等待交互的启发式关键词（命中其一即视为提问）
QUESTION_HINTS = (
    "？", "?", "请选择", "请确认", "请问", "是否",
    "要不要", "你希望", "哪个", "选哪个", "选哪一个",
)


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


def analyze_last_assistant(transcript_path, tail_lines=50):
    """读取 transcript jsonl，返回最后一条 assistant 消息的纯文本。

    transcript 是每行一个 JSON 的对话记录。倒序扫描末尾 tail_lines 行，
    取首个 type==assistant 且含可读文本的条目。任何异常返回 None（兜底）。
    """
    # 空路径或文件不存在，直接兜底返回 None
    if not transcript_path or not os.path.exists(transcript_path):
        return None
    try:
        with open(transcript_path, "r", encoding="utf-8") as f:
            lines = f.readlines()[-tail_lines:]
    except Exception:
        # 文件读取失败（权限/编码等），静默兜底
        return None
    # 倒序找最后一条 assistant 消息
    for line in reversed(lines):
        line = line.strip()
        if not line:
            # 跳过空行
            continue
        try:
            obj = json.loads(line)
        except Exception:
            # 单行 JSON 损坏，跳过继续找下一条
            continue
        if obj.get("type") == "assistant":
            content = obj.get("message", {}).get("content", [])
            text = extract_plain_text(content)
            if text:
                # 取最后一条可读 assistant 文本
                return text
    # 未找到任何可读 assistant 消息
    return None


def looks_like_question(text):
    """启发式判断文本是否在提问/等待交互。

    只检查末尾 200 字符（提问通常落在结尾）。诚实声明：非 100% 准确，
    误判为「提问」顶多多播报一次，误判为「完成」顶多少一次提醒，可接受。
    """
    if not text:
        return False
    tail = text[-200:]
    return any(hint in tail for hint in QUESTION_HINTS)


def summarize(text, max_len=80):
    """把长文本压缩成可播报的短摘要：取最后一个非空段、合并空白、截断到末尾 max_len 字。

    <p><b>需求来源（用户输入摘要）</b>：Task 5 — summarize 会话语音播报，
    取末段、压缩空白、截断到 max_len，便于 say 命令播报。</p>

    @param text 原始长文本，可能含多段换行与多余空白
    @return 压缩后的短摘要字符串；空输入返回空串
    """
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


def format_questions(questions):
    """把 AskUserQuestion 的 tool_input.questions 转成播报文本。

    只取第一个问题（避免播报过长），最多列 4 个选项标签。

    <p><b>需求来源（用户输入摘要）</b>：Task 6 — format_questions 会话语音播报，
    结构化提取 AskUserQuestion 的 questions（含 options 标签），转成可播报短文本。</p>

    @param questions AskUserQuestion 的 questions 列表，元素为 dict；空或 None 返回空串
    @return 拼接好的播报文本；只取首个问题、选项最多 4 个
    """
    # 空列表或 None 直接返回空串
    if not questions:
        return ""
    # 只取第一个问题，避免多问播报过长
    q = questions[0]
    # 兼容 dict 与非 dict 元素
    question = q.get("question", "") if isinstance(q, dict) else str(q)
    # 提取选项标签，最多 4 个；防御：options 必须是 list（AskUserQuestion schema 保证），
    # 若上游传入非 list（如脏数据的字符串）会逐字符误迭代，此处强制置空
    opts = q.get("options", []) if isinstance(q, dict) else []
    if not isinstance(opts, list):
        opts = []
    labels = []
    for opt in opts[:4]:
        if isinstance(opt, dict):
            # dict 取 label 字段
            labels.append(opt.get("label", ""))
        else:
            # 非 dict 直接转字符串
            labels.append(str(opt))
    # 拼接问题主体
    text = "需要你选择：" + question
    # 选项用顿号连接，过滤空标签
    opt_text = "、".join(l for l in labels if l)
    if opt_text:
        text += "。选项：" + opt_text
    return text


def in_dnd_window(cfg):
    """判断当前时间是否落在勿扰（do-not-disturb）时段内。

    支持跨午夜时段（如 22:00-08:00）。用 HH:MM 字符串比较即可满足精度需求。

    <p><b>需求来源（用户输入摘要）</b>：Task 7 — in_dnd_window 会话语音播报，
    按配置 dnd.start/dnd.end 判定当前是否勿扰，disabled 时直接放行。</p>

    @param cfg 完整配置 dict，需含 dnd 子配置（enabled/start/end）
    @return True 表示当前处于勿扰时段、应抑制播报；False 表示可播报
    """
    # 取出勿扰子配置，缺失则按空 dict 处理
    dnd = cfg.get("dnd", {})
    # 未启用勿扰，直接放行
    if not dnd.get("enabled"):
        return False
    # 当前时间，HH:MM 字符串
    now = time.strftime("%H:%M")
    # 起止时间，缺省用 22:00 / 08:00
    start = dnd.get("start", "22:00")
    end = dnd.get("end", "08:00")
    if start <= end:
        # 同日窗口，如 12:00-14:00：落在 [start, end) 内即勿扰
        return start <= now < end
    else:
        # 跨午夜窗口，如 22:00-08:00：晚于等于 start 或早于 end 即勿扰
        return now >= start or now < end


def is_duplicate(session_id, text, within):
    """防抖：同会话、同文本、within 秒内重复则返回 True，否则记录并返回 False。

    state 文件 state/<session_id>.json 存上次播报的文本哈希与时间戳。
    任何读写异常都静默兜底（返回 False），最多防抖失效，绝不阻断会话。

    <p><b>需求来源（用户输入摘要）</b>：Task 8 — is_duplicate 同会话防抖去重，
    按 session+text 哈希 + 时间戳判定 within 秒内是否重复播报。</p>

    @param session_id 会话标识，None/空则不去重直接放行
    @param text 待播报文本，参与 SHA1 哈希比对
    @param within 去重窗口秒数，两次播报间隔小于该值且文本相同视为重复
    @return True 表示 within 内重复、应抑制；False 表示可播报（并已写入本次记录）
    """
    # 无会话标识，无法去重，直接放行
    if not session_id:
        return False
    # 确保 state 目录存在
    try:
        os.makedirs(STATE_DIR, exist_ok=True)
    except Exception:
        # 目录创建失败，放弃去重放行
        return False
    # 规范化会话标识：仅保留安全字符，防止路径分隔符（../ 等）导致文件写到 state 目录之外
    safe_id = re.sub(r"[^A-Za-z0-9_-]", "_", str(session_id))
    # state 文件名 = 会话标识.json
    state_file = os.path.join(STATE_DIR, safe_id + ".json")
    # 文本哈希，避免长文本落盘
    text_hash = hashlib.sha1(text.encode("utf-8")).hexdigest()
    now = time.time()
    # 读上次记录，命中同哈希且在窗口内则判重
    try:
        with open(state_file, "r", encoding="utf-8") as f:
            prev = json.load(f)
        if prev.get("text_hash") == text_hash and (now - prev.get("ts", 0)) < within:
            return True
    except Exception:
        # 首次或文件损坏，按无记录处理
        pass
    # 写本次记录（失败也无所谓，最多防抖失效）
    try:
        with open(state_file, "w", encoding="utf-8") as f:
            json.dump({"text_hash": text_hash, "ts": now}, f)
    except Exception:
        pass
    return False


def build_say_command(text, cfg):
    """按配置构造 `say` 命令的参数列表（纯函数，便于测试）。

    <p><b>需求来源（用户输入摘要）</b>：Task 9 — build_say_command 会话语音播报，
    按 voice/rate 配置拼装 macOS say 命令参数，供 speak_async 异步播报调用。</p>

    @param text 待播报文本，作为 say 命令最后一个位置参数
    @param cfg 完整配置 dict，读取 voice/rate 两个可选字段
    @return list[str]：say 命令的参数列表，如 ["say", "-v", "Tingting", "-r", "190", "文本"]
    """
    # 基础命令
    cmd = ["say"]
    # 配置了语音则加 -v
    if cfg.get("voice"):
        cmd += ["-v", str(cfg["voice"])]
    # 配置了语速则加 -r
    if cfg.get("rate"):
        cmd += ["-r", str(cfg["rate"])]
    # 文本作为最后一个位置参数
    cmd.append(text)
    return cmd


def speak_async(text, cfg):
    """异步调用 say 播报，不阻塞 hook；可选先打断上一句正在播放的 say。

    interrupt 打断逻辑：先同步杀掉正在播放的旧 say（subprocess.run 等待 pkill
    退出），再 Popen 新 say。早期实现里 pkill 与新 say 都用异步 Popen 并发启动，
    pkill -f "say -v <voice>" 按命令行模糊匹配，会把同一次调用刚 fork 出来的新 say
    （其命令行同样以 say -v <voice> 开头）一并 SIGTERM（returncode=-15），导致本次
    播报哑火——表现为「直接 say 能出声、经引擎触发却静音」。改为同步 pkill 后，新 say
    启动时 pkill 已退出，不会被误杀；连续触发时后一句仍能打断前一句。

    <p><b>需求来源（用户输入摘要）</b>：Task 9 — speak_async 会话语音播报，后台 fork say
    进程播报，stdout/stderr 丢弃，interrupt 开启时先 pkill 同语音 say 避免堆积。
    本次实测修复：用户反馈「命令完成 / 等待输入播报听不到声音」，实测定位为 pkill 与新
    say 异步并发，pkill 误杀新 say（SIGTERM -15）；已将 pkill 改为 subprocess.run 同步执行。</p>

    @param text 待播报文本，空串则什么都不做
    @param cfg 完整配置 dict，读取 interrupt 与 voice（用于 pkill 匹配）
    @return 无返回值；新 say 进程在后台运行，调用方不等待
    """
    # 空文本无需播报
    if not text:
        return
    # 打断正在播放的同语音 say，避免排队堆积
    if cfg.get("interrupt"):
        # 必须同步等待 pkill 完成（旧 say 被终止）后再启动新 say：否则异步 pkill 会
        # 按命令行模糊匹配把刚 fork 出来的新 say 一并 SIGTERM，导致本次播报哑火
        subprocess.run(
            ["pkill", "-f", "say -v " + str(cfg.get("voice", "Tingting"))],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )
    # 按配置构造 say 命令
    cmd = build_say_command(text, cfg)
    # 后台执行，stdout/stderr 丢弃，不等待
    subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def resolve_text(event, data, cfg):
    """按事件类型解析出要播报的文本；无内容返回 None（调用方据此跳过播报）。

    会话语音播报的事件调度整合入口：把 Claude Code / Cursor 的 hook 事件
    分派到对应的解析逻辑，复用前序各 helper，最终只产出一个播报文本字符串。
    - notification：权限请求 / idle 等待等通知，直接播报 message 字段；
    - pretool：PreToolUse(AskUserQuestion)，结构化提取问题与选项；
    - stop：会话结束，读 transcript 判定「完成」还是「提问等待输入」。

    <p><b>需求来源（用户输入摘要）</b>：Task 10 — resolve_text 整合事件调度，
    按 notification/pretool/stop 三类事件复用已有 helpers（format_questions /
    analyze_last_assistant / looks_like_question / summarize）产出播报文本，
    无匹配事件返回 None，解析失败兜底为完成。</p>

    @param event 事件类型字符串，如 "notification" / "pretool" / "stop"
    @param data hook 透传的数据 dict，结构随事件类型不同
    @param cfg 完整配置 dict，读取 stop_phrase / input_phrase（用于 stop 分支兜底）
    @return 解析出的播报文本字符串；无匹配事件或无可播内容时返回 None
    """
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


def main():
    """入口：从 stdin 读 hook JSON、按 argv[1] 事件调度、异步播报。

    任何异常都静默 exit 0 —— 本脚本绝不能阻断 Claude Code / Cursor 会话
    （尤其 Claude Code 的 Stop hook 若 exit 2 会让 agent 继续跑）。

    <p><b>需求来源（用户输入摘要）</b>：Task 11 — main 入口与会话语音播报 hooks
    装配，读 stdin JSON、按 argv[1] 事件调度 resolve_text，经总开关/勿扰/防抖
    三道闸门后 speak_async 异步播报，全程 try/except 兜底保证 exit 0 不阻断会话。</p>

    @return 无返回值；任何路径最终都 sys.exit(0)
    """
    try:
        try:
            # 从 stdin 读取 hook 透传的 JSON 数据
            data = json.load(sys.stdin)
        except Exception:
            # stdin 不是合法 JSON，静默退出
            sys.exit(0)
        # 缺少事件参数，静默退出
        if len(sys.argv) < 2:
            sys.exit(0)
        event = sys.argv[1]

        cfg = load_config()
        # 总开关 / 勿扰时段 → 静默
        if not cfg.get("enabled", True) or in_dnd_window(cfg):
            sys.exit(0)

        # 按事件类型解析播报文本
        text = resolve_text(event, data, cfg)
        # 无可播内容，静默退出
        if not text:
            sys.exit(0)

        # session_id（Claude Code）或 conversation_id（Cursor）
        session_id = data.get("session_id") or data.get("conversation_id") or "default"
        # 同会话同文本防抖去重
        if is_duplicate(session_id, text, cfg.get("debounce_seconds", 3)):
            sys.exit(0)

        # 异步播报，不阻塞 hook
        speak_async(text, cfg)
    except Exception:
        # 兜底：任何未预期异常都不阻断会话
        pass
    sys.exit(0)


if __name__ == "__main__":
    main()
