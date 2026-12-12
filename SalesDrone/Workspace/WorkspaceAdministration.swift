import Dynatrace
import SwiftUI

struct WorkspaceAdministration: View {
    var body: some View {
        List {
            Section("Administration") {
                NavigationLink {
                    WorkspacePeople().trackDestination("Open workspace members")
                } label: {
                    Label("People and access", systemImage: "person.2")
                }.withCustomInstrumentationConfig(.useControlName("Open workspace"), .doNotReportStateVariable)
                NavigationLink {
                    WorkspacePolicyView().trackDestination("Open workspace policy")
                } label: {
                    Label("Reports and lead access", systemImage: "doc.text")
                }.withCustomInstrumentationConfig(.useControlName("Open workspace"), .doNotReportStateVariable)
                NavigationLink {
                    TokenManagement().trackDestination("Open developer settings")
                } label: {
                    Label("Developer settings", systemImage: "curlybraces")
                }.withCustomInstrumentationConfig(.useControlName("Open workspace"), .doNotReportStateVariable)
                NavigationLink {
                    ResetManagement().trackDestination("Open data management")
                } label: {
                    Label("Lead data management", systemImage: "externaldrive")
                }.withCustomInstrumentationConfig(.useControlName("Open workspace"), .doNotReportStateVariable)
            }
            Section("Leads") {
                NavigationLink {
                    WorkspaceSettingsEditor(kind: .fields).trackDestination("Open field directory")
                } label: {
                    Label("Fields and access", systemImage: "list.bullet.rectangle")
                }.withCustomInstrumentationConfig(.useControlName("Open workspace"), .doNotReportStateVariable)
            }
            Section("Email") {
                NavigationLink("Workspace email policy") { WorkspaceSettingsEditor(kind: .policy) }.withCustomInstrumentationConfig(
                    .useControlName("Workspace email policy"), .doNotReportStateVariable)
                NavigationLink("Email Beta access") { WorkspaceSettingsEditor(kind: .beta) }.withCustomInstrumentationConfig(
                    .useControlName("Email Beta access"), .doNotReportStateVariable)
                NavigationLink("Templates and delivery") { EmailDeliverySettings() }.withCustomInstrumentationConfig(
                    .useControlName("Templates and delivery"), .doNotReportStateVariable)
            }
            Section("Intelligence") {
                NavigationLink("AI insights") { WorkspaceSettingsEditor(kind: .insights) }.withCustomInstrumentationConfig(
                    .useControlName("AI insights"), .doNotReportStateVariable)
                NavigationLink("Research and indexing") { WorkspaceSettingsEditor(kind: .research) }.withCustomInstrumentationConfig(
                    .useControlName("Research and indexing"), .doNotReportStateVariable)
                NavigationLink {
                    WorkspaceSettingsEditor(kind: .scoring).trackDestination("Open scoring settings")
                } label: {
                    Label("Insights and scoring", systemImage: "chart.bar")
                }.withCustomInstrumentationConfig(.useControlName("Open workspace"), .doNotReportStateVariable)
            }
        }.navigationTitle("Workspace settings")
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
