#!/bin/bash
# Compila in release e crea un vero bundle "USB Port Mapper.app" nella cartella build/.
# Uso:  bash Scripts/build_app.sh     (dalla cartella del progetto)
set -euo pipefail

cd "$(dirname "$0")/.."
APP_NAME="USB Port Mapper"
EXEC="USBPortMapper"
OUT="build/${APP_NAME}.app"

echo "▸ Compilazione (release)…"
swift build -c release
BIN="$(swift build -c release --show-bin-path)/${EXEC}"

echo "▸ Creazione bundle ${OUT}"
rm -rf "${OUT}"
mkdir -p "${OUT}/Contents/MacOS" "${OUT}/Contents/Resources"
cp "${BIN}" "${OUT}/Contents/MacOS/${EXEC}"
cp "Resources/AppIcon.icns" "${OUT}/Contents/Resources/AppIcon.icns"
# Traduzioni dell'interfaccia (it, en, es, fr, de, pt, ru, zh-Hans, ja)
cp -R Sources/USBPortMapper/Resources/*.lproj "${OUT}/Contents/Resources/"

cat > "${OUT}/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>it</string>
    <key>CFBundleExecutable</key><string>${EXEC}</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleLocalizations</key>
    <array>
        <string>it</string><string>en</string><string>es</string><string>fr</string><string>de</string>
        <string>pt</string><string>ru</string><string>zh-Hans</string><string>ja</string>
    </array>
    <key>CFBundleAllowMixedLocalizations</key><true/>
    <key>CFBundleIdentifier</key><string>com.hackintosh.usbportmapper</string>
    <key>CFBundleName</key><string>${APP_NAME}</string>
    <key>CFBundleDisplayName</key><string>${APP_NAME}</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSHumanReadableCopyright</key><string>Strumento per la mappatura USB su Hackintosh / OpenCore</string>
</dict>
</plist>
PLIST

# Firma ad‑hoc: sufficiente per eseguirla sul proprio Mac.
codesign --force --sign - "${OUT}" >/dev/null 2>&1 || echo "  (firma ad-hoc non riuscita, l'app funziona comunque in locale)"

# Forza il Finder/Dock ad aggiornare l'icona se il bundle esisteva già.
touch "${OUT}"

echo "✓ Fatto: ${OUT}"
echo "  Avvia con:  open \"${OUT}\""
