# Ski Guide Jacket watch

Checks three shops every 15 minutes for a men's Medium Arc'teryx Ski Guide Jacket and
sends a phone notification through ntfy when one is in stock.

Shops covered: Tactical Distributors, Arc'teryx Resale, Operator Outlet.

## Files

- `check_stock.py` does the checking and sends the notification.
- `.github/workflows/watch.yml` tells GitHub to run it on a schedule.
- `state.json` remembers what was in stock last time, so you are alerted once per restock.

## Setup

1. Install the ntfy app on your phone and subscribe to a long, hard-to-guess topic name.
2. In this repository: Settings > Secrets and variables > Actions > New repository secret.
   Name it `NTFY_TOPIC` and paste the topic name as the value.
3. Actions tab > "Ski Guide Jacket watch" > Run workflow, with "Send a test notification only" ticked.
4. Run it once more without the tick and read the log. Each shop should report a count.

## Changing what it watches

Edit the top of `check_stock.py`:

- `WANTED_SIZES` for a different size.
- `SHOPS` to add another Shopify-based shop or product page.
- The `cron` line in `watch.yml` to change how often it runs.

## Limits

- GitHub may start scheduled runs late, especially in a new repository.
- If a shop blocks the checker, you get a "Stock watch problem" notification after 6 failed runs in a row.
- It does not cover StockX, the Arc'teryx Outlet or Deliberate Dynamics.
