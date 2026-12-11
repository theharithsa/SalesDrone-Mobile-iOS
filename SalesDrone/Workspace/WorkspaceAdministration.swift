import Dynatrace
import SwiftUI

struct WorkspaceAdministration: View {
    var body: some View {
        List {
            Section("Administration") {
                NavigationLink { WorkspaceMembers().trackDestination("Open workspace members") } label: { Label("People and access", systemImage: "person.2") }
                NavigationLink { WorkspacePolicyView().trackDestination("Open workspace policy") } label: { Label("Reports and lead access", systemImage: "doc.text") }
                NavigationLink { AccessTokens().trackDestination("Open developer settings") } label: { Label("Developer settings", systemImage: "curlybraces") }
                NavigationLink { DataManagement().trackDestination("Open data management") } label: { Label("Lead data management", systemImage: "externaldrive") }
            }
            Section("Leads") {
                NavigationLink { FieldDirectory().trackDestination("Open field directory") } label: { Label("Fields and access", systemImage: "list.bullet.rectangle") }
            }
            Section("Intelligence") {
                NavigationLink { ScoringDirectory().trackDestination("Open scoring settings") } label: { Label("Insights and scoring", systemImage: "chart.bar") }
            }
        }.navigationTitle("Workspace settings")
    }
}

private struct WorkspaceMembers: View {
    struct Member: Decodable, Identifiable { let id, name, role, scope: String; let active: Bool }
    @EnvironmentObject private var session: AppSession
    var body: some View {
        List {
            if session.mode == .demo { row(.init(id: "demo", name: session.displayName, role: "Admin", scope: "all", active: true)) }
            else { WorkspacePages(path: "/members", empty: "No members.", row: row) }
        }.navigationTitle("People and access")
    }
    private func row(_ item: Member) -> some View {
        TrackedDisclosure("Toggle member details") {
            LabeledContent("Lead scope", value: item.scope == "all" ? "All leads" : "Assigned leads")
            LabeledContent("Status", value: item.active ? "Active" : "Inactive")
        } label: { LabeledContent(item.name, value: item.role) }
    }
}

private struct WorkspacePolicy: Codable, Equatable {
    let version: Int
    var assignedOnly, exportsEnabled, memberExportsEnabled, memberIntelligenceEnabled: Bool
}

private struct WorkspacePolicyView: View {
    @EnvironmentObject private var session: AppSession
    @State private var revision = 0
    var body: some View {
        Group {
            if session.mode == .demo {
                Form {
                    Section("Workspace") {
                        LabeledContent("Lead scope", value: "All demo leads")
                        LabeledContent("Exports", value: "Enabled")
                    }
                    Section("Member defaults") {
                        LabeledContent("Reports", value: "Enabled")
                        LabeledContent("Intelligence", value: "Enabled")
                    }
                }
            } else {
                WorkspaceLoad(revision: revision, load: {
                    guard let api = session.api else { throw WorkspaceIssue.offline }
                    let value: WorkspacePolicy = try await api.request("/workspace-settings")
                    return value
                }) { value in PolicyEditor(policy: value, refresh: { revision += 1 }).id(value.version) }
            }
        }.navigationTitle("Reports and lead access")
    }
}

private struct PolicyEditor: View {
    let policy: WorkspacePolicy
    let refresh: () -> Void
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var rep: RepStore
    @State private var draft: WorkspacePolicy
    @State private var confirmation = false
    @State private var busy = false
    @State private var error: String?
    init(policy: WorkspacePolicy, refresh: @escaping () -> Void) {
        self.policy = policy; self.refresh = refresh
        _draft = State(initialValue: policy)
    }
    var body: some View {
        Form {
            Section("Workspace") {
                Toggle("Only assigned leads", isOn: $draft.assignedOnly.trackingSelection("Only assigned leads")).withCustomInstrumentationConfig(.useControlName("Only assigned leads"), .doNotReportStateVariable)
                Toggle("Allow exports", isOn: $draft.exportsEnabled.trackingSelection("Allow exports")).withCustomInstrumentationConfig(.useControlName("Allow exports"), .doNotReportStateVariable)
            }
            Section("Member defaults") {
                Toggle("Reports", isOn: $draft.memberExportsEnabled.trackingSelection("Reports")).withCustomInstrumentationConfig(.useControlName("Reports"), .doNotReportStateVariable)
                Toggle("Intelligence", isOn: $draft.memberIntelligenceEnabled.trackingSelection("Intelligence")).withCustomInstrumentationConfig(.useControlName("Intelligence"), .doNotReportStateVariable)
            }
            if let error {
                Section { Text(error); Button("Reload current policy", action: { MobileTelemetry.action("Reload current policy"); refresh() }).withCustomInstrumentationConfig(.useControlName("Reload current policy")) }
            }
        }.disabled(busy)
        .toolbar { Button("Save") {
            MobileTelemetry.action("Save")
            confirmation = true
        }.disabled(busy || policy == draft).withCustomInstrumentationConfig(.useControlName("Save")) }
        .confirmationDialog("Apply these settings to the workspace?", isPresented: $confirmation) {
            Button("Apply changes") {
                MobileTelemetry.action("Apply changes")
                Task { await save() }
            }.withCustomInstrumentationConfig(.useControlName("Apply changes"))
            Button("Cancel", role: .cancel) {
                MobileTelemetry.action("Cancel")
            }.withCustomInstrumentationConfig(.useControlName("Cancel"))
        }
    }
    private func save() async {
        struct Update: Encodable {
            let expectedVersion: Int; let exportsEnabled, assignedOnly, memberExportsEnabled, memberIntelligenceEnabled: Bool
        }
        guard !busy, let api = session.api else { return }
        busy = true; error = nil
        defer { busy = false }
        do {
            let patch = Update(expectedVersion: policy.version, exportsEnabled: draft.exportsEnabled, assignedOnly: draft.assignedOnly, memberExportsEnabled: draft.memberExportsEnabled, memberIntelligenceEnabled: draft.memberIntelligenceEnabled)
            let _: WorkspacePolicy = try await api.request("/workspace-settings", method: "PATCH", body: patch)
            await session.renewMembership(rep: rep)
            await rep.refresh()
            refresh()
        } catch { self.error = error.localizedDescription }
    }
}

private struct AccessTokens: View {
    struct Token: Decodable, Identifiable { let id, name: String; let scopes: [String]; let active: Bool }
    @EnvironmentObject private var session: AppSession
    var body: some View {
        List {
            Section("Personal access tokens") {
                if session.mode == .demo { Text("No tokens in the demo workspace.").foregroundStyle(.secondary) }
                else {
                    WorkspacePages(path: "/personal-access-tokens", empty: "No personal access tokens.") { (token: Token) in
                        TrackedDisclosure("Toggle token details") {
                            LabeledContent("Status", value: token.active ? "Active" : "Inactive")
                            ForEach(token.scopes, id: \.self) { Text($0).font(.footnote) }
                        } label: { Text(token.name) }
                    }
                }
            }
        }.navigationTitle("Developer settings")
    }
}

private struct DataManagement: View {
    struct Status: Decodable {
        struct Job: Decodable { let status, phase: String; let deletedRecords: Int }
        let active: Bool
        let job: Job?
    }
    @EnvironmentObject private var session: AppSession
    var body: some View {
        List {
            if session.mode == .live {
                Section("Lead data reset") {
                    WorkspaceLoad(load: {
                        guard let api = session.api else { throw WorkspaceIssue.offline }
                        let status: Status = try await api.request("/lead-data-reset")
                        return status
                    }) { value in
                        LabeledContent("Status", value: value.job?.status ?? "No reset scheduled")
                        if let job = value.job {
                            LabeledContent("Phase", value: job.phase)
                            LabeledContent("Deleted records", value: String(job.deletedRecords))
                        }
                    }
                }
            }
            Section {
                NavigationLink(value: AppRoute.archives) { Label("Archived leads", systemImage: "archivebox") }
                if session.can("imports:read") { NavigationLink(value: AppRoute.imports) { Label("Imports", systemImage: "tray.and.arrow.down") } }
            }
        }.navigationTitle("Lead data management")
    }
}

private struct FieldDirectory: View {
    struct Fields: Decodable { let values: [String: [String]]; let labels: [String: String]?; let hiddenFields: [String]? }
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var rep: RepStore
    var body: some View {
        Group {
            if session.mode == .demo {
                fields(.init(values: ["stage": Array(Set(rep.leads.map(\.stage))).sorted(), "source": Array(Set(rep.leads.map(\.source))).sorted()], labels: ["stage": "Sales stage", "source": "Enquiry source"], hiddenFields: []))
            } else {
                WorkspaceLoad(load: {
                    guard let api = session.api else { throw WorkspaceIssue.offline }
                    let config: Fields = try await api.request("/field-options")
                    return config
                }, content: fields)
            }
        }.navigationTitle("Fields and access")
    }
    private func fields(_ config: Fields) -> some View {
        List {
            ForEach(config.values.keys.sorted(), id: \.self) { key in
                TrackedDisclosure("Toggle workspace field options", title: Text(config.labels?[key] ?? key.capitalized)) {
                    LabeledContent("Visibility", value: config.hiddenFields?.contains(key) == true ? "Hidden" : "Visible")
                    ForEach(config.values[key] ?? [], id: \.self) { Text($0) }
                }
            }
        }
    }
}

private struct ScoringDirectory: View {
    struct Config: Decodable { let enabled: Bool; let version: Int }
    @EnvironmentObject private var session: AppSession
    var body: some View {
        List {
            if session.mode == .live {
                WorkspaceLoad(load: {
                    guard let api = session.api else { throw WorkspaceIssue.offline }
                    let config: Config = try await api.request("/scoring-settings")
                    return config
                }) { config in
                    LabeledContent("Scoring", value: config.enabled ? "Enabled" : "Disabled")
                    LabeledContent("Configuration version", value: String(config.version))
                }
            }
            NavigationLink(value: AppRoute.insights) { Label("Workspace insights", systemImage: "chart.bar") }
        }.navigationTitle("Insights and scoring")
    }
}
