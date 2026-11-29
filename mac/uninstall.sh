#!/bin/bash
# Stop the Mac checker and remove its background job.
#
#   mac/uninstall.sh          stop the job, keep the installed files
#   mac/uninstall.sh --all    also delete the installed files, key and log
set -euo pipefail

APP="$HOME/Library/Application Support/SkiWatch"
LABEL="com.skiwatch.checker"

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/$LABEL.plist"
echo "Background job removed."

if [ "${1:-}" = "--all" ]; then
  rm -rf "$APP"
  echo "Deleted: $APP"
else
  echo "Installed files kept in: $APP"
fi
