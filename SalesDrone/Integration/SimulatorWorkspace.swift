#if DEBUG && targetEnvironment(simulator)
    import Foundation

    /// Only the isolated UI-test suite can inject an account. Every request stays inside this URLProtocol.
    @MainActor final class SimulatorWorkspace: SessionAuthenticating {
        let profile: LiveProfile
        init?(environment: [String: String]) {
            guard environment["SALESDRONE_UI_TEST_SUITE"]?.hasPrefix("SalesDrone.UITests.") == true,
                let input = environment["SALESDRONE_UI_TEST_API"],
                let fixture = try? JSONDecoder().decode(CRMValue.self, from: Data(input.utf8)),
                let bytes = try? JSONEncoder().encode(fixture["GET /me"]),
                let profile = try? JSONDecoder().decode(LiveProfile.self, from: bytes)
            else { return nil }
            self.profile = profile
            SimulatorAPIProtocol.configure(fixture.fields)
        }
        func restore() async throws -> LiveProfile? { profile }
        func signIn() async throws -> LiveProfile { profile }
        func signOut() throws {}
        func acceptInvitation(_ profile: LiveProfile) async throws -> LiveProfile { throw RepIssue.unavailable }
        func client(for profile: LiveProfile) throws -> SalesDroneAPI {
            let config = URLSessionConfiguration.ephemeral
            config.protocolClasses = [SimulatorAPIProtocol.self]
            return SalesDroneAPI(baseURL: URL(string: "https://salesdrone.invalid/api/v1")!, configuration: config) { _ in
                APIAuthorization(idToken: "fixture", appCheckToken: "fixture")
            }
        }
        func googlePhotoURL(for uid: String) -> URL? { nil }
        func handle(_ url: URL) -> Bool { false }
    }

    private final class SimulatorAPIProtocol: URLProtocol {
        private static let lock = NSLock()
        private nonisolated(unsafe) static var routes: [String: CRMValue] = [:]
        static func configure(_ source: [String: CRMValue]) { lock.withLock { routes = source } }
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            guard let url = request.url, url.host == "salesdrone.invalid", url.path.hasPrefix("/api/v1/") else {
                client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
                return
            }
            let route = String(url.path.dropFirst(7))
            let method = request.httpMethod ?? "GET"
            let key = method + " " + route
            let (status, result): (Int, CRMValue) = Self.lock.withLock {
                guard let value = Self.routes[key] else {
                    return (
                        404,
                        .object(["error": .object(["code": .text("MISSING_FIXTURE"), "message": .text("Missing simulator fixture")])])
                    )
                }
                if let update = value.fields["fixtureUpdate"] {
                    Self.routes["GET " + route] = update
                    return (200, update)
                }
                return (200, value)
            }
            guard
                let response = HTTPURLResponse(
                    url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"]),
                let bytes = try? JSONEncoder().encode(result)
            else {
                client?.urlProtocol(self, didFailWithError: URLError(.cannotDecodeContentData))
                return
            }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: bytes)
            client?.urlProtocolDidFinishLoading(self)
        }
        override func stopLoading() {}
    }
#endif
