#!/bin/zsh
# Compile the bundled sources locally, without downloads or automatic installation.
emulate -L zsh
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
if [[ $# != 1 || "$1" != /* ]]; then
  print -u2 '用法：/bin/zsh scripts/build.sh /absolute/output/directory'
  exit 64
fi
if [[ $(uname -s) != Darwin ]] || ! xcrun --find swiftc >/dev/null 2>&1; then
  print -u2 '需要 macOS 与 Apple 命令行开发者工具。'
  exit 69
fi
TMPDIR="$(getconf DARWIN_USER_TEMP_DIR)"
export TMPDIR
src="${0:A:h:h}/assets"
output="$1"
app="$output/滚轮语音.app"
if [[ -e "$app" || -L "$app" ]]; then
  print -u2 "目标文件已存在，未覆盖：$app"
  exit 73
fi
mkdir -p "$output"
stage="$(mktemp -d "$output/.wheelvoice.XXXXXXXX")"
trap 'rm -rf -- "$stage"' EXIT
sdk="$(xcrun --sdk macosx --show-sdk-path)"
B="$stage/滚轮语音.app/Contents"
mkdir -p "$B/MacOS" "$B/Resources"
cp "$src/Info.plist" "$B/Info.plist"
cp "$src/main.swift" "$B/Resources/Source.txt"
plutil -lint "$B/Info.plist"
xcrun --sdk macosx swift "$src/Icon.swift" "$stage/Voice.iconset"
/usr/bin/iconutil --convert icns "$stage/Voice.iconset" --output "$B/Resources/Voice.icns"
arches="${ARCHS:-arm64 x86_64}"
parts=()
for arch in ${=arches}; do
  case "$arch" in
    arm64|x86_64) ;;
    *) print -u2 "不支持的架构：$arch"; exit 64;;
  esac
  xcrun --sdk macosx swiftc -sdk "$sdk" -swift-version 5 -target "$arch-apple-macosx14.0" \
    -module-name WheelVoice -O -whole-module-optimization -file-prefix-map "$src=Sources" \
    -debug-prefix-map "$src=Sources" "$src/main.swift" -o "$stage/WheelVoice-$arch"
  parts+=("$stage/WheelVoice-$arch")
done
exe="$B/MacOS/WheelVoice"
if (( ${#parts} == 1 )); then
  cp "${parts[1]}" "$exe"
else
  xcrun lipo -create "${parts[@]}" -output "$exe"
fi
chmod 755 "$exe"
xcrun lipo -archs "$exe"
/usr/bin/codesign --force --sign - --options runtime --timestamp=none "$stage/滚轮语音.app"
/usr/bin/codesign --verify --strict --all-architectures "$stage/滚轮语音.app"
"$exe" --self-test
mv -n "$stage/滚轮语音.app" "$output/"
if [[ -e "$stage/滚轮语音.app" ]]; then
  print -u2 '目标文件已存在，未覆盖。'
  exit 73
fi
print "已构建 $app"
