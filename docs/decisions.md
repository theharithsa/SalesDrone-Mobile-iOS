# SalesDrone iOS decisions

The project owner requested a native iOS glass interface and chose App Launchpad as the repository template, with app-launchpad and dt-obs installed locally. The exact template version and revision are in the [project metadata](../project.json).

The approved pilot serves reps making follow-up calls. It uses SwiftUI, four main tabs, a dedicated search tab and the existing SalesDrone API. The deployment target is iOS 16. The app uses the system glass tab bar on iOS 26 and later and standard native tabs on earlier releases. The existing Firebase project contains the iOS registration `com.salesdrone.app`. The local Debug and Release builds include its configuration. Physical-device coverage and the Apple signing team remain open.

The scope of native telemetry collection, consent, tenant and retention still need a decision before enabling the SDK. The owner selected the public GitHub repository `theharithsa/SalesDrone-Mobile-iOS`. The inherited template and design skill retain their respective license notices.

On 11 December 2026 the owner approved the light/dark designs and motion walkthrough and requested implementation. The native Xcode project builds the demo and the Firebase-backed client from one target. The Workspace tab checks the current member’s capabilities.
