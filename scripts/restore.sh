#!/bin/bash
# 把 logo 灯恢复成系统默认行为。任何时候觉得灯不对劲都可以运行。
# 不需要 sudo，不改系统文件。

cd "$(dirname "$0")/.." || exit 1

echo "1/3 停止正在运行的 logoctl 特效…"
pkill -INT -f "logoctl (breathe|pulse)" 2>/dev/null && sleep 1

echo "2/3 把控制权交还给系统…"
LOGOCTL=""
if command -v logoctl >/dev/null 2>&1; then
    LOGOCTL="logoctl"
elif [ -x .build/release/logoctl ]; then
    LOGOCTL=".build/release/logoctl"
elif [ -x .build/debug/logoctl ]; then
    LOGOCTL=".build/debug/logoctl"
elif [ -x /Applications/LidGlow.app/Contents/MacOS/logoctl ]; then
    LOGOCTL="/Applications/LidGlow.app/Contents/MacOS/logoctl"
fi

BACKUP="$HOME/Library/Application Support/LidGlow/system-tables-backup.plist"
if [ -n "$LOGOCTL" ]; then
    # logoctl on 会把系统的 logo 对照表写回原值（核对一致后才删除备份）
    if "$LOGOCTL" on; then
        rm -f "$HOME/Library/Application Support/LidGlow/state.json"
    else
        echo "   ⚠️ logoctl on 失败。"
    fi
else
    echo "   没找到 logoctl（Could not find logoctl）。请先编译 / Build it first: swift build -c release"
fi
if [ -f "$BACKUP" ]; then
    echo "   ⚠️ 系统对照表的备份还在，说明还没恢复成功：$BACKUP"
    echo "      请编译后重新运行本脚本，或者把这个文件附在 issue 里。不要删除它。"
fi

echo "3/3 完成。"
echo
echo "如果 logo 还是不对："
echo "  • 按亮度键调一下屏幕亮度（系统会重新设定 logo 亮度）"
echo "  • 还不行就重启电脑（驱动状态在内存里，重启后会重置）"
echo
echo "如果你曾经用过苹果官方的关灯命令，需要另外运行这条（需要管理员密码）："
echo "  sudo defaults delete com.apple.CoreBrightness LEBacklightMode"
