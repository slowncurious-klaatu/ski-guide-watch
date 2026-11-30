#!/bin/bash
# Install or update the Mac checker.
#
#   mac/install.sh            install the files and start the background job
#   mac/install.sh --no-start install the files only
#
# Everything it needs is copied to ~/Library/Application Support/SkiWatch, so the job
# keeps working wherever this project folder lives. Run it again after changing
# check_stock.py or mac/mac_watch.py.
set -euo pipefail

SRC="$(cd "$(dirname "$0")/.." && pwd)"
APP="$HOME/Library/Application Support/SkiWatch"
LABEL="com.skiwatch.checker"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
TICK=30  # the job wakes every 30 seconds; mac_watch.py decides whether a check is due

mkdir -p "$APP"
chmod 700 "$APP"
cp "$SRC/check_stock.py" "$SRC/mac/mac_watch.py" "$APP/"

if [ ! -x "$APP/venv/bin/python" ]; then
  "${PYTHON:-python3}" -m venv "$APP/venv"
fi
"$APP/venv/bin/python" -m pip install --quiet --disable-pip-version-check -r "$SRC/requirements.txt"

# The private push key, if this project folder has one and it is not installed yet.
if [ -f "$SRC/.local/vapid-private-key.txt" ] && [ ! -f "$APP/vapid-private-key.txt" ]; then
  install -m 600 "$SRC/.local/vapid-private-key.txt" "$APP/vapid-private-key.txt"
fi

# EVERY_SECONDS=300 mac/install.sh sets how often to check without opening the app.
if [ -n "${EVERY_SECONDS:-}" ]; then
  printf '{"interval": %d}\n' "$EVERY_SECONDS" > "$APP/settings.json"
fi

mkdir -p "$HOME/Library/LaunchAgents"
cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array>
    <string>$APP/venv/bin/python</string>
    <string>$APP/mac_watch.py</string>
  </array>
  <key>WorkingDirectory</key><string>$APP</string>
  <key>StartInterval</key><integer>$TICK</integer>
  <key>RunAtLoad</key><true/>
  <key>StandardOutPath</key><string>$APP/watch.log</string>
  <key>StandardErrorPath</key><string>$APP/watch.log</string>
</dict>
</plist>
EOF

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
if [ "${1:-}" = "--no-start" ]; then
  echo "Installed in: $APP (background job not started)"
else
  launchctl bootstrap "gui/$(id -u)" "$PLIST"
  echo "Installed in: $APP"
  echo "Checking while this Mac is awake. Change how often in the Ski Watch app."
fi
