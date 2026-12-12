import XCTest
@testable import SalesDrone

@MainActor
final class LeadDirectoryFilterTests: XCTestCase {
    private func liveStore() async throws -> RepStore {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [LeadFilterStub.self]
        let api = SalesDroneAPI(baseURL: URL(string: "https://directory.example/api/v1")!,
                                configuration: configuration) { _ in
            .init(idToken: "fixture", appCheckToken: "fixture")
        }
        let store = RepStore()
        await store.startLive(api: api)
        XCTAssertNil(store.loadError)
        return store
    }

    func testStageAndAssigneeFindMatchesBeyondSparsePages() async throws {
        let store = try await liveStore()
        let stage = try await store.search("", stage: "Proposal + review")
        XCTAssertEqual(stage.items.map(\.id), ["other", "mine"])
        let mine = try await store.search("", stage: "Proposal + review", assignedTo: "Rep-A")
        XCTAssertEqual(mine.items.map(\.id), ["mine"])
        XCTAssertEqual(mine.nextCursor, "remaining")
        let remaining = try await store.search("", cursor: mine.nextCursor, stage: "Proposal + review", assignedTo: "Rep-A")
        XCTAssertTrue(remaining.items.isEmpty)
        XCTAssertNil(remaining.nextCursor)
    }

    func testSparseFilterRetainsContinuationAndRejectsRepeatedCursor() async throws {
        let store = try await liveStore()
        let page = try await store.search("", stage: "Sparse")
        XCTAssertTrue(page.items.isEmpty)
        XCTAssertEqual(page.nextCursor, "10")
        let match = try await store.search("", cursor: page.nextCursor, stage: "Sparse")
        XCTAssertEqual(match.items.map(\.id), ["mine"])
        do {
            _ = try await store.search("", stage: "Repeated cursor")
            XCTFail("The same cursor must not restart a page.")
        } catch {
            XCTAssertEqual(error as? RepIssue, .badPage)
        }
    }
}

private final class LeadFilterStub: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "directory.example" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { query.first { $0.name == name }?.value }
        let mine = #"{"id":"mine","name":"Fixture","stage":" proposal + REVIEW ","assignedToUid":"Rep-A","version":1}"#
        let other = #"{"id":"other","name":"Fixture","stage":" proposal + REVIEW ","assignedToUid":"rep-a","version":1}"#
        var body = #"{"items":[]}"#
        var status = 200
        switch url.path {
        case "/api/v1/dashboard": body = dashboardFixtureJSON
        case "/api/v1/tasks": break
        case "/api/v1/field-options": body = #"{"values":{"stage":["Proposal + review"]}}"#
        case "/api/v1/leads":
            guard let stage = value("stage") else { break }
            if value("assignedToUid") != nil {
                status = 403
                body = #"{"error":{"code":"SCOPE","message":"Only admins can filter other assignees"}}"#
            } else if let json = value("filters"),
                      let filters = try? JSONDecoder().decode([[String: String]].self, from: Data(json.utf8)) {
                XCTAssertTrue(filters.isEmpty || filters == [["field": "assignedToUid", "op": "equals", "value": "Rep-A"]])
                let cursor = value("cursor")
                switch stage {
                case "Proposal + review":
                    if cursor == nil {
                        body = #"{"items":[],"nextCursor":"after scan","scanLimited":true}"#
                    } else if cursor == "after scan" {
                        body = #"{"items":[\#(other),\#(mine)],"nextCursor":"remaining"}"#
                    } else { XCTAssertEqual(cursor, "remaining") }
                case "Sparse":
                    let page = Int(cursor ?? "0") ?? -1
                    body = page < 10 ? #"{"items":[],"nextCursor":"\#(page + 1)"}"# : #"{"items":[\#(mine)]}"#
                case "Repeated cursor": body = #"{"items":[],"nextCursor":"repeat"}"#
                default: XCTFail("Unexpected stage")
                }
            }
        default: XCTFail("Unexpected filter endpoint")
        }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
