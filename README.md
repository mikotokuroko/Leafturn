# Leafturn for Mac

Leafturn puts a full-size month and your upcoming Apple Calendar events on the desktop as two native widgets. The calendar shows renewal icons and a monthly total in your preferred currency. The agenda stays on today while you browse.

Version 1.6 uses SwiftUI, WidgetKit and EventKit on macOS 14 or later. The preview uses example data. The setup app can stay closed. Leafturn has no persistent Dock icon, menu bar item or login service.

## Design credit

The renewal calendar was inspired by [Maksym Kunytsia’s original subscription calendar interaction](https://x.com/marten_maxxx/status/2135395547121176906) ([@marten_maxxx](https://x.com/marten_maxxx), 22 December 2026). Thanks to [Abraham John (@Abmankendrick)](https://x.com/Abmankendrick/status/2135687527403061453) for sharing the clip. Leafturn is an independent SwiftUI implementation for macOS.

<p align="center">
  <img src="Docs/Widgets.png" alt="A January calendar with renewal icons, a monthly total and a separate four-event agenda" width="392">
</p>

## Get started

1. On a Mac with Xcode and an Apple Development signing identity, run **Build Leafturn.command**. See [Build and verify](#build-and-verify) for the Xcode steps.
2. Open the signed Leafturn app. Add a subscription or connect Apple Calendar in Settings. You can use either feature independently.
3. Close setup and add the widgets below. To keep an existing layout, update the signed app in place under the same team.

## Two desktop widgets

Right-click the desktop, choose **Edit Widgets** and search for **Leafturn**. Add **Large** for the month, then **Medium** below it for the agenda. If Large is already on the desktop, keep it and add only Medium. Both are native macOS widgets and can move independently.

- **Large** keeps a full-width month even when Calendar is connected. Dots mark Calendar events. A renewal has a slightly tilted service icon and a small upright date at its lower right. Today has a red date in full color and an outline in monochrome. In tinted desktop mode, a cutout behind the date keeps the number legible. When several plans renew together, the day shows one icon, preferring an unpaid plan. The day view lists them all. A dimmed icon means all renewals on that date are paid.
- **Medium** uses the full width for up to four upcoming Apple Calendar events. Each row shows the title, day and time. When Leafturn displays an older saved agenda, it shows the time of the last update and up to three events. The list follows today even when Large shows another month. Click an event for that day or the widget background for the full agenda. Leafturn does not request Reminders access.
- **Extra Large Portrait** is also available on macOS 27 or later with a compatible build. It combines the full month and up to six events. WidgetKit sets the size. Leafturn creates no separate desktop panel.

Use the month arrows to browse and click the month title to return to today. The selection lasts until the next local day. Click a marked date to see that day’s events and original subscription prices. Use **Mark Paid** or **Undo Paid** there for local checkmarks. These controls never trigger payments.

The amount below the grid covers only the selected month. **Est. due** means the amount includes a currency conversion. **Due** means the amount is exact in the selected currency. It shows unpaid renewals for the current and future months and the scheduled total for earlier months. Click the amount to manage subscriptions or check missing rates. Use **Subscriptions** to add, change or remove plans. No membership list, add control or service shortcuts appear on the desktop.

## Currency and rates

Enter the original price and currency for each plan. Choose **Settings → Show totals in** at any time. Changing the display currency leaves original prices and historical payments alone. Changing a plan's billing currency applies to the edited plan, and each recorded payment keeps its own original price and currency.

When conversion is needed, Leafturn reads the [European Central Bank daily euro reference rates](https://www.ecb.europa.eu/stats/eurofxref/eurofxref-daily.xml). A fixed HTTPS request downloads the same euro table for everyone. It includes no plan names, amounts, selected currencies, calendar IDs or event data. Artwork loads locally. No account, bank connection or payment service is involved.

The **ⓘ** next to the amount opens the source, reference date, local retrieval time and quote direction. Rates are quoted as units of the display currency for one unit of the billing currency. For example, the USD to AUD multiplier is the ECB AUD quote divided by its USD quote. The ECB daily file gives a date, so the displayed check time is the retrieval time. Estimates use the latest reference date, including for past months.

The calculation sums integer minor units by currency, converts with decimal arithmetic and rounds the total once to the display currency's precision. Per-plan estimates are rounded separately for reading. The estimates can differ from the card issuer's charges. A missing rate, unsupported currency pair or quote more than four calendar days old in Frankfurt time hides the affected total. The ECB does not cover all supported entry currencies, including VND. Unconverted amounts remain available. The cache normally refreshes after six hours, with a 30-minute retry limit. Use **Refresh** in Settings for a manual check.

## Apple Calendar

Open Leafturn and choose **Settings → Connect Apple Calendar** once for both sizes. macOS calls its read permission **Full Access**. Leafturn uses EventKit only to read events and makes no calendar changes. You can keep using subscriptions without this permission.

- All calendars are included by default. Use **Calendars** to choose a subset. **Hide event titles** replaces titles with **Busy** and clears the prior preview cache.
- In the app, **Upcoming** shows the next 45 days, including all-day events, meetings in progress, recurring occurrences and renewals. Extend the list in 45-day steps. Click a marked date for its day view.
- The setup window listens for EventKit changes. WidgetKit controls background refresh. Only widgets that show event times schedule updates at the start and end of each event. Local midnights, calendar cache expiry and rate expiry remain scheduled. With Calendar enabled, normal updates request a refresh after 30 minutes. macOS may defer that request.
- The local widget preview holds up to six events and a set of busy dates for this month, the following two months and the visible month with its neighbors, separate from the ledger. The Large timeline omits event titles. The Medium timeline omits the ledger and has no currency download. This preview expires after six hours or a time-zone change. Where the extension cannot read Calendar directly, open Leafturn to renew the local preview. Turning off events clears it. Calendar names, notes, locations and attendees are excluded from the preview.

## Month navigation

Leafturn prepares both neighboring pages with each active timeline entry. The arrows use WidgetKit’s native toggle behavior to show the selected page while the app intent saves the month and macOS updates the controls. Clicking the month title returns to today using a normal button. If a scheduled refresh arrives late, a fallback entry still has functioning arrows and macOS draws the new page after the intent runs.

A turn uses locally saved rates. An expired or missing quote hides the estimate and schedules an earlier refresh. An unfamiliar month can gain event dots during the refresh if a local dates-only Calendar lookup is needed. The temporary page has a solid backing to prevent doubled dates on a translucent desktop. The wallpaper effect returns when WidgetKit finishes the update. The agenda follows today throughout.

macOS controls the time between a click and the next usable set of controls. Allow the update to finish before clicking another arrow. Repeated input against the same old page cannot skip months.

## Build and verify

1. Keep this folder on a Mac with full Xcode. Use Xcode 27 for Extra Large Portrait. Open **Verify Leafturn.command** for local tests and an unsigned build. Run `bash Scripts/preview.sh` to render synthetic previews under `.layout/previews`.
2. Use **Build Leafturn.command** with your existing Apple Development identity. With a single identity the script builds, checks both signatures, checks the shared App Group and opens **Build/Leafturn.app**. It installs no packages and makes no account changes. For build-only use `LEAFTURN_BUILD_ONLY=1 /bin/bash "Build Leafturn.command"`.
3. With multiple identities, open **LeafturnWidget.xcodeproj**, select the same existing team for **Leafturn** and **LeafturnCalendar**, then run the **Leafturn** scheme on **My Mac**. Keep the signed containing app on the Mac.
4. Use the same signed containing app for both widgets. Adding a second widget does not require a second copy of Leafturn. To check placement counts locally, run the installed executable with `--inspect-widget`.

## Storage and updates

Both targets use the same team-prefixed macOS App Group. The existing relative file path stays `Leafturn/calendar-v1.json`. Reading the previous version is non-destructive. The first successful change creates a byte-for-byte `before-currencies-v1.json` backup of a single-currency ledger, then atomically saves version 2. Legacy plans and payments inherit only their recorded ledger currency. A missing or unrecognized currency stops migration. Keep the same signing team when updating. Older releases cannot read the new ledger format.

The source contains no private ledger, signing key, account identifier or real calendar export. See [Verification.md](Verification.md) and [Artwork.md](Artwork.md).
