#!/bin/bash
# Installiert die Mac-App „Auswahl nach Bridge“ in deinen Programme-Ordner.
# Danach öffnet der Knopf „In Bridge öffnen“ auf der Galerie-Seite die App direkt.
set -e
cd "$(dirname "$0")"
APP="$HOME/Applications/Auswahl nach Bridge.app"
PB=/usr/libexec/PlistBuddy
echo "Installiere „Auswahl nach Bridge“ …"
mkdir -p "$HOME/Applications"
rm -rf "$APP"
osacompile -s -o "$APP" _intern/app.applescript
mkdir -p "$APP/Contents/Resources/werkzeug"
cp -R _intern/auswahl-nach-bridge.pl _intern/fenster.js _intern/lib "$APP/Contents/Resources/werkzeug/"
PL="$APP/Contents/Info.plist"
$PB -c "Delete :CFBundleIdentifier" "$PL" 2>/dev/null || true
$PB -c "Add :CFBundleIdentifier string at.jakobberger.auswahl-nach-bridge" "$PL"
$PB -c "Delete :CFBundleURLTypes" "$PL" 2>/dev/null || true
$PB -c "Add :CFBundleURLTypes array" \
    -c "Add :CFBundleURLTypes:0 dict" \
    -c "Add :CFBundleURLTypes:0:CFBundleURLName string Fotogalerie Bridge" \
    -c "Add :CFBundleURLTypes:0:CFBundleURLSchemes array" \
    -c "Add :CFBundleURLTypes:0:CFBundleURLSchemes:0 string fotogalerie-bridge" "$PL"
xattr -cr "$APP" 2>/dev/null || true
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true
LSR=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
[ -x "$LSR" ] && "$LSR" -f "$APP" || true
echo
echo "Fertig! Die App liegt hier: $APP"
echo "Auf der Galerie-Seite jetzt einfach „In Bridge öffnen“ drücken."
open -R "$APP"
