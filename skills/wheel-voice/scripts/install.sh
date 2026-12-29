#!/bin/zsh
# 从此技能自带的源码构建。仅 --install 会写入用户的应用程序目录。
emulate -L zsh
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin

usage() {
    print -r -- '用法  /bin/zsh scripts/install.sh --check | --install'
    print -r -- '  --check    在临时目录编译并自检，不安装或打开界面'
    print -r -- '  --install  安装到 ~/Applications，打开滚轮语音，不覆盖已有副本'
}
fail() {
    print -ru2 -- "$1"
    exit 1
}
(( $# <= 1 )) || { usage >&2; exit 2; }
case "${1:-}" in
    --install|--check) mode=$1 ;;
    ""|-h|--help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
esac

[[ $(uname -s) == Darwin ]] || fail '滚轮语音需要 macOS 14 或更新版本。'
os_version=$(sw_vers -productVersion)
(( ${os_version%%.*} >= 14 )) || fail '滚轮语音需要 macOS 14 或更新版本。'
script_dir=${0:A:h}
[[ -r "$script_dir/build.sh" ]] || fail '找不到构建脚本。请解压完整的 wheel-voice 技能目录。'
xcode-select -p >/dev/null 2>&1 && xcrun --find swiftc >/dev/null 2>&1 ||
    fail '缺少 Swift 编译工具。可运行 xcode-select --install 安装 Apple 命令行工具。'

app_name='滚轮语音.app'
check_running() {
    if pgrep -U "$UID" -x WheelVoice >/dev/null; then
        fail '滚轮语音已在运行，请直接从菜单栏打开。没有安装第二份。'
    elif (( $? > 1 )); then
        fail '无法检查现有进程，本次安装已停止。'
    fi
}

if [[ "$mode" == --install ]]; then
    (( EUID != 0 )) || fail '请用日常登录的用户运行，不要使用 sudo。'
    [[ "${HOME:-}" == /* && "$HOME" != / ]] || fail '找不到当前用户的主目录。'
    dest_dir="$HOME/Applications"
    for existing in "$dest_dir/$app_name" "/Applications/$app_name"; do
        if [[ -e "$existing" || -L "$existing" ]]; then
            fail "已有同名副本，未覆盖。请检查 $existing"
        fi
    done
    check_running
    # 只查找同名应用，避免重复安装其他目录中已有的副本。
    found=$(mdfind "kMDItemFSName == '滚轮语音.app'" 2>/dev/null || true)
    if [[ -n "$found" ]]; then
        fail '已找到同名应用。请在访达中查找「滚轮语音.app」并检查已有副本，本次未安装。'
    fi
    mkdir -p "$dest_dir"
    parent_dir=$dest_dir
else
    parent_dir=${TMPDIR:-/tmp}
fi

stage=$(mktemp -d "${parent_dir:A}/.wheel-voice.XXXXXXXX")
trap '/bin/rm -rf -- "$stage"' EXIT
trap 'exit 130' HUP INT TERM
ARCHS=$(uname -m) /bin/zsh "$script_dir/build.sh" "$stage/build"
app="$stage/build/$app_name"
[[ -x "$app/Contents/MacOS/WheelVoice" ]] || fail '未找到编译完成的应用。'
# build.sh 已校验签名并运行过 --self-test。
if [[ "$mode" == --check ]]; then
    print -r -- '构建和自检通过。没有安装或启动应用。'
    exit 0
fi

check_running
# 使用同一目录所在的文件系统，以不覆盖模式移动到目标父目录。
/bin/mv -n "$app" "$dest_dir/"
[[ ! -e "$app" ]] || fail '发现同名副本，已停止安装并保留已有文件。'
print -r -- '已安装到 ~/Applications/滚轮语音.app。请确认信任后自行决定是否授予系统控制权限。'
print -r -- '若授权后仍在等待，请退出滚轮语音再打开。'
/usr/bin/open "$dest_dir/$app_name" || fail '应用已安装，暂未成功启动。请在访达中打开它。'
