import SwiftUI

enum SessionMode { case signedOut, demo, live }
enum StartupState: Equatable { case loading, ready, failed(String) }

enum DisplayMode: String, Codable, CaseIterable, Identifiable {
    case system, light, dark
    var id: Self { self }
    var scheme: ColorScheme? {
        switch self { case .system: nil; case .light: .light; case .dark: .dark }
    }
}

enum AccentPalette: String, Codable, CaseIterable, Identifiable {
    case blue, teal, plum, clay, monochrome
    var id: Self { self }
    var label: String {
        switch self {
        case .blue: "Ocean"
        case .teal: "Forest"
        case .plum: "Plum"
        case .clay: "Terracotta"
        case .monochrome: "Black & white"
        }
    }
    var color: Color {
        switch self {
        case .blue: .appAccent
        case .teal: .adaptive(light: 0x146653, dark: 0x83D4BD)
        case .plum: .adaptive(light: 0x684FA1, dark: 0xC5A9F2)
        case .clay: .adaptive(light: 0x88432F, dark: 0xEDB299)
        case .monochrome: Color(uiColor: .label)
        }
    }
}

extension Color {
    static let appAccent = adaptive(light: 0x0C4180, dark: 0x87BFFF)
    static let illustrationPaper = adaptive(light: 0xF5F5F5, dark: 0x1C1C1E)

    static func adaptive(light: Int, dark: Int) -> Color {
        Color(uiColor: UIColor { traits in
            let rgb = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((rgb >> 16) & 255) / 255,
                           green: CGFloat((rgb >> 8) & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        })
    }
}

struct AccountPreferences: Codable, Equatable {
    var appearance: DisplayMode = .system
    var accent: AccentPalette = .blue
    var bookMode = false
    var fontStyle: ReadingFont?
    var displayScale: Int?
    var timezone = TimeZone.current.identifier
    var automaticReminders = true
    var reminderTime = "10:00"
    var nextWeekRule = "seven_days"
    var moveWeekends = false

    init() {}

    init(_ live: LiveProfile.Preferences) {
        appearance = DisplayMode(rawValue: live.appearance ?? "") ?? .system
        accent = AccentPalette(rawValue: live.accentPalette ?? "") ?? .blue
        bookMode = live.bookMode ?? false
        fontStyle = live.fontStyle.flatMap(ReadingFont.init(rawValue:))
        displayScale = live.displayScale
        timezone = live.timezone ?? TimeZone.current.identifier
        automaticReminders = live.automaticReminders ?? true
        reminderTime = live.reminderTime ?? "10:00"
        nextWeekRule = live.nextWeekRule ?? "seven_days"
        moveWeekends = live.moveWeekends ?? false
    }
}

@MainActor final class AppSession: ObservableObject {
    @Published private(set) var startup: StartupState = .loading
    @Published private(set) var mode = SessionMode.signedOut
    @Published private(set) var profile: LiveProfile?
    @Published private(set) var preferences = AccountPreferences()
    @Published private(set) var busy = false
    @Published private(set) var pendingInvite: LiveProfile?
    @Published var showingInvite = false
    @Published var preview: AccountPreferences?
    @Published var notice: String?
    private(set) var api: SalesDroneAPI?
    let auth: any SessionAuthenticating
    private let defaults: UserDefaults
    private let monitoring: MobileTelemetry?
    private var generation = UUID()
    private let activeDemoKey = "session.demo.active"
    private let demoPreferencesKey = "preferences.demo.v1"

    init(defaults: UserDefaults = .standard, enableLive: Bool = true,
         monitoring: MobileTelemetry? = nil, auth: (any SessionAuthenticating)? = nil) {
        self.monitoring = monitoring
        self.defaults = defaults
        self.auth = auth ?? LiveSession(enabled: enableLive)
    }
    @Published var demoSettings: [String: CRMValue] = [:]
    var bookMode: Bool { preferences.bookMode }
    var leadSectionOrder: [LeadSection] {
        get {
            guard let uid else { return LeadSection.allCases }
            return LeadSection.order(defaults.stringArray(forKey: "lead.layout." + uid))
        }
        set {
            guard let uid else { return }
            objectWillChange.send()
            defaults.set(newValue.map(\.rawValue), forKey: "lead.layout." + uid)
        }
    }
    var uid: String? { mode == .demo ? "demo" : profile?.identity.uid }
    var displayName: String { mode == .demo ? "Meera Kapoor" : (profile?.identity.name ?? profile?.identity.email ?? "Account") }
    var profilePhotoURL: URL? {
        guard mode == .live, let identity = profile?.identity else { return nil }
        return LiveProfile.Identity.googlePhotoURL(identity.photoURL) ?? auth.googlePhotoURL(for: identity.uid)
    }
    var isAdmin: Bool { mode == .demo || (mode == .live && profile?.member?.role == "Admin") }
    var canExport: Bool { mode == .demo || (mode == .live && profile?.canExport == true) }
    func can(_ capability: String) -> Bool { mode == .demo || (mode == .live && profile?.capabilities.contains(capability) == true) }

    func restore(rep: RepStore) async {
        guard startup != .ready, !busy else { return }
        startup = .loading
        if defaults.bool(forKey: activeDemoKey) { enterDemo(rep: rep); return }
        let attempt = generation
        busy = true
        defer { busy = false }
        do {
            let existing = try await auth.restore()
            guard generation == attempt else { return }
            if let existing { try await enterLive(existing, rep: rep) }
            else { startup = .ready }
        } catch {
            guard generation == attempt else { return }
            if let failure = error as? APIError,
               failure.status == 401 || (failure.status == 403 && failure.code != "APP_CHECK") {
                signOut(rep: rep)
                notice = "Sign in again to confirm your workspace access."
            } else {
                let message = error is CancellationError ? "Your connection was interrupted." : error.localizedDescription
                startup = .failed(message)
            }
        }
    }

    func enterDemo(rep: RepStore) {
        guard !busy, mode == .signedOut, pendingInvite == nil else { return }
        generation = UUID()
        if let data = defaults.data(forKey: demoPreferencesKey),
           let saved = try? JSONDecoder().decode(AccountPreferences.self, from: data) {
            preferences = saved
        } else { preferences = AccountPreferences() }
        api = nil
        profile = nil
        notice = nil
        rep.startDemo()
        defaults.set(true, forKey: activeDemoKey)
        monitoring?.updateIdentity(uid: nil, email: nil)
        mode = .demo
        startup = .ready
    }

    func signIn(rep: RepStore) async {
        guard !busy, mode == .signedOut, pendingInvite == nil else { return }
        busy = true
        defer { busy = false }
        do { try await enterLive(try await auth.signIn(), rep: rep) }
        catch is CancellationError { }
        catch { notice = error.localizedDescription }
    }

    private func enterLive(_ incoming: LiveProfile, rep: RepStore) async throws {
        guard incoming.isMember else {
            startup = .ready
            if incoming.invitation != nil {
                pendingInvite = incoming
                showingInvite = true
                return
            }
            try auth.signOut()
            notice = "This Google account has no active SalesDrone membership. Ask your workspace administrator for access or try the demo."
            return
        }
        let client = try auth.client(for: incoming)
        generation = UUID()
        let attempt = generation
        startup = .loading
        profile = incoming
        api = client
        preferences = AccountPreferences(incoming.preferences)
        defaults.set(false, forKey: activeDemoKey)
        monitoring?.updateIdentity(uid: incoming.identity.uid, email: incoming.identity.email)
        mode = .live
        await rep.startLive(api: client)
        if generation == attempt { startup = .ready }
    }

    func acceptInvite(_ invited: LiveProfile, rep: RepStore) async {
        guard !busy, pendingInvite?.identity.uid == invited.identity.uid else { return }
        busy = true
        showingInvite = false
        pendingInvite = nil
        defer { busy = false }
        do { try await enterLive(try await auth.acceptInvitation(invited), rep: rep) }
        catch { notice = error.localizedDescription }
    }

    func declineInvite() {
        showingInvite = false
        pendingInvite = nil
        do { try auth.signOut() }
        catch { notice = error.localizedDescription }
    }

    func signOut(rep: RepStore) {
        demoSettings.removeAll()
        generation = UUID()
        let live = mode == .live || startup != .ready
        rep.clear()
        preview = nil
        pendingInvite = nil
        showingInvite = false
        defaults.set(false, forKey: activeDemoKey)
        monitoring?.updateIdentity(uid: nil, email: nil)
        mode = .signedOut
        startup = .ready
        api = nil
        profile = nil
        preferences = AccountPreferences()
        if live {
            do { try auth.signOut() }
            catch { notice = error.localizedDescription }
        }
    }

    func renewMembership(rep: RepStore) async {
        guard !busy, mode == .live, let api else { return }
        let check = generation
        do {
            let current = try await api.profile()
            guard generation == check else { return }
            guard current.isMember, current.identity.uid == uid else {
                signOut(rep: rep)
                notice = "Your workspace access has changed. Sign in again to continue."
                return
            }
            let scopeChanged = current.member?.scope != profile?.member?.scope || current.capabilities != profile?.capabilities
                || current.member?.role != profile?.member?.role || current.canExport != profile?.canExport
                || current.member?.leadFeatureAccess?.intelligence != profile?.member?.leadFeatureAccess?.intelligence
            monitoring?.updateIdentity(uid: current.identity.uid, email: current.identity.email)
            profile = current
            if scopeChanged {
                rep.clear()
                await rep.startLive(api: api)
            }
        } catch let error as APIError where error.status == 401 || error.status == 403 {
            guard generation == check else { return }
            signOut(rep: rep)
            notice = "Please sign in again to confirm workspace access."
        } catch { /* A temporary connection failure leaves the current session available for retry. */ }
    }

    func save(_ edited: AccountPreferences, followUps: Bool = false) async throws {
        let check = generation
        switch mode {
        case .signedOut: throw CancellationError()
        case .demo: defaults.set(try JSONEncoder().encode(edited), forKey: demoPreferencesKey)
        case .live:
            guard let api else { throw CancellationError() }
            if followUps {
                struct Changes: Encodable {
                    let automaticReminders: Bool
                    let reminderTime: String
                    let nextWeekRule: String
                    let moveWeekends: Bool
                }
                let values = Changes(automaticReminders: edited.automaticReminders, reminderTime: edited.reminderTime, nextWeekRule: edited.nextWeekRule, moveWeekends: edited.moveWeekends)
                let _: APIEmpty = try await api.request("/me", method: "PATCH", body: values)
            } else {
                try await api.updatePreferences(appearance: edited.appearance.rawValue, accentPalette: edited.accent.rawValue, bookMode: edited.bookMode,
                                                timezone: edited.timezone, fontStyle: edited.fontStyle?.rawValue,
                                                displayScale: edited.displayScale)
            }
        }
        guard generation == check else { throw CancellationError() }
        preferences = edited
    }
}
