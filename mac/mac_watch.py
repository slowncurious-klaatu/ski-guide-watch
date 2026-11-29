#!/usr/bin/env python3
"""Run the stock check on this Mac instead of on GitHub.

It reuses check_stock.py and changes only what happens around it:
  - state and secrets live next to this file (the folder install.sh creates),
  - every alert also shows a Mac notification with a sound,
  - an "In stock" alert opens the shop's checkout in the browser with the
    jacket already in the cart. Paying is still up to you.

Run with --test to send a test alert without checking the shops.
"""
import datetime
import os
import subprocess
import sys

HOME = os.path.dirname(os.path.abspath(__file__))
os.chdir(HOME)
sys.path.insert(0, HOME)

import check_stock as cs  # noqa: E402  (must come after the path is set)

LOG_FILE = "watch.log"
LOG_LIMIT = 500_000  # bytes; the log is emptied when it grows past this
IN_STOCK_PRIORITY = 5  # check_stock.py uses this priority only for "In stock" alerts


def read_file(name):
    try:
        with open(os.path.join(HOME, name), encoding="utf-8") as fh:
            return fh.read().strip()
    except FileNotFoundError:
        return ""


def mac_alert(title, message):
    script = 'display notification (item 2 of argv) with title (item 1 of argv) sound name "Glass"'
    subprocess.run(
        ["osascript", "-e", "on run argv", "-e", script, "-e", "end run", title, message],
        check=False,
        capture_output=True,
        timeout=20,
    )


send_to_phone = cs.notify


def notify(title, message, click=None, priority=4):
    """Alert on the Mac first, then the phone. Never stops the run."""
    mac_alert(title, message)
    if priority >= IN_STOCK_PRIORITY and click and click.startswith("https://"):
        subprocess.run(["open", click], check=False)
    try:
        send_to_phone(title, message, click=click, priority=priority)
    except Exception as err:
        print(f"  (the phone alert failed: {err})")
    return True


def main():
    try:
        if os.path.getsize(LOG_FILE) > LOG_LIMIT:
            open(LOG_FILE, "w").close()
    except OSError:
        pass
    print(datetime.datetime.now().strftime("--- %Y-%m-%d %H:%M:%S"), flush=True)

    # The phone alert is optional: it needs both files below.
    os.environ.pop("NTFY_TOPIC", None)
    os.environ["VAPID_PRIVATE_KEY"] = read_file("vapid-private-key.txt")
    os.environ["PUSH_SUBSCRIPTION"] = read_file("device-code.json")
    if "--test" in sys.argv:
        os.environ["TEST_NOTIFY"] = "1"
    else:
        os.environ.pop("TEST_NOTIFY", None)

    cs.FAILURES_BEFORE_ALERT = 30  # at one check every 2 minutes, an hour of failures
    cs.notify = notify
    return cs.main()


if __name__ == "__main__":
    sys.exit(main())
