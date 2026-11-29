#!/bin/bash
set -euo pipefail
umask 077
USER_ID="${1:?需要授权用户 UID}"
case "$USER_ID" in *[!0-9]*|'') exit 1 ;; esac
SOURCE_DIR="$(cd "$(dirname "$0")" && pwd)"
LABEL=top.wherewego.vnt.core
HELPER="/Library/PrivilegedHelperTools/$LABEL"
PLIST="/Library/LaunchDaemons/$LABEL.plist"
SERVICE_ROOT='/Library/Application Support/VNTC/Service'
test "$(id -u)" = 0
test -x "$SOURCE_DIR/vnt_macos_service"
install -d -o root -g wheel -m 755 /Library/PrivilegedHelperTools
install -d -o root -g wheel -m 700 "$SERVICE_ROOT"

# 将旧版 root 界面的实际数据迁回登录用户，仅首次安装执行。
if [ ! -e "$SERVICE_ROOT/gui-migration-complete" ]; then
  USER_NAME="$(id -un "$USER_ID")"
  USER_DIR="$(dscl . -read "/Users/$USER_NAME" NFSHomeDirectory | sed 's/^NFSHomeDirectory: //')"
  ROOT_DATA='/var/root/Library/Application Support/top.wherewego.vntApp'
  USER_DATA="$USER_DIR/Library/Application Support/top.wherewego.vntApp"
  if [ -d "$ROOT_DATA" ] && [ ! -e "$USER_DATA" ]; then
    ditto "$ROOT_DATA" "$USER_DATA"
    chown -R "$USER_ID:$(id -g "$USER_NAME")" "$USER_DATA"
  fi
  if [ -f /var/root/Library/Preferences/top.wherewego.vntApp.plist ]; then
    PREFS_TEMP="$(mktemp /tmp/vnt-preferences.XXXXXX)"
    defaults export top.wherewego.vntApp - > "$PREFS_TEMP"
    chown "$USER_ID" "$PREFS_TEMP"
    sudo -u "$USER_NAME" defaults import top.wherewego.vntApp "$PREFS_TEMP"
    rm -f "$PREFS_TEMP"
  fi
  sudo -u "$USER_NAME" defaults delete top.wherewego.vntApp flutter.is-close-app 2>/dev/null || true
  touch "$SERVICE_ROOT/gui-migration-complete"
fi
launchctl bootout "system/$LABEL" 2>/dev/null || true
install -o root -g wheel -m 755 "$SOURCE_DIR/vnt_macos_service" "$HELPER"
cat > "$PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>$LABEL</string>
<key>ProgramArguments</key><array><string>$HELPER</string><string>$USER_ID</string></array>
<key>RunAtLoad</key><true/>
<key>KeepAlive</key><true/>
<key>Umask</key><integer>63</integer>
<key>StandardOutPath</key><string>$SERVICE_ROOT/launchd.stdout.log</string>
<key>StandardErrorPath</key><string>$SERVICE_ROOT/launchd.stderr.log</string>
</dict></plist>
PLIST
chown root:wheel "$PLIST"
chmod 644 "$PLIST"
plutil -lint "$PLIST"
launchctl bootstrap system "$PLIST"
echo VNT_MACOS_SERVICE_INSTALLED
