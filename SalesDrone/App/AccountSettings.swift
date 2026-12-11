import Dynatrace
import SwiftUI

struct AccountSettings: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var navigation: AppNavigation
    @EnvironmentObject private var rep: RepStore
    @State private var confirming = false

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    Text(session.displayName.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined())
                        .font(.headline).frame(width: 46, height: 46)
                        .background(.quaternary, in: Circle()).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(session.displayName).font(.headline)
                        Text(session.mode == .demo ? "Demo workspace" : (session.profile?.identity.email ?? "Workspace member"))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }.padding(.vertical, 4)
            }
            Section("Personal") {
                NavigationLink(value: AppRoute.appearance) { Label("Appearance & time", systemImage: "circle.lefthalf.filled") }
                    .accessibilityIdentifier("settings.appearance")
                NavigationLink(value: AppRoute.followUpPreferences) { Label("Follow-up preferences", systemImage: "clock.arrow.circlepath") }
                Button {
                    MobileTelemetry.action("Notifications")
                    navigation.present(.inbox)
                } label: { Label("Notifications", systemImage: "bell") }.withCustomInstrumentationConfig(.useControlName("Notifications"))
            }
            Section("Privacy") {
                NavigationLink { MonitoringSettings().trackDestination("Open usage privacy") } label: {
                    Label("Usage privacy", systemImage: "hand.raised")
                }
            }
            Section("Help") {
                NavigationLink(value: AppRoute.about) { Label("About SalesDrone", systemImage: "info.circle") }
            }
            Section { Button("Sign out", role: .destructive) {
                MobileTelemetry.action("Request sign out")
                confirming = true
            }.withCustomInstrumentationConfig(.useControlName("Request sign out")) }
        }
        .navigationTitle("Settings")
        .confirmationDialog("Sign out of SalesDrone?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) {
                MobileTelemetry.action("Confirm sign out")
                session.signOut(rep: rep)
            }.withCustomInstrumentationConfig(.useControlName("Confirm sign out"))
            Button("Cancel", role: .cancel) {
                MobileTelemetry.action("Cancel")
            }.withCustomInstrumentationConfig(.useControlName("Cancel"))
        }
    }
}

struct AboutView: View {
    var body: some View {
        List {
            HStack(spacing: 12) {
                Image("SalesDroneMark").resizable().scaledToFit().frame(width: 40, height: 40)
                Text("SalesDrone").font(.title2.bold())
            }.padding(.vertical, 8)
            LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
            Text("Manage enquiries, record conversations, and keep track of your next follow-up.")
        }.navigationTitle("About SalesDrone")
    }
}

struct AppearanceSettings: View {
    @EnvironmentObject private var session: AppSession
    @Environment(\.dismiss) private var dismiss
    @State private var draft = AccountPreferences()
    @State private var initialized = false
    @State private var saving = false
    @State private var failure: String?

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    ForEach(DisplayMode.allCases) { mode in
                        Button {
                            MobileTelemetry.action("Choose appearance")
                            draft.appearance = mode
                        } label: {
                            VStack(spacing: 8) {
                                specimen(mode)
                                Text(mode.rawValue.capitalized).font(.subheadline)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(mode.rawValue.capitalized)
                        .accessibilityAddTraits(draft.appearance == mode ? .isSelected : [])
                        .accessibilityIdentifier("appearance.\(mode.rawValue)").withCustomInstrumentationConfig(.useControlName("Choose appearance"))
                    }
                }.padding(.vertical, 6)
            } header: { Text("Appearance") } footer: { Text("System follows your iPhone’s appearance.") }
            Section("Accent colour") {
                ForEach(AccentPalette.allCases) { accent in
                    Button {
                        MobileTelemetry.action("Choose accent")
                        draft.accent = accent
                    } label: {
                        HStack(spacing: 12) {
                            Circle().fill(accent.color).frame(width: 22, height: 22).accessibilityHidden(true)
                            Text(accent.label).foregroundStyle(.primary)
                            Spacer()
                            if draft.accent == accent { Image(systemName: "checkmark").fontWeight(.semibold) }
                        }
                    }.accessibilityAddTraits(draft.accent == accent ? .isSelected : []).withCustomInstrumentationConfig(.useControlName("Choose accent"))
                }
            }
            Section {
                Toggle("Book mode", isOn: $draft.bookMode.trackingSelection("Book mode")).withCustomInstrumentationConfig(.useControlName("Book mode"), .doNotReportStateVariable)
                NavigationLink { TimeZoneSelector(selection: $draft.timezone).trackDestination("Open time zones") } label: {
                    LabeledContent("Time zone", value: draft.timezone)
                }
            }
            if let failure { Text(failure).foregroundStyle(.red) }
        }
        .navigationTitle("Appearance & time")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    MobileTelemetry.action("Save")
                    saving = true
                    Task {
                        defer { saving = false }
                        do { try await session.save(draft); dismiss() }
                        catch { failure = error.localizedDescription }
                    }
                }.disabled(saving).accessibilityIdentifier("appearance.save").withCustomInstrumentationConfig(.useControlName("Save"))
            }
        }
        .onAppear {
            if !initialized { draft = session.preferences; initialized = true }
            session.preview = draft
        }
        .onValueChange(of: draft) { value in session.preview = value }
        .onDisappear { session.preview = nil }
    }

    private func specimen(_ mode: DisplayMode) -> some View {
        ZStack {
            HStack(spacing: 0) {
                (mode == .dark ? Color(white: 0.11) : Color(white: 0.96))
                (mode == .light ? Color(white: 0.96) : Color(white: 0.11))
            }
            Text("Aa").font(.title.weight(.semibold))
                .foregroundStyle(mode == .light ? .black : .white)
            if mode == .system {
                Text("Aa").font(.title.weight(.semibold)).foregroundStyle(.black)
                    .mask { GeometryReader { bounds in Rectangle().frame(width: bounds.size.width / 2) } }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 62)
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(draft.appearance == mode ? draft.accent.color : .secondary.opacity(0.35), lineWidth: draft.appearance == mode ? 2 : 1) }
        .accessibilityHidden(true)
    }
}

private struct TimeZoneSelector: View {
    @Binding var selection: String
    @State private var search = ""
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        List(TimeZone.knownTimeZoneIdentifiers.filter { search.isEmpty || $0.localizedCaseInsensitiveContains(search) }, id: \.self) { zone in
            Button {
                MobileTelemetry.action("Choose time zone")
                selection = zone
                dismiss()
            } label: {
                HStack {
                    Text(zone).foregroundStyle(.primary)
                    Spacer()
                    if selection == zone { Image(systemName: "checkmark") }
                }
            }.withCustomInstrumentationConfig(.useControlName("Choose time zone"))
        }.navigationTitle("Time zone").trackSearchActivation("Open time zone search").searchable(text: $search, prompt: "Search time zones")
    }
}

struct FollowUpPreferences: View {
    @EnvironmentObject private var session: AppSession
    @Environment(\.dismiss) private var dismiss
    @State private var draft = AccountPreferences()
    @State private var time = Date()
    @State private var errorMessage: String?
    @State private var saving = false
    var body: some View {
        Form {
            Toggle("Automatic reminders", isOn: $draft.automaticReminders.trackingSelection("Automatic reminders")).withCustomInstrumentationConfig(.useControlName("Automatic reminders"), .doNotReportStateVariable)
            DatePicker("Default reminder time", selection: $time.trackingSelection("Default reminder time"), displayedComponents: .hourAndMinute).withCustomInstrumentationConfig(.useControlName("Default reminder time"), .doNotReportStateVariable)
            Picker("Next week means", selection: $draft.nextWeekRule.trackingSelection("Next week means")) {
                Text("Seven days from today").tag("seven_days")
                Text("Next Monday").tag("next_monday")
            }.withCustomInstrumentationConfig(.useControlName("Next week means"), .doNotReportStateVariable)
            Toggle("Move weekends to Monday", isOn: $draft.moveWeekends.trackingSelection("Move weekends to Monday")).withCustomInstrumentationConfig(.useControlName("Move weekends to Monday"), .doNotReportStateVariable)
            if let errorMessage { Text(errorMessage).foregroundStyle(.red) }
        }
        .onAppear {
            draft = session.preferences
            let parts = draft.reminderTime.split(separator: ":").compactMap { Int($0) }
            if parts.count == 2 { time = Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: Date()) ?? Date() }
        }
        .navigationTitle("Follow-up preferences")
        .toolbar {
            Button("Save") {
                MobileTelemetry.action("Save")
                let cal = Calendar.current
                draft.reminderTime = String(format: "%02d:%02d", cal.component(.hour, from: time), cal.component(.minute, from: time))
                saving = true
                Task {
                    defer { saving = false }
                    do { try await session.save(draft, followUps: true); dismiss() }
                    catch { errorMessage = error.localizedDescription }
                }
            }.disabled(saving).withCustomInstrumentationConfig(.useControlName("Save"))
        }
    }
}
