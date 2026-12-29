#!/bin/zsh
# Construit "All Converter.app" dans ./dist puis l'installe dans ~/Applications.
set -e
cd "$(dirname "$0")"
swift build -c release
APP="dist/All Converter.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/bin"
cp .build/release/AllConverter "$APP/Contents/MacOS/AllConverter"
# Outils embarqués (ffmpeg, cwebp, potrace, mobitool), fabriqués une fois par outils/construire.sh.
if [ -x outils/bin/ffmpeg ]; then
  cp outils/bin/* "$APP/Contents/Resources/bin/"
  cp -R outils/licences "$APP/Contents/Resources/licences"
else
  echo "Attention : outils/bin absent, l'app utilisera ceux de Homebrew. Pour les embarquer : outils/construire.sh"
fi
[ -f assets/AppIcon.icns ] && cp assets/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# Icône au format récent d'Apple (assets/AppIcon.icon compilé par actool) : garde le fond orange en mode sombre.
[ -f assets/Assets.car ] && cp assets/Assets.car "$APP/Contents/Resources/Assets.car"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>All Converter</string>
  <key>CFBundleDisplayName</key><string>All Converter</string>
  <key>CFBundleIdentifier</key><string>studio.liberum.allconverter</string>
  <key>CFBundleExecutable</key><string>AllConverter</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.2</string>
  <key>CFBundleVersion</key><string>3</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIconName</key><string>AppIcon</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>CFBundleDocumentTypes</key><array><dict>
    <key>CFBundleTypeName</key><string>Tout fichier</string>
    <key>CFBundleTypeRole</key><string>Viewer</string>
    <key>LSHandlerRank</key><string>Alternate</string>
    <key>LSItemContentTypes</key><array><string>public.item</string><string>public.folder</string></array>
  </dict></array>
</dict></plist>
PLIST
codesign --force --deep --sign - "$APP"
mkdir -p ~/Applications
rm -rf ~/Applications/"All Converter.app"
cp -R "$APP" ~/Applications/
echo "OK : ~/Applications/All Converter.app"
