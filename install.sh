#!/bin/zsh
# CraftCrown 빌드 + 설치 (다시 실행하면 기능만 업데이트)
#   ./install.sh            기능(build/libCraftCrown.dylib)만 다시 빌드하고 재시작 — macOS 권한 유지됨
#   ./install.sh --launcher 실행기 앱까지 새로 만듦 — 이 경우 손쉬운 사용·입력 모니터링 권한을 다시 켜야 함
set -e
cd "$(dirname "$0")"
APP="$HOME/Applications/CraftCrown.app"
LABEL="com.kyeokyeo.craftcrown"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"

mkdir -p build "$HOME/Library/Logs"
swiftc -O -emit-library src/core.swift src/settings.swift -o build/libCraftCrown.new.dylib
swift test/selftest.swift build/libCraftCrown.new.dylib  # 실패하면 set -e 로 여기서 멈춤, 기존 dylib 유지
mv build/libCraftCrown.new.dylib build/libCraftCrown.dylib
codesign --force --sign - build/libCraftCrown.dylib 2>/dev/null

if [[ "$1" == "--launcher" || ! -x "$APP/Contents/MacOS/CraftCrown" ]]; then
  mkdir -p "$APP/Contents/MacOS"
  swiftc -O src/launcher.swift -o "$APP/Contents/MacOS/CraftCrown"
  cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>$LABEL</string>
  <key>CFBundleName</key><string>CraftCrown</string>
  <key>CFBundleExecutable</key><string>CraftCrown</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleVersion</key><string>2</string>
  <key>LSUIElement</key><true/>
</dict></plist>
EOF
  codesign --force --sign - --identifier "$LABEL" "$APP"
  echo "실행기 새로 만듦 → 시스템 설정에서 손쉬운 사용·입력 모니터링 권한을 다시 켜 주세요"
fi

cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>$APP/Contents/MacOS/CraftCrown</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>StandardOutPath</key><string>$HOME/Library/Logs/CraftCrown.log</string>
  <key>StandardErrorPath</key><string>$HOME/Library/Logs/CraftCrown.log</string>
</dict></plist>
EOF
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null && sleep 1 || true
launchctl bootstrap "gui/$(id -u)" "$PLIST"
echo "설치 완료. 로그: ~/Library/Logs/CraftCrown.log"
