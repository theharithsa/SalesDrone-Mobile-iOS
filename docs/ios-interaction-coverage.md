# SalesDrone iOS interaction coverage

The SalesDrone Xcode scheme downloads the pinned Dynatrace SwiftUI instrumentor on its first build. The installer verifies the release archive against the SHA-256 in Dynatrace’s formula. Xcode runs the executable from the macOS user cache, including for projects on file shares. CI can set SALESDRONE_DYNATRACE_TOOL_CACHE to a writable host-local directory. Device and simulator builds use the same instrumentor. The SDK’s build watchdog restores the source after compilation. Run simultaneous builds in separate checkouts. [Official SwiftUI instrumentation](https://docs.dynatrace.com/docs/observe/digital-experience-classic/rum-classic/mobile-applications/instrument-ios-app/instrumentation/instrument-swiftui-controls) · [Pinned release formula](https://github.com/Dynatrace/homebrew-tools/blob/main/DTSwiftInstrumentor%408.351.1.1004.rb)

An opted-in app sends one named Grail user action from each control handler. Examples include `Log call`, `Cancel`, `Select Workspace tab` and `Open team activity`. The SDK completes that action at activation, so rapid taps can produce separate records. Raw SDK touch, navigation and HTTP events provide supporting context. Automatic user-action grouping is disabled to avoid counting a second UIKit action for the same tap. Disabling it also disables the SDK’s automatic app-start user action. Startup measurements and user actions are separate signals. [SDK action semantics](https://docs.dynatrace.com/latest/observe/mobile/ios/10-user-actions)

| Interaction | Capture path |
| --- | --- |
| Phone shortcuts in Leads and lead details | `Call lead`, `Choose lead phone number`, `Call selected lead number` and `Cancel phone selection` capture the user’s choice. Action names omit lead names and phone numbers. Phone handles dialing after the handoff. |
| Lead directory filters | Changing a filter reports `Sales stage` or `Assigned to me`. The clear, retry and pagination buttons report `Clear lead filters`, `Retry lead filters` and `Load more leads`. These names omit stage values and assignee IDs. |
| Buttons, toolbar items, swipe action buttons and menu choices | The button’s action closure reports its fixed name, including keyboard and VoiceOver activations. |
| Pickers, segmented controls, steppers, toggles and dates | The binding setter reports a user selection change. A model refresh uses the underlying binding. Control payloads omit the selected value. |
| Tab selection and pull to refresh | The tab selection setter and the refresh callbacks report the action. |
| Destination-based navigation links | Each destination reports its first appearance for that presentation. |
| Value-based navigation links and back navigation on the app’s bound stack | The path setter reports a fixed route name or `Navigate back`. Associated record IDs are excluded. |
| Disclosure rows and horizontal swipes in the lead book | The expansion binding and drag handler report a named action. Previous/next buttons use their normal button handlers. |
| Text fields and search | Each field reports when it gains focus. Search reports activation. Entered characters are excluded. |
| Document pickers | The launch button reports the entry action. A successful selection or export reports an action from the app’s completion callback. |
| System presentation and input | The SDK observes native touches and navigation for menu and sheet presentation. Named app actions cover the choices within menus. Interactions inside Google sign-in, Files, Quick Look and the keyboard are outside the app’s handlers. |

The `leads.new` button and `lead.more` menu use the vendor’s local SwiftUI exclusion. The generated UIKit bridge had removed their native toolbar accessibility identifiers on iOS 18.6. The new-enquiry handler and all four choices inside the lead menu report named actions directly. Opening the system menu itself can appear as a generic UIKit interaction.

## Build 10 dashboard interactions

Selecting a different series in Workspace reports `Change workspace metric`. Pulls report `Refresh workspace`, `Refresh companies` or `Refresh grouped leads` on those screens. The Insights link uses the existing navigation binding. Cache hits keep their UI action and send no synthetic network event. A shared network request produces one API observation for its actual response.

## Build 9 workspace interactions

Native company drilldowns, dashboard grouping, batch preview and apply, task edits, import review, email, research and administration use bounded action names. The app's route binding covers value-based SwiftUI links. Cross-screen links from email and research open the scoped record in the Leads tab. The build 9 simulator audit counted 163 named button handlers, 80 selection bindings and 9 refresh callbacks. All 158 discoverable button initializers were instrumented. The route binding covered the other 19 navigation links. Build the scheme, then run the generated-source audit below. A simulator receipt establishes instrumentation coverage. A tenant receipt requires a monitored account session.

## Check a build

After building the shared scheme, run the audit against the expanded vendor build report.

```sh
python3 scripts/check-ios-interactions.py dynatrace_instrumented/current
```

The Release device build with OneAgent 8.351.1 included **104 named button handlers, 40 named selection bindings and 8 named refresh callbacks**. The counts describe source sites. A repeated lead row contributes one site regardless of how many leads are visible.

| Kind | Instrumented by SDK | Named by app |
| --- | ---: | ---: |
| Button | 99 | 104 |
| Picker | 17 | 17 |
| Toggle | 15 | 15 |
| Date picker | 6 | 6 |
| Stepper | 2 | 2 |
| Menu presentation | 4 | System-managed |
| Tab view | 2 | Both use the app’s tab-selection binding |
| Navigation link | 10 | 10 destination appearances and 17 value-based links |

The audit checks each generated button handler, selection binding and refresh callback for its app-level action. It checks that skipped link initializers use the route fallback and that generated SDK code omits automatic labels and bound state. Review the generated Swift when adding a new control type or custom gesture. The vendor’s per-control configuration belongs at the end of the control’s modifier chain.

## Check a session

Enable **User Interactions** in the mobile frontend’s **Settings → Enablement and cost control**. Exercise an opted-in session on a simulator or device. In Users & Sessions, inspect interactions for taps and gestures, along with user actions for navigation and custom callbacks. Use the named user-action rows for control counts. Inspect raw touch rows separately for SDK-level gesture evidence. Run the same sequence with collection disabled to check withdrawal. [Mobile interaction settings](https://docs.dynatrace.com/latest/observe/mobile/additional-configuration/user-interactions) · [User action detection](https://docs.dynatrace.com/latest/observe/mobile/ios/10-user-actions) · [SalesDrone verification queries](observability.md)

For a representative session, select each tab, open a lead using a directory row, switch its activity segment, open the call form, expand call details, change a picker, focus the notes field, save a fictional call, and swipe the lead book to its next page. Verify the concrete controls, the custom actions, and the matching API response event in that session. Also exercise access-controlled imports, administration and export with a test member allowed to use those features. A generated action count is build evidence. Tenant receipt requires finding the corresponding event in the test session.
