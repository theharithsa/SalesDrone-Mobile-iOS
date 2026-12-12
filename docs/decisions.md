# SalesDrone iOS decisions

The project owner requested a native iOS glass interface and chose App Launchpad as the repository template, with app-launchpad and dt-obs installed locally. The exact template version and revision are in the [project metadata](../project.json).

The approved pilot serves reps making follow-up calls. It uses SwiftUI, four main tabs, a dedicated search tab and the existing SalesDrone API. The deployment target is iOS 16. The app uses the system glass tab bar on iOS 26 and later and standard native tabs on earlier releases. The existing Firebase project contains the iOS registration `com.salesdrone.app`. The local Debug and Release builds include its configuration. Physical-device coverage and the Apple signing team remain open.

The owner selected Dynatrace OneAgent for iOS, the supplied mobile frontend and default-on usage monitoring with a persistent opt-out starting in build 3. The member’s email is the approved user tag on login and authenticated app opens. Client business events carry the W3C trace ID of the corresponding SalesDrone API attempt. The tenant governs retention and sampling. [Mobile monitoring contract](observability.md)

The owner selected the public GitHub repository `theharithsa/SalesDrone-Mobile-iOS`. The inherited template, design skill and Dynatrace skills retain their respective license notices.

On 11 December 2026 the owner approved the light/dark designs and motion walkthrough and requested implementation. The native Xcode project builds the demo and the Firebase-backed client from one target. The Workspace tab checks the current member’s capabilities.
