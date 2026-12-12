import XCTest
@testable import SalesDrone

@MainActor
final class RepStoreTests: XCTestCase {
    private func isolated() throws -> (UserDefaults,String) {
        let name = "test.salesdrone.rep." + UUID().uuidString
        return (try XCTUnwrap(UserDefaults(suiteName:name)),name)
    }

    func testCallAndFollowUpCommitOnceAndSurviveRelaunch() async throws {
        let (defaults,name) = try isolated()
        defer { defaults.removePersistentDomain(forName:name) }
        let store = RepStore(defaults:defaults)
        store.startDemo()
        let lead = try XCTUnwrap(store.lead("anika"))
        let callsBefore = store.activities.count
        let tasksBefore = store.tasks.count
        let key = UUID()
        let draft = RepActivityDraft(outcome:"Connected",disposition:"Callback requested",notes:"Test the revised estimate.",
                                     followUp:.init(title:"Check estimate",dueAt:.now.addingTimeInterval(86400)),expectedVersion:lead.version)
        try await store.saveActivity(draft,for:lead.id,key:key)
        try await store.saveActivity(draft,for:lead.id,key:key)
        XCTAssertEqual(store.activities.count,callsBefore+1)
        XCTAssertEqual(store.tasks.count,tasksBefore+1)
        XCTAssertEqual(store.lead(lead.id)?.version,lead.version+1)
        let next = RepStore(defaults:defaults)
        next.startDemo()
        XCTAssertEqual(next.activities.filter { $0.notes == draft.notes }.count,1)
        let reminder = try XCTUnwrap(next.tasks.first { $0.title == "Check estimate" })
        XCTAssertEqual(reminder.leadId,lead.id)
        try await next.complete(reminder,comment:"Proposal reviewed.")
        XCTAssertEqual(next.tasks.first { $0.id == reminder.id }?.state,"Completed")
    }

    func testSignedOutStoreClearsUserDataAndRejectsWrites() async throws {
        let (defaults,name) = try isolated()
        defer { defaults.removePersistentDomain(forName:name) }
        let store = RepStore(defaults:defaults)
        store.startDemo()
        let count = store.tasks.count
        store.clear()
        XCTAssertNil(store.lead("anika"))
        XCTAssertTrue(store.leads.isEmpty && store.tasks.isEmpty && store.activities.isEmpty)
        do {
            try await store.addReminder(.init(title:"Must not save"),key:UUID())
            XCTFail("Signed-out write accepted.")
        } catch { XCTAssertEqual(error as? RepIssue,.signedOut) }
        store.startDemo()
        XCTAssertEqual(store.tasks.count,count)
    }

    func testStaleOrRestrictedCallDoesNotCreateAnOrphanReminder() async throws {
        let (defaults,name) = try isolated()
        defer { defaults.removePersistentDomain(forName:name) }
        let store = RepStore(defaults:defaults)
        store.startDemo()
        let lead = try XCTUnwrap(store.lead("anika"))
        let count = store.tasks.count
        try await store.saveActivity(.init(outcome:"Connected",disposition:"Do not contact",notes:"Requested no outreach.",
                                           expectedVersion:lead.version),for:lead.id,key:UUID())
        let events = store.activities.count
        do {
            try await store.saveActivity(.init(outcome:"Connected",followUp:.init(title:"Invalid follow-up"),
                                               expectedVersion:lead.version),for:lead.id,key:UUID())
            XCTFail("Saved a restricted callback.")
        } catch { XCTAssertEqual(error as? RepIssue,.restricted) }
        XCTAssertEqual(store.activities.count,events)
        XCTAssertEqual(store.tasks.count,count)
    }
}

private final class RepContractStub: URLProtocol {
    private final class Memory: @unchecked Sendable {
        let lock = NSLock()
        var writes: Set<String> = []
    }
    private static let memory = Memory()
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "rep.example" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        let lead = #"{"id":"live-lead","name":"Contract contact","version":2,"stage":"Working","assignedToUid":null}"#
        let activity = #"{"id":"only-activity","leadId":"live-lead","type":"call","notes":"Fixture","createdAt":"2026-12-11T04:12:55.459Z"}"#
        let body: String
        var status = 200
        let testingCall = request.value(forHTTPHeaderField: "Authorization") == "Bearer fixture-call"
        if testingCall {
            XCTAssertEqual(request.httpMethod, "GET", "Opening Phone must only read the lead.")
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-Firebase-AppCheck"), "fixture-attestation")
        }
        switch (request.httpMethod,url.path) {
        case ("GET","/api/v1/leads") where testingCall:
            let rows = ["changed", "suppressed", "revoked"].map { id in
                #"{"id":"\#(id)","name":"Contact","version":1,"stage":"Working","phone":"+12025550111"}"#
            }
            body = "{\"items\":[\(rows.joined(separator: ","))]}"
        case ("GET","/api/v1/leads/changed"):
            body = #"{"id":"changed","name":"Contact","version":2,"stage":"Working","phone":"+12025550122"}"#
        case ("GET","/api/v1/leads/suppressed"):
            body = #"{"id":"suppressed","name":"Contact","version":2,"stage":"Working","phone":"+12025550111","doNotContact":true}"#
        case ("GET","/api/v1/leads/revoked"):
            status = 403
            body = #"{"error":{"code":"FORBIDDEN","message":"Access revoked."}}"#
        case ("GET","/api/v1/leads"): body = "{\"items\":[\(lead)],\"nextCursor\":null}"
        case ("GET","/api/v1/tasks"): body = #"{"items":[],"nextCursor":null}"#
        case ("GET","/api/v1/field-options"): body = #"{"values":{"stage":["Working"],"outcome":["Connected"]}}"#
        case ("POST","/api/v1/leads/live-lead/activities"):
            guard let key = request.value(forHTTPHeaderField:"Idempotency-Key") else {
                client?.urlProtocol(self,didFailWithError:URLError(.badServerResponse)); return
            }
            Self.memory.lock.lock()
            let committed = Self.memory.writes.insert(key).inserted
            Self.memory.lock.unlock()
            if committed {
                // The backend committed but the client did not receive the response.
                client?.urlProtocol(self,didFailWithError:URLError(.networkConnectionLost))
                return
            }
            body = "{\"lead\":\(lead),\"activity\":\(activity)}"
        default: client?.urlProtocol(self,didFailWithError:URLError(.unsupportedURL)); return
        }
        let response = HTTPURLResponse(url:url,statusCode:status,httpVersion:"HTTP/1.1",headerFields:["Content-Type":"application/json"])!
        client?.urlProtocol(self,didReceive:response,cacheStoragePolicy:.notAllowed)
        client?.urlProtocol(self,didLoad:Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

extension RepStoreTests {
    func testLiveCallPreflightReadsCurrentNumberAndRespectsRevocation() async throws {
        let (defaults, name) = try isolated()
        defer { defaults.removePersistentDomain(forName: name) }
        let store = RepStore(defaults: defaults)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [RepContractStub.self]
        let api = SalesDroneAPI(baseURL: URL(string: "https://rep.example/api/v1")!, configuration: config) { _ in
            .init(idToken: "fixture-call", appCheckToken: "fixture-attestation")
        }
        await store.startLive(api: api)
        XCTAssertNil(store.loadError)
        XCTAssertEqual(store.leads.count, 3)
        XCTAssertTrue(store.leads.allSatisfy { store.phoneContacts(for: $0).first?.dialValue == "+12025550111" })

        let changed = try await store.leadForCall("changed")
        XCTAssertEqual(store.phoneContacts(for: changed).first?.dialValue, "+12025550122")
        let suppressed = try await store.leadForCall("suppressed")
        XCTAssertTrue(suppressed.doNotContact)
        XCTAssertNil(store.phoneContacts(for: suppressed).first?.dialValue)
        do {
            _ = try await store.leadForCall("revoked")
            XCTFail("A revoked lead remained callable.")
        } catch {
            XCTAssertEqual((error as? APIError)?.status, 403)
        }
        XCTAssertNil(store.lead("revoked"))
        XCTAssertTrue(store.activities.isEmpty)
    }

    func testLiveRetryReusesWriteIdentityAndKeepsDemoSeparate() async throws {
        let (defaults,name) = try isolated()
        defer { defaults.removePersistentDomain(forName:name) }
        let store = RepStore(defaults:defaults)
        store.startDemo()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [RepContractStub.self]
        let api = SalesDroneAPI(baseURL:URL(string:"https://rep.example/api/v1")!,configuration:config) { _ in
            .init(idToken:"fixture",appCheckToken:"fixture")
        }
        await store.startLive(api:api)
        XCTAssertNil(store.loadError)
        XCTAssertNil(store.lead("anika"))
        let lead = try XCTUnwrap(store.lead("live-lead"))
        let draft = RepActivityDraft(outcome:"Connected",notes:"Fixture",expectedVersion:lead.version)
        let key = UUID()
        do { try await store.saveActivity(draft,for:lead.id,key:key); XCTFail("Expected an interrupted response") }
        catch { XCTAssertTrue(store.activities.isEmpty) }
        try await store.saveActivity(draft,for:lead.id,key:key)
        XCTAssertEqual(store.activities.map(\.id),["only-activity"])
        store.startDemo()
        XCTAssertNil(store.lead("live-lead"))
        XCTAssertFalse(store.activities.contains { $0.id == "only-activity" })
    }
}
