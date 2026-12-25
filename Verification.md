# Leafturn 1.6 verification

The release was exercised on Apple silicon with macOS 27.3 and Xcode 27.3. Run **Verify Leafturn.command** for a local model test and unsigned Xcode build. Run **Build Leafturn.command** with an existing Apple Development identity to validate the signed bundle.

## Automated checks

All 57 XCTest cases passed in debug and release. Test ledgers and events are synthetic. The suites cover the following behavior.

- Date grids from 1900 through 2200, both week starts, leap years, end-of-month rules, first renewal dates, daylight saving changes, replayed controls, file corruption and concurrent updates.
- Read-only migration of an old ledger, byte-for-byte backup on first save, original payment snapshots, unknown currency rejection, edit conflicts and repeat batch imports.
- ECB quote direction, decimal totals, zero-decimal currencies, exact half-cent boundaries, missing rates, expired reference days, invalid feeds, failed refresh, cache throttling and protection against older quotes. Tests use fixed synthetic rates only.
- All-day exclusive ends, ongoing and overnight meetings, multiple instances of a recurring event, calendar cache privacy, time-zone changes, denied access, empty selections and refresh boundaries.
- Header clearance, binding positions, tilted renewal artwork and date badge boundaries in five- and six-week months, native SF Symbols, a four-row agenda, three rows plus the cache timestamp, and six rows on portrait widgets.
- Independent navigation, different dates for a browsed month and today, simultaneous events and renewals, overnight routing, privacy when titles are hidden, and family-specific limits on event data. The medium layout only uses Apple Calendar rows. The large calendar carries no event titles.
- Month turns with fresh, expired and missing FX quotes. Tests inject Calendar and rate readers and fail on any call when nearby month dots are present. They cover the date-only lookup for an uncached month, prior calendar cache decoding, cross-year dots, selection limits and normal refresh after navigation. Both prepared pages are compared with the actual navigation result, including month, row count, dates, dots, icons, footer and balance.

The unsigned and signed macOS builds compiled. The app and extension signatures, App Group, entitlements and all nine embedded service images were checked. An earlier native Swift check fetched and parsed the ECB HTTPS document. No live data is needed to run the unit tests.

## Timing check

In 100 warm local turns using a synthetic ledger, six events, a Sydney time zone and three timeline entries, the optimized model and local file operations took a median of 2.7 ms and a 95th percentile of 3.4 ms. Calendar and rate lookups were injected to fail on unexpected requests. This measures local work only.

A separate SwiftUI ImageRenderer comparison on the same Mac measured 30 offscreen renders per layout. Drawing ordinary dates as text took a median of 24.4 ms, down from 28.5 ms. All eight comparison images matched pixel for pixel at 344 and 278 points. These timings exclude the WidgetKit host and do not predict desktop click latency.

## Native interface checks

Run `bash Scripts/preview.sh` to reproduce offline renderings of the SwiftUI views at desktop sizes. The checks include five-week and six-week calendars, three adjacent renewal dates, a large and medium pair, a combined portrait view, long titles, hidden titles, the disconnected state, light and dark appearance and simulated monochrome. The monochrome simulation does not reproduce the final macOS wallpaper treatment exactly. Tinted dates use a cutout in the service artwork, so a solid badge cannot obscure the date when WidgetKit recolors both the badge and its number.

The installed 1.6 build 15 was checked in desktop mode with one Large and one Medium widget. The app stayed closed during navigation. The arrows, month-title control, marked dates and footer remained accessible. The medium widget exposed four event links with no month grid. Synthetic data is used for all shared images.

On the final forward and backward desktop tests, the first screenshots already showed the new month, correct dates, markers, renewal icons and balance at 0.50 and 0.53 seconds from the start of each automated click. The tool waits before taking the first screenshot, so the exact time to first paint is unknown. The macOS accessibility tree showed the new controls by 1.58 and 1.41 seconds, respectively. The solid temporary background gave way to the desktop material on refresh. Rapid repeat input can still be limited by WidgetKit.

During the 1.3 currency and Calendar work, an isolated build of the setup interface was launched with a private test folder and synthetic events. A billing currency and amount were changed and saved, then checked after a process restart. Switching the display currency left the originals intact. An unsupported rate suppressed the converted total. The rates info control revealed the source, dates and quote direction. The agenda displayed different timed and all-day events under different dates. Marking a sample occurrence paid and undoing it left later renewals untouched.

## Live checks after deployment

1. Confirm that the installed extension has the same signing team, App Group and widget kind. Keep an existing placement. Use a test calendar and test plan if exercising payment controls.
2. Open **Settings → Connect Apple Calendar** and decide whether to grant the system permission. Confirm that selected calendars, recurring occurrences and changed events reach the agenda. Hide titles and check the refreshed widget.
3. Place one Large and one Medium widget. Use the app executable's `--inspect-widget` option to confirm both family counts. Browse the month and check that Medium still shows upcoming events relative to today. Compare the monochrome appearance on the desktop. Confirm that a busy date opens the correct day and the amount opens setup.
4. Recheck after sleep, midnight and a time-zone change. macOS owns the final WidgetKit schedule.

Synthetic checks do not establish live EventKit permission, the final desktop appearance, or real-time refresh.
