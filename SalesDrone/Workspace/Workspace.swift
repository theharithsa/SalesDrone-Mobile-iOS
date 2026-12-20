import Dynatrace
import SwiftUI

struct WorkspaceHome: View {
    @EnvironmentObject private var rep: RepStore
    @EnvironmentObject private var session: AppSession

    var body: some View {
        List {
            if session.can("leads:read") {
                Section {
                    WorkspaceDashboard(.workspace).padding(.vertical, 8)
                }
            }
            HStack(spacing: 14) {
                AccountAvatar()
                VStack(alignment: .leading, spacing: 4) {
                    Text(session.displayName).font(.headline)
                    Text(session.isAdmin ? "Workspace administrator" : "Workspace member")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }.padding(.vertical, 6)
            Section("Insights") {
                link("Workspace insights", "chart.bar", .insights)
                if session.mode == .live && session.can("leads:read") {
                    NavigationLink {
                        PersonalSummary().trackDestination("View personal activity")
                    } label: {
                        Label("My activity", systemImage: "person.text.rectangle")
                    }.withCustomInstrumentationConfig(.useControlName("View personal activity"), .doNotReportStateVariable)
                }
                link("Lead Assistant", "text.bubble", .assistant)
                link("Lead hygiene", "checklist", .hygiene)
                link("Team", "person.2", .team)
            }
            Section("Manage") {
                if session.can("leads:read") { NavigationLink("Companies", value: AppRoute.companies) }
                if session.profile?.emailBeta == true {
                    NavigationLink("Email Beta") { EmailInbox() }.withCustomInstrumentationConfig(
                        .useControlName("Email Beta"), .doNotReportStateVariable)
                }
                NavigationLink("Email preferences") { WorkspaceSettingsEditor(kind: .mail) }.withCustomInstrumentationConfig(
                    .useControlName("Email preferences"), .doNotReportStateVariable)
                link("Imports", "tray.and.arrow.down", .imports)
                link("Lead reports", "doc.text", .report)
                link("Archives", "archivebox", .archives)
                link("Workspace settings", "gearshape", .admin)
            }
            Section {
                NavigationLink(value: AppRoute.settings) { Label("Account settings", systemImage: "person.crop.circle") }
            }
        }.listStyle(.plain).headerProminence(.increased).navigationTitle("Workspace")
            .toolbar { ToolbarItem(placement: .primaryAction) { QuickNavigationButton() } }
            .refreshable {
                MobileTelemetry.action("Refresh workspace")
                await rep.refreshFromPull()
            }
    }

    @ViewBuilder private func link(_ title: String, _ symbol: String, _ route: AppRoute) -> some View {
        if workspaceAccess(route, session) {
            NavigationLink(value: route) { Label(title, systemImage: symbol).padding(.vertical, 5) }
        }
    }
}

@MainActor func workspaceAccess(_ route: AppRoute, _ session: AppSession) -> Bool {
    guard session.mode != .signedOut else { return false }
    switch route {
    case .assistant: return session.can("assistant:query")
    case .hygiene: return session.can("hygiene:read")
    case .team, .admin, .people: return session.isAdmin
    case .email: return session.profile?.emailBeta == true
    case .report: return session.canExport
    case .imports: return session.can("imports:read")
    case .archives, .insights: return session.can("leads:read")
    default: return false
    }
}

struct WorkspaceDestination: View {
    let route: AppRoute
    @EnvironmentObject private var session: AppSession

    var body: some View {
        if workspaceAccess(route, session) {
            switch route {
            case .insights: WorkspaceInsights()
            case .assistant: WorkspaceAssistant()
            case .hygiene: WorkspaceHygiene()
            case .team: WorkspaceTeam()
            case .imports: WorkspaceImports()
            case .report: WorkspaceReport()
            case .archives: WorkspaceArchives()
            case .admin: WorkspaceAdministration()
            case .email: EmailInbox()
            case .people: WorkspacePeople()
            default: unavailable
            }
        } else { unavailable }
    }

    private var unavailable: some View {
        UnavailableStateView("Access unavailable", systemImage: "lock", description: Text("This workspace feature requires permission from your administrator."))
    }
}

struct WorkspacePage<Item: Decodable>: Decodable {
    let items: [Item]
    let nextCursor: String?
}

enum WorkspaceIssue: LocalizedError {
    case offline, message(String)
    var errorDescription: String? {
        switch self {
        case .offline: return "Your workspace connection is unavailable. Sign in again to reconnect."
        case .message(let text): return text
        }
    }
}

func workspaceDate(_ value: String?) -> Date? {
    guard let value else { return nil }
    return (try? Date(value, strategy: .iso8601.time(includingFractionalSeconds: true))) ?? (try? Date(value, strategy: .iso8601))
}

struct WorkspaceLoad<Value, Content: View>: View {
    var revision = 0
    let load: () async throws -> Value
    @ViewBuilder let content: (Value) -> Content
    @State private var value: Value?
    @State private var error: String?
    @State private var attempt = 0

    var body: some View {
        Group {
            if let error {
                UnavailableStateView {
                    Label("Couldn’t load workspace data", systemImage: "exclamationmark.arrow.triangle.2.circlepath")
                } description: {
                    Text(error)
                } actions: {
                    Button("Try again") {
                        MobileTelemetry.action("Try again")
                        attempt += 1
                    }.withCustomInstrumentationConfig(.useControlName("Try again"))
                }
            } else if let value { content(value) }
            else { ProgressView("Loading…") }
        }
        .task(id: [revision, attempt]) { await refresh() }
        .refreshable {
            MobileTelemetry.action("Refresh workspace data")
            await refresh()
        }
    }

    @MainActor private func refresh() async {
        do {
            let fresh = try await load()
            try Task.checkCancellation()
            value = fresh
            error = nil
        } catch is CancellationError {} catch {
            if !Task.isCancelled { value = nil; self.error = error.localizedDescription }
        }
    }
}

struct WorkspacePages<Item: Decodable & Identifiable, Row: View>: View {
    let path: String
    var revision = 0
    var empty = "No records"
    var query: [URLQueryItem] = []
    @ViewBuilder let row: (Item) -> Row
    @EnvironmentObject private var session: AppSession
    @State private var items: [Item] = []
    @State private var cursor: String?
    @State private var loading = true
    @State private var error: String?
    @State private var generation = UUID()
    @State private var requestedRevision: Int?

    var body: some View {
        Group {
            ForEach(items, content: row)
            if let error {
                VStack(alignment: .leading, spacing: 8) {
                    Text(error).foregroundStyle(.secondary)
                    Button("Try again") {
                        MobileTelemetry.action("Try again")
                        Task { await fetch(cursor) }
                    }.withCustomInstrumentationConfig(.useControlName("Try again"))
                }
            } else if loading {
                ProgressView("Loading…")
            } else if let cursor {
                Button("Load more") {
                    MobileTelemetry.action("Load more")
                    Task { await fetch(cursor) }
                }.withCustomInstrumentationConfig(.useControlName("Load more"))
            } else if items.isEmpty {
                Text(empty).foregroundStyle(.secondary)
            }
        }
        .task(id: revision) {
            // A Group can start one task per visible row. Only the first one owns this page.
            guard requestedRevision != revision else { return }
            requestedRevision = revision
            generation = UUID()
            items = []
            cursor = nil
            loading = true
            await fetch(nil)
            if Task.isCancelled && requestedRevision == revision { requestedRevision = nil }
        }
    }

    @MainActor private func fetch(_ next: String?) async {
        guard let api = session.api else { error = WorkspaceIssue.offline.localizedDescription; loading = false; return }
        let token = generation
        loading = true
        error = nil
        do {
            var q = query + [URLQueryItem(name: "limit", value: "30")]
            if let next { q.append(URLQueryItem(name: "cursor", value: next)) }
            let page: WorkspacePage<Item> = try await api.request(path, query: q)
            guard generation == token, !Task.isCancelled else { return }
            let known = Set(next == nil ? [] : items.map(\.id))
            items = (next == nil ? [] : items) + page.items.filter { !known.contains($0.id) }
            cursor = page.nextCursor
        } catch {
            guard generation == token, !Task.isCancelled else { return }
            // A changed access policy invalidates records already loaded on preceding pages.
            if let failure = error as? APIError, [401, 403, 404, 409].contains(failure.status) {
                items = []
                cursor = nil
            }
            self.error = error.localizedDescription
        }
        loading = false
    }
}
