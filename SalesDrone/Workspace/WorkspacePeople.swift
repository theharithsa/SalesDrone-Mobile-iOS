import Dynatrace
import SwiftUI

struct WorkspacePeople: View {
    @EnvironmentObject private var session: AppSession
    @State private var revision = 0
    @State private var invite = false
    var body: some View {
        List {
            Section("Members") {
                CRMCollection(
                    path: "/members", revision: revision,
                    demo: [.object(["name": .text(session.displayName), "role": .text("Admin"), "active": .bool(true)])]
                ) { member in
                    if member["role"].string == "Admin" {
                        LabeledContent(member["name"].string, value: "Admin")
                    } else {
                        NavigationLink {
                            MemberAccessForm(member: member) { revision += 1 }
                        } label: {
                            LabeledContent(member["name"].string, value: member["active"].enabled ? member["role"].string : "Suspended")
                        }.withCustomInstrumentationConfig(.useControlName("Open access settings"), .doNotReportStateVariable)
                    }
                }
            }
            Section("Invitations") {
                CRMCollection(path: "/invitations", revision: revision, empty: "No invitations") { item in
                    VStack(alignment: .leading) {
                        Text(item["email"].string)
                        Text(item["role"].string).font(.caption)
                        if item["active"].enabled {
                            CRMAction(
                                "Resend invitation", path: "/email/invitations/" + item["id"].string + "/resend",
                                payload: .object(["expectedVersion": item["version"]]), confirms: true
                            ) { _ in revision += 1 }
                            CRMAction(
                                "Revoke invitation", path: "/invitations/" + item["id"].string, method: "DELETE", payload: .object([:]),
                                confirms: true
                            ) { _ in revision += 1 }
                        }
                    }
                }
                NavigationLink("Invite member") { MemberAccessForm(member: nil) { revision += 1 } }.withCustomInstrumentationConfig(
                    .useControlName("Invite member"), .doNotReportStateVariable)
            }
        }.navigationTitle("People and access")
    }
}

private struct MemberAccessForm: View {
    let member: CRMValue?, completed: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var email = ""
    @State private var role: String
    @State private var scope: String
    @State private var active: Bool
    @State private var export: String
    @State private var permissions: Set<String>
    @State private var custom = false
    private let choices = [
        "leads:read", "leads:create", "leads:edit", "activities:write", "tasks:write", "imports:read", "imports:write", "imports:share",
        "hygiene:read", "hygiene:run", "hygiene:ai", "assistant:query",
    ]
    init(member: CRMValue?, completed: @escaping () -> Void) {
        self.member = member
        self.completed = completed
        _role = State(initialValue: member?["role"].string ?? "Viewer")
        _scope = State(initialValue: member?["scope"].string ?? "assigned")
        _active = State(initialValue: member?["active"].enabled ?? true)
        _export = State(initialValue: member?["leadExportAccess"].string.nonempty ?? "inherit")
        _permissions = State(initialValue: Set(member?["capabilities"].entries.map(\.string) ?? ["leads:read"]))
        _custom = State(initialValue: member != nil)
    }
    var body: some View {
        Form {
            if member == nil {
                TextField("Email address", text: $email).trackInputFocus("Focus access settings input").keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
            }
            Picker("Role", selection: $role.trackingSelection("Role")) {
                Text("Viewer").tag("Viewer")
                Text("Sales representative").tag("SDR")
            }.withCustomInstrumentationConfig(.useControlName("Role"), .doNotReportStateVariable)
            Picker("Scope", selection: $scope.trackingSelection("Scope")) {
                Text("Assigned leads").tag("assigned")
                Text("All leads").tag("all")
            }.withCustomInstrumentationConfig(.useControlName("Scope"), .doNotReportStateVariable)
            if member != nil {
                Toggle("Active member", isOn: $active.trackingSelection("Active member")).withCustomInstrumentationConfig(
                    .useControlName("Active member"), .doNotReportStateVariable)
                Picker("Export access", selection: $export.trackingSelection("Export access")) {
                    ForEach(["inherit", "allow", "deny"], id: \.self) { Text($0.capitalized).tag($0) }
                }.withCustomInstrumentationConfig(.useControlName("Export access"), .doNotReportStateVariable)
            }
            Toggle("Choose individual permissions", isOn: $custom.trackingSelection("Choose individual permissions"))
                .withCustomInstrumentationConfig(.useControlName("Choose individual permissions"), .doNotReportStateVariable)
            if custom {
                ForEach(choices, id: \.self) { cap in
                    Toggle(
                        cap,
                        isOn: Binding(
                            get: { permissions.contains(cap) },
                            set: { if $0 { permissions.insert(cap) } else { permissions.remove(cap) } }
                        ).trackingSelection("Change access settings")
                    ).withCustomInstrumentationConfig(.useControlName("Change access settings"), .doNotReportStateVariable)
                }
            }
            CRMAction(
                member == nil ? "Send invitation" : "Save member access",
                path: member.map { "/members/" + ($0["uid"].string.nonempty ?? $0["id"].string) } ?? "/invitations",
                method: member == nil ? "POST" : "PATCH", payload: payload, confirms: true
            ) { _ in
                completed()
                dismiss()
            }
            .disabled(member == nil && !email.contains("@"))
        }.navigationTitle(member?["name"].string ?? "Invite member")
    }
    private var payload: CRMValue {
        var body: [String: CRMValue] = ["role": .text(role), "scope": .text(scope)]
        if custom { body["capabilities"] = .list(permissions.sorted().map(CRMValue.text)) }
        if let member {
            body["active"] = .bool(active)
            body["expectedVersion"] = member["version"]
            body["leadExportAccess"] = .text(export)
        } else {
            body["email"] = .text(email.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return .object(body)
    }
}

extension String { var nonempty: String? { isEmpty ? nil : self } }

struct TokenManagement: View {
    @EnvironmentObject private var session: AppSession
    @State private var name = ""
    @State private var days = 30
    @State private var scopes = Set<String>()
    @State private var revision = 0
    @State private var secret: String?
    var body: some View {
        Form {
            if let secret {
                Section("New access token") {
                    Text("Copy your token now. It is displayed once.")
                    SecureField("Token", text: .constant(secret)).trackInputFocus("Focus access settings input").privacySensitive()
                        .disabled(true)
                    Button("Copy token") {
                        MobileTelemetry.action("Copy token")
                        let pasteboard = UIPasteboard.general
                        pasteboard.setItems(
                            [["public.utf8-plain-text": secret]],
                            options: [.localOnly: true, .expirationDate: Date.now.addingTimeInterval(120)])
                    }.withCustomInstrumentationConfig(.useControlName("Copy token"), .doNotReportStateVariable)
                    Button("Done") {
                        MobileTelemetry.action("Done")
                        self.secret = nil
                    }.withCustomInstrumentationConfig(.useControlName("Done"), .doNotReportStateVariable)
                }
            } else {
                Section("Create token") {
                    TextField("Name", text: $name).trackInputFocus("Focus access settings input")
                    Picker("Expires in", selection: $days.trackingSelection("Expires in")) {
                        ForEach([7, 30, 90], id: \.self) { Text("\($0) days").tag($0) }
                    }.withCustomInstrumentationConfig(.useControlName("Expires in"), .doNotReportStateVariable)
                    WorkspaceLoad(load: {
                        guard let api = session.api else { return CRMValue.null }
                        let page: CRMValue = try await api.request("/personal-access-tokens")
                        return page
                    }) { page in
                        ForEach(page["availableScopes"].entries, id: \.self) { item in
                            let id = item["id"].string
                            Toggle(
                                item["label"].string.nonempty ?? id,
                                isOn: Binding(
                                    get: { scopes.contains(id) }, set: { if $0 { scopes.insert(id) } else { scopes.remove(id) } }
                                ).trackingSelection("Change access settings")
                            ).withCustomInstrumentationConfig(.useControlName("Change access settings"), .doNotReportStateVariable)
                        }
                    }
                    CRMAction(
                        "Create access token", path: "/personal-access-tokens",
                        payload: .object([
                            "name": .text(name), "scopes": .list(scopes.sorted().map(CRMValue.text)), "expiresInDays": .integer(days),
                        ]), confirms: true, keyed: false
                    ) { result in
                        secret = result["token"].string.nonempty
                        name = ""
                        scopes = []
                        revision += 1
                    }.disabled(name.isEmpty || scopes.isEmpty)
                }
            }
            Section("Issued tokens") {
                CRMCollection(path: "/personal-access-tokens", revision: revision, empty: "No tokens") { item in
                    Text(item["name"].string)
                    Text(item["scopes"].string).font(.caption)
                    if item["active"].enabled {
                        CRMAction(
                            "Revoke token", path: "/personal-access-tokens/" + item["id"].string, method: "DELETE",
                            payload: .object([:]), confirms: true, keyed: false
                        ) { _ in revision += 1 }
                    }
                }
            }
        }.navigationTitle("Developer settings").onDisappear { secret = nil }
    }
}

struct ResetManagement: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var rep: RepStore
    @State private var revision = 0
    @State private var confirmation = ""
    @State private var acknowledged = false
    @State private var preview: CRMValue?
    var body: some View {
        Form {
            WorkspaceLoad(
                revision: revision,
                load: {
                    guard let api = session.api else { return CRMValue.null }
                    let status: CRMValue = try await api.request("/lead-data-reset")
                    return status
                }
            ) { status in
                if case .object = status["job"] {
                    let job = status["job"]
                    Section("Latest reset") {
                        LabeledContent("Status", value: job["status"].string)
                        LabeledContent("Phase", value: job["phase"].string)
                        LabeledContent("Deleted records", value: job["deletedRecords"].string)
                        if job["status"].string == "Blocked" {
                            Text(job["lastError"].string)
                            CRMAction(
                                "Resume interrupted reset", path: "/lead-data-reset/" + job["id"].string + "/resume",
                                payload: .object(["expectedVersion": job["version"]]), confirms: true
                            ) { _ in revision += 1 }
                        }
                    }
                }
                if !status["active"].enabled {
                    Section("Reset lead data") {
                        Text("This permanently deletes workspace leads, tasks, activity and related files for every member.")
                        CRMAction("Preview affected records", path: "/lead-data-reset/preview", payload: .object([:]), keyed: false) {
                            preview = $0
                            confirmation = ""
                            acknowledged = false
                        }
                        if let preview {
                            LabeledContent("Leads", value: preview["counts"]["leads"].string)
                            LabeledContent("Archived", value: preview["counts"]["archived"].string)
                            Toggle(
                                "I understand this deletes workspace data",
                                isOn: $acknowledged.trackingSelection("I understand this deletes workspace data")
                            ).withCustomInstrumentationConfig(
                                .useControlName("I understand this deletes workspace data"), .doNotReportStateVariable)
                            TextField("Type DELETE ALL LEADS", text: $confirmation).trackInputFocus("Focus access settings input")
                                .autocorrectionDisabled().textInputAutocapitalization(.characters)
                            CRMAction(
                                "Permanently delete lead data", path: "/lead-data-reset",
                                payload: .object(["previewId": preview["previewId"], "confirmation": .text(confirmation)]),
                                confirms: true
                            ) { _ in
                                self.preview = nil
                                revision += 1
                                Task { await rep.refresh() }
                            }.disabled(
                                !acknowledged || confirmation != "DELETE ALL LEADS"
                                    || (workspaceDate(preview["expiresAt"].string) ?? .distantPast) < .now)
                        }
                    }
                }
            }
            Button("Refresh status") {
                MobileTelemetry.action("Refresh status")
                revision += 1
            }.withCustomInstrumentationConfig(.useControlName("Refresh status"), .doNotReportStateVariable)
        }.navigationTitle("Lead data management")
    }
}
