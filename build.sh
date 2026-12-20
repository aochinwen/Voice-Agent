#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

echo "Building hid_bridge..."
clang -O2 -Wall hid_bridge.c -o hid_bridge -framework IOKit -framework CoreFoundation

echo "Building click_send..."
swiftc -O click_send.swift -o click_send -framework Cocoa -framework ApplicationServices

echo "Building Voice Agent.app..."
mkdir -p "Voice Agent.app/Contents/MacOS"
cat > "Voice Agent.app/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key>
  <string>Voice Agent</string>
  <key>CFBundleIdentifier</key>
  <string>local.voiceagent.hud</string>
  <key>CFBundleName</key>
  <string>Voice Agent</string>
  <key>CFBundleDisplayName</key>
  <string>Voice Agent</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>1.1</string>
  <key>NSMicrophoneUsageDescription</key>
  <string>Voice Agent uses your microphone for continuous speech-to-text input.</string>
  <key>NSSpeechRecognitionUsageDescription</key>
  <string>Voice Agent transcribes your speech directly into the reply box.</string>
</dict>
</plist>
EOF

swiftc -O MacropadHUD.swift -o "Voice Agent.app/Contents/MacOS/Voice Agent" \
  -framework Cocoa -framework AVFoundation -framework Speech -framework QuartzCore -framework UniformTypeIdentifiers

chmod +x notify_agent.py build.sh
echo "Done! Run 'node server.mjs' and 'open \"Voice Agent.app\"' to start."
