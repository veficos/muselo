#!/usr/bin/env bash
# 把 flutter build macos 产出的通用（x86_64 + arm64）Muselo.app 拆成两个单架构包，去掉本地符号后重新 ad-hoc 签名。
# 用法：tool/package_macos.sh <Muselo.app> <输出目录>
# 产物：<输出目录>/muselo-macos-arm64.zip、muselo-macos-x64.zip
#
# 签名顺序：先签内层的 framework / dylib（不带 entitlements），最后签 .app 本身并带上 Release.entitlements
# （沙盒、网络等权限都在里面，漏掉会导致联网失败）。
set -euo pipefail

app="$1"
out="$2"
here="$(cd "$(dirname "$0")/.." && pwd)"
entitlements="$here/macos/Runner/Release.entitlements"
mkdir -p "$out"

machos() {
  find "$1" -type f -perm -u+x -o -type f -name '*.dylib' | while read -r f; do
    file -b "$f" | grep -q 'Mach-O' && printf '%s\n' "$f"
  done
}

for arch in arm64 x86_64; do
  name=$([ "$arch" = arm64 ] && echo arm64 || echo x64)
  work="$(mktemp -d)"
  ditto "$app" "$work/Muselo.app"
  while read -r bin; do
    if lipo -info "$bin" 2>/dev/null | grep -q 'Architectures in the fat file'; then
      lipo -thin "$arch" "$bin" -output "$bin.thin" && mv "$bin.thin" "$bin"
    fi
    strip -x "$bin" 2>/dev/null || true
  done < <(machos "$work/Muselo.app")
  find "$work/Muselo.app/Contents/Frameworks" -depth \( -name '*.framework' -o -name '*.dylib' \) -print0 2>/dev/null |
    xargs -0 -I{} codesign --force --sign - --timestamp=none {}
  codesign --force --sign - --timestamp=none --entitlements "$entitlements" "$work/Muselo.app"
  codesign --verify --deep --strict "$work/Muselo.app"
  # ditto 保留 .app 里的符号链接与扩展属性（zip 命令会弄坏 Framework 结构）。
  ditto -c -k --sequesterRsrc --keepParent "$work/Muselo.app" "$out/muselo-macos-$name.zip"
  rm -rf "${work:?}"
done
