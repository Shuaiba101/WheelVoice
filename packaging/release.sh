#!/bin/zsh
# Run from any directory, with dmgbuild 1.6.5 on PATH.
emulate -L zsh
set -euo pipefail
repo="${0:A:h:h}"
out="${1:-$repo/dist}"
out="${out:a}"
command -v dmgbuild >/dev/null || { print -u2 '缺少 dmgbuild。请参阅 README 中的打包说明。'; exit 69; }
mkdir -p "$out"
for file in WheelVoice-macOS.dmg wheel-voice-skill.zip SHA256SUMS.txt; do
  if [[ -e "$out/$file" || -L "$out/$file" ]]; then
    print -u2 "未覆盖已有文件，请指定新的输出目录：$file"; exit 73
  fi
done
tmp="$(mktemp -d "$out/.package.XXXXXXXX")"
trap 'rm -rf -- "$tmp"' EXIT
ARCHS="arm64 x86_64" /bin/zsh "$repo/skills/wheel-voice/scripts/build.sh" "$tmp"
app="$tmp/滚轮语音.app"
slices=" $(xcrun lipo -archs "$app/Contents/MacOS/WheelVoice") "
[[ "$slices" == *" arm64 "* && "$slices" == *" x86_64 "* ]] || { print -u2 "缺少目标架构"; exit 1; }
xcrun swift "$repo/packaging/Backdrop.swift" 1 "$tmp/background.png"
xcrun swift "$repo/packaging/Backdrop.swift" 2 "$tmp/background@2x.png"
dmgbuild -s "$repo/packaging/dmg.py" -Dapp="$app" -Dimage="$tmp/background.png" \
    "WheelVoice" "$tmp/WheelVoice-macOS.dmg"
hdiutil verify -quiet "$tmp/WheelVoice-macOS.dmg"
(
    cd "$repo/skills"
    COPYFILE_DISABLE=1 /usr/bin/zip -Xq "$tmp/wheel-voice-skill.zip" \
      wheel-voice/SKILL.md wheel-voice/agents/openai.yaml \
      wheel-voice/scripts/{install,build}.sh wheel-voice/assets/{main.swift,Info.plist,Icon.swift}
)
(
    cd "$tmp"
    unzip -tq wheel-voice-skill.zip
    shasum -a 256 WheelVoice-macOS.dmg wheel-voice-skill.zip > SHA256SUMS.txt
    shasum -a 256 -c SHA256SUMS.txt
    mv -n -- WheelVoice-macOS.dmg wheel-voice-skill.zip SHA256SUMS.txt "$out/"
)
