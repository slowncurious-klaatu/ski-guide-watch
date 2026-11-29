#!/usr/bin/env python3
"""Watch Shopify-based shops for a men's Medium Arc'teryx Ski Guide Jacket.

Each run:
  1. asks every shop for its product data (known pages plus a search),
  2. looks for a Medium variant marked available,
  3. compares with the previous run (state.json),
  4. sends a push notification through ntfy for anything newly in stock.

Uses only the Python standard library, so there is nothing to install.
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
                }
    return hits, problems


def notify(title, message, click=None, priority=4):
    topic = os.environ.get("NTFY_TOPIC", "").strip()
    print(f"NOTIFY: {title} | {message} | {click or ''}")
    if not topic:
        print("  (NTFY_TOPIC is not set, so no push was sent)")
        return False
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
                click=item["url"],
                priority=5,
            )

    state["in_stock"] = current
    # Changes once a day, which keeps the repository active so GitHub keeps the schedule on.
    state["last_checked_day"] = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%d")
    save_state(state)
    return 0


if __name__ == "__main__":
    sys.exit(main())
