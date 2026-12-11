import XCTest
@testable import SalesDrone

private final class TraceEchoProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let url = request.url!
        let carrier = request.value(forHTTPHeaderField: "traceparent")
        var status = 200
        var payload: [String: Any] = [
            "traceparent": carrier ?? "",
            "tracestate": request.value(forHTTPHeaderField: "tracestate") ?? ""
        ]
        if url.path.hasSuffix("/activities"), request.value(forHTTPHeaderField: "Authorization") == "Bearer initial" {
            XCTAssertEqual(carrier, "00-11111111111111111111111111111111-aaaaaaaaaaaaaaaa-01")
            status = 401
            payload = ["error": ["code": "UNAUTHENTICATED", "message": "fixture private detail"]]
        } else if url.path.hasSuffix("/conflict") || url.path.hasSuffix("/unknown") {
            status = 409
            payload = ["error": ["code": url.path.hasSuffix("/conflict") ? "STALE_VERSION" : "untrusted detail",
                                 "message": "fixture private detail"]]
        } else if url.path.hasSuffix("/offline") {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: try! JSONSerialization.data(withJSONObject: payload))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@MainActor private final class RecordingAPIEvents {
    var generation: UInt? = 1
    var generated = 0
    var contextAvailable = true
    var events: [[String: Any]] = []

    func client(validate: @escaping @MainActor () throws -> Void = {}) -> SalesDroneAPI {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [TraceEchoProtocol.self]
        let telemetry = MobileAPITelemetry(consentGeneration: { self.generation }, generateTrace: {
            self.generated += 1
            guard self.contextAvailable else { return nil }
            let id = String(repeating: self.generated == 1 ? "1" : "2", count: 32)
            return .init(traceparent: "00-\(id)-aaaaaaaaaaaaaaaa-01", tracestate: "dtr=fixture")
        }, sendEvent: { self.events.append($0) })
        return SalesDroneAPI(baseURL: URL(string: "https://fixture.example/api/v1")!,
                             configuration: config, telemetry: telemetry, validateSession: validate) { refresh in
            .init(idToken: refresh ? "refreshed" : "initial", appCheckToken: "fake")
        }
    }
}

final class MobileAPITelemetryTests: XCTestCase {
    private struct Echo: Decodable {
        let traceparent: String
        let tracestate: String
    }

    @MainActor func testRetryPublishesOnlyFinalResponseWithItsActualOutboundTrace() async throws {
        let sink = RecordingAPIEvents()
        let response: Echo = try await sink.client().request("/leads/private-id/activities", method: "POST",
            query: [.init(name: "q", value: "private query")], body: ["note": "private contents"], idempotencyKey: UUID())
        XCTAssertEqual(sink.generated, 2)
        XCTAssertEqual(sink.events.count, 1)
        let event = try XCTUnwrap(sink.events.first)
        let traceID = try XCTUnwrap(event["trace_id"] as? String)
        XCTAssertEqual(traceID, String(repeating: "2", count: 32))
        XCTAssertEqual(response.traceparent, "00-\(traceID)-aaaaaaaaaaaaaaaa-01")
        XCTAssertEqual(response.tracestate, "dtr=fixture")
        XCTAssertEqual(event["attempt"] as? Int, 2)
        XCTAssertEqual(event["http.response.status_code"] as? Int, 200)
        XCTAssertEqual(event["event.authority"] as? String, "client-observed")
        XCTAssertEqual(event["outcome"] as? String, "accepted")
        XCTAssertEqual(event["operation"] as? String, "lead.activity.add")
        XCTAssertEqual(Set(event.keys), ["trace_id", "attempt", "http.response.status_code", "operation", "event.authority", "outcome"])
    }

    @MainActor func testNoConsentOrUnavailableSDKContextStillCompletesTheRequest() async throws {
        let sink = RecordingAPIEvents()
        sink.generation = nil
        let client = sink.client()
        let privateResponse: Echo = try await client.request("/me")
        XCTAssertEqual(privateResponse.traceparent, "")
        XCTAssertEqual(sink.generated, 0)
        sink.generation = 2
        sink.contextAvailable = false
        let untraced: Echo = try await client.request("/me")
        XCTAssertEqual(untraced.traceparent, "")
        XCTAssertEqual(sink.generated, 1)
        XCTAssertTrue(sink.events.isEmpty)
    }

    @MainActor func testResponseAfterConsentChangeCannotUseAnotherSession() async throws {
        for newGeneration: UInt? in [nil, 3] {
            let sink = RecordingAPIEvents()
            // validateSession runs after authorization and again after the response.
            let client = sink.client { if sink.generated > 0 { sink.generation = newGeneration } }
            let response: Echo = try await client.request("/me")
            XCTAssertFalse(response.traceparent.isEmpty)
            XCTAssertTrue(sink.events.isEmpty)
        }
    }

    @MainActor func testRejectedResponsesUseOnlyKnownCodesAndTransportErrorsEmitNothing() async throws {
        let sink = RecordingAPIEvents()
        let client = sink.client()
        for (id, errorType) in [("conflict", "STALE_VERSION"), ("unknown", "APPLICATION_ERROR")] {
            do {
                let _: Echo = try await client.request("/tasks/\(id)", method: "PATCH")
                XCTFail("Expected a conflict")
            } catch let error as APIError { XCTAssertEqual(error.status, 409) }
            let event = try XCTUnwrap(sink.events.last)
            XCTAssertEqual(event["operation"] as? String, "task.update")
            XCTAssertEqual(event["outcome"] as? String, "rejected")
            XCTAssertEqual(event["error.type"] as? String, errorType)
            XCTAssertEqual(event["http.response.status_code"] as? Int, 409)
        }
        do {
            let _: Echo = try await client.request("/tasks/offline", method: "PATCH")
            XCTFail("Expected a transport error")
        } catch let error as URLError { XCTAssertEqual(error.code, .notConnectedToInternet) }
        let _: Echo = try await client.request("/leads")
        XCTAssertEqual(sink.events.count, 2)
        XCTAssertEqual(sink.generated, 3)
    }

    func testRedactsCustomerQueriesIDsAndThirdPartyAuthURLs() {
        let root = "https://example.firebaseapp.com/api/v1"
        XCTAssertEqual(MobileAPITelemetry.redactedURL(root + "/leads/private/tasks/secret?q=customer#draft"),
                       root + "/leads/:id/tasks/:id")
        XCTAssertEqual(MobileAPITelemetry.redactedURL(root + "/leads/private%2Fencoded"), root + "/leads/:id")
        XCTAssertEqual(MobileAPITelemetry.redactedURL(root + "/future/private"), root)
        XCTAssertEqual(MobileAPITelemetry.redactedURL("https://user:secret@auth.example/path/key?code=secret"),
                       "https://auth.example/")
        XCTAssertEqual(MobileAPITelemetry.redactedURL("file:///private/file"), "https://redacted.invalid/")
    }
}
