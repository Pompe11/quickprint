#!/bin/zsh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
# 在临时目录里编译+签名，最后 ditto 到 dist。
# 原因：项目如果放在 iCloud 云盘（如 ~/Documents），FileProvider 会给 bundle 打上
# com.apple.FinderInfo / com.apple.fileprovider.* 扩展属性，codesign 直接拒签
# （resource fork, Finder information, or similar detritus not allowed）。
STAGE="${TMPDIR:-/tmp}/quickprint-build"
APP="$STAGE/快印.app"
OUT="$ROOT/dist/快印.app"
APEX="$APP/Contents/PlugIns/QuickPrintFinder.appex"

if [ -d /Applications/Xcode.app/Contents/Developer ]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

rm -rf "$STAGE"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APEX/Contents/MacOS"
cp "$ROOT/Info.plist" "$APP/Contents/Info.plist"
if [ -f "$ROOT/dist/AppIcon.icns" ]; then cp "$ROOT/dist/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"; fi

echo "编译主程序… ($(xcrun --find swiftc))"
# 通用二进制：Apple Silicon + Intel 各编一份再 lipo
for arch in arm64 x86_64; do
  xcrun swiftc -O -swift-version 5 \
    -target "$arch-apple-macos14.0" \
    -framework AppKit -framework PDFKit -framework UniformTypeIdentifiers \
    -o "$STAGE/QuickPrint-$arch" \
    "$ROOT/Sources/main.swift"
done
lipo -create "$STAGE/QuickPrint-arm64" "$STAGE/QuickPrint-x86_64" -output "$APP/Contents/MacOS/QuickPrint"

echo "编译访达扩展…"
cp "$ROOT/FinderExt/Info.plist" "$APEX/Contents/Info.plist"
for arch in arm64 x86_64; do
  xcrun swiftc -O -swift-version 5 \
    -target "$arch-apple-macos13.0" \
    -module-name QuickPrintFinderExt \
    -framework Cocoa -framework FinderSync \
    -Xlinker -e -Xlinker _NSExtensionMain \
    -o "$STAGE/QuickPrintFinder-$arch" \
    "$ROOT/FinderExt/FinderSync.swift"
done
lipo -create "$STAGE/QuickPrintFinder-arm64" "$STAGE/QuickPrintFinder-x86_64" -output "$APEX/Contents/MacOS/QuickPrintFinder"

echo "签名…"
xattr -cr "$APP"
codesign --force --sign - --entitlements "$ROOT/FinderExt/entitlements.plist" "$APEX"
# appex 签名后可能又带上扩展属性，外层签名前再清一次
xattr -cr "$APP"
codesign --force --sign - "$APP"
codesign --verify --deep --strict "$APP" && echo "签名校验通过"

mkdir -p "$ROOT/dist"
rm -rf "$OUT"
ditto --norsrc --noextattr "$APP" "$OUT"

# 顺手打个发布用的 zip：从 STAGE（干净目录）压，别从 dist 压——
# 项目放在 iCloud 目录时 dist 里的 bundle 会被 FileProvider 打上扩展属性，
# 解压后 codesign --verify 会报 resource fork / Finder information not allowed
ZIP="$ROOT/dist/QuickPrint.zip"
rm -f "$ZIP"
COPYFILE_DISABLE=1 ditto -c -k --norsrc --noextattr --keepParent "$APP" "$ZIP"
echo "完成：$OUT"
echo "发布包：$ZIP"
