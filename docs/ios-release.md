# SalesDrone for iPhone · 1.0 release candidate

The Xcode scheme is **SalesDrone**, the bundle ID is `com.salesdrone.app`, the marketing version is **1.0** and the simulator candidate is **build 11**. The app targets iPhone on iOS 16.0 and later. The demo uses fictional records stored on the phone. Live access requires an approved Google workspace account.

## Build 11 simulator review

Compare [web 2.17.0](https://github.com/theharithsa/SalesDrone/tree/2c631009d21c4feee81f5a8c955b5d9b42804613) with the [iPhone workflows](web-and-iphone.md) under [issue 29](https://github.com/theharithsa/SalesDrone-Mobile-iOS/issues/29). See [build 11 checks](testing.md#build-11-workflow-checks) for fixtures and connected-test boundaries.

Build 11 uses the existing API and the same bundle ID, signing capabilities and minimum OS. No new secrets, database migrations or service deployments are part of this client change. Field setup during import persists at validation, even if import is cancelled. A saved-choice rename updates both active and archived records. Test these operations only on disposable data. Reinstalling the earlier client leaves server changes, sent messages, notification registrations and queued jobs intact.

## Dashboard and device review

Open Today with a restored account to see six scoped totals above the agenda. In Workspace, switch between calls, connected calls and new leads. Open Insights to review the pipeline. Repeat a lead search, pull to refresh, and confirm the list reflects recent edits. Use Leads to open a company and select one of its records. The feature guide lists the native paths for rep, pilot and administrator workflows. Physical testing follows simulator review. For remote reminders, provision the Push Notifications entitlement, configure the appropriate APNs key in Firebase, and release the matching server notification payload. [Feature guide](web-and-iphone.md) · [Server pull request](https://github.com/theharithsa/SalesDrone/pull/324)

## App Store listing draft

| Field | English copy |
| --- | --- |
| Name | SalesDrone |
| Subtitle | Leads, calls and follow-ups |
| Primary category | Business |
| Keywords | sales,crm,pipeline,enquiry,callback,reminder,team,workspace |
| Promotional text | Keep the next call, the last conversation and the follow-up together. Explore a fictional workspace on your iPhone, or sign in to your team's SalesDrone account. |

**Description**

See who needs a call today. Open a lead to read the conversation so far, log the outcome, and set a follow-up while the details are fresh. Your next action appears in Tasks.

Use Leads to find an enquiry or add a new one. Open Workspace for team activity and the tools your account can access. Choose a light or dark appearance, or let SalesDrone follow your iPhone.

Choose **Try demo** to explore with fictional records. To work with your team's live data, sign in with an approved Google account.

## Store artwork and product site

The English iPhone screenshots show the same fictional enquiry across the callback flow. Each file is an opaque 1206 × 2622 PNG captured on the iPhone 17 simulator on iOS 27.2. Upload them in this order to the medium iPhone display set. [Apple's screenshot specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications)

1. [Today with the next callback](../design/ios/release-1.0/app-store/01-today.png)
2. [Lead and conversation history](../design/ios/release-1.0/app-store/02-lead.png)
3. [Log a call and set a follow-up](../design/ios/release-1.0/app-store/03-log-call.png)

The [iPhone Air dark set](../design/ios/release-1.0/app-store/iphone-air-dark) covers the same three screens at the large iPhone display size of 1260 × 2736.

The [layered app icon](../SalesDrone/AppIcon.icon) ships through Xcode in the app bundle. Review its [six system appearances](../design/ios/release-1.0/icon-appearances.jpg), the [classic and glass tab bars](../design/ios/release-1.0/tab-bars.png) and the [iOS 27 tab bar at two system glass settings](../design/ios/release-1.0/glass-appearance.png).

The public pre-release site includes iPhone Air screenshots in light and dark mode, an 11-second captioned walkthrough, and eight guides. Readers can open support and privacy information without signing in. [Landing page](https://theharithsa.github.io/SalesDrone-Mobile-iOS/) · [Support](https://theharithsa.github.io/SalesDrone-Mobile-iOS/docs/product.html#support) · [Privacy](https://theharithsa.github.io/SalesDrone-Mobile-iOS/docs/privacy.html)

GitHub Pages first deployed revision `bf5c066` on 12 December 2026. All eight guides served that revision over HTTPS. Chromium and WebKit checks at widths of 320, 390, 1024 and 1440 pixels covered keyboard navigation, video playback, captions and guide navigation. A missing nested URL returned HTTP 404 with a working link home. [Deployment record](https://github.com/theharithsa/SalesDrone-Mobile-iOS/actions/runs/48930796367)

## Local archive preflight

Xcode 27.2 archived the arm64 Release configuration for a generic iOS device with signing disabled. The archive contains SalesDrone 1.0 (1), minimum iOS 16.0, the compiled AppIcon, the app dSYM, the matching Firebase configuration, Dynatrace and 19 app and dependency privacy manifests. This Mac had zero valid signing identities for the preflight. For a fresh local packaging check, choose an unused archive output path.

```sh
xcodebuild -project SalesDrone.xcodeproj -scheme SalesDrone \
  -configuration Release -destination 'generic/platform=iOS' \
  -archivePath "$HOME/Library/Developer/Xcode/Archives/SalesDrone-1.0-preflight.xcarchive" \
  CODE_SIGNING_ALLOWED=NO archive
```

## Install on a test iPhone

1. Connect and trust the iPhone in Xcode’s Device Hub. In the **SalesDrone** target, open **Signing & Capabilities**, select the team that owns `com.salesdrone.app`, and enable automatic signing. Select the phone as the run destination and register it if Xcode prompts.
2. To test immediately, choose **Product → Run**. To export an IPA, choose **Product → Archive** for an iOS device. In Organizer, select the signed archive, choose **Distribute App → Debugging** for your development device, and export. Use **Release Testing** when distributing to devices covered by the team’s distribution profile.
3. Install the exported `.ipa` on a registered phone with Device Hub or Apple Configurator. Open **Try demo**, log a call and verify that the follow-up survives relaunch. For a live workspace, first include the registered Firebase configuration and confirm that App Attest is enabled for the app. [Apple’s device distribution guide](https://developer.apple.com/documentation/xcode/distributing-apps-to-your-development-devices) · [Connect a live workspace](../README.md#connect-a-live-workspace)

## Review instructions

1. Launch SalesDrone and choose **Try demo**. On Today, open the next scheduled call to see the lead and its conversation history.
2. Tap **Log call**, select an outcome, turn on **Schedule a follow-up**, enter the next action, and tap **Save**. Open Tasks to find it. The demo keeps these changes on the test phone.
3. Return to Today and open **Account settings → Usage privacy** to inspect optional usage sharing. From Settings, open **Appearance & time** to switch between System, Light and Dark.
4. For review of authenticated features, provision a dedicated, approved review member and fictional records in an appropriate workspace. Supply any login and contact details privately in App Store Connect. Confirm Google sign-in, workspace access, an authorized save and sign-out on the signed build.

## Signing, privacy and submission

- GitHub Pages hosts the pre-release documentation. Confirm the pilot distribution plan and product license with the publisher and record those decisions before running `python3 scripts/check_foundation.py --ready --json`. The checkout includes an MIT license. [Project decision record](../project.json)
- Select the publishing team in Xcode. Confirm that its explicit App ID, App Attest capability and distribution profile match `com.salesdrone.app`. On a physical iPhone, verify production App Attest with the registered Firebase app and verify the saved record from another client. [Firebase App Check for Apple platforms](https://firebase.google.com/docs/app-check/ios/app-attest-provider)
- Archive the **Release** configuration for **Any iOS Device (arm64)** with the publishing team selected. Use Organizer to validate, upload and install the processed build through TestFlight. Confirm the uploaded build is available for version 1.0 in App Store Connect before upload. Preserve the signed archive and dSYMs.
- Review the privacy report generated from the final archive and the actual server-side retention practices. The app declares its own use of UserDefaults for local settings. Google/Firebase process authentication and app attestation for live members. The API handles workspace records, notes and attachments. While usage sharing is on (the default from build 3), Dynatrace receives interaction and request data and the signed-in member's email tag. Check these flows against the App Store privacy questionnaire. [Apple's app privacy guidance](https://developer.apple.com/app-store/app-privacy-details/)
- Have the publisher approve the public privacy notice for the signed build. Add its URL to **Usage privacy** and App Store Connect. On the signed candidate, open the link from both the sign-in screen and Account settings and confirm the policy loads without a login. [App Review Guidelines §5.1.1(i)](https://developer.apple.com/app-store/review/guidelines/#privacy)
- Verify account creation with the backend owner before submission. SalesDrone authenticates with Firebase before checking workspace membership. Firebase documents that a first Google sign-in normally creates an account. The web 2.16.0 API documents GET and PATCH on `/api/v1/me` and has no account-deletion operation. Confirm the identity lifecycle with the backend owner and test first sign-in with disposable identities in a matching environment, including a user without workspace access. If either path creates an account, provide an in-app way to initiate its deletion, accessible to users on that path, and verify deletion of the test account and associated personal data. A web flow must link directly to the deletion page. Record the lifecycle verified for this release in the review notes. [SalesDrone 2.16.0 API contract](https://github.com/theharithsa/SalesDrone/blob/e514979f37d3a0b85568a6ffbef7199d4ee5895d/docs/openapi.json) · [Firebase Google sign-in](https://firebase.google.com/docs/auth/ios/google-signin) · [Apple’s account deletion guidance](https://developer.apple.com/help/app-review/guideline-reference/5-1-1-account-deletion)
- Supply the publisher's copyright, support contact, publicly reachable support URL, distribution territories, age-rating answers, encryption responses and review contact. Confirm the appropriate distribution method and sign-in eligibility for a workspace app. [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/)
- Select a signed, processed build, attach the current screenshots, and set the release method in App Store Connect. Submit after the publisher has approved the listing and verified the signed flows. [Apple's submission procedure](https://developer.apple.com/help/app-store-connect/manage-submissions-to-app-review/submit-an-app)

See the [device test record](testing.md), [SalesDrone monitoring guide](observability.md) and [release procedure](release-plan.md).
