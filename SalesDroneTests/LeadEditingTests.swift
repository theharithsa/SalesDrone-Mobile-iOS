import XCTest
@testable import SalesDrone

@MainActor
final class LeadEditingTests: XCTestCase {
    func testEditConflictAndArchiveRoundTripPreserveContactAndHistory() async throws {
        let suite = "salesdrone.test.lead-editor." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = RepStore(defaults: defaults)
        store.startDemo()
        let original = try XCTUnwrap(store.lead("anika"))
        var edited = original
        edited.company = "Field Studio"
        edited.email = "Contact@Example.invalid"
        edited.stage = "Won"
        try await store.editLead(original, to: edited)
        try await store.editLead(original, to: edited)

        let saved = try XCTUnwrap(store.lead(original.id))
        XCTAssertEqual(saved.version, original.version + 1)
        XCTAssertEqual(saved.phone, original.phone)
        XCTAssertEqual(saved.assignedToUid, original.assignedToUid)
        XCTAssertEqual(saved.email, "contact@example.invalid")
        XCTAssertEqual(saved.company, "Field Studio")
        let (_, stages, _) = try await store.journey(for: saved.id)
        XCTAssertEqual(stages.map(\.from), [original.stage])
        XCTAssertEqual(stages.map(\.to), ["Won"])

        var stale = original
        stale.company = "Older draft"
        do {
            try await store.editLead(original, to: stale)
            XCTFail("A conflicting revision was accepted")
        } catch {
            XCTAssertEqual(error as? RepIssue, .conflict)
        }
        XCTAssertEqual(store.lead(saved.id), saved)

        try await store.addReminder(.init(title: "Check paperwork", kind: "administrative", leadId: saved.id), key: UUID())
        try await store.archiveLead(saved)
        try await store.archiveLead(saved)
        XCTAssertNil(store.lead(saved.id))
        XCTAssertEqual(store.archivedDemoLeads.filter { $0.id == saved.id }.count, 1)

        let restarted = RepStore(defaults: defaults)
        restarted.startDemo()
        let archived = try XCTUnwrap(restarted.archivedDemoLeads.first { $0.id == saved.id })
        XCTAssertEqual(archived.phone, saved.phone)
        XCTAssertNotNil(archived.archivedAt)
        XCTAssertEqual(restarted.tasks.first { $0.id == "call-anika" }?.state, "Cancelled")
        XCTAssertEqual(restarted.tasks.first { $0.title == "Check paperwork" }?.state, "Pending")

        var duplicate = RepEnquiryDraft()
        duplicate.phone = saved.phone
        do {
            try await restarted.createEnquiry(duplicate, key: UUID().uuidString)
            XCTFail("Created a duplicate of an archived lead")
        } catch { XCTAssertEqual((error as? APIError)?.code, "DUPLICATE_ARCHIVED") }

        try restarted.restoreDemoLead(id: saved.id)
        let restored = try XCTUnwrap(restarted.lead(saved.id))
        XCTAssertEqual(restored.email, saved.email)
        XCTAssertEqual(restored.stage, "Won")
        XCTAssertEqual(restored.company, saved.company)
        XCTAssertFalse(restored.archived)
        XCTAssertFalse(restarted.archivedDemoLeads.contains { $0.id == saved.id })
        XCTAssertEqual(restarted.tasks.first { $0.id == "call-anika" }?.state, "Cancelled")
        let (_, restoredHistory, _) = try await restarted.journey(for: restored.id)
        XCTAssertEqual(restoredHistory.map(\.id), stages.map(\.id))
    }

    func testPatchContainsOnlyEditedFieldsAndSourceVersion() throws {
        let original = RepLead(id: "one", name: " Ada ", phone: "+12025550100", email: "ADA@Example.invalid", version: 17, doNotContact: true)
        var edited = original
        edited.company = " New Co "
        edited.doNotContact = false
        edited.needsReview = true
        let patch = RepLeadPatch(original: original, edited: edited)
        let dictionary = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(patch)) as? [String: Any])
        XCTAssertEqual(Set(dictionary.keys), ["company", "expectedVersion"])
        XCTAssertEqual(dictionary["expectedVersion"] as? Int, 17)
        XCTAssertEqual(dictionary["company"] as? String, "New Co")
        XCTAssertTrue(patch.applying(to: original).doNotContact)
        XCTAssertFalse(patch.applying(to: original).needsReview)
    }
}
