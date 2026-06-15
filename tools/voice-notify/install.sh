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
