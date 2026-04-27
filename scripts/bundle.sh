#!/bin/bash
# Build Brain Dump into a runnable .app bundle.
# Uses swiftc directly (SwiftPM manifest linking is broken on this Xcode
# Command Line Tools install — known duplicate-modulemap bug).
set -euo pipefail

APP_NAME="Glass"
BUNDLE_ID="com.arun.glass"
VERSION="1.0"

cd "$(dirname "$0")/.."

OUT_DIR="build"
mkdir -p "$OUT_DIR"

# --- Workaround: hide the stale duplicate modulemap via VFS overlay -----
# /Library/Developer/CommandLineTools/usr/include/swift/ ships two near-identical
# modulemap files (module.modulemap from 2023 and bridging.modulemap from 2025)
# both defining module 'SwiftBridging'. Clang errors with "redefinition of module".
# The overlay swaps the old module.modulemap for an empty file.
# If your CLT install is clean (only bridging.modulemap present), this is a no-op.
WORK=/tmp/bd-build
mkdir -p "$WORK"
: > "$WORK/empty.modulemap"
cat > "$WORK/overlay.yaml" <<EOF
{
  "version": 0,
  "use-external-names": false,
  "roots": [
    {
      "type": "directory",
      "name": "/Library/Developer/CommandLineTools/usr/include/swift",
      "contents": [
        {
          "type": "file",
          "name": "module.modulemap",
          "external-contents": "$WORK/empty.modulemap"
        }
      ]
    }
  ]
}
EOF

echo "→ Compiling Swift sources…"
swiftc -target arm64-apple-macosx14.0 \
       -O \
       -parse-as-library \
       -Xfrontend -vfsoverlay -Xfrontend "$WORK/overlay.yaml" \
       -Xcc -ivfsoverlay -Xcc "$WORK/overlay.yaml" \
       -module-cache-path "$WORK/modcache" \
       Sources/BrainDumpApp/*.swift \
       -o "$OUT_DIR/$APP_NAME"

APP_DIR="$OUT_DIR/$APP_NAME.app"
CONTENTS="$APP_DIR/Contents"
MAC_OS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"

rm -rf "$APP_DIR"
mkdir -p "$MAC_OS" "$RESOURCES"

mv "$OUT_DIR/$APP_NAME" "$MAC_OS/$APP_NAME"
chmod +x "$MAC_OS/$APP_NAME"

cat > "$CONTENTS/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>$APP_NAME</string>
  <key>CFBundleDisplayName</key><string>Glass</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleExecutable</key><string>$APP_NAME</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
  <key>NSHumanReadableCopyright</key><string>Arun · Glass</string>
</dict>
</plist>
EOF

echo "✅ Built $APP_DIR"
echo "   Run:   open $APP_DIR"
