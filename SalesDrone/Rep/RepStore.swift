import Foundation
import Combine

@MainActor
final class RepStore: ObservableObject {
    @Published private var records = RepSnapshot() {
        didSet {
            if oldValue.leads != records.leads { leadRevision &+= 1 }
        }
    }
    private(set) var leadRevision: UInt64 = 0
    @Published private(set) var fields: [String: [String]] = [:]
    @Published private(set) var fieldConfig: RepFields?
    @Published private(set) var loading = false
    @Published private(set) var loadError: String?
    @Published private(set) var nextLeadPage: String?
    @Published private(set) var dashboard: DashboardSnapshot?
    @Published private(set) var dashboardError: String?
    private var liveDetails: [String: RepLead] = [:]
    private(set) var api: SalesDroneAPI?
    private(set) var isDemo = false
    private var generation = UUID()
    private var refreshID = UUID()
    private var pullRefreshTask: Task<Void, Never>?
    private struct TaskChange: Hashable { let id: String; let version: Int; let comment: String; let dueAt: Date?; let timezone: String? }
    private var completionKeys: [TaskChange: UUID] = [:]
    private let defaults: UserDefaults
    private let demoKey = "salesdrone.demo.rep.v1"

    var leads: [RepLead] { records.leads }
    var tasks: [RepTask] { records.tasks }
    var activities: [RepActivity] { records.activities }
    func lead(_ id: String) -> RepLead? { liveDetails[id] ?? leads.first { $0.id == id } }

    func displayName(for lead: RepLead) -> String {
        if (isDemo || fieldConfig != nil) && fieldConfig?.hiddenFields?.contains("phone") != true {
            return lead.displayName
        }
        return [lead.name, lead.company].first { !$0.isEmpty } ?? "Unnamed lead"
    }

    func phoneContacts(for lead: RepLead) -> [RepPhoneContact] {
        guard isDemo || fieldConfig != nil else { return [] }
        return lead.phoneContacts(fields: fieldConfig)
    }

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    func clear() {
        generation = UUID()
        refreshID = UUID()
        pullRefreshTask?.cancel()
        pullRefreshTask = nil
        completionKeys.removeAll()
        isDemo = false
        api?.invalidateReads()
        api = nil
        records = .init()
        fields = [:]
        fieldConfig = nil
        liveDetails = [:]
        nextLeadPage = nil
        dashboard = nil
        dashboardError = nil
        loadError = nil
        loading = false
    }

    func startDemo() {
        clear()
        isDemo = true
        fields = ["stage": ["New","Working","Qualified","Meeting booked","Nurture","Disqualified","Won"],
                  "source": ["Direct enquiry","Referral","Website","Other"],
                  "outcome": ["Connected","No answer","Busy","Voicemail","Wrong number","Failed"],
                  "disposition": ["None","Interested","Not interested","Callback requested","Do not contact"],
                  "countryCode": ["+91","+1","+44"]]
        do {
            #if DEBUG
            if ProcessInfo.processInfo.environment["SALESDRONE_UI_TEST_SUITE"]?.hasPrefix("SalesDrone.UITests.") == true,
               let json = ProcessInfo.processInfo.environment["SALESDRONE_UI_TEST_LEADS"] {
                struct Fixture: Decodable { let fields: RepFields; let leads: [RepLead] }
                let fixture = try JSONDecoder().decode(Fixture.self, from: Data(json.utf8))
                fieldConfig = fixture.fields
                if defaults.data(forKey: demoKey) == nil {
                    var snapshot = RepSnapshot.sample()
                    snapshot.leads.insert(contentsOf: fixture.leads, at: 0)
                    try commit(snapshot)
                }
            }
            #endif
            if let stored = defaults.data(forKey: demoKey) {
                records = try JSONDecoder().decode(RepSnapshot.self, from: stored)
            } else {
                try commit(.sample())
            }
        } catch {
            loadError = RepIssue.damagedDemo.localizedDescription
        }
    }

    func startLive(api: SalesDroneAPI) async {
        clear()
        self.api = api
        let token = generation
        await refresh()
        // An interrupted first read has no previous snapshot to display. Give Today its normal retry.
        if generation == token, fieldConfig == nil, loadError == nil, !loading {
            loadError = "Your workspace couldn’t finish loading. Try again."
        }
    }

    private func commit(_ next: RepSnapshot) throws {
        guard isDemo, loadError == nil else { throw RepIssue.signedOut }
        defaults.set(try JSONEncoder().encode(next), forKey: demoKey)
        records = next
    }

    private func active(_ token: UUID) throws {
        guard token == generation, !Task.isCancelled else { throw CancellationError() }
    }

    private func allPages<T: Decodable>(_ path: String, query: [URLQueryItem] = []) async throws -> [T] {
        guard let api else { throw RepIssue.signedOut }
        let token = generation
        var rows: [T] = []
        var cursor: String?
        var seen: Set<String> = []
        repeat {
            var params = query
            params.append(URLQueryItem(name: "limit", value: "100"))
            if let cursor { params.append(.init(name: "cursor", value: cursor)) }
            let page: RepPage<T> = try await api.request(path, query: params)
            try active(token)
            rows += page.items
            cursor = page.nextCursor
            if let cursor, !seen.insert(cursor).inserted { throw RepIssue.badPage }
        } while cursor != nil
        return rows
    }

    func refreshFromPull() async {
        // SwiftUI can end the refresh control's task while the same workspace is still visible.
        // Keep the read with the workspace, and share it if another pull arrives before it finishes.
        if let pullRefreshTask {
            await pullRefreshTask.value
            return
        }
        guard api != nil, !Task.isCancelled else { return }
        let token = generation
        let task = Task {
            await refresh()
            if token == generation { pullRefreshTask = nil }
        }
        pullRefreshTask = task
        await task.value
    }

    func refresh() async {
        guard let api, !Task.isCancelled else { return }
        let token = generation
        api.invalidateReads()
        let requestID = UUID()
        refreshID = requestID
        loading = true
        defer { if requestID == refreshID { loading = false } }
        do {
            async let list: RepPage<RepLead> = api.request("/leads", query: [.init(name: "limit", value: "50")])
            async let work: [RepTask] = allPages("/tasks", query: [.init(name: "view", value: "accessible")])
            async let options: RepFields = api.request("/field-options")
            async let metrics = fetchDashboard(api)
            let (page, tasks, choices) = try await (list, work, options)
            let snapshot = await metrics
            try active(token)
            guard requestID == refreshID else { return }
            switch snapshot {
            case .success(let value): dashboard = value; dashboardError = nil
            case .failure(let error):
                if !(error is CancellationError) || dashboard == nil {
                    if let denied = error as? APIError, [401, 403].contains(denied.status) { dashboard = nil }
                    dashboardError = "Workspace metrics couldn’t be loaded."
                }
            }
            records.leads = page.items
            records.tasks = tasks
            nextLeadPage = page.nextCursor
            fields = choices.values
            fieldConfig = choices
            loadError = nil
        } catch {
            guard token == generation, requestID == refreshID, !(error is CancellationError) else { return }
            if let denied = error as? APIError, [401,403].contains(denied.status) {
                dashboard = nil
                dashboardError = nil
                liveDetails = [:]
                records = .init()
                nextLeadPage = nil
            } else if Task.isCancelled {
                return
            }
            loadError = error.localizedDescription
        }
    }

    /// Revisiting a dashboard never reloads the task list, field options or lead directory.
    func revisitDashboard() async {
        guard let api, !loading, dashboard != nil else { return }
        let id = refreshID
        do {
            let snapshot: DashboardSnapshot = try await api.recent(.dashboard)
            guard id == refreshID else { return }
            if dashboard != snapshot { dashboard = snapshot }
            if dashboardError != nil { dashboardError = nil }
        } catch {
            guard id == refreshID, !(error is CancellationError) else { return }
            if let denied = error as? APIError, [401, 403].contains(denied.status) { dashboard = nil }
            dashboardError = "Workspace metrics couldn’t be refreshed."
        }
    }

    private func fetchDashboard(_ api: SalesDroneAPI) async -> Result<DashboardSnapshot, Error> {
        do { return .success(try await api.recent(.dashboard)) } catch { return .failure(error) }
    }

    func loadMoreLeads() async throws {
        guard let api, let cursor = nextLeadPage else { return }
        let token = generation
        let page: RepPage<RepLead> = try await api.request("/leads", query: [.init(name:"limit",value:"50"), .init(name:"cursor",value:cursor)])
        try active(token)
        guard cursor == nextLeadPage else { return }
        guard page.nextCursor != cursor else { throw RepIssue.badPage }
        let known = Set(leads.map(\.id))
        records.leads += page.items.filter { !known.contains($0.id) }
        nextLeadPage = page.nextCursor
    }

    func search(_ query: String, cursor: String? = nil, stage: String = "", assignedTo: String? = nil, criteria: LeadCriteria = .init())
        async throws -> RepPage<RepLead>
    {
        guard let api else {
            guard isDemo else { throw RepIssue.signedOut }
            let selectedStage = Self.normalizedStage(stage)
            let items = leads.filter { record in
                (stage.isEmpty || Self.normalizedStage(record.stage) == selectedStage) &&
                    (assignedTo == nil || assignedTo == record.assignedToUid) && criteria.matches(record)
                    &&
                (query.isEmpty || [record.name,record.company,record.phone,record.email].contains { $0.localizedCaseInsensitiveContains(query) })
            }
            return .init(items:items, nextCursor:nil)
        }
        let token = generation
        var params = [URLQueryItem(name: "limit", value: "50")]
        let term = query.isEmpty ? criteria.term : query
        if !term.isEmpty { params.append(.init(name: "search", value: term)) }
        if criteria.active && !term.isEmpty { params.append(.init(name: "field", value: criteria.searchField)) }
        if !criteria.source.isEmpty { params.append(.init(name: "source", value: criteria.source)) }
        if !criteria.owner.isEmpty { params.append(.init(name: "assignedToUid", value: criteria.owner)) }
        if !stage.isEmpty { params.append(.init(name: "stage", value: stage)) }
        if !stage.isEmpty || assignedTo != nil || criteria.active {
            // Supplying filters selects the web directory's normalized, workspace-scoped comparison.
            // Its column predicate supports self-assignment for members of every role.
            let columns =
                criteria.conditions + (assignedTo.map { [LeadCondition(field: "assignedToUid", op: "equals", value: $0)] } ?? [])
            params.append(try LeadCondition.queryItem(columns))
        }

        // The API can reach its scan limit before a match. Leave a continuation for
        // the UI after ten pages so a very sparse filter doesn't hold the screen open.
        var nextCursor = cursor
        var seen = Set<String>()
        if let cursor { seen.insert(cursor) }
        for _ in 0..<10 {
            var pageQuery = params
            if let nextCursor { pageQuery.append(.init(name: "cursor", value: nextCursor)) }
            let page: RepPage<RepLead> = try await api.recent(.leads, query: pageQuery)
            try active(token)
            if let after = page.nextCursor, !seen.insert(after).inserted {
                api.invalidateReads()
                throw RepIssue.badPage
            }
            // Firebase UIDs are case-sensitive. The general-purpose column filter is not.
            let matches = assignedTo.map { uid in page.items.filter { $0.assignedToUid == uid } } ?? page.items
            if !matches.isEmpty || page.nextCursor == nil {
                return .init(items: matches, nextCursor: page.nextCursor)
            }
            nextCursor = page.nextCursor
        }
        return .init(items: [], nextCursor: nextCursor)
    }

    private static func normalizedStage(_ stage: String) -> String {
        stage.precomposedStringWithCompatibilityMapping
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased(with: Locale(identifier: "en"))
    }

    func segment(_ id: String) throws -> String {
        guard !id.isEmpty, id != ".", id != "..", !id.contains("/"), !id.contains("?"), !id.contains("#"), !id.contains("%") else { throw RepIssue.unavailable }
        return id
    }

    /// Recheck the accessible record before handing a saved number to Phone.
    func leadForCall(_ id: String) async throws -> RepLead {
        guard let api else {
            guard isDemo, let lead = lead(id) else { throw RepIssue.unavailable }
            return lead
        }
        let token = generation
        do {
            let current: RepLead = try await api.request("/leads/" + segment(id))
            try active(token)
            guard current.id == id else { throw RepIssue.unavailable }
            return current
        } catch {
            if generation == token { invalidate(id, on: error) }
            throw error
        }
    }

    func tasks(forLead id: String) async throws -> [RepTask] {
        if isDemo { return tasks.filter { $0.leadId == id } }
        return try await allPages("/leads/" + segment(id) + "/tasks")
    }

    func loadDetail(_ id: String) async throws {
        guard let api else {
            guard isDemo, lead(id) != nil else { throw RepIssue.unavailable }
            return
        }
        let token = generation
        let path = try "/leads/" + segment(id)
        do {
            async let record: RepLead = api.request(path)
            async let history: [RepActivity] = allPages(path + "/activities")
            let (lead, events) = try await (record, history)
            try active(token)
            liveDetails[id] = lead
            records.activities.removeAll { $0.leadId == id }
            records.activities += events
            if let ix = records.leads.firstIndex(where: { $0.id == id }) { records.leads[ix] = lead }
        } catch {
            if generation == token { invalidate(id, on: error) }
            throw error
        }
    }

    private func invalidate(_ id: String, on error: Error) {
        guard let denied = error as? APIError, [401,403,404].contains(denied.status) else { return }
        liveDetails.removeValue(forKey:id)
        records.leads.removeAll { $0.id == id }
        records.activities.removeAll { $0.leadId == id }
        records.tasks.removeAll { $0.leadId == id }
    }

    func saveActivity(_ draft: RepActivityDraft, for id: String, key: UUID) async throws {
        guard let current = lead(id) else { throw RepIssue.unavailable }
        if draft.type == "call", !current.canContact { throw RepIssue.restricted }
        if let api {
            let token = generation
            do {
                let saved: RepSavedCall = try await api.request("/leads/\(try segment(id))/activities", method:"POST", body:draft, idempotencyKey:key)
                try active(token)
                liveDetails[id] = saved.lead
                if let ix = records.leads.firstIndex(where: { $0.id == id }) { records.leads[ix] = saved.lead }
                records.activities.removeAll { $0.id == saved.activity.id }
                records.activities.insert(saved.activity, at:0)
                await refresh()
            } catch {
                if generation == token { invalidate(id, on:error) }
                throw error
            }
            return
        }
        if records.savedKeys.contains(key.uuidString) { return }
        guard current.version == draft.expectedVersion, let ix = leads.firstIndex(where: { $0.id == id }) else { throw RepIssue.conflict }
        var next = records
        next.activities.insert(.init(id:UUID().uuidString,leadId:id,type:draft.type,notes:draft.notes,createdAt:.now,
                                     outcome:draft.outcome,disposition:draft.disposition,actorUid:"demo"),at:0)
        next.leads[ix].version += 1
        if let stage = draft.stage, stage != current.stage {
            next.recordStage(id: id, from: current.stage, to: stage)
            next.leads[ix].stage = stage
        }
        if draft.disposition == "Do not contact" {
            next.leads[ix].doNotContact = true
            for index in next.tasks.indices where next.tasks[index].leadId == id && next.tasks[index].kind == "outreach" && next.tasks[index].state == "Pending" {
                next.tasks[index].state = "Cancelled"
                next.tasks[index].version += 1
            }
        }
        if let follow = draft.followUp {
            guard draft.disposition != "Do not contact" else { throw RepIssue.restricted }
            next.tasks.append(.init(id:UUID().uuidString,title:follow.title,dueAt:follow.dueAt,leadId:id,kind:follow.kind,canManage:true))
        }
        next.savedKeys.insert(key.uuidString)
        try commit(next)
    }

    func addReminder(_ draft: RepReminderDraft, key: UUID) async throws {
        guard !draft.title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { throw RepIssue.invalid }
        if let id = draft.leadId, draft.kind == "outreach", lead(id)?.canContact != true { throw RepIssue.restricted }
        if let api {
            let token = generation
            let result: RepTask = try await api.request("/tasks",method:"POST",body:draft,idempotencyKey:key)
            try active(token)
            records.tasks.removeAll { $0.id == result.id }
            records.tasks.append(result)
            await refresh()
            return
        }
        if records.savedKeys.contains(key.uuidString) { return }
        var next = records
        next.tasks.append(.init(id:UUID().uuidString,title:draft.title,dueAt:draft.dueAt,leadId:draft.leadId,kind:draft.kind,canManage:true))
        next.savedKeys.insert(key.uuidString)
        try commit(next)
    }

    func complete(_ task: RepTask, comment: String) async throws {
        try await change(task, dueAt:nil,timezone:nil,comment:comment)
    }

    func reschedule(_ task: RepTask, to date: Date, timezone: String, comment: String) async throws {
        try await change(task,dueAt:date,timezone:timezone,comment:comment)
    }

    private func change(_ task: RepTask, dueAt: Date?, timezone: String?, comment: String) async throws {
        let reason = comment.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !reason.isEmpty && reason.count <= 500 else { throw RepIssue.invalid }
        guard task.mayComplete, task.state == "Pending" else { throw RepIssue.unavailable }
        if let api {
            struct Patch: Encodable {
                let expectedVersion: Int
                let state: String?
                let dueAt: Date?
                let timezone: String?
                let comment: String
            }
            let token = generation
            let path: String
            let change = TaskChange(id:task.id,version:task.version,comment:reason,dueAt:dueAt,timezone:timezone)
            var key: UUID?
            if task.canManage == true, let lead = task.leadId {
                key = completionKeys[change] ?? UUID()
                completionKeys[change] = key
                path = "/leads/\(try segment(lead))/tasks/\(try segment(task.id))"
            } else { path = "/tasks/\(try segment(task.id))" }
            do {
                let patch = Patch(expectedVersion:task.version,state:dueAt == nil ? "Completed" : nil,dueAt:dueAt,timezone:timezone,comment:reason)
                let updated: RepTask = try await api.request(path,method:"PATCH",body:patch,idempotencyKey:key)
                try active(token)
                if let ix = records.tasks.firstIndex(where: { $0.id == task.id }) { records.tasks[ix] = updated }
                completionKeys.removeValue(forKey:change)
                await refresh()
            } catch {
                if token == generation { await refresh() }
                throw error
            }
            return
        }
        guard let ix = tasks.firstIndex(where: { $0.id == task.id }), tasks[ix].version == task.version else { throw RepIssue.conflict }
        var next = records
        if let dueAt { next.tasks[ix].dueAt = dueAt }
        else { next.tasks[ix].state = "Completed" }
        next.tasks[ix].latestComment = reason
        next.tasks[ix].version += 1
        try commit(next)
    }

    func createEnquiry(_ draft: RepEnquiryDraft, key: String) async throws {
        guard !draft.phone.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { throw RepIssue.invalid }
        if let api {
            guard let uuid = UUID(uuidString:key) else { throw RepIssue.invalid }
            let token = generation
            let date = DateFormatter()
            date.locale = Locale(identifier:"en_US_POSIX")
            date.calendar = Calendar(identifier:.gregorian)
            date.timeZone = TimeZone(identifier:draft.timezone) ?? .current
            date.dateFormat = "yyyy-MM-dd"
            struct Payload: Encodable {
                let name, company, phone, email, source, enquiryDate, initialDiscussion, countryCode: String
                let customFields: [String:RepFieldValue]
                let assignedToUid: String?
                let allowDuplicate: Bool
                let location, zone, stage, legacyStatus: String
            }
            let values = Payload(name:draft.name,company:draft.company,phone:draft.phone,email:draft.email,
                                 source:draft.source,enquiryDate:date.string(from:draft.enquiryDate),
                initialDiscussion: draft.notes, countryCode: draft.countryCode, customFields: draft.customFields,
                assignedToUid: draft.assignedToUid, allowDuplicate: draft.allowDuplicate, location: draft.location, zone: draft.zone,
                stage: draft.stage, legacyStatus: draft.legacyStatus)
            let newLead: RepLead = try await api.request("/leads",method:"POST",body:values,idempotencyKey:uuid)
            try active(token)
            records.leads.removeAll { $0.id == newLead.id }
            records.leads.insert(newLead, at:0)
            return
        }
        if records.savedKeys.contains(key) { return }
        let matches: (RepLead) -> Bool = { lead in
            lead.phone.filter(\.isNumber) == draft.phone.filter(\.isNumber) ||
                (!draft.email.isEmpty && lead.email.caseInsensitiveCompare(draft.email) == .orderedSame)
        }
        guard draft.allowDuplicate || !leads.contains(where: matches) else { throw RepIssue.duplicate }
        guard !archivedDemoLeads.contains(where: matches) else {
            throw APIError(status: 409, code: "DUPLICATE_ARCHIVED", message: "An archived enquiry uses this contact. Review Archives to restore it.")
        }
        var next = records
        let newLead = RepLead(id: UUID().uuidString, name: draft.name, company: draft.company, stage: draft.stage, phone: draft.phone,
                              countryCode: draft.countryCode, email: draft.email, source: draft.source,
            assignedToUid: draft.assignedToUid ?? "demo", createdAt: .now, customFields: draft.customFields, location: draft.location,
            zone: draft.zone, legacyStatus: draft.legacyStatus)
        next.leads.insert(newLead, at:0)
        if !draft.notes.isEmpty {
            next.activities.insert(.init(id:UUID().uuidString, leadId:newLead.id, type:"note",notes:draft.notes,createdAt:.now,actorUid:"demo"),at:0)
        }
        next.savedKeys.insert(key)
        try commit(next)
    }

    var archivedDemoLeads: [RepLead] {
        guard isDemo else { return [] }
        if let stored = records.archivedLeads { return stored }
        // Existing demo sessions may already have restored one of the two initial archive records.
        return [
            RepLead(id: "archived-noor", name: "Noor Ali", company: "Papertrail Press", stage: "Nurture", archived: true, archivedAt: "2026-12-04T10:00:00Z"),
            RepLead(id: "archived-kabir", name: "Kabir Das", company: "Signal Grove", stage: "Disqualified", archived: true)
        ].filter { lead($0.id) == nil }
    }

    func editLead(_ original: RepLead, to edited: RepLead, comment: String = "") async throws {
        guard let local = lead(original.id), original.id == edited.id, !local.archived else { throw RepIssue.unavailable }
        let patch = RepLeadPatch(original: original, edited: edited, comment: comment)
        guard patch.hasChanges else { return }
        let updated = patch.applying(to: local)
        if !updated.needsReview && updated.phone.isEmpty && updated.email.isEmpty {
            throw APIError(status: 400, code: "CONTACT", message: "Add a phone number or email.")
        }
        if let phone = patch.phone, !phone.isEmpty {
            let allowed = CharacterSet(charactersIn: "+0123456789 ().-")
            guard (7...15).contains(phone.filter(\.isNumber).count), phone.unicodeScalars.allSatisfy(allowed.contains),
                  !phone.dropFirst().contains("+") else {
                throw APIError(status: 400, code: "PHONE", message: "Enter a phone number with 7–15 digits.")
            }
        }

        if let api {
            let token = generation
            let path = try "/leads/" + segment(original.id)
            var saved: RepLead
            do {
                saved = try await api.request(path, method: "PATCH", body: patch)
            } catch {
                if generation == token { invalidate(original.id, on: error) }
                // Lead PATCH is versioned. A retry following a lost reply can return STALE_VERSION.
                // Check the intended fields before treating that version conflict as a successful save.
                guard (error as? APIError)?.code == "STALE_VERSION",
                      let current: RepLead = try? await api.request(path),
                      !current.archived, current.version > original.version,
                      patch.comments == nil || current.latestComment == patch.comments, patch.applying(to: current) == current else { throw error }
                saved = current
            }
            try active(token)
            liveDetails[saved.id] = saved
            if let index = records.leads.firstIndex(where: { $0.id == saved.id }) { records.leads[index] = saved }
            return
        }
        guard isDemo else { throw RepIssue.signedOut }
        guard local.version == original.version else {
            if updated == local && patch.comments == nil { return }
            throw RepIssue.conflict
        }
        let phone = updated.phone.filter(\.isNumber)
        let otherLeads = (leads + archivedDemoLeads).filter { $0.id != local.id }
        if patch.phone != nil && !phone.isEmpty && otherLeads.contains(where: { $0.phone.filter(\.isNumber) == phone }) {
            throw RepIssue.duplicate
        }
        if patch.email != nil && !updated.email.isEmpty && otherLeads.contains(where: { $0.email.caseInsensitiveCompare(updated.email) == .orderedSame }) {
            throw APIError(status: 409, code: "DUPLICATE", message: "This email belongs to another lead.")
        }
        var next = records
        guard let index = next.leads.firstIndex(where: { $0.id == original.id }) else { throw RepIssue.unavailable }
        next.leads[index] = updated
        next.leads[index].version += 1
        if let notes = patch.comments {
            next.leads[index].latestComment = notes
            next.activities.insert(.init(id: UUID().uuidString, leadId: original.id, type: "note",
                                         notes: notes, createdAt: .now, actorUid: "demo"), at: 0)
        }
        if let stage = patch.stage { next.recordStage(id: original.id, from: local.stage, to: stage) }
        next.activities.insert(.init(id: UUID().uuidString, leadId: original.id, type: "change",
                                     notes: patch.stage.map { "Stage changed to " + $0 } ?? "Lead details updated",
                                     createdAt: .now, actorUid: "demo"), at: 0)
        try commit(next)
    }

    func archiveLead(_ original: RepLead) async throws {
        if let api {
            let token = generation
            let path = try "/leads/" + segment(original.id)
            do {
                let _: APIEmpty = try await api.request(path + "/archive", method: "POST", body: ["expectedVersion": original.version])
            } catch {
                if generation == token { invalidate(original.id, on: error) }
                guard (error as? APIError)?.code == "STALE_VERSION",
                      let current: RepLead = try? await api.request(path), current.archived else { throw error }
            }
            try active(token)
            liveDetails.removeValue(forKey: original.id)
            records.leads.removeAll { $0.id == original.id }
            await refresh()
            return
        }
        guard isDemo else { throw RepIssue.signedOut }
        if archivedDemoLeads.contains(where: { $0.id == original.id }) { return }
        guard var saved = lead(original.id), saved.version == original.version else { throw RepIssue.conflict }
        var next = records
        saved.archived = true
        saved.archivedAt = Date.now.ISO8601Format()
        saved.version += 1
        next.archivedLeads = [saved] + archivedDemoLeads
        next.leads.removeAll { $0.id == saved.id }
        for index in next.tasks.indices where next.tasks[index].leadId == saved.id && next.tasks[index].state == "Pending" && next.tasks[index].kind == "outreach" {
            next.tasks[index].state = "Cancelled"
            next.tasks[index].version += 1
        }
        next.activities.insert(.init(id: UUID().uuidString, leadId: saved.id, type: "change", notes: "Lead archived",
                                     createdAt: .now, actorUid: "demo"), at: 0)
        try commit(next)
    }

    func restoreDemoLead(id: String) throws {
        guard isDemo else { throw RepIssue.signedOut }
        guard lead(id) == nil else { return }
        let archived = archivedDemoLeads
        guard var restored = archived.first(where: { $0.id == id }) else { throw RepIssue.unavailable }
        restored.archived = false
        restored.archivedAt = nil
        restored.version += 1
        var next = records
        next.archivedLeads = archived.filter { $0.id != id }
        next.leads.insert(restored, at: 0)
        next.activities.insert(.init(id: UUID().uuidString, leadId: id, type: "change", notes: "Lead restored",
                                     createdAt: .now, actorUid: "demo"), at: 0)
        try commit(next)
    }

    func files(for id: String) async throws -> [RepFile] {
        if isDemo {
            guard lead(id) != nil else { throw RepIssue.unavailable }
            let uploaded = records.uploadedFiles?[id] ?? []
            guard id == "anika" else { return uploaded }
            return
                (uploaded + [
                    RepFile(id: "proposal", name: "Revised proposal.pdf", size: 0, state: "Ready", createdAt: .now),
                    RepFile(id: "notes", name: "Meeting notes.txt", size: 70, state: "Ready", createdAt: .now),
                ]).filter { !(records.removedFiles?[id] ?? []).contains($0.id) }
        }
        return try await allPages("/leads/\(try segment(id))/attachments")
    }

    func removeFile(_ file: RepFile, leadID: String) async throws {
        if let api {
            guard let version = file.version else { throw RepIssue.conflict }
            let _: APIEmpty = try await api.request(
                "/leads/" + segment(leadID) + "/attachments/" + segment(file.id), method: "DELETE", body: ["expectedVersion": version])
        } else {
            guard isDemo else { throw RepIssue.signedOut }
            var next = records
            var removed = next.removedFiles ?? [:]; removed[leadID, default: []].append(file.id)
            next.removedFiles = removed; next.uploadedFiles?[leadID]?.removeAll { $0.id == file.id }
            try commit(next)
        }
    }

    private func demoFilesDirectory() throws -> URL {
        let base = try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true)
        var folder = base.appendingPathComponent("SalesDroneDemo/Files",isDirectory:true)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        var properties = URLResourceValues()
        properties.isExcludedFromBackup = true
        try folder.setResourceValues(properties)
        return folder
    }

    func fileBytes(for leadID: String, file: RepFile) async throws -> Data? {
        if isDemo {
            guard lead(leadID) != nil else { throw RepIssue.unavailable }
            guard records.uploadedFiles?[leadID]?.contains(where: { $0.id == file.id }) == true else { return nil }
            return try Data(contentsOf:demoFilesDirectory().appendingPathComponent(try segment(file.id)))
        }
        guard let api else { throw RepIssue.signedOut }
        let token = generation
        let bytes = try await api.data("/leads/\(try segment(leadID))/attachments/\(try segment(file.id))/content")
        try active(token)
        return bytes
    }

    func uploadFile(leadID:String, filename:String, bytes:Data, key:UUID) async throws {
        if let api {
            let token = generation
            try await api.uploadAttachment(leadID:leadID,filename:filename,bytes:bytes,key:key)
            try active(token)
            return
        }
        guard isDemo, lead(leadID) != nil else { throw RepIssue.unavailable }
        guard !bytes.isEmpty, bytes.count <= 8*1024*1024 else { throw RepIssue.invalid }
        if records.savedKeys.contains(key.uuidString) { return }
        let url = try demoFilesDirectory().appendingPathComponent(key.uuidString)
        try bytes.write(to:url,options:[.atomic,.completeFileProtection])
        var next = records
        var uploads = next.uploadedFiles ?? [:]
        uploads[leadID,default:[]].insert(.init(id:key.uuidString,name:filename,size:bytes.count,state:"Ready",createdAt:.now),at:0)
        next.uploadedFiles = uploads
        next.savedKeys.insert(key.uuidString)
        do { try commit(next) }
        catch { try? FileManager.default.removeItem(at:url); throw error }
    }

    func journey(for id: String) async throws -> (String, [RepJourney.Change], Bool) {
        guard let api else {
            guard let record = lead(id), isDemo else { throw RepIssue.unavailable }
            return (record.stage, records.stageHistory?[id] ?? [], false)
        }
        let token = generation
        var cursor: String?
        var seen: Set<String> = []
        var changes: [RepJourney.Change] = []
        var page: RepJourney
        repeat {
            var query: [URLQueryItem] = []
            if let cursor { query.append(.init(name:"cursor",value:cursor)) }
            page = try await api.request("/leads/\(try segment(id))/journey",query:query)
            try active(token)
            changes += page.items
            cursor = page.nextCursor
            if let cursor, !seen.insert(cursor).inserted { throw RepIssue.badPage }
        } while cursor != nil
        return (page.currentStage,changes,page.historyComplete)
    }
}

extension RepStore {
    func demoBatch(_ input: CRMValue, apply: Bool) throws -> CRMValue {
        guard isDemo else { throw RepIssue.signedOut }
        var next = records, rows = [CRMValue](), changed = 0
        for item in input["items"].entries {
            guard let i = next.leads.firstIndex(where: { $0.id == item["id"].string }),
                item["expectedVersion"] == .integer(next.leads[i].version)
            else { throw RepIssue.conflict }
            let old = next.leads[i]
            var lead = old, before = [String: CRMValue](), after = [String: CRMValue]()
            for (key, value) in input["changes"].fields {
                if key == "customFields" {
                    let changes = try JSONDecoder().decode([String: RepFieldValue].self, from: JSONEncoder().encode(value))
                    for (id, new) in changes {
                        before[id] = .text(lead.customFields[id]?.display ?? ""); after[id] = .text(new.display);
                        lead.customFields[id] = new
                    }
                } else {
                    before[key] = .text(LeadCriteria.values(lead, key).joined(separator: ", ")); after[key] = value
                    switch key {
                    case "stage": lead.stage = value.string
                    case "source": lead.source = value.string
                    case "company": lead.company = value.string
                    case "tags": lead.tags = value.entries.map(\.string)
                    default: if let path = LeadCriteria.optionalFields[key] { lead[keyPath: path] = value.string }
                    }
                }
            }
            if let assignment = input.fields["assignedToUid"] {
                before["assignedToUid"] = .text(lead.assignedToUid ?? "Unassigned")
                lead.assignedToUid = assignment == .null ? nil : assignment.string
                after["assignedToUid"] = .text(lead.assignedToUid ?? "Unassigned")
            }
            if old != lead {
                changed += 1; lead.version += 1; next.leads[i] = lead
                if old.stage != lead.stage { next.recordStage(id: lead.id, from: old.stage, to: lead.stage) }
            }
            rows.append(.object(["name": .text(lead.name), "before": .object(before), "after": .object(after)]))
        }
        if apply { try commit(next) }
        return .object(["count": .integer(rows.count), "changedCount": .integer(changed), "items": .list(rows)])
    }
}
