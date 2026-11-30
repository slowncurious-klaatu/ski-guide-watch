#!/usr/bin/env python3
"""Run the stock check on this Mac instead of on GitHub.

It reuses check_stock.py and changes only what happens around it:
  - state and secrets live next to this file (the folder install.sh creates),
  - every alert also shows a Mac notification with a sound,
  - an "In stock" alert opens the shop's checkout in the browser with the
    jacket already in the cart. Paying is still up to you,
  - progress is written to status.json and history.jsonl while it runs, which
    is what the Ski Watch app (macapp/) displays.

Run with --test to send a test alert without checking the shops.
A file named "paused" next to this script makes every run skip the check.
"""
import datetime
import json
import os
import subprocess
import sys
import time

HOME = os.path.dirname(os.path.abspath(__file__))
os.chdir(HOME)
sys.path.insert(0, HOME)

import check_stock as cs  # noqa: E402  (must come after the path is set)

LOG_FILE = "watch.log"
LOG_LIMIT = 500_000  # bytes; the log is emptied when it grows past this
STATUS_FILE = "status.json"
HISTORY_FILE = "history.jsonl"
HISTORY_KEEP = 400  # runs
PAUSE_FILE = "paused"
IN_STOCK_PRIORITY = 5  # check_stock.py uses this priority only for "In stock" alerts
SHORT_SIZES = {"x-small": "XS", "small": "S", "medium": "M", "large": "L", "x-large": "XL",
               "xx-large": "XXL", "2x-large": "XXL", "3x-large": "3XL", "xxx-large": "3XL"}


def read_file(name):
    try:
        with open(os.path.join(HOME, name), encoding="utf-8") as fh:
            return fh.read().strip()
    except FileNotFoundError:
        return ""


# ---- Alerts --------------------------------------------------------------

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


# ---- Live status for the app ---------------------------------------------

status = {}
seen_products = []  # (page url, product data) for the shop being checked
fetch_json = cs.fetch_json
check_one_shop = cs.check_shop


def save_status():
    tmp = STATUS_FILE + ".tmp"
    with open(tmp, "w", encoding="utf-8") as fh:
        json.dump(status, fh)
    os.replace(tmp, STATUS_FILE)  # the app never sees a half-written file


def load_status():
    try:
        with open(STATUS_FILE, encoding="utf-8") as fh:
            old = json.load(fh)
    except (FileNotFoundError, json.JSONDecodeError):
        old = {}
    known = {shop.get("name"): shop for shop in old.get("shops", [])}
    status.clear()
    status.update(old)
    # One entry per shop in SHOPS, keeping what the last run saw until this run replaces it.
    status["shops"] = [
        dict(known.get(shop["name"], {"products": [], "problems": [], "mediums": 0}),
             name=shop["name"], site=shop["base"], state="waiting")
        for shop in cs.SHOPS
    ]


def remembering_fetch(url):
    data = fetch_json(url)
    if url.endswith(".js") and isinstance(data, dict) and "variants" in data:
        seen_products.append((url[:-3], data))
    return data


def describe(shop, url, product):
    """What the app shows for one product page: every variant and whether it can be bought."""
    names = [str(option.get("name", "")).lower() if isinstance(option, dict) else str(option).lower()
             for option in product.get("options", [])]
    size_at = names.index("size") if "size" in names else None
    variants = []
    for variant in product.get("variants", []):
        parts = [str(part) for part in (variant.get("options") or [])]
        if size_at is not None and size_at < len(parts):
            size = parts[size_at]
            group = " / ".join(part for at, part in enumerate(parts) if at != size_at)
        else:
            size, group = variant.get("title") or "?", ""
        variants.append({
            "size": SHORT_SIZES.get(size.strip().lower(), size),
            "group": group,
            "available": bool(variant.get("available")),
            "wanted": cs.is_wanted_size(variant),
            "price": (variant.get("price") or 0) / 100,
            "cart": f"{shop['base']}/cart/{variant.get('id')}:1",
        })
    # Some shops list each colour as its own page with the same title; the page name tells them apart.
    page = url.rsplit("/", 1)[-1]
    words = page.rsplit("_", 1)[-1].split("-") if "_" in page else []
    detail = " ".join(word.upper() if word in ("ii", "iii", "iv") else word.capitalize() for word in words)
    return {"title": product.get("title") or "", "detail": detail, "url": url, "variants": variants}


def check_shop(shop):
    entry = next(item for item in status["shops"] if item["name"] == shop["name"])
    entry["state"] = "checking"
    status["checking"] = shop["name"]
    save_status()

    seen_products.clear()
    hits, problems = check_one_shop(shop)

    entry["products"] = [
        describe(shop, url, product)
        for url, product in seen_products
        if cs.title_matches(product.get("title"), url.rsplit("/", 1)[-1])
    ]
    entry["problems"] = [str(problem) for problem in problems]
    entry["mediums"] = len(hits)
    entry["state"] = "problem" if problems else "ok"
    entry["checked_at"] = time.time()
    status["checking"] = None
    save_status()
    return hits, problems


def add_history(started, mediums):
    line = json.dumps({
        "at": started,
        "seconds": round(time.time() - started, 2),
        "mediums": mediums,
        "problems": sum(1 for shop in status["shops"] if shop.get("problems")),
    })
    try:
        with open(HISTORY_FILE, encoding="utf-8") as fh:
            lines = fh.read().splitlines()
    except FileNotFoundError:
        lines = []
    lines = (lines + [line])[-HISTORY_KEEP:]
    with open(HISTORY_FILE + ".tmp", "w", encoding="utf-8") as fh:
        fh.write("\n".join(lines) + "\n")
    os.replace(HISTORY_FILE + ".tmp", HISTORY_FILE)


def run_check():
    started = time.time()
    load_status()
    status.update({
        "state": "checking",
        "checking": None,
        "run_started": started,
        "interval": float(os.environ.get("SKIWATCH_INTERVAL", "120")),
        "phone_alerts": bool(os.environ["VAPID_PRIVATE_KEY"] and os.environ["PUSH_SUBSCRIPTION"]),
        "error": None,
    })
    save_status()

    cs.fetch_json = remembering_fetch
    cs.check_shop = check_shop
    code = 1
    try:
        code = cs.main()
    except Exception as err:
        status["error"] = f"{type(err).__name__}: {err}"
        raise
    finally:
        try:
            with open(cs.STATE_FILE, encoding="utf-8") as fh:
                status["in_stock"] = list(json.load(fh).get("in_stock", {}).values())
        except (FileNotFoundError, json.JSONDecodeError):
            status["in_stock"] = []
        for shop in status["shops"]:
            if shop["state"] in ("waiting", "checking"):
                shop["state"] = "problem"
        status.update({"state": "idle", "checking": None, "last_finished": time.time()})
        save_status()
        add_history(started, len(status["in_stock"]))
    return code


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
    cs.FAILURES_BEFORE_ALERT = 30  # at one check every 2 minutes, an hour of failures
    cs.notify = notify

    if "--test" in sys.argv:
        os.environ["TEST_NOTIFY"] = "1"
        return cs.main()
    os.environ.pop("TEST_NOTIFY", None)

    if os.path.exists(PAUSE_FILE):
        print("paused: no check this time")
        return 0
    return run_check()


if __name__ == "__main__":
    sys.exit(main())
