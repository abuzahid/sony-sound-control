#!/bin/zsh
# Builds build/XM5 Control.app. With --install, also copies it to ~/Applications.
set -euo pipefail
cd "${0:A:h:h}"
APP="build/XM5 Control.app"
mkdir -p build
swift build -c release --product XM5Control &
BUILD=$!
[[ build/AppIcon.icns -nt scripts/make-icon.swift ]] || { swift scripts/make-icon.swift build/AppIcon.iconset && iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns; }
wait $BUILD
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/XM5Control" "$APP/Contents/MacOS/"
cp Resources/Info.plist "$APP/Contents/"
cp build/AppIcon.icns THIRD_PARTY_NOTICES.md "$APP/Contents/Resources/"
# Describes the app's Shortcuts actions to macOS. Xcode does this for its own projects; here it is a separate step.
INTERMEDIATES=.build/out/Intermediates.noindex/XM5Control.build/Release
CONSTANTS=(${(f)"$(find $INTERMEDIATES -name '*.swiftconstvalues' 2>/dev/null)"})
if (( ${#CONSTANTS} )); then
  print -l $PWD/$^CONSTANTS > build/constants.txt
  find "$PWD/Sources/XM5Control" -name '*.swift' > build/sources.txt
  DEVELOPER=$(xcode-select -p)
  xcrun appintentsmetadataprocessor --output "$APP/Contents/Resources" --toolchain-dir "$DEVELOPER/Toolchains/XcodeDefault.xctoolchain" \
    --module-name XM5Control --sdk-root "$(xcrun --sdk macosx --show-sdk-path)" --xcode-version "$(xcodebuild -version | awk '/Build/{print $3}')" \
    --platform-family macOS --deployment-target 15.0 --target-triple "$(uname -m)-apple-macos15.0" \
    --source-file-list build/sources.txt --swift-const-vals-list build/constants.txt --force --quiet-warnings > build/intents.log 2>&1 \
    || echo "Shortcuts actions were not added; see build/intents.log"
fi
# The stable identifier keeps the Bluetooth permission across rebuilds.
codesign --force --sign - --identifier local.xm5control --requirements '=designated => identifier "local.xm5control"' "$APP"
codesign --verify --strict "$APP"
if [[ "${1:-}" == --install ]]; then
  mkdir -p ~/Applications
  rm -rf ~/Applications/"XM5 Control.app"
  ditto "$APP" ~/Applications/"XM5 Control.app"
  echo "Installed to ~/Applications/XM5 Control.app"
fi
