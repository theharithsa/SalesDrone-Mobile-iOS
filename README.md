<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="site/media/app-icon-dark.png">
    <img src="site/media/app-icon.png" width="80" height="80" alt="SalesDrone app icon">
  </picture>
</p>

<h1 align="center">SalesDrone for iPhone</h1>

<p align="center">A native SwiftUI companion to <a href="https://github.com/theharithsa/SalesDrone"><strong>SalesDrone</strong></a> for enquiries, calls and follow-ups.</p>

<p align="center">
  <a href="https://github.com/theharithsa/SalesDrone-Mobile-iOS/actions/workflows/foundation.yml?query=branch%3Amain"><img alt="Foundation checks on main" src="https://github.com/theharithsa/SalesDrone-Mobile-iOS/actions/workflows/foundation.yml/badge.svg?branch=main&amp;event=push"></a>
  <a href="#compatibility-and-tests"><img alt="iOS deployment target 16.0 and later" src="https://img.shields.io/badge/iOS-16.0%2B-24292f?logo=apple&amp;logoColor=white"></a>
  <a href="https://developer.apple.com/xcode/swiftui/"><img alt="Built with SwiftUI" src="https://img.shields.io/badge/UI-SwiftUI-9b412c?logo=swift&amp;logoColor=white"></a>
  <a href="#connect-a-live-workspace"><img alt="Firebase Auth and App Check" src="https://img.shields.io/badge/Firebase-Auth%20%2B%20App%20Check-785313?logo=firebase&amp;logoColor=white"></a>
  <a href="LICENSE"><img alt="Source license" src="https://img.shields.io/github/license/theharithsa/SalesDrone-Mobile-iOS?label=source%20license&amp;color=345e51"></a>
</p>

This repository contains the iPhone client. The **[parent SalesDrone repository](https://github.com/theharithsa/SalesDrone)** contains the web workspace and the shared HTTP API. Both clients use the same workspace membership rules and records. [Web product guide](https://theharithsa.github.io/SalesDrone/product.html) · [OpenAPI contract](https://github.com/theharithsa/SalesDrone/blob/main/docs/openapi.json)

In the **build 11 simulator candidate**, Today puts six workspace metrics above your calls, agenda and recent leads. Workspace compares calls, connections and new leads across two seven-day periods. Open Insights for the pipeline and underlying leads. Leads, company drilldowns, batch editing, Email Beta and administration use native SwiftUI and the existing SalesDrone API. Your role and pilot access determine which tools appear. [Web and iPhone feature comparison](docs/web-and-iphone.md)

The [SalesDrone 2.17 comparison](docs/web-and-iphone.md) covers multiple products, field choice renaming, lead scores, import tools, Email Beta and team reports. Use **Workspace → Quick navigation** or Command-K to see destinations for your account.

Recent dashboard, lead search and company results are reused for up to 30 seconds in the current session. Pull down to get fresh results.

Watch the callback walkthrough or read the iPhone build notes. [iPhone pre-release site](https://theharithsa.github.io/SalesDrone-Mobile-iOS/) · [iPhone changelog](CHANGELOG.md)

## A callback in three screens

Open the next call on **Today**. The **Lead** screen shows who owns the enquiry and what happened in the last conversation. **Log call** records the outcome and lets you schedule a follow-up that appears in **Tasks**.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="design/ios/release-1.0/app-store/iphone-air-dark/01-today.png">
    <img src="design/ios/release-1.0/app-store/01-today.png" width="30%" alt="Today showing the next callback, agenda and recent leads">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="design/ios/release-1.0/app-store/iphone-air-dark/02-lead.png">
    <img src="design/ios/release-1.0/app-store/02-lead.png" width="30%" alt="Lead detail showing the sales stage, owner and conversation history">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="design/ios/release-1.0/app-store/iphone-air-dark/03-log-call.png">
    <img src="design/ios/release-1.0/app-store/03-log-call.png" width="30%" alt="Log call sheet with an outcome, notes and the option to schedule a follow-up">
  </picture>
</p>

These screenshots use fictional records from the **1.0 release candidate (build 1)**, captured on iPhone 17 in light mode and iPhone Air in dark mode. [Full-size screenshots](design/ios/release-1.0/app-store) · [11-second walkthrough](site/media/callback.mp4) · [English captions](site/media/callback.vtt)

## Run in Xcode

1. Clone the repository and open [SalesDrone.xcodeproj](SalesDrone.xcodeproj) in Xcode.
2. Select the **SalesDrone** scheme and an installed iPhone simulator. Allow Swift Package Manager to resolve the dependencies, then choose **Product → Run**.
3. Choose **Try demo** on the sign-in screen. Log a call, schedule a follow-up and reopen the app to find it in **Tasks**.

The first build downloads the Dynatrace SwiftUI instrumentor that matches the pinned SDK. The demo keeps its fictional workspace on the phone and works offline after the initial build. You can try it without a Google account or Firebase configuration. In **Account settings → Appearance & time**, choose System, Light or Dark. [Install on a test iPhone](docs/ios-release.md#install-on-a-test-iphone)

## Connect a live workspace

Live sign-in uses Firebase Authentication and App Check. The app calls the SalesDrone API, which checks membership and permissions before returning workspace data.

1. A project maintainer can download the registered iOS configuration for `com.salesdrone.app` from the [SalesDrone Firebase project](https://console.firebase.google.com/project/sales-drone-avinya/settings/general/ios:com.salesdrone.app). Save it as `SalesDrone/GoogleService-Info.plist`. Git ignores this file.
2. For a physical iPhone, select the matching Apple team in **Signing & Capabilities** and configure App Attest for the Firebase registration. A Debug simulator connecting to the live API uses a privately registered App Check debug token. [App Attest setup](https://firebase.google.com/docs/app-check/ios/app-attest-provider)
3. Run the app and choose **Continue with Google** using an approved workspace account. [Firebase Apple setup](https://firebase.google.com/docs/ios/setup) · [Google sign-in setup](https://firebase.google.com/docs/auth/ios/google-signin)

## Compatibility and tests

The deployment target is **iOS 16.0**. On iOS 16 through 18, SalesDrone uses the classic system tab bar. On **iOS 26 and later**, the system draws Liquid Glass. The release candidate gives all five tabs icon-only controls with spoken names. On **iOS 27**, the tab bar follows **Settings → Appearance → Liquid Glass**. [Glass at 0% and 100% on iPhone Air](design/ios/release-1.0/glass-appearance.png)

| Release-candidate check | Verified coverage |
| --- | --- |
| Device matrix | 19 simulator and OS combinations across iOS 17.5, 18.6, 26.0 and 27.2 |
| Full suite | 30 tests passed on each of iPhone 15 Pro, 15 Pro Max, 16, 17, Air and closed Duo |
| Navigation | Today, Leads, Tasks, Workspace and Search, including both displays on Duo |
| Release status | Unsigned device archive built with Xcode 27.2. Execution on iOS 16 and signed physical-device App Attest validation are pending. |

To run the suite from a checkout, choose **Product → Test**. The UI tests use an isolated demo and the API tests use fixtures. This command runs the suite on an installed iPhone 17 simulator.

```sh
xcodebuild test -project SalesDrone.xcodeproj -scheme SalesDrone \
  -destination 'platform=iOS Simulator,name=iPhone 17,OS=latest' \
  -parallel-testing-enabled NO
```

The **Foundation checks** badge tracks repository CI on `main`. Run those checks locally with `sh scripts/check.sh` and Python 3.11 or later. [Repository test guide](docs/testing.md) · [Full release-candidate device matrix](docs/testing.md#release-candidate-matrix)

## Release and design notes

The 1.0 release-candidate source includes the demo, live workspace, layered app icon, icon-only tabs and mobile monitoring. **Usage privacy → Share usage data** is on by default. Members can turn it off at any time. While sharing is on, Dynatrace Mobile RUM tags their session with their signed-in email. Each mobile API response event includes a `trace_id` that can be matched to a captured backend OpenTelemetry trace.

The [release guide](docs/ios-release.md) includes the App Store draft, screenshots and signing checklist. The [monitoring guide](docs/observability.md) includes the Grail query for correlating mobile events with backend spans.

Build the [product landing page](site/index.html) and guides locally with `python3 scripts/build_public_docs.py --output dist/ios-preview`, using an empty output directory. Open `dist/ios-preview/index.html` to preview the site. The [layered app icon](SalesDrone/AppIcon.icon) is included in the Xcode target.

[App icon appearances](design/ios/release-1.0/icon-appearances.jpg) · [Screen design review (PDF)](design/ios/SalesDrone-iOS-design-review.pdf) · [Full motion review (MP4)](design/ios/SalesDrone-iOS-motion-review.mp4)

[Build plan](IOS-PLAN.md) · [Service handoff](skills/service-salesdrone-ios/continuation.md) · [Project skills](skills/README.md) · [Template provenance](project.json)

Template version: **1.18.0**
