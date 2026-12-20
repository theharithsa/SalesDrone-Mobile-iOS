# SalesDrone for iPhone changelog

## 1.0 (build 11) — Simulator candidate

- Workspace shows one total when an activity date is missing or invalid. It compares weeks only for 14 consecutive calendar days.
- Choose multiple products when creating, editing or batch updating a lead. An existing product stays selected when you add another. Use **Exact match** to find leads with a particular product.
- Choose a sales stage and enquiry status when creating a lead. Edit country code and status, add a comment while editing, and arrange lead sections from **Lead layout**. Book mode keeps filters and batch tools available.
- See current lead scores and risk indicators in the directory with intelligence access. Open **Workspace → My activity** for your own calls and due tasks. Team includes more per-member figures and daily activity.
- Open **Quick navigation** from Workspace, Search or Command-K. The menu follows your permissions. Font and scale preferences sync with the web app, with native iPhone type styles and accessibility sizing.
- Review registered notification devices, send a test or revoke a registration. Email Beta adds message formatting, links, quoted replies and plain-text viewing.
- Get a CSV template, map comment columns, set up extra fields, filter import history and save validation errors as JSON. Administrators can rename saved choices across active and archived leads and review knowledge index progress.
- [Web and iPhone comparison](docs/web-and-iphone.md) covers what differs and what still needs a signed-device check.

## 1.0 (build 10) — Earlier pilot

- Today keeps the six metrics above your next call, agenda and recent leads. Open tasks shows how many are due today.
- In Workspace, switch between calls, connected calls and new leads to compare the last seven days with the previous seven. Insights opens directly on lead groups and drilldowns.
- Repeat searches, filters, company lists and dashboard visits can reuse results for 30 seconds. Pull down for a fresh read. The cache stays in memory and clears when you leave the app, sign out or change records.

## 1.0 (build 9) — Simulator candidate

- Today opens with six workspace metrics and a 14-day activity chart. Workspace insights adds selectable lead breakdowns, team workload, call outcomes, qualification and links to the underlying records.
- Leads adds a searchable company directory, advanced filters, versioned batch preview and apply, inline stage changes, configured fields and ownership. Lead history brings dated activities and linked tasks together, with separate controls for activity corrections, contact restrictions, files and archived records.
- Task detail adds editing, assignment, snooze, cancellation, reopen and change history. Pilot members can read and reply to email in the app. Members can configure digests and notification delivery.
- Workspace adds native import mapping and row results, filtered workbook export and re-import, and drilldowns from Team, Assistant and Hygiene. Administrators can edit field layout, scoring, AI settings, email, roles, access tokens and reset controls.
- Adds Firebase Messaging registration and notification links. Physical alert delivery depends on the companion server change and APNs provisioning. [Server change](https://github.com/theharithsa/SalesDrone/pull/324)

## 1.0 (build 8) — Unreleased

- A branded launch screen stays visible while SalesDrone restores your account and loads Today. Signed-out users go straight to sign-in once the account check finishes.

## 1.0 (build 7) — Unreleased

- Pulling to refresh Today keeps the current workspace visible when iOS cancels an interrupted refresh. A network failure still offers Retry.

## 1.0 (build 6) — Unreleased

- About opens [salesdrone.in](https://salesdrone.in) and checks the web version there. Lead initials appear in circles in the directory, lead details, Today, Search and Book Mode.

## 1.0 (build 5) — Unreleased

- Leads uses the same sales stage comparison as the web app. The list shows the active filters, updates when you save a lead, and offers a retry if a request fails.

## 1.0 (build 4) — Unreleased

- View saved phone numbers in lead details. Tap the phone icon in Leads to call an eligible number. If the lead has several callable numbers, choose the one to use before confirming in iOS.
- When the workspace profile has no usable photo URL, SalesDrone checks the matching signed-in Google profile and Firebase account for a photo.

## 1.0 (build 3) — Unreleased

- The tab bar uses lighter outline icons inside the system Liquid Glass controls.

- Usage monitoring starts on launch. A saved choice to turn off **Share usage data** still applies when you update or reopen the app.

## 1.0 (build 2) — Unreleased

- Your Google profile photo appears in Today, Workspace and account settings. Initials stand in when a photo is unavailable.
- **Settings → About SalesDrone** links to the web workspace, describes the product and shows the installed iPhone build alongside the current web version. When offline, it shows the last web version it verified, if available.
- On iOS 26 and later, content can scroll behind the native glass tab bar without the extra bottom fade at standard contrast. Reduce Transparency and Increase Contrast keep the system’s scroll-edge treatment.

## 1.0 (build 1) — Unreleased

Release candidate reviewed on 12 December 2026.

### Leads and follow-ups

- Open the next callback from **Today**, read the lead’s history, and save the call outcome, notes and next follow-up together. The follow-up appears in **Tasks**, where you can reschedule or complete it.
- Create, edit, archive and restore leads within your workspace permissions. Try the same daily workflow offline with fictional records, or sign in with an approved Google account to work with your team’s live data.
- Use **Workspace** to import CSV or Excel files, export lead reports and ask Lead Assistant about accessible leads. For Excel imports you can choose the worksheet, header row and column mapping.

### Appearance and privacy

- The five tabs use icons with spoken names for VoiceOver. Before iOS 26 the app uses the classic tab bar. On iOS 26 and later it uses system Liquid Glass, including the iPhone’s transparency preference on iOS 27.
- The Home Screen icon uses the SalesDrone drone mark and adapts to the system’s icon appearance. [Icon previews](design/ios/release-1.0/icon-appearances.jpg)
- **Usage privacy → Share usage data** starts off. When you enable it, Dynatrace records app interactions and request performance. Your signed-in workspace email identifies your session, and a trace ID connects a mobile operation to its recorded backend request.

### Testing and availability

The app targets iOS 16 and later. Build 1 was checked on 19 simulator and OS combinations from iOS 17.5 through 27.2. The arm64 device archive is built. Apple signing, a live App Attest check on a physical iPhone, and an iOS 16 runtime check are still pending. [Compatibility and test coverage](README.md#compatibility-and-tests)

[Web and iPhone feature comparison](docs/web-and-iphone.md) · [App Launchpad template history](docs/template-changelog.md)

The [1.0 release guide](docs/ios-release.md) includes the draft listing, screenshots and device-signing checklist.
