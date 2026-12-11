import SwiftUI

@main
struct SalesDroneApp: App {
    @StateObject private var session: AppSession
    @StateObject private var rep: RepStore
    private let defaults: UserDefaults

    init() {
        #if DEBUG
        if let suite = ProcessInfo.processInfo.environment["SALESDRONE_UI_TEST_SUITE"],
           suite.hasPrefix("SalesDrone.UITests."), let isolated = UserDefaults(suiteName: suite) {
            defaults = isolated
            _session = StateObject(wrappedValue: AppSession(defaults: isolated, enableLive: false))
            _rep = StateObject(wrappedValue: RepStore(defaults: isolated))
            return
        }
        #endif
        defaults = .standard
        _session = StateObject(wrappedValue: AppSession())
        _rep = StateObject(wrappedValue: RepStore())
    }
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            SessionRoot()
                .environmentObject(session)
                .environmentObject(rep)
                .defaultAppStorage(defaults)
                .environment(\.timeZone, TimeZone(identifier: session.preferences.timezone) ?? .current)
                .preferredColorScheme((session.preview ?? session.preferences).appearance.scheme)
                .tint((session.preview ?? session.preferences).accent.color)
                .task { await session.restore(rep: rep) }
                .onOpenURL { _ = session.auth.handle($0) }
                .onValueChange(of: phase) { phase in
                    if phase == .active { Task { await session.renewMembership(rep: rep) } }
                }
        }
    }
}

private struct SessionRoot: View {
    @EnvironmentObject private var session: AppSession
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if session.mode == .signedOut { SignInView() }
            else { SalesDroneTabs().id(session.uid) }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: session.mode)
        .alert("SalesDrone", isPresented: Binding(
            get: { session.notice != nil },
            set: { if !$0 { session.notice = nil } }
        )) {
            Button("OK", role: .cancel) { session.notice = nil }
        } message: { Text(session.notice ?? "") }
    }
}

private struct SalesDroneTabs: View {
    @StateObject private var navigation = AppNavigation()
    @State private var searchPresented = false

    var body: some View {
        tabs
        .sheet(item: $navigation.sheet) { item in
            NavigationStack {
                if item == .inbox { InboxView() }
                else { RepSheet(sheet: item) }
            }
            .presentationDragIndicator(.visible)
        }
        .environmentObject(navigation)
    }

    @ViewBuilder private var tabs: some View {
        if #available(iOS 26, *) {
            TabView(selection: $navigation.tab) {
                ForEach(AppTab.allCases.filter { $0 != .search }, id: \.self) { tab in
                    Tab(value: tab) { stack(tab) } label: { tab.label }
                }
                Tab(value: AppTab.search, role: .search) { stack(.search) }
            }
            .searchable(text: $navigation.query, isPresented: $searchPresented, prompt: "Search leads")
            .tabViewSearchActivation(.searchTabSelection)
            .tabBarMinimizeBehavior(.onScrollDown)
        } else {
            TabView(selection: $navigation.tab) {
                ForEach(AppTab.allCases, id: \.self) { tab in
                    stack(tab).tabItem { tab.label }.tag(tab)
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
                        .accessibilityIdentifier("signin.google")
                        Button("Try demo") { session.enterDemo(rep: rep) }
                            .font(.body.weight(.semibold)).foregroundStyle(.primary)
                            .frame(minHeight: 44)
                            .accessibilityIdentifier("signin.demo")
                    }
                    .disabled(session.busy)
                    .padding(.horizontal, 26).padding(.bottom, 20)
                }.frame(minHeight: viewport.size.height)
            }
        }
        .background(Color.illustrationPaper.ignoresSafeArea())
        .alert("Join the SalesDrone workspace?", isPresented: $session.showingInvite, presenting: session.pendingInvite) { profile in
            Button("Accept invitation") { Task { await session.acceptInvite(profile, rep: rep) } }
            Button("Cancel", role: .cancel) { session.declineInvite() }
        } message: { profile in
            Text("Accept the invitation for " + profile.identity.email + " to open your workspace.")
        }
    }
}
