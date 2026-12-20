import Dynatrace
import SwiftUI

@main
struct SalesDroneApp: App {
    @UIApplicationDelegateAdaptor(SalesDronePush.self) private var push
    @StateObject private var session: AppSession
    @StateObject private var rep: RepStore
    private let defaults: UserDefaults

    init() {
        #if DEBUG
        if let suite = ProcessInfo.processInfo.environment["SALESDRONE_UI_TEST_SUITE"],
           suite.hasPrefix("SalesDrone.UITests."), let isolated = UserDefaults(suiteName: suite) {
            defaults = isolated
                #if targetEnvironment(simulator)
                    let fixture = SimulatorWorkspace(environment: ProcessInfo.processInfo.environment)
                    _session = StateObject(wrappedValue: AppSession(defaults: isolated, enableLive: false, auth: fixture))
                #else
            _session = StateObject(wrappedValue: AppSession(defaults: isolated, enableLive: false))
                #endif
            _rep = StateObject(wrappedValue: RepStore(defaults: isolated))
            return
        }
        #endif
        MobileTelemetry.shared.activate()
        defaults = .standard
        _session = StateObject(wrappedValue: AppSession(monitoring: .shared))
        _rep = StateObject(wrappedValue: RepStore())
    }
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            SessionRoot()
                .environmentObject(push)
                .environmentObject(session)
                .environmentObject(rep)
                .defaultAppStorage(defaults)
                .modifier(ReadingPreferences(preferences: session.preview ?? session.preferences))
                .environment(\.timeZone, TimeZone(identifier: session.preferences.timezone) ?? .current)
                .preferredColorScheme((session.preview ?? session.preferences).appearance.scheme)
                .tint((session.preview ?? session.preferences).accent.color)
                .task {
                    await session.restore(rep: rep); push.connect(session)
                }
                .onValueChange(of: session.uid) { _ in push.connect(session) }
                .onOpenURL { _ = session.auth.handle($0) }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
                    session.api?.invalidateReads()
                }
                .onValueChange(of: phase) { phase in
                    if phase == .background { session.api?.invalidateReads() }
                    if phase == .active {
                        MobileTelemetry.shared.activate()
                        Task { await session.renewMembership(rep: rep) }
                    }
                }
        }
    }
}

private struct SessionRoot: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var rep: RepStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            switch session.startup {
            case .loading:
                LaunchSplash()
            case .failed(let message):
                VStack(spacing: 16) {
                    Image("SalesDroneMark").resizable().scaledToFit().frame(width: 64, height: 64)
                        .accessibilityHidden(true)
                    Text("Couldn’t open your workspace").font(.title2.bold())
                    Text(message).foregroundStyle(.secondary)
                    Button("Retry") {
                        MobileTelemetry.action("Retry workspace startup")
                        Task { await session.restore(rep: rep) }
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("launch.retry")
                    .withCustomInstrumentationConfig(.useControlName("Retry workspace startup"))
                    Button("Sign out") {
                        MobileTelemetry.action("Sign out during startup")
                        session.signOut(rep: rep)
                    }
                    .accessibilityIdentifier("launch.signOut")
                    .withCustomInstrumentationConfig(.useControlName("Sign out during startup"))
                }
                .multilineTextAlignment(.center)
                .padding()
            case .ready:
                if session.mode == .signedOut { SignInView() }
                else { SalesDroneTabs().id(session.uid) }
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: session.startup)
        .alert("SalesDrone", isPresented: Binding(
            get: { session.notice != nil },
            set: { if !$0 { session.notice = nil } }
        )) {
            Button("OK", role: .cancel) {
                MobileTelemetry.action("OK")
                session.notice = nil
            }.withCustomInstrumentationConfig(.useControlName("OK"))
        } message: { Text(session.notice ?? "") }
    }
}

private struct LaunchSplash: View {
    var body: some View {
        ZStack {
            Color(uiColor: .systemBackground)
            Image("SalesDroneMark")
                .resizable().scaledToFit()
                .frame(width: 80, height: 80)
            ProgressView()
                .tint(.secondary)
                .offset(y: 76)
        }
        .ignoresSafeArea()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Opening SalesDrone")
        .accessibilityIdentifier("launch.splash")
    }
}

private struct SalesDroneTabs: View {
    @EnvironmentObject private var push: SalesDronePush
    @EnvironmentObject private var session: AppSession
    @StateObject private var navigation = AppNavigation()
    @State private var searchPresented = false

    var body: some View {
        tabs
        .background {
            Button {
                MobileTelemetry.action("Quick navigation shortcut")
                navigation.showingNavigation = true
            } label: { Color.clear.frame(width: 0, height: 0) }
                .keyboardShortcut("k", modifiers: .command).accessibilityHidden(true)
                .withCustomInstrumentationConfig(.useControlName("Quick navigation shortcut"), .doNotReportStateVariable)
        }
        .sheet(isPresented: $navigation.showingNavigation) { QuickNavigation() }
        .sheet(item: $navigation.sheet) { item in
            NavigationStack {
                if item == .inbox { InboxView() }
                else { RepSheet(sheet: item) }
            }
            .presentationDragIndicator(.visible)
        }
            .task(id: push.destination) {
                if let route = push.destination, session.mode == .live {
                    switch route {
                    case .task: navigation.select(.tasks)
                    case .lead: navigation.select(.leads)
                    default: return
                    }
                    navigation.popToRoot(); navigation.push(route); push.consume()
                }
            }
        .environmentObject(navigation)
    }

    @ViewBuilder private var tabs: some View {
        if #available(iOS 26, *) {
            TabView(selection: navigation.tabSelection) {
                ForEach(AppTab.allCases.filter { $0 != .search }, id: \.self) { tab in
                    Tab(value: tab) { stack(tab) } label: { tab.icon }
                        .accessibilityLabel(tab.item.title)
                }
                Tab(value: AppTab.search, role: .search) { stack(.search) }
                    .accessibilityLabel(AppTab.search.item.title)
            }
            .searchable(text: $navigation.query, isPresented: $searchPresented, prompt: "Search leads")
            .tabViewSearchActivation(.searchTabSelection)
            .tabBarMinimizeBehavior(.onScrollDown)
            // The SDK's View bridge cannot wrap accessible TabContent. The selection binding records each tab change.
            .withCustomInstrumentationConfig(.skipInstrumentation)
        } else {
            TabView(selection: navigation.tabSelection) {
                ForEach(AppTab.allCases, id: \.self) { tab in
                    stack(tab)
                        .tabItem { tab.icon }
                        .tag(tab)
                }
            }
        }
    }

    private func stack(_ tab: AppTab) -> some View {
        NavigationStack(path: navigation.path(for: tab)) {
            Group {
                if tab == .workspace { WorkspaceHome() }
                else if #unavailable(iOS 26), tab == .search {
                    RepRoot(tab: .search)
                        .searchable(text: $navigation.query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search leads")
                }
                else { RepRoot(tab: tab) }
            }
            .navigationDestination(for: AppRoute.self) { route in
                switch route {
                case .companies: CompaniesScreen()
                case let .filteredLeads(field, value, title): FilteredLeadsScreen(field: field, value: value, title: title)
                case .task(let id): TaskDestination(id: id)
                case .settings: AccountSettings()
                case .appearance: AppearanceSettings()
                case .followUpPreferences: FollowUpPreferences()
                case .about: AboutView()
                case .lead, .book, .files, .journey, .unavailable: RepDestination(route: route)
                default: WorkspaceDestination(route: route)
                }
            }
        }
    }
}

private struct SignInView: View {
    @State private var showingPrivacy = false
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var rep: RepStore

    var body: some View {
        GeometryReader { viewport in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 7) {
                        Image("SalesDroneMark").resizable().scaledToFit().frame(width: 30, height: 30)
                            .accessibilityHidden(true)
                        Text("SalesDrone").font(.title3.bold())
                    }.padding(.horizontal, 26).padding(.top, 12)
                    Spacer(minLength: 36)
                    Image("PhonePlate").resizable().scaledToFit().accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Sign in").font(.largeTitle.bold())
                        Text("Use your approved Google account.").font(.body)
                    }.padding(.horizontal, 26).padding(.top, 32)
                    Spacer(minLength: 45)
                    VStack(spacing: 7) {
                        Button {
                            MobileTelemetry.action("Continue with Google")
                            Task { await session.signIn(rep: rep) }
                        } label: {
                            HStack(spacing: 12) {
                                if session.busy { ProgressView().tint(.black) }
                                else { Image("GoogleMark").resizable().scaledToFit().frame(width: 20, height: 20).accessibilityHidden(true) }
                                Text("Continue with Google").font(.body.weight(.semibold))
                            }
                            .frame(maxWidth: .infinity, minHeight: 53)
                            .foregroundStyle(Color(white: 0.1))
                            .background(.white, in: RoundedRectangle(cornerRadius: 12))
                            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.black.opacity(0.17)) }
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("signin.google").withCustomInstrumentationConfig(.useControlName("Continue with Google"))
                        Button("Try demo") {
                            MobileTelemetry.action("Try demo")
                            session.enterDemo(rep: rep)
                        }
                            .font(.body.weight(.semibold)).foregroundStyle(.primary)
                            .frame(minHeight: 44)
                            .accessibilityIdentifier("signin.demo").withCustomInstrumentationConfig(.useControlName("Try demo"))
                        Button("Usage privacy") {
                            MobileTelemetry.action("Usage privacy")
                            showingPrivacy = true
                        }
                            .font(.footnote).foregroundStyle(.secondary)
                            .frame(minHeight: 44)
                            .accessibilityIdentifier("signin.privacy").withCustomInstrumentationConfig(.useControlName("Usage privacy"))
                    }
                    .disabled(session.busy)
                    .padding(.horizontal, 26).padding(.bottom, 20)
                }.frame(minHeight: viewport.size.height)
            }
        }
        .background(Color.illustrationPaper.ignoresSafeArea())
        .sheet(isPresented: $showingPrivacy) {
            NavigationStack {
                MonitoringSettings()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") {
                                MobileTelemetry.action("Done")
                                showingPrivacy = false
                            }.withCustomInstrumentationConfig(.useControlName("Done"))
                        }
                    }
            }
        }
        .alert("Join the SalesDrone workspace?", isPresented: $session.showingInvite, presenting: session.pendingInvite) { profile in
            Button("Accept invitation") {
                MobileTelemetry.action("Accept invitation")
                Task { await session.acceptInvite(profile, rep: rep) }
            }.withCustomInstrumentationConfig(.useControlName("Accept invitation"))
            Button("Cancel", role: .cancel) {
                MobileTelemetry.action("Cancel")
                session.declineInvite()
            }.withCustomInstrumentationConfig(.useControlName("Cancel"))
        } message: { profile in
            Text("Accept the invitation for " + profile.identity.email + " to open your workspace.")
        }
    }
}
