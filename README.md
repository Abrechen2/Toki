# Toki

Toki (時, Japanese for "time") is an iPhone app for working hours, overtime and
vacation days. It does what a classic time tracker does, plus two things most of
them cannot:

- **Vacation credits** — whole extra vacation days for single days, e.g. for a
  weekend assignment or a travel day. The day then counts as no overtime.
- **Automatic entries by location** — arriving at and leaving the office are
  recorded in the background (first arrival = start, last departure = end,
  rounded to 5 minutes, stays under one hour ignored, odd days flagged).

Everything stays on the device. There is no account, no server and no tracking.

German UI with an English translation.

## Features

- Month list with one-tap workdays (swipe right) and vacation (swipe left);
  day sheet with editable start, end and break.
- Target hours and default times per weekday, set independently. The target is
  frozen per day, so later schedule changes never rewrite past days.
- Overtime account with initial balance; year overview with chart.
- Vacation account: starting value, yearly entitlement on 1 January, nothing
  expires; quick vacation booking from a start date and an end date or a number
  of days — weekends, public holidays of the chosen German state and days that
  already have entries are skipped.
- Categories for working times (e.g. "Switzerland"): a category either counts as normal work time
  and only labels it, or keeps its time separate from target, actual time and overtime (paid
  separately); export one category for a month, a year or any period as PDF/CSV with its total.
- Review list of days that may deserve a credit (weekend work, notes mentioning
  vacation).
- PDF per month or year, CSV (semicolon, German decimals).
- Automatic JSON backup after every change to a folder of your choice (e.g.
  iCloud Drive), 30 daily copies; restore from any of them.
- Import of `.mytimebackup` files from *myTime – Zeiterfassung*, with a preview
  of the totals before anything is saved (format: `docs/mytime-backup-format.md`).

## Working-time documentation (ArbZG mode)

An optional mode for people whose employer asks for a monthly working-time
record under the German Working Time Act (*Arbeitszeitgesetz*, ArbZG). It is
**off by default**; as long as it is off, Toki behaves exactly as described
above. Switch it on in the settings (section "Arbeitszeitnachweis", switch "Nachweis nach ArbZG").

**Versioned rules.** Switching on, switching off and changing a rule only
start or end a rule version **from today**. A day is judged by the version
that covers it, so days before the start keep the old rules and nothing in
the past is recalculated. The overtime account follows the mode from its
account-rules date, with an opening balance that you confirm after checking it.

### Fixed checks and agreement settings

Statutory limits are fixed and cannot be changed:

- at most 10 hours of work per day
- breaks of 30 minutes (more than 6 h) or 45 minutes (more than 9 h), in parts
  of at least 15 minutes, and no more than 6 hours without a break
- 11 hours of rest between two working days
- work on a Sunday or public holiday needs a replacement rest day within 2
  weeks (Sunday) or 8 weeks (holiday), counting the work day; the deadline
  moves back to the previous working day that is not a holiday
- 15 Sundays per year free of work
- an average of at most 8 hours per working day over 24 weeks (shown as a hint
  while the reference period is incomplete)

Everything that depends on the agreement with the employer is a setting with a
neutral default: how passive travel counts (1:1, capped per day, 50 % or not at
all), whether business meals count towards the account (they are always
working time under the ArbZG), a minimum credit for work on weekends and
holidays, a surcharge, whether a replacement rest day reduces the account by
the daily target, upper and lower account limits, whether Toki asks about
travel, an automatic break, the location span, how long visits are kept, the
reminder day, the recipient, signature fields and archiving. Defaults: travel
1:1, no minimum credit, no surcharge, no limits, no automatic break.

### Entering times

- **Stamping card** on the first screen: "Kommen" / "Gehen" with a running
  timer.
- **Automatic break**: if a stamped day ends without a break, Toki can insert
  the statutory one. It counts immediately but stays marked unconfirmed until
  you confirm it.
- **Location stamping**: the stay at the office location can span first
  arrival to last departure or become one block per stay. Minutes are exact (no
  rounding). Gaps between stays are inferred as work and Toki asks whether a
  gap was a break; these values also stay unconfirmed until you confirm them.
- **Timeline editor** for a day with blocks for work, breaks, passive travel
  and business meals, with time zones for trips abroad.
- **Travel prompt**: when a trip needs a decision, Toki asks whether the
  journey was working time; the setting controls how often.
- **Findings never block saving.** Violations stay visible. You can attach a
  reason, mark a case as an emergency or exceptional case under § 14 ArbZG and
  record the date the employer was informed. This never hides the finding.
- Open replacement-rest obligations are listed with their deadlines and
  reminders; booking a replacement rest day fulfils them.

### Monthly statement

*Monatsabschluss* builds a statement per month: a PDF (one row per day with
times, breaks, work, travel, check result and a summary, optionally with
signature fields) and a CSV, both listing working times and the place names of your entries. Every creation is a
new version. Days changed after a version was created appear as corrections
(old → new) in the next version; a change in an earlier month invalidates a
later confirmation. You can mark a version as sent and as confirmed by the
employer. A reminder points to the monthly close on the configured day.

If archiving is on, each version is stored permanently in the folder
`Nachweise/` inside the automatic backup folder.

### Responsibilities and limits

- The **employer** stays responsible for receiving the records, checking them
  and keeping them for at least two years (§ 16 ArbZG). Toki only produces the
  statement.
- Rules of the statutory minimum wage for working-time accounts (§ 2 MiLoG)
  are **not** checked by the app.
- Toki is not legal advice. The default settings are not an agreement; set
  them as agreed with your employer.
- The checks follow the **German** Working Time Act as of December 2026. They
  are hints; no warranty is given for later changes in the law. Rules for other
  countries (Austria, Switzerland) are not built in yet.

### Privacy

All data stays on the device and in your own iCloud Drive folder. Raw location
visits are deleted after the retention period you set (at least 8 days);
afterwards only the working times derived from them remain. Statements contain
working times and place names, never coordinates or raw location data.

## How Toki calculates

- **Worked** = Σ work entries (end − start − break).
- **Target of a day** = 0 when the day has no entries or an absence entry
  (vacation, sick, child sick, public holiday, special leave), otherwise the
  target frozen on that day.
- **Overtime of a day** = worked − target + manual correction; 0 on credited
  days and while a work entry has no end yet. An overtime-reduction entry keeps
  the day's target, so the day shows −target.
- **Overtime account** = initial balance + Σ overtime of all days.
- **Vacation balance on a date** = starting value + entitlement for every
  1 January after the starting date − vacation days + credits. A half-day
  entry counts 0.5; credits can be whole or half days.
- **24 and 31 December** are ordinary workdays by default. If your employer
  treats them differently, set the rule under *Job → Jahresende* (contract,
  collective agreement or works agreement decides, not Toki): *Half day off*
  halves the target of those days and a vacation day taken costs 0.5; *Vacation
  costs half* keeps the target and a vacation day taken costs 0.5. It applies
  only on workdays of the schedule and from the chosen date on; earlier years
  keep their numbers.
- **Public holidays** come from the German state you pick, from Austria (the 13
  national holidays) or from Switzerland (only the federal 1 August; the rest
  is cantonal). *Own free days* (cantonal holidays, company holidays, bridge
  days) count like public holidays, one-off or every year.

These rules reproduce myTime's own totals for imported data before any credit is
applied.

## Layout

| Path | Content |
|---|---|
| `Packages/TokiCore/` | Pure Swift rules (Foundation only): accounts, credits, German public holidays, quick vacation planner, location days, myTime import, CSV, backup |
| `Toki/` | SwiftUI + SwiftData app, PDF export, string catalogs (source language German) |
| `TokiUITests/` | End-to-end tests in the simulator |
| `docs/` | myTime backup format |
| `tools/make-icon.swift` | Renders the app icon |

## Build and test

Requires Xcode 26 (iOS 17 deployment target). The project uses folder-synchronised
groups, so new files are picked up without editing the project file.

```bash
cd Packages/TokiCore && swift test          # rules, runs on macOS (and Linux)

tools/ui-test.sh                             # UI tests in the simulator, prepared
```

UI tests launch the app with `-uiTesting` (Debug only): an empty in-memory store.
`tools/ui-test.sh` picks an iPhone simulator (or `TOKI_SIM=<id>`), grants Toki
location access, sets a simulated location far from the test office and runs the
suite serially (`-scheme Toki -parallel-testing-enabled NO`). Without that
preparation the location tests (OfficeSetup, StaleStay) fail although the app is
fine. Extra arguments go to `xcodebuild`, e.g.
`tools/ui-test.sh -only-testing:TokiUITests/StaleStayUITests`. The geofence
test moves the location from outside and runs only with
`TEST_RUNNER_TOKI_GEOFENCE_TEST=1` (see `TokiUITests/GeofenceUITests.swift`).

Restoring a backup through the real document picker: put a backup named
`Toki-Test-Sicherung.json` into the simulator's "On My iPhone" (the `File Provider Storage` folder of
the `com.apple.DocumentsApp` LocalStorage group container) and run with
`TEST_RUNNER_TOKI_RESTORE_TEST=1` (see `TokiUITests/RestoreBackupUITests.swift`).

To build for your own device, change the bundle identifier and the development
team in the project settings.

## Contributing

Issues and pull requests are welcome. Please read `CONTRIBUTING.md` first —
contributions need a short licence grant so the project can stay flexible.

## Support

Toki is free, without ads and without tracking. If it saves you time, you can support its
development with [a small donation via PayPal](https://www.paypal.com/donate/?hosted_button_id=W3MA5RQWWJS2U).

## Licence

The source code is licensed under the [Mozilla Public License 2.0](LICENSE).

The name "Toki" and the app icon are not covered by the licence; please use your
own name and icon for a published fork.

## Privacy

<https://www.abrechen2.de/apps/toki/datenschutz/> (German) ·
<https://www.abrechen2.de/en/apps/toki/privacy/> (English)
