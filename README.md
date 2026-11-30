# Ski Guide Jacket watch

Checks three shops every 15 minutes for a men's Medium Arc'teryx Ski Guide Jacket and
sends a phone notification when one is in stock. Alerts go to a small private web app on
your Home Screen, to ntfy, or to both.

Shops covered: Tactical Distributors, Arc'teryx Resale, Operator Outlet.

## Files

- `check_stock.py` does the checking and sends the notification.
- `.github/workflows/watch.yml` tells GitHub to run it on a schedule.
- `state.json` remembers what was in stock last time, so you are alerted once per restock.
- `docs/` is the Home Screen app: a status page that also receives the alerts.
- `requirements.txt` lists the one library the workflow installs to send alerts to the app.
- `mac/` holds the optional checker that runs on a Mac.
- `macapp/` holds the optional Mac app that shows the checker live.

## Setup: Home Screen app

The app is a web page served by GitHub Pages. Alerts go from GitHub straight to Apple's or
Google's push service, signed with a key only this repository holds.

1. Settings > Pages > Source "Deploy from a branch", then pick the branch and the `/docs` folder.
2. Settings > Secrets and variables > Actions > New repository secret. Name it
   `VAPID_PRIVATE_KEY` and paste the private push key. Its public half is `PUSH_PUBLIC_KEY`
   in `docs/index.html`; the two must be replaced together.
3. On the phone, open `https://slowncurious-klaatu.github.io/ski-guide-watch/`. On iPhone use
   Safari, choose Share > Add to Home Screen, then open the app from the Home Screen.
4. Tap "Enable notifications", then "Copy device code".
5. Add a second secret named `PUSH_SUBSCRIPTION` with the device code as its value. For more
   than one device, put the codes in a list: `[code1, code2]`.
6. Actions tab > "Ski Guide Jacket watch" > Run workflow, with "Send a test notification only" ticked.

Anyone can open the page, but it shows only what this repository already shows, and alerts
go only to devices whose code is in `PUSH_SUBSCRIPTION`.

## Setup: ntfy (optional)

1. Install the ntfy app on your phone and subscribe to a long, hard-to-guess topic name.
2. In this repository: Settings > Secrets and variables > Actions > New repository secret.
   Name it `NTFY_TOPIC` and paste the topic name as the value.
3. Actions tab > "Ski Guide Jacket watch" > Run workflow, with "Send a test notification only" ticked.
4. Run it once more without the tick and read the log. Each shop should report a count.

## Mac checker (optional)

Runs the same check on a Mac every 2 minutes, as a background job that starts at login.
It only runs while the Mac is awake, so GitHub stays the backup.

When a Medium is in stock it shows a Mac notification, alerts the phone app, and opens the
shop's checkout in the browser with the jacket already in the cart. It never pays: you
confirm the purchase yourself.

- Install or update: `mac/install.sh` (run it again after changing `check_stock.py`).
- Check less or more often: use the menu next to "Next check" in the Mac app (30 seconds to
  15 minutes), or run `EVERY_SECONDS=300 mac/install.sh`. The default is every 2 minutes.
- Test alert: `~/Library/Application\ Support/SkiWatch/venv/bin/python ~/Library/Application\ Support/SkiWatch/mac_watch.py --test`
- Stop it: `mac/uninstall.sh` (add `--all` to delete its files too).

Its files, log (`watch.log`) and own `state.json` live in `~/Library/Application Support/SkiWatch`.
To alert the phone it needs two files there: `vapid-private-key.txt` and `device-code.json`
(the device code copied from the app). Because the Mac and GitHub keep separate state, the
same restock can alert twice.

## Mac app (optional)

`Ski Watch.app` shows what the Mac checker is doing, live, on a dark "lift board":

- **Coverage strip:** whether the Mac checker and the GitHub backup are running, and what
  happens while the Mac sleeps.
- **Status pane:** a countdown to the next check, Check now, Pause and Test buttons, your
  alert rules, and a "Show my size only" switch.
- **Timeline:** checked periods, gaps and restocks over 2 hours, 24 hours or 7 days.
- **Shops:** every listing with its sizes, when a Medium was last in stock, and price changes.
  Clicking an in-stock size opens that shop's checkout.

Alert rules (maximum price, minimum condition, colours) are set with **Edit rules** and saved
in `rules.json` next to the checker. A Medium that breaks a rule still shows on the board,
dimmed, but does not alert or open a checkout. The rules apply to the Mac checker only; the
GitHub backup alerts for every Medium.

- Build and install: `macapp/build.sh --install` (needs Apple's Command Line Tools, not Xcode).
- The app only displays and controls the Mac checker above, so install that first. Quitting the
  app does not stop the checks.
- After changing the Swift files in `macapp/Sources`, run the build command again.

## Changing what it watches

Edit the top of `check_stock.py`:

- `WANTED_SIZES` for a different size.
- `SHOPS` to add another Shopify-based shop or product page.
- The `cron` line in `watch.yml` to change how often it runs.

## Limits

- GitHub may start scheduled runs late, especially in a new repository.
- If a shop blocks the checker, you get a "Stock watch problem" notification after 6 failed runs in a row.
- If no alert channel accepts a notification, the run fails and the alert is tried again next run.
- If the phone issues a new device code (after reinstalling the app, for example), update `PUSH_SUBSCRIPTION`.
- The app's status page reads this repository through GitHub, so it stops loading if the repository is made private.
- It does not cover StockX, the Arc'teryx Outlet or Deliberate Dynamics.
