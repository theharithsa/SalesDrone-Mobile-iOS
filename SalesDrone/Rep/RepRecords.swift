import Foundation

struct RepLead: Identifiable, Codable, Equatable {
    var id: String
    var name: String
    var company = ""
    var stage = "New"
    var phone = ""
    var phoneNormalized: String?
    var originalPhone: String?
    var countryCode: String?
    var email = ""
    var source = ""
    var version = 1
    var assignedToUid: String?
    var doNotContact = false
    var needsReview = false
    var archived = false
    var createdAt: Date?
    var archivedAt: String?
    var customFields: [String: RepFieldValue] = [:]
    var location: String?
    var zone: String?
    var enquiryDate: String?
    var initialDiscussion: String?
    var serial: String?
    var legacyStatus: String?
    var followUp1: String?
    var followUp2: String?
    var followUp3: String?
    var followUp4: String?
    var comments: String?
    var latestComment: String?
    var lastCallOutcome: String?
    var lastContactAt: String?
    var jobTitle: String?
    var website: String?
    var tags: [String]?
    var initials: String { String(displayName.split(separator: " ").prefix(2).compactMap(\.first)).uppercased() }
    var displayName: String { [name, company, phone].first { !$0.isEmpty } ?? "Unnamed lead" }
    var canContact: Bool { !doNotContact && !needsReview }
}

extension RepLead {
    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        id = try fields.decode(String.self, forKey: .id)
        archived = try fields.decodeIfPresent(Bool.self, forKey: .archived) ?? false
        createdAt = try fields.decodeIfPresent(Date.self, forKey: .createdAt)
        archivedAt = try fields.decodeIfPresent(String.self, forKey: .archivedAt)
        name = try fields.decode(String.self, forKey: .name)
        company = try fields.decodeIfPresent(String.self, forKey: .company) ?? ""
        stage = try fields.decode(String.self, forKey: .stage)
        version = try fields.decode(Int.self, forKey: .version)
        phone = try fields.decodeIfPresent(String.self, forKey: .phone) ?? ""
        phoneNormalized = try fields.decodeIfPresent(String.self, forKey: .phoneNormalized)
        originalPhone = try fields.decodeIfPresent(String.self, forKey: .originalPhone)
        countryCode = try fields.decodeIfPresent(String.self, forKey: .countryCode)
        customFields = try fields.decodeIfPresent([String: RepFieldValue].self, forKey: .customFields) ?? [:]
        email = try fields.decodeIfPresent(String.self, forKey: .email) ?? ""
        source = try fields.decodeIfPresent(String.self, forKey: .source) ?? ""
        location = try fields.decodeIfPresent(String.self, forKey: .location)
        zone = try fields.decodeIfPresent(String.self, forKey: .zone)
        enquiryDate = try fields.decodeIfPresent(String.self, forKey: .enquiryDate)
        initialDiscussion = try fields.decodeIfPresent(String.self, forKey: .initialDiscussion)
        serial = try fields.decodeIfPresent(String.self, forKey: .serial)
        legacyStatus = try fields.decodeIfPresent(String.self, forKey: .legacyStatus)
        followUp1 = try fields.decodeIfPresent(String.self, forKey: .followUp1)
        followUp2 = try fields.decodeIfPresent(String.self, forKey: .followUp2)
        followUp3 = try fields.decodeIfPresent(String.self, forKey: .followUp3)
        followUp4 = try fields.decodeIfPresent(String.self, forKey: .followUp4)
        comments = try fields.decodeIfPresent(String.self, forKey: .comments)
        latestComment = try fields.decodeIfPresent(String.self, forKey: .latestComment)
        lastCallOutcome = try fields.decodeIfPresent(String.self, forKey: .lastCallOutcome)
        lastContactAt = try fields.decodeIfPresent(String.self, forKey: .lastContactAt)
        jobTitle = try fields.decodeIfPresent(String.self, forKey: .jobTitle)
        tags = try fields.decodeIfPresent([String].self, forKey: .tags)
        website = try fields.decodeIfPresent(String.self, forKey: .website)
        assignedToUid = try fields.decodeIfPresent(String.self, forKey: .assignedToUid)
        doNotContact = try fields.decodeIfPresent(Bool.self, forKey: .doNotContact) ?? false
        needsReview = try fields.decodeIfPresent(Bool.self, forKey: .needsReview) ?? false
    }
}

/// Only changed fields are sent so server-controlled restrictions and custom fields survive edits.
struct RepLeadPatch: Encodable {
    let expectedVersion: Int
    let name, company, phone, email, source, stage: String?
    let location, zone, enquiryDate, initialDiscussion, legacyStatus, countryCode, comments: String?
    let customFields: [String: RepFieldValue]?

    init(original: RepLead, edited: RepLead, comment: String = "") {
        expectedVersion = original.version
        func difference(_ before: String, _ after: String) -> String? {
            guard before != after else { return nil }
            let trimmed = after.trimmingCharacters(in: .whitespacesAndNewlines)
            return before == trimmed ? nil : trimmed
        }
        name = difference(original.name, edited.name)
        company = difference(original.company, edited.company)
        phone = difference(original.phone, edited.phone)
        email = original.email == edited.email ? nil : difference(original.email, edited.email.lowercased())
        source = difference(original.source, edited.source)
        stage = difference(original.stage, edited.stage)
        location = difference(original.location ?? "", edited.location ?? "")
        zone = difference(original.zone ?? "", edited.zone ?? "")
        enquiryDate = difference(original.enquiryDate ?? "", edited.enquiryDate ?? "")
        initialDiscussion = difference(original.initialDiscussion ?? "", edited.initialDiscussion ?? "")
        legacyStatus = difference(original.legacyStatus ?? "", edited.legacyStatus ?? "")
        countryCode = difference(original.countryCode ?? "", edited.countryCode ?? "")
        comments = difference("", comment)
        let changed = edited.customFields.filter { original.customFields[$0.key] != $0.value }
        customFields = changed.isEmpty ? nil : changed
    }

    var hasChanges: Bool {
        customFields != nil
            || [name, company, phone, email, source, stage, location, zone, enquiryDate, initialDiscussion, countryCode, legacyStatus, comments].contains { $0 != nil }
    }

    func applying(to lead: RepLead) -> RepLead {
        var result = lead
        result.name = name ?? lead.name
        result.company = company ?? lead.company
        if let phone {
            result.phone = phone
            result.originalPhone = nil
            result.phoneNormalized = nil
        }
        result.email = email ?? lead.email
        result.source = source ?? lead.source
        result.stage = stage ?? lead.stage
        if let countryCode {
            result.countryCode = countryCode
            if countryCode != lead.countryCode { result.phoneNormalized = nil }
        }
        if let legacyStatus { result.legacyStatus = legacyStatus }
        if let location { result.location = location }
        if let zone { result.zone = zone }
        if let enquiryDate { result.enquiryDate = enquiryDate }
        if let initialDiscussion { result.initialDiscussion = initialDiscussion }
        if let customFields { result.customFields.merge(customFields) { _, updated in updated } }
        return result
    }
}

struct RepActivity: Identifiable, Codable {
    var id: String
    var leadId: String
    var type: String
    var notes: String
    var createdAt: Date
    var outcome: String?
    var disposition: String?
    var actorUid: String?
    var imported: Bool?
    var sourceColumn: String?
    var revision: Int?
    var durationSeconds: Int?
    var autoReminder: CRMValue?
}

struct RepTask: Identifiable, Codable {
    var id: String
    var createdAt: Date?
    var title: String
    var dueAt: Date
    var leadId: String?
    var state = "Pending"
    var kind = "outreach"
    var version = 1
    var canManage: Bool?
    var canEditOwn: Bool?
    var latestComment: String?
    var recipientUid: String?
    var changeHistory: [CRMValue]?
    var lead: LeadSummary?
    struct LeadSummary: Codable { let id: String; let name: String; let company: String? }
    var mayComplete: Bool { canManage == true || canEditOwn == true }
}

struct RepFile: Identifiable, Codable {
    var version: Int? = nil
    let id: String
    let name: String
    let size: Int
    let state: String
    let createdAt: Date
}

struct RepJourney: Decodable {
    struct Change: Identifiable, Codable {
        let id: String
        let from: String?
        let to: String
        let createdAt: Date
    }
    let items: [Change]
    let currentStage: String
    let historyComplete: Bool
    let nextCursor: String?
}

struct RepPage<Element: Decodable>: Decodable { let items: [Element]; let nextCursor: String? }

struct RepEnquiryDraft: Equatable {
    var assignedToUid: String?
    var allowDuplicate = false
    var location = ""
    var zone = ""
    var name = ""
    var company = ""
    var phone = ""
    var email = ""
    var source = "Referral"
    var stage = "New"
    var legacyStatus = ""
    var enquiryDate = Date.now
    var notes = ""
    var countryCode = "+91"
    var timezone = TimeZone.current.identifier
    var customFields: [String: RepFieldValue] = [:]
}

struct RepReminderDraft: Encodable, Equatable {
    var recipientUid: String?
    var title = ""
    var dueAt = Date.now.addingTimeInterval(3600)
    var timezone = TimeZone.current.identifier
    var kind = "outreach"
    var leadId: String?
}

struct RepActivityDraft: Encodable, Equatable {
    var type = "call"
    var outcome: String?
    var disposition: String?
    var notes = ""
    var durationSeconds: Int?
    var stage: String?
    var followUp: RepReminderDraft?
    var expectedVersion: Int
}

struct RepSavedCall: Decodable { let lead: RepLead; let activity: RepActivity }
enum RepFieldValue: Codable, Equatable {
    case text(String), number(Double), flag(Bool), selections([String]), empty

    init(from decoder: Decoder) throws {
        let box = try decoder.singleValueContainer()
        if box.decodeNil() { self = .empty }
        else if let text = try? box.decode(String.self) { self = .text(text) }
        else if let flag = try? box.decode(Bool.self) { self = .flag(flag) }
        else if let number = try? box.decode(Double.self) { self = .number(number) }
        else { self = .selections(try box.decode([String].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var box = encoder.singleValueContainer()
        switch self {
        case .text(let text): try box.encode(text)
        case .number(let number): try box.encode(number)
        case .flag(let flag): try box.encode(flag)
        case .selections(let values): try box.encode(values)
        case .empty: try box.encodeNil()
        }
    }
}

struct RepCustomField: Decodable, Identifiable {
    let id: String
    let label: String
    let type: String
    let options: [String]
    let required: Bool
    let deleted: Bool
}
struct RepFields: Decodable {
    let values: [String: [String]]
    let labels: [String: String]?
    let hiddenFields: [String]?
    let customFields: [RepCustomField]?
    var fieldOrder: [String]? = nil
    let headerFields: [String]?
}
extension RepFields {
    static func ordered(_ keys: [String], by order: [String]?) -> [String] {
        var remaining = Set(keys)
        return ((order ?? []) + keys).filter { remaining.remove($0) != nil }
    }
}

enum RepIssue: String, LocalizedError {
    case signedOut = "Sign in again to continue."
    case unavailable = "You no longer have access to this lead."
    case restricted = "Outreach is restricted for this lead."
    case conflict = "This record changed. Close the form and reopen it to review the latest version."
    case invalid = "Check the required fields and try again."
    case damagedDemo = "The stored demo could not be read."
    case duplicate = "A lead with this phone number already exists."
    case badPage = "The server returned a repeated page."
    var errorDescription: String? { rawValue }
}

struct RepSnapshot: Codable {
    var leads: [RepLead] = []
    var activities: [RepActivity] = []
    var tasks: [RepTask] = []
    var savedKeys: Set<String> = []
    var archivedLeads: [RepLead]?
    var stageHistory: [String: [RepJourney.Change]]?
    var uploadedFiles: [String: [RepFile]]?
    var removedFiles: [String: [String]]?

    mutating func recordStage(id: String, from: String, to: String) {
        var history = stageHistory ?? [:]
        history[id, default: []].insert(.init(id: UUID().uuidString, from: from, to: to, createdAt: .now), at: 0)
        stageHistory = history
    }

    static func sample(now: Date = .now) -> Self {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        func due(_ days: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            let day = cal.date(byAdding: .day, value: days, to: today) ?? today
            return cal.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
        }
        let rows = [
            ("anika","Anika Rao","Northline Studio","Qualified"), ("ravi","Ravi Shah","Fieldwork Co.","Working"),
            ("noor","Noor Thomas","Forma Works","Meeting booked"), ("ishan","Ishan Lal","Arc & Loom","New"),
            ("elena","Elena Moss","Atlas Print","Working"), ("mara","Mara Chen","Morrow Paper","New"),
            ("sam","Sam Arden","Harbour Press","Qualified")
        ]
        var data = Self()
        data.leads = rows.enumerated().map { i, row in
            RepLead(id: row.0, name: row.1, company: row.2, stage: row.3, phone: "+1202555010\(i)",
                source: "Referral", assignedToUid: i < 4 ? "demo" : nil, createdAt: due(-i, 9))
        }
        data.activities = [
            RepActivity(id: "proposal", leadId: "anika", type: "note", notes: "Sent the revised proposal. Anika asked for a call after her team review.", createdAt: due(-1,16,12), actorUid: "demo"),
            RepActivity(id: "previous-call", leadId: "anika", type: "call", notes: "Discussed the proposal timeline.", createdAt: due(-1,15,50), outcome: "Connected", disposition: "Callback requested", actorUid: "demo"),
            RepActivity(id: "email", leadId: "anika", type: "note", notes: "Shared the proposal by email.", createdAt: due(-2,11), actorUid: "demo")
        ]
        data.tasks = [
            RepTask(id: "follow-ravi", title: "Follow up with Ravi", dueAt: due(-1,15), leadId: "ravi", canManage: true),
            RepTask(id: "call-anika", title: "Call Anika back", dueAt: due(0,10,30), leadId: "anika", canManage: true),
            RepTask(id: "weekly-notes", title: "Review weekly notes", dueAt: due(0,15), kind: "administrative", canEditOwn: true),
            RepTask(id: "delivery", title: "Confirm sample delivery", dueAt: due(3,14), leadId: "ishan", canManage: true)
        ]
        return data
    }
}
