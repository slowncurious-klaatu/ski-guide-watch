#!/usr/bin/env python3
"""Run the stock check on this Mac instead of on GitHub.

It reuses check_stock.py and changes only what happens around it:
  - state and secrets live next to this file (the folder install.sh creates),
  - every alert also shows a Mac notification with a sound,
  - an "In stock" alert opens the shop's checkout in the browser with the
    jacket already in the cart. Paying is still up to you,
  - progress is written to status.json and history.jsonl while it runs, which
    is what the Ski Watch app (macapp/) displays,
  - alert rules from rules.json decide which Mediums may alert, and listings.json
    remembers when each variant was last in stock and what it cost.

Run with --test to send a test alert without checking the shops.
A file named "paused" next to this script makes every run skip the check.
How often it checks comes from settings.json, which the app writes.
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
HISTORY_KEEP = 6000  # runs: a little over a week at one check every 2 minutes
RULES_FILE = "rules.json"        # alert rules, written by the app
LISTINGS_FILE = "listings.json"  # what has been seen of each variant over time
GITHUB_REPO = "slowncurious-klaatu/ski-guide-watch"  # where the backup check runs
CONDITION_RANK = {"any": 0, "fair": 1, "good": 2, "great": 3, "very good": 3, "excellent": 4,
                  "like new": 5, "new": 6}
PAUSE_FILE = "paused"
SETTINGS_FILE = "settings.json"  # {"interval": seconds between checks}, written by the app
FORCE_FILE = "check-now"         # the app creates this to ask for a check right away
DEFAULT_INTERVAL = 120
TICK = 30  # how often the background job wakes this script; also the shortest interval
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
run = {}  # things one run needs but the app does not: the per-variant history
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
    run["requests"] = run.get("requests", 0) + 1
    data = fetch_json(url)
    if url.endswith(".js") and isinstance(data, dict) and "variants" in data:
        seen_products.append((url[:-3], data))
    return data


def load_json(name, default):
    try:
        with open(name, encoding="utf-8") as fh:
            return json.load(fh)
    except (FileNotFoundError, json.JSONDecodeError):
        return default


def save_json(name, data):
    with open(name + ".tmp", "w", encoding="utf-8") as fh:
        json.dump(data, fh)
    os.replace(name + ".tmp", name)


# ---- Alert rules -----------------------------------------------------------
# rules.json is written by the app: {"max_price": 700, "min_condition": "excellent",
# "excluded_colours": ["Viper Yellow"]}. Anything missing means "no limit".

def muted_reason(rules, price, condition, colour):
    """Why a rule keeps this variant from alerting, or None when it may alert."""
    limit = rules.get("max_price")
    if limit and price > float(limit):
        return f"Over ${float(limit):,.0f}"
    wanted = CONDITION_RANK.get(str(rules.get("min_condition") or "any").lower(), 0)
    # A listing without a condition is new stock; an unknown condition is let through.
    have = CONDITION_RANK.get(condition.lower(), 99) if condition else 99
    if have < wanted:
        return f"Below {str(rules['min_condition']).capitalize()}"
    if colour and colour.lower() in {str(c).lower() for c in rules.get("excluded_colours") or []}:
        return "Colour excluded"
    return None


def describe(shop, url, product, rules, listings, now):
    """What the app shows for one product page: every variant, whether it can be
    bought, whether a rule mutes it, and what has been seen of it so far."""
    names = [str(option.get("name", "")).lower() if isinstance(option, dict) else str(option).lower()
             for option in product.get("options", [])]

    def option_at(*wanted_names):
        return next((at for at, name in enumerate(names) if name in wanted_names), None)

    size_at, colour_at, condition_at = option_at("size"), option_at("color", "colour"), option_at("condition")
    # Some shops list each colour as its own page with the same title; the page name tells them apart.
    page = url.rsplit("/", 1)[-1]
    words = page.rsplit("_", 1)[-1].split("-") if "_" in page else []
    detail = " ".join(word.upper() if word in ("ii", "iii", "iv") else word.capitalize() for word in words)

    variants, muted_ids = [], set()
    for variant in product.get("variants", []):
        parts = [str(part) for part in (variant.get("options") or [])]

        def part(at):
            return parts[at] if at is not None and at < len(parts) else ""

        if size_at is not None and size_at < len(parts):
            size = parts[size_at]
            group = " / ".join(text for at, text in enumerate(parts) if at != size_at)
        else:
            size, group = variant.get("title") or "?", ""
        price = (variant.get("price") or 0) / 100
        available = bool(variant.get("available"))
        wanted = cs.is_wanted_size(variant)
        colour, condition = part(colour_at) or detail, part(condition_at)
        muted = muted_reason(rules, price, condition, colour) if wanted else None
        if muted:
            muted_ids.add(variant.get("id"))
        cart = f"{shop['base']}/cart/{variant.get('id')}:1"

        # What has been seen of this exact variant over time.
        seen = listings.setdefault(cart, {"first_seen": now, "price": price})
        if price != seen["price"]:
            seen.update(price_previous=seen["price"], price_changed_at=now, price=price)
        if available:
            seen["available_since"] = seen.get("available_since") or now
        elif seen.get("available_since"):
            seen.update(last_start=seen["available_since"], last_end=now, available_since=None)
        seen["seen_at"] = now

        variants.append({
            "size": SHORT_SIZES.get(size.strip().lower(), size),
            "group": group,
            "colour": colour,
            "condition": condition,
            "available": available,
            "wanted": wanted,
            "muted": muted,
            "price": price,
            "cart": cart,
            "first_seen": seen["first_seen"],
            "available_since": seen.get("available_since"),
            "last_start": seen.get("last_start"),
            "last_end": seen.get("last_end"),
            "price_previous": seen.get("price_previous"),
            "price_changed_at": seen.get("price_changed_at"),
        })
    return {"title": product.get("title") or "", "detail": detail, "url": url, "variants": variants}, muted_ids


def check_shop(shop):
    entry = next(item for item in status["shops"] if item["name"] == shop["name"])
    entry["state"] = "checking"
    status["checking"] = shop["name"]
    save_status()

    seen_products.clear()
    hits, problems = check_one_shop(shop)

    rules, listings, now = status["rules"], run["listings"], time.time()
    products, muted_ids = [], set()
    for url, product in seen_products:
        if cs.title_matches(product.get("title"), url.rsplit("/", 1)[-1]):
            described, muted = describe(shop, url, product, rules, listings, now)
            products.append(described)
            muted_ids |= muted
    # A Medium that a rule mutes is shown in the app but never alerts.
    hits = {key: hit for key, hit in hits.items() if key.rsplit("|", 1)[-1] not in {str(i) for i in muted_ids}}

    entry["products"] = products
    entry["problems"] = [str(problem) for problem in problems]
    entry["mediums"] = len(hits)
    entry["state"] = "problem" if problems else "ok"
    entry["checked_at"] = time.time()
    status["checking"] = None
    save_status()
    return hits, problems


def check_github():
    """Is the GitHub backup actually running on its schedule? Asked at most every 10 minutes."""
    known = status.get("github") or {}
    if time.time() - known.get("checked_at", 0) < 600:
        return
    try:
        data = fetch_json(f"https://api.github.com/repos/{GITHUB_REPO}/actions/workflows/watch.yml/runs"
                          "?event=schedule&per_page=1")
        runs = data.get("workflow_runs") or []
        last = None
        if runs:
            stamp = runs[0]["created_at"].replace("Z", "+00:00")
            last = datetime.datetime.fromisoformat(stamp).timestamp()
        status["github"] = {"scheduled_runs": data.get("total_count", 0), "last_scheduled": last,
                            "checked_at": time.time()}
    except Exception as err:
        print(f"  (could not ask GitHub about its schedule: {type(err).__name__})")
        status["github"] = dict(known, checked_at=time.time() - 300)  # try again in 5 minutes


def add_history(started, mediums):
    line = json.dumps({
        "at": started,
        "seconds": round(time.time() - started, 2),
        "mediums": mediums,
        "problems": sum(1 for shop in status["shops"] if shop.get("problems")),
        "every": status.get("interval"),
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


def run_check(interval):
    started = time.time()
    load_status()
    status.update({
        "state": "checking",
        "checking": None,
        "run_started": started,
        "interval": interval,
        "phone_alerts": bool(os.environ["VAPID_PRIVATE_KEY"] and os.environ["PUSH_SUBSCRIPTION"]),
        "error": None,
        "rules": load_json(RULES_FILE, {}),
    })
    run["listings"] = load_json(LISTINGS_FILE, {})
    run["requests"] = 0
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
        # Forget variants no shop has listed for a month, then keep the rest for next time.
        month_ago = time.time() - 30 * 86400
        save_json(LISTINGS_FILE, {key: seen for key, seen in run["listings"].items()
                                  if seen.get("seen_at", 0) > month_ago})
        status["requests"] = run["requests"]  # pages asked of the shops this run
        check_github()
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
    testing = "--test" in sys.argv
    # The background job wakes this script every 30 seconds; most times there is
    # nothing to do. A check runs when one is due, or when the app asked for one.
    interval = max(float(load_json(SETTINGS_FILE, {}).get("interval") or DEFAULT_INTERVAL), TICK)
    forced = os.path.exists(FORCE_FILE)
    if forced:
        os.remove(FORCE_FILE)
    if not testing:
        if os.path.exists(PAUSE_FILE):
            return 0
        last = load_json(STATUS_FILE, {}).get("run_started") or 0
        if not forced and time.time() - last < interval - 5:
            return 0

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
    cs.FAILURES_BEFORE_ALERT = max(3, round(3600 / interval))  # about an hour of failures
    cs.notify = notify

    if testing:
        os.environ["TEST_NOTIFY"] = "1"
        return cs.main()
    os.environ.pop("TEST_NOTIFY", None)
    return run_check(interval)


if __name__ == "__main__":
    sys.exit(main())
