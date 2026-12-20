import Dynatrace
import SwiftUI

/// The settings and import endpoints share typed scalar, list and dictionary values.
enum CRMValue: Codable, Equatable, Hashable {
    case text(String)
    case number(Double)
    case bool(Bool)
    case list([Self])
    case object([String: Self])
    case null

    init(from decoder: Decoder) throws {
        let box = try decoder.singleValueContainer()
        if box.decodeNil() {
            self = .null
        } else if let value = try? box.decode(String.self) {
            self = .text(value)
        } else if let value = try? box.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? box.decode(Double.self) {
            self = .number(value)
        } else if let value = try? box.decode([Self].self) {
            self = .list(value)
        } else {
            self = .object(try box.decode([String: Self].self))
        }
    }

    func encode(to encoder: Encoder) throws {
        var box = encoder.singleValueContainer()
        switch self {
        case .text(let value): try box.encode(value)
        case .number(let value): try box.encode(value)
        case .bool(let value): try box.encode(value)
        case .list(let value): try box.encode(value)
        case .object(let value): try box.encode(value)
        case .null: try box.encodeNil()
        }
    }

    var fields: [String: Self] {
        if case .object(let value) = self { return value }
        return [:]
    }
    var entries: [Self] {
        if case .list(let value) = self { return value }
        return []
    }
    var string: String {
        switch self {
        case .text(let value): return value
        case .number(let value): return value.formatted(.number.locale(Locale(identifier: "en_US_POSIX")).grouping(.never))
        case .bool(let value): return value ? "true" : "false"
        case .list(let value): return value.map(\.string).joined(separator: ", ")
        default: return ""
        }
    }
    var enabled: Bool { self == .bool(true) }
    subscript(_ key: String) -> Self { fields[key] ?? .null }
    static func integer(_ n: Int) -> Self { .number(Double(n)) }
}

struct CRMCollection<Row: View>: View {
    let path: String
    var query: [URLQueryItem] = []
    var revision = 0
    var empty = "No records"
    var demo: [CRMValue] = []
    var allowLimit = true
    @ViewBuilder let row: (CRMValue) -> Row
    var body: some View {
        CRMCollectionPage(path: path, query: query, empty: empty, demo: demo, allowLimit: allowLimit, row: row)
            .id(Identity(path: path, query: query, revision: revision, demo: demo))
    }
    private struct Identity: Hashable {
        let path: String
        let query: [URLQueryItem]
        let revision: Int
        let demo: [CRMValue]
    }
}

private struct CRMCollectionPage<Row: View>: View {
    let path: String
    let query: [URLQueryItem]
    let empty: String
    let demo: [CRMValue]
    let allowLimit: Bool
    @ViewBuilder let row: (CRMValue) -> Row
    @EnvironmentObject private var session: AppSession
    @State private var items: [CRMValue] = []
    @State private var cursor: String?
    @State private var seen: Set<String> = []
    @State private var error: String?
    @State private var loaded = false
    @State private var loading = false

    var body: some View {
        Group {
            ForEach(Array(items.enumerated()), id: \.offset) { item in
                row(item.element)
            }
            if let error {
                Text(error).foregroundStyle(.secondary)
                Button("Try again") {
                    MobileTelemetry.action("Try again")
                    Task { await fetch(cursor) }
                }.withCustomInstrumentationConfig(.useControlName("Try again"), .doNotReportStateVariable)
            } else if !loaded {
                ProgressView("Loading…").task { await fetch(nil) }
            } else if loading {
                ProgressView("Loading…")
            } else if let cursor {
                Button("Load more") {
                    MobileTelemetry.action("Load more")
                    Task { await fetch(cursor) }
                }.withCustomInstrumentationConfig(.useControlName("Load more"), .doNotReportStateVariable)
            } else if items.isEmpty {
                Text(empty).foregroundStyle(.secondary)
            }
        }
    }

    @MainActor private func fetch(_ after: String?) async {
        guard !loading else { return }
        loading = true
        error = nil
        defer { loading = false }
        do {
            if session.mode == .demo {
                items = demo
                loaded = true
                return
            }
            guard let api = session.api else { throw WorkspaceIssue.offline }
            var params = query
            if allowLimit { params.append(.init(name: "limit", value: "50")) }
            if let after { params.append(.init(name: "cursor", value: after)) }
            let page: RepPage<CRMValue>
            if let route = RecentReads.Route(rawValue: path), route == .leads || route == .companies {
                page = try await api.recent(route, query: params)
            } else {
                page = try await api.request(path, query: params)
            }
            try Task.checkCancellation()
            if let next = page.nextCursor, !seen.insert(next).inserted {
                api.invalidateReads()
                throw RepIssue.badPage
            }
            var known = Set(items.map { $0["id"].string }.filter { !$0.isEmpty })
            items += page.items.filter { $0["id"].string.isEmpty || known.insert($0["id"].string).inserted }
            cursor = page.nextCursor
            loaded = true
        } catch {
            guard !Task.isCancelled, !(error is CancellationError) else { return }
            if let refusal = error as? APIError, [401, 403, 404].contains(refusal.status) {
                items = []
                cursor = nil
            }
            self.error = error.localizedDescription
        }
    }
}

/// A sheet or view-based navigation stack can open an authorized lead in the Leads tab.
struct WorkspaceDirectoryLink<Label: View>: View {
    let route: AppRoute
    @ViewBuilder let label: () -> Label
    @EnvironmentObject private var navigation: AppNavigation

    var body: some View {
        Button {
            MobileTelemetry.action("Open linked directory record")
            navigation.paths[.leads] = [route]
            navigation.select(.leads)
        } label: { label() }
        .withCustomInstrumentationConfig(.useControlName("Open linked directory record"), .doNotReportStateVariable)
    }
}

struct AssigneePicker: View {
    var title = "Assigned to"
    @Binding var selected: String
    var empty = "Unassigned"
    @EnvironmentObject private var session: AppSession
    var body: some View {
        WorkspaceLoad(load: load) { all in
            let members = all.filter { $0["leadAssignable"].enabled && $0["active"].enabled || session.mode == .demo }
            Picker(title, selection: $selected.trackingSelection("Select assignee")) {
                Text(empty).tag("")
                if !selected.isEmpty && !members.contains(where: { $0["id"].string == selected }) {
                    Text("Current member").tag(selected)
                }
                ForEach(members, id: \.self) { row in
                    Text(row["name"].string).tag(row["id"].string)
                }
            }.withCustomInstrumentationConfig(.useControlName("Select assignee"), .doNotReportStateVariable)
        }
    }
    private func load() async throws -> [CRMValue] {
        try await Self.members(session)
    }
    static func members(_ session: AppSession) async throws -> [CRMValue] {
        if session.mode == .demo { return [.object(["id": .text("demo"), "name": .text(session.displayName)])] }
        guard let api = session.api else { throw WorkspaceIssue.offline }
        var cursor: String?
        var rows: [CRMValue] = []
        var seen = Set<String>()
        repeat {
            var params = [URLQueryItem(name: "limit", value: "100")]
            if let cursor { params.append(.init(name: "cursor", value: cursor)) }
            let page: RepPage<CRMValue> = try await api.request("/lead-assignees", query: params)
            rows += page.items
            cursor = page.nextCursor
            if let cursor, !seen.insert(cursor).inserted { throw RepIssue.badPage }
        } while cursor != nil
        return rows
    }
}

extension RepFieldValue {
    // A Product saved before web 2.17 can still arrive as a single string.
    var selectedChoices: [String] {
        switch self {
        case .text(let value) where !value.isEmpty: [value]
        case .selections(let values): values
        default: []
        }
    }

    func settingChoice(_ option: String, selected: Bool) -> Self {
        var choices = selectedChoices.filter { $0 != option }
        if selected {
            guard choices.count < 30 else { return self }
            choices.append(option)
        }
        return .selections(choices)
    }

    var display: String {
        switch self {
        case .text(let value): value
        case .number(let number): CRMValue.number(number).string
        case .flag(let flag): flag ? "Yes" : "No"
        case .selections(let values): values.joined(separator: ", ")
        case .empty: ""
        }
    }
}

struct CustomLeadInput: View {
    let field: RepCustomField
    @Binding var values: [String: RepFieldValue]
    private var title: String { field.label + (field.required ? " (required)" : "") }
    var body: some View {
        let input = Binding<String>(
            get: { values[field.id]?.display ?? "" },
            set: { text in
                if text.isEmpty {
                    values[field.id] = .empty
                } else if field.type == "number", let number = Double(text), number.isFinite {
                    values[field.id] = .number(number)
                } else {
                    values[field.id] = .text(text)
                }
            })
        switch field.type {
        case "checkbox":
            Toggle(
                title,
                isOn: Binding(get: { values[field.id] == .flag(true) }, set: { values[field.id] = .flag($0) }).trackingSelection(
                    "Change workspace field")
            )
            .withCustomInstrumentationConfig(.useControlName("Change custom switch"), .doNotReportStateVariable)
        case "select":
            Picker(title, selection: input.trackingSelection("Change workspace field")) {
                Text("Choose").tag("")
                ForEach(field.options, id: \.self) { Text($0).tag($0) }
            }.withCustomInstrumentationConfig(.useControlName("Choose custom option"), .doNotReportStateVariable)
        case "multiSelect":
            TrackedDisclosure("Expand multiple choices") {
                // Retired choices remain removable while selected.
                ForEach(field.options + selections.filter { !field.options.contains($0) }, id: \.self) { option in
                    Toggle(
                        option,
                        isOn: Binding(
                            get: { selections.contains(option) },
                            set: { on in
                                values[field.id] = (values[field.id] ?? .empty).settingChoice(option, selected: on)
                            }
                        ).trackingSelection("Change workspace field")
                    ).disabled(selections.count >= 30 && !selections.contains(option))
                        .withCustomInstrumentationConfig(.useControlName("Change custom selections"), .doNotReportStateVariable)
                }
                if selections.count >= 30 { Text("Choose up to 30 options.").font(.footnote) }
            } label: {
                VStack(alignment: .leading) {
                    Text(title)
                    if !selections.isEmpty {
                        Text(selections.joined(separator: ", ")).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
        default:
            TextField(title, text: input, axis: field.type == "textarea" ? .vertical : .horizontal).trackInputFocus(
                "Focus workspace field input"
            )
            .keyboardType(field.type == "number" ? .numbersAndPunctuation : .default).trackInputFocus("Focus custom field")
        }
    }
    private var selections: [String] {
        values[field.id]?.selectedChoices ?? []
    }
}
