# SalesDrone for iPhone

SalesDrone is a native SwiftUI app for managing enquiries, recording calls, and scheduling follow-ups. It uses the existing SalesDrone HTTP API. The included demo stores its fictional workspace on the iPhone and works offline.

## Run in Xcode

Open [SalesDrone.xcodeproj](SalesDrone.xcodeproj), select the **SalesDrone** scheme and an iPhone simulator, and press **Run**. The initial build resolves the checked-in Swift package versions. The app supports iOS 16.0 and later. iOS 26 and later use the system Liquid Glass tab bar. Earlier versions use native tab navigation with the search field on the Search tab. Choose **Try demo** to open Today, tap the next call, then log a call and schedule a follow-up. Open Tasks to see the saved reminder. Account settings contains the appearance, accent, Book mode and time zone preferences.

## Test on iPhone 15 and 16

The [tested device matrix](docs/testing.md#iphone-compatibility) includes the base, Plus, Pro and Pro Max models in both families and the iPhone 16e. In Xcode, open **Settings → Components** to install an iOS simulator runtime. In Device Hub, add an iPhone simulator for that runtime, choose it in the SalesDrone scheme, and select **Product → Test**. The demo and automated tests run without a Firebase configuration file.

| Model | Earliest compatible iOS |
| --- | --- |
| iPhone 15, 15 Plus, 15 Pro, 15 Pro Max | 17.0 |
| iPhone 16, 16 Plus, 16 Pro, 16 Pro Max | 18.0 |
| iPhone 16e | 18.3 |

For a physical iPhone, connect and trust it on the Mac, enable Developer Mode, select the device in the SalesDrone scheme, and choose your Apple team in **Signing & Capabilities**. Press **Run** to install the app. Live sign-in on the phone also requires the App Attest configuration below.

To exercise iOS 16 itself, use an iPhone 14 or another iOS 16-capable model with a compatible Xcode and runtime. Xcode 27.2 can build the iOS 16 target and runs simulators starting at iOS 17. [Apple’s Xcode compatibility table](https://developer.apple.com/xcode/system-requirements/)

## Connect a Firebase account

Firebase project `sales-drone-avinya` contains **SalesDrone for iPhone**, registered as `com.salesdrone.app`. Google sign-in is enabled. The live build uses Firebase Authentication and App Check to read and write workspace data through the existing versioned API.

1. On a fresh checkout, download the plist from [the iOS app’s Firebase settings](https://console.firebase.google.com/project/sales-drone-avinya/settings/general/ios:com.salesdrone.app) to `SalesDrone/GoogleService-Info.plist`. Git ignores the local copy. The target declares the registered Google callback scheme in `Config/Info.plist`. At launch, the app verifies the configuration matches its bundle identifier and callback scheme.
2. For a physical device, register App Attest for the iOS app and select the matching Apple development team and provisioning profile in Xcode. The Debug simulator uses Firebase’s debug provider and requires a privately registered debug token for live requests.
3. Run the app and choose **Continue with Google** using an approved member account. The API checks the Firebase ID token and App Check token. A successful membership lookup opens the live workspace.

See the [Firebase Apple setup](https://firebase.google.com/docs/ios/setup), [Google sign-in setup](https://firebase.google.com/docs/auth/ios/google-signin) and [App Attest setup](https://firebase.google.com/docs/app-check/ios/app-attest-provider).

## Test

Use **Product → Test** in Xcode. From the project directory, the equivalent command is:

```sh
xcodebuild -project SalesDrone.xcodeproj -scheme SalesDrone \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  -parallel-testing-enabled NO test
```

The UI tests launch an isolated demo. Integration tests exercise token handling, authorization and HTTP responses with local fixtures. Run `sh scripts/check.sh` with Python 3.11 or later for the repository checks. [Service handoff](skills/service-salesdrone-ios/continuation.md) · [Observability plan](docs/observability.md)

## Design and delivery

Template version: **1.18.0**

[Approved screens](design/ios/SalesDrone-iOS-design-review.pdf) · [Motion walkthrough](design/ios/SalesDrone-iOS-motion-review.mp4) · [iOS plan](IOS-PLAN.md) · [Agent instructions](AGENTS.md) · [Local skills](skills/catalog.json) · [Template provenance](project.json)
