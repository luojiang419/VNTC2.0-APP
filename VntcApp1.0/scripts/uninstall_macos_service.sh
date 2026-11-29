#!/bin/bash
set -euo pipefail
test "$(id -u)" = 0
LABEL=top.wherewego.vnt.core
launchctl bootout "system/$LABEL"
rm -f "/Library/LaunchDaemons/$LABEL.plist" "/Library/PrivilegedHelperTools/$LABEL"
echo 'VNT 后台服务已卸载，组网配置保留'
