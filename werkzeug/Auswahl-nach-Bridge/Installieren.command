#!/bin/bash
# Installiert / aktualisiert die Mac-App „Auswahl nach Bridge“.
# Die Werkzeug-Dateien kommen nach ~/Library/Application Support/Auswahl nach Bridge/werkzeug.
# Die App selbst wird nur neu gebaut, wenn sie sich geändert hat – dann behält macOS ihre Erlaubnisse.
set -e
cd "$(dirname "$0")"
APP="$HOME/Applications/Auswahl nach Bridge.app"
SUP="$HOME/Library/Application Support/Auswahl nach Bridge"
PB=/usr/libexec/PlistBuddy
echo "Installiere „Auswahl nach Bridge“ …"

# 1. Werkzeug-Dateien (immer aktualisieren)
mkdir -p "$SUP"
rm -rf "$SUP/werkzeug.neu"
mkdir -p "$SUP/werkzeug.neu"
cp -R _intern/auswahl-nach-bridge.pl _intern/mitlaufen.js _intern/lib "$SUP/werkzeug.neu/"
rm -rf "$SUP/werkzeug"
mv "$SUP/werkzeug.neu" "$SUP/werkzeug"
xattr -cr "$SUP/werkzeug" 2>/dev/null || true

# 2. App nur bauen, wenn neu oder geändert
if [ -d "$APP" ] && cmp -s _intern/app.applescript "$SUP/app.applescript" && codesign --verify "$APP" >/dev/null 2>&1; then
  echo "App ist schon aktuell – deine Erlaubnisse bleiben erhalten."
else
  osascript -e 'tell application id "at.jakobberger.auswahl-nach-bridge" to quit' >/dev/null 2>&1 || true
  mkdir -p "$HOME/Applications"
  rm -rf "$APP"
  osacompile -s -o "$APP" _intern/app.applescript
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
  cp _intern/app.applescript "$SUP/app.applescript"
  echo "App neu gebaut. macOS fragt beim ersten Mitlaufen einmal nach „Bildschirmaufnahme“."
fi
echo
echo "Fertig! Die App liegt hier: $APP"
echo "Auf der Galerie-Seite jetzt einfach „In Bridge öffnen“ drücken."
