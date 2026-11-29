#!/usr/bin/env python3
"""Watch Shopify-based shops for a men's Medium Arc'teryx Ski Guide Jacket.

Each run:
  1. asks every shop for its product data (known pages plus a search),
  2. looks for a Medium variant marked available,
  3. compares with the previous run (state.json),
  4. sends a push notification for anything newly in stock: to the home-screen
     app (docs/) when VAPID_PRIVATE_KEY and PUSH_SUBSCRIPTION are set, and
     through ntfy when NTFY_TOPIC is set.

Checking uses only the Python standard library. Sending to the app needs the
pywebpush package (requirements.txt), which the workflow installs.
"""
import datetime
import json
import os
import sys
import urllib.error
import urllib.parse
import urllib.request

# ---- What to watch -------------------------------------------------------

WANTED_SIZES = {"m", "medium"}          # change to {"l", "large"} etc. if needed
TITLE_MUST_CONTAIN = "ski guide jacket"  # matched against the product title
TITLE_MUST_NOT_CONTAIN = ("women",)      # skip the women's jacket
SEARCH_TERM = "ski guide jacket"

SHOPS = [
    {
        "name": "Tactical Distributors",
        "base": "https://www.tacticaldistributors.com",
        "handles": ["dm-arcteryx-pro-ski-guide-jacket-mens"],
    },
    {
        "name": "Arc'teryx Resale",
        "base": "https://www.resale.arcteryx.com",
        "handles": [
            "ski-guide-jacket-mens_x000005405_dynasty-ii",
            "ski-guide-jacket-mens_x000005405_dynasty",
            "ski-guide-jacket-mens_x000005405_viper-yellow",
            "ski-guide-jacket-mens_x000009171_viper-yellow",
            "ski-guide-jacket-mens_x000009171_lt-tanager",
        ],
    },
    {
        "name": "Operator Outlet",
        "base": "https://operatoroutlet.com",
        "handles": [],
    },
]

# ---- Settings ------------------------------------------------------------

STATE_FILE = "state.json"
FAILURES_BEFORE_ALERT = 6   # consecutive failed runs before you are told a shop check is broken
USER_AGENT = "Mozilla/5.0 (personal stock watcher)"
TIMEOUT = 25
APP_URL = "https://slowncurious-klaatu.github.io/ski-guide-watch/"  # the home-screen app (docs/)
PUSH_KEEP_SECONDS = 12 * 60 * 60  # how long a phone that is offline can still receive an alert


class PageGone(Exception):
    """The shop no longer has this product page (HTTP 404)."""


def fetch_json(url):
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT, "Accept": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=TIMEOUT) as resp:
            return json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as err:
        if err.code == 404:
            raise PageGone(url) from err
        raise


def title_matches(title, handle=""):
    text = (title or "").lower()
    if TITLE_MUST_CONTAIN not in text:
        return False
    combined = text + " " + (handle or "").lower()
    return not any(word in combined for word in TITLE_MUST_NOT_CONTAIN)


def is_wanted_size(variant):
    parts = [p.strip().lower() for p in (variant.get("title") or "").split("/")]
    return any(p in WANTED_SIZES for p in parts)


def discover_handles(shop):
    """Use the shop's search so new colours or new listings are picked up."""
    query = urllib.parse.urlencode(
        {"q": SEARCH_TERM, "resources[type]": "product", "resources[limit]": 10}
    )
    data = fetch_json(f"{shop['base']}/search/suggest.json?{query}")
    products = data.get("resources", {}).get("results", {}).get("products", [])
    return [p["handle"] for p in products if title_matches(p.get("title"), p.get("handle"))]


def check_shop(shop):
    """Return (hits, problems). hits maps a unique key to details of an in-stock Medium."""
    hits, problems = {}, []
    handles = list(shop["handles"])
    try:
        for handle in discover_handles(shop):
            if handle not in handles:
                handles.append(handle)
    except Exception as err:  # search is a bonus; known pages are still checked
        problems.append(f"search failed: {err}")

    for handle in handles:
        url = f"{shop['base']}/products/{handle}"
        try:
            product = fetch_json(url + ".js")
        except PageGone:
            continue  # page removed by the shop; not an error
        except Exception as err:
            problems.append(f"{handle}: {err}")
            continue
        if not title_matches(product.get("title"), handle):
            continue
        for variant in product.get("variants", []):
            if variant.get("available") and is_wanted_size(variant):
                key = f"{shop['name']}|{handle}|{variant.get('id')}"
                hits[key] = {
                    "shop": shop["name"],
                    "product": product.get("title"),
                    "variant": variant.get("title"),
                    "price": (variant.get("price") or 0) / 100,
                    "url": url,
                    # Shopify link that puts this exact variant in the cart and opens checkout.
                    "cart": f"{shop['base']}/cart/{variant.get('id')}:1",
                }
    return hits, problems


def send_ntfy(topic, title, message, click, priority):
    body = {"topic": topic, "title": title, "message": message, "priority": priority, "tags": ["ski"]}
    if click:
        body["click"] = click
    req = urllib.request.Request(
        "https://ntfy.sh/",
        data=json.dumps(body).encode("utf-8"),
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=TIMEOUT):
        pass


def send_web_push(private_key, device_codes, title, message, click, priority):
    """Send straight to the home-screen app. Returns how many devices accepted it.

    Nothing here prints a device code or its address: the run log is public.
    """
    from pywebpush import WebPushException, webpush  # installed by the workflow

    devices = json.loads(device_codes)
    if isinstance(devices, dict):
        devices = [devices]
    # This shape is shown by newer iPhones on their own, and by docs/sw.js everywhere else.
    payload = json.dumps(
        {"web_push": 8030, "notification": {"title": title, "body": message, "navigate": click or APP_URL}}
    )
    accepted = 0
    for number, device in enumerate(devices, start=1):
        try:
            webpush(
                subscription_info=device,
                data=payload,
                vapid_private_key=private_key,
                # Who is sending: the app's own site (the library accepts no path here).
                vapid_claims={"sub": "https://" + urllib.parse.urlsplit(APP_URL).netloc},
                ttl=PUSH_KEEP_SECONDS,
                headers={"Urgency": "high" if priority >= 4 else "normal"},
                timeout=TIMEOUT,
            )
            accepted += 1
        except WebPushException as err:
            status = getattr(err.response, "status_code", None)
            if status in (404, 410):
                print(f"  (device {number} is no longer registered: open the app, enable notifications"
                      " again and update the PUSH_SUBSCRIPTION secret)")
            else:
                print(f"  (app push to device {number} was refused with status {status})")
        except Exception as err:
            print(f"  (app push to device {number} failed: {type(err).__name__})")
    return accepted


def notify(title, message, click=None, priority=4):
    """Send through every channel that has its secrets set. True if at least one worked."""
    print(f"NOTIFY: {title} | {message} | {click or ''}")
    topic = os.environ.get("NTFY_TOPIC", "").strip()
    push_key = os.environ.get("VAPID_PRIVATE_KEY", "").strip()
    device_codes = os.environ.get("PUSH_SUBSCRIPTION", "").strip()
    tried = delivered = 0

    if push_key and device_codes:
        tried += 1
        try:
            if send_web_push(push_key, device_codes, title, message, click, priority):
                delivered += 1
                print("  (sent to the app)")
        except Exception as err:
            print(f"  (app push could not be sent: {type(err).__name__})")
    if topic:
        tried += 1
        try:
            send_ntfy(topic, title, message, click, priority)
            delivered += 1
            print("  (sent through ntfy)")
        except Exception as err:
            print(f"  (ntfy failed: {type(err).__name__})")

    if not tried:
        print("  (no notification secrets are set, so nothing was sent)")
        return False
    if not delivered:
        # Stop before state.json is saved, so the next run tries this alert again.
        raise RuntimeError("the notification could not be delivered")
    return True


def load_state():
    try:
        with open(STATE_FILE, encoding="utf-8") as fh:
            state = json.load(fh)
    except (FileNotFoundError, json.JSONDecodeError):
        state = {}
    state.setdefault("in_stock", {})
    state.setdefault("failures", {})
    return state


def save_state(state):
    with open(STATE_FILE, "w", encoding="utf-8") as fh:
        json.dump(state, fh, indent=2, sort_keys=True)
        fh.write("\n")


def main():
    if os.environ.get("TEST_NOTIFY"):
        sent = notify("Stock watch test", "Notifications are working.", priority=3)
        return 0 if sent else 1

    state = load_state()
    previous = state["in_stock"]
    current = {}

    for shop in SHOPS:
        hits, problems = check_shop(shop)
        name = shop["name"]
        page_problems = [p for p in problems if not p.startswith("search failed")]
        search_failed = len(page_problems) < len(problems)
        # A run counts as failed when product pages could not be read, or when the
        # search failed for a shop that has no known pages to fall back on.
        hard_failure = not hits and (bool(page_problems) or (search_failed and not shop["handles"]))
        if problems:
            print(f"{name}: problems: {problems}")
        if hard_failure:
            state["failures"][name] = state["failures"].get(name, 0) + 1
            if state["failures"][name] == FAILURES_BEFORE_ALERT:
                notify(
                    "Stock watch problem",
                    f"The {name} check has failed {FAILURES_BEFORE_ALERT} runs in a row: {problems[0]}",
                    priority=3,
                )
            # keep what we knew about this shop so a blip does not cause a repeat alert later
            for key, value in previous.items():
                if key.startswith(name + "|"):
                    current[key] = value
        else:
            state["failures"][name] = 0
            current.update(hits)
        print(f"{name}: {len(hits)} Medium in stock")

    for key, item in current.items():
        if key not in previous:
            notify(
                f"In stock: {item['variant']} at {item['shop']}",
                f"{item['product']} ({item['variant']}) for ${item['price']:,.2f}",
                click=item.get("cart") or item["url"],
                priority=5,
            )

    state["in_stock"] = current
    # Changes once a day, which keeps the repository active so GitHub keeps the schedule on.
    state["last_checked_day"] = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%d")
    save_state(state)
    return 0


if __name__ == "__main__":
    sys.exit(main())
