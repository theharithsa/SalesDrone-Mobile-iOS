import XCTest
@testable import SalesDrone

private final class APIContractProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let url = request.url!
        var status = 200
        var payload = "{}"
        switch url.path {
        case "/api/v1/leads":
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertTrue(url.absoluteString.contains("%2B"))
            XCTAssertEqual(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
                           [URLQueryItem(name: "cursor", value: "signed+/=cursor")])
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer fixture-initial")
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-Firebase-AppCheck"), "fixture-attestation")
            payload = #"{"items":[{"createdAt":"2026-12-11T08:30:00.000Z"},{"createdAt":"2026-12-11T08:30:00Z"}],"nextCursor":"next-page"}"#
        case "/api/v1/leads/example/activities":
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Idempotency-Key"), "00000000-0000-0000-0000-000000000001")
            if request.value(forHTTPHeaderField: "Authorization") == "Bearer fixture-initial" {
                status = 401
                payload = #"{"error":{"code":"UNAUTHENTICATED","message":"Sign in again."}}"#
            } else {
                XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer fixture-refreshed")
                payload = #"{"ok":true}"#
            }
        case "/api/v1/leads/example/attachments":
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertNotNil(request.value(forHTTPHeaderField: "Idempotency-Key"))
            payload = #"{"id":"file","state":"Pending"}"#
        case "/api/v1/leads/example/attachments/file/content":
            XCTAssertEqual(request.httpMethod, "PUT")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/octet-stream")
            payload = #"{"id":"file","state":"Ready"}"#
        case "/api/v1/tasks/example":
            status = 409
            payload = #"{"error":{"code":"STALE_VERSION","message":"This record changed. Refresh before saving."}}"#
        default:
            XCTFail("Unexpected route \(url.path)")
        }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(payload.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

final class IntegrationTests: XCTestCase {
    private func client(validate: @escaping @MainActor () throws -> Void = {}) -> SalesDroneAPI {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [APIContractProtocol.self]
        return SalesDroneAPI(baseURL: URL(string: "https://salesdrone.example/api/v1")!,
                             configuration: configuration, validateSession: validate) { refresh in
            APIAuthorization(idToken: refresh ? "fixture-refreshed" : "fixture-initial", appCheckToken: "fixture-attestation")
        }
    }

    func testPagedReadCarriesIdentityAttestationAndOpaqueCursor() async throws {
        struct Page: Decodable {
            struct Item: Decodable { let createdAt: Date }
            let items: [Item]
            let nextCursor: String?
        }
        let result: Page = try await client().request("/leads", query: [URLQueryItem(name: "cursor", value: "signed+/=cursor")])
        XCTAssertEqual(result.items.count, 2)
        XCTAssertEqual(result.items[0].createdAt, result.items[1].createdAt)
        XCTAssertEqual(result.nextCursor, "next-page")
    }

    func testAuthRefreshKeepsWriteIdentity() async throws {
        let key = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let _: APIEmpty = try await client().request("/leads/example/activities", method: "POST",
                                                     body: ["kind": "call"], idempotencyKey: key)
    }

    func testAttachmentUsesReservationAndUploadsRawBytes() async throws {
        try await client().uploadAttachment(leadID: "example", filename: "notes.txt", bytes: Data("Follow up".utf8), key: UUID())
    }

    func testConflictIsReturnedForCallerRecovery() async {
        do {
            let _: APIEmpty = try await client().request("/tasks/example", method: "PATCH", body: ["expectedVersion": 1])
            XCTFail("Expected a conflict")
        } catch let error as APIError {
            XCTAssertEqual(error.status, 409)
            XCTAssertEqual(error.code, "STALE_VERSION")
        } catch { XCTFail(String(describing: error)) }
    }

    func testInvalidRouteAndEndedSessionStopBeforeTransport() async {
        for path in ["/../other", "//outside.example/path", "/leads?query=wrong"] {
            do {
                let _: APIEmpty = try await client().request(path)
                XCTFail("Unexpected route was accepted")
            } catch let error as APIError { XCTAssertEqual(error.code, "INVALID_ROUTE") }
            catch { XCTFail(String(describing: error)) }
        }
        do {
            let ended = client { throw CancellationError() }
            let _: APIEmpty = try await ended.request("/me")
            XCTFail("Ended session performed a request")
        } catch is CancellationError {} catch { XCTFail(String(describing: error)) }
    }

    func testGoogleProfilePhotoDecodesAndOlderProfilesRemainValid() throws {
        let decoder = JSONDecoder()
        let valid = "https://lh3.googleusercontent.com/a/synthetic-avatar"
        let payload = #"{"uid":"fixture","email":"member@example.invalid","photoURL":"\#(valid)"}"#
        let identity = try decoder.decode(LiveProfile.Identity.self, from: Data(payload.utf8))
        XCTAssertEqual(LiveProfile.Identity.googlePhotoURL(identity.photoURL)?.absoluteString, valid)

        let older = #"{"uid":"fixture","email":"member@example.invalid"}"#
        let withoutPhoto = try decoder.decode(LiveProfile.Identity.self, from: Data(older.utf8))
        XCTAssertNil(LiveProfile.Identity.googlePhotoURL(withoutPhoto.photoURL))
        for invalid in ["http://lh3.googleusercontent.com/picture", "https://lh3.googleusercontent.com.example.org/a",
                        "https://other.example@lh3.googleusercontent.com/a", "file:///avatar.png"] {
            XCTAssertNil(LiveProfile.Identity.googlePhotoURL(invalid))
        }
    }

    func testUnapprovedProfileNeverGrantsCapabilities() throws {
        let decoder = JSONDecoder()
        let guest = #"{"mode":"demo","identity":{"uid":"g","email":"guest@example.invalid"},"member":null,"preferences":{}}"#
        let profile = try decoder.decode(LiveProfile.self, from: Data(guest.utf8))
        XCTAssertFalse(profile.isMember)
        XCTAssertTrue(profile.capabilities.isEmpty)
        XCTAssertFalse(profile.canExport)
    }
}
