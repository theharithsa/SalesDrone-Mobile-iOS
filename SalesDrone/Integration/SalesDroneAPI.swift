import Foundation

struct APIError: LocalizedError {
    let status: Int
    let code: String
    let message: String
    var errorDescription: String? { message }
}

struct APIEmpty: Decodable {}

struct LiveProfile: Decodable {
    struct Identity: Decodable {
        let uid: String
        let email: String
        let name: String?
        let photoURL: String?

        static func googlePhotoURL(_ value: String?) -> URL? {
            guard let value, let components = URLComponents(string: value),
                  components.scheme?.lowercased() == "https",
                  components.host?.lowercased().hasSuffix(".googleusercontent.com") == true,
                  components.user == nil, components.password == nil,
                  components.port == nil || components.port == 443 else { return nil }
            return components.url
        }
    }

    struct Member: Decodable {
        struct LeadFeatureAccess: Decodable {
            var intelligence: Bool? = nil
            let export: Bool
        }
        let uid: String
        let role: String
        let active: Bool
        let scope: String
        let capabilities: Set<String>
        let leadFeatureAccess: LeadFeatureAccess?
    }

    struct Invitation: Decodable {
        let id: String
        let role: String
        let scope: String
    }

    struct Preferences: Decodable {
        let appearance: String?
        let accentPalette: String?
        let bookMode: Bool?
        var fontStyle: String? = nil
        var displayScale: Int? = nil
        let timezone: String?
        let automaticReminders: Bool?
        let reminderTime: String?
        let nextWeekRule: String?
        let moveWeekends: Bool?
    }

    var emailBeta: Bool? = nil
    let identity: Identity
    let mode: String
    let invitation: Invitation?
    let member: Member?
    let preferences: Preferences

    var isMember: Bool {
        mode == "live" && member?.active == true && member?.uid == identity.uid
    }

    var capabilities: Set<String> { isMember ? member?.capabilities ?? [] : [] }
    var canExport: Bool { isMember && member?.leadFeatureAccess?.export == true }
}

struct APIAuthorization {
    let idToken: String
    let appCheckToken: String
}

private final class ProtectedRequestDelegate: NSObject, URLSessionTaskDelegate {
    // The hosting API returns its own responses. Tokens must never follow a redirect.
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

final class SalesDroneAPI {
    private struct ErrorEnvelope: Decodable {
        struct Failure: Decodable { let code: String; let message: String }
        let error: Failure
    }

    @MainActor private lazy var reads = RecentReads()

    @MainActor func invalidateReads() { reads.clear() }

    @MainActor func recent<T: Decodable & Sendable>(_ route: RecentReads.Route, query: [URLQueryItem] = []) async throws -> T {
        try checkReadSession()
        let result: T = try await reads.read(route, query: query) { [self] in
            let data = try await send(route.rawValue, method: "GET", query: query, bytes: nil, key: nil)
            return (try await decode(data), data.count)
        }
        try checkReadSession()
        return result
    }

    @MainActor private func checkReadSession() throws {
        do { try validateSession() }
        catch {
            invalidateReads()
            throw error
        }
    }

    private let baseURL: URL
    private let session: URLSession
    private let telemetry: MobileAPITelemetry
    private let authorize: @MainActor (Bool) async throws -> APIAuthorization
    private let validateSession: @MainActor () throws -> Void

    init(baseURL: URL, configuration: URLSessionConfiguration = .ephemeral,
         telemetry: MobileAPITelemetry = .live,
         validateSession: @escaping @MainActor () throws -> Void = {},
         authorize: @escaping @MainActor (Bool) async throws -> APIAuthorization) {
        self.baseURL = baseURL
        self.telemetry = telemetry
        self.validateSession = validateSession
        self.authorize = authorize
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: configuration, delegate: ProtectedRequestDelegate(), delegateQueue: nil)
    }

    deinit { session.invalidateAndCancel() }

    func profile() async throws -> LiveProfile { try await request("/me") }

    func updatePreferences(appearance: String, accentPalette: String, bookMode: Bool, timezone: String,
                           fontStyle: String? = nil, displayScale: Int? = nil) async throws {
        struct Update: Encodable {
            let appearance: String
            let accentPalette: String
            let bookMode: Bool
            let timezone: String
            let fontStyle: String?
            let displayScale: Int?
        }
        let update = Update(appearance: appearance, accentPalette: accentPalette, bookMode: bookMode, timezone: timezone,
                            fontStyle: fontStyle, displayScale: displayScale)
        let _: LiveProfile.Preferences = try await request("/me", method: "PATCH", body: update)
    }

    func request<T: Decodable>(_ path: String, method: String = "GET", query: [URLQueryItem] = [],
                               body: (any Encodable)? = nil, idempotencyKey: UUID? = nil) async throws -> T {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        let bytes = try body.map { try encoder.encode($0) }
        let result = try await send(path, method: method, query: query, bytes: bytes, key: idempotencyKey)
        return try await decode(result)
    }

    private func decode<T: Decodable>(_ result: Data) async throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            if let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text) { return date }
            if let date = try? Date.ISO8601FormatStyle().parse(text) { return date }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Expected an ISO 8601 timestamp.")
        }
        do {
            return try decoder.decode(T.self, from: result)
        } catch {
            throw APIError(status: 200, code: "INVALID_RESPONSE", message: "SalesDrone returned an unreadable response.")
        }
    }

    func data(_ path: String) async throws -> Data {
        try await send(path, method: "GET", query: [], bytes: nil, key: nil)
    }

    func uploadAttachment(leadID: String, filename: String, bytes: Data, key: UUID) async throws {
        struct Reservation: Encodable { let name: String; let size: Int; let contentType: String }
        struct Record: Decodable { let id: String; let state: String }
        let mimeTypes = [
            "jpg": "image/jpeg", "jpeg": "image/jpeg", "png": "image/png", "gif": "image/gif",
            "webp": "image/webp", "pdf": "application/pdf", "txt": "text/plain", "csv": "text/csv",
            "doc": "application/msword", "docx": "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
            "xls": "application/vnd.ms-excel", "xlsx": "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
            "ppt": "application/vnd.ms-powerpoint", "pptx": "application/vnd.openxmlformats-officedocument.presentationml.presentation"
        ]
        let name = filename.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.utf16.count <= 180,
              name.rangeOfCharacter(from: CharacterSet(charactersIn: "/\\").union(.controlCharacters)) == nil,
              let mime = mimeTypes[(name as NSString).pathExtension.lowercased()] else {
            throw APIError(status: 400, code: "FILE_TYPE", message: "Choose a supported file with a valid name.")
        }
        guard (1...8 * 1024 * 1024).contains(bytes.count) else {
            throw APIError(status: 400, code: "FILE_SIZE", message: "Choose a nonempty file up to 8 MiB.")
        }
        let path = "/leads/\(leadID)/attachments"
        let body = Reservation(name: name, size: bytes.count, contentType: mime)
        let record: Record = try await request(path, method: "POST", body: body, idempotencyKey: key)
        // Replaying the same reservation returns its original ID. PUT is checksum-idempotent.
        let response = try await send(path + "/\(record.id)/content", method: "PUT", query: [], bytes: bytes,
                                      key: nil, contentType: "application/octet-stream")
        guard let ready = try? JSONDecoder().decode(Record.self, from: response),
              ready.id == record.id, ready.state == "Ready" else {
            throw APIError(status: 200, code: "INVALID_RESPONSE", message: "Upload confirmation is unavailable. Retry the same file.")
        }
    }

    private func send(_ path: String, method: String, query: [URLQueryItem], bytes: Data?, key: UUID?, contentType: String = "application/json") async throws -> Data {
        let segments = path.split(separator: "/", omittingEmptySubsequences: false)
        let validCharacters = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_.:-")
        guard baseURL.scheme == "https", baseURL.host != nil, segments.first == "", segments.count > 1,
              segments.dropFirst().allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && $0.unicodeScalars.allSatisfy(validCharacters.contains) }),
              var parts = URLComponents(url: baseURL.appendingPathComponent(String(path.dropFirst())), resolvingAgainstBaseURL: false) else {
            throw APIError(status: 0, code: "INVALID_ROUTE", message: "This SalesDrone address is invalid.")
        }
        if !query.isEmpty {
            parts.queryItems = query
            // Express uses form-style query parsing, where a literal "+" is a space.
            parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }
        guard let url = parts.url else {
            throw APIError(status: 0, code: "INVALID_ROUTE", message: "This SalesDrone address is invalid.")
        }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = bytes
        if bytes != nil { request.setValue(contentType, forHTTPHeaderField: "Content-Type") }
        if let key { request.setValue(key.uuidString, forHTTPHeaderField: "Idempotency-Key") }

        let operation = MobileAPITelemetry.operation(method: method, path: path)
        let writesRecords = method != "GET" && path != "/devices" && !path.hasPrefix("/devices/")
        return try await execute(request, operation: operation, writesRecords: writesRecords)
    }

    @MainActor private func execute(_ request: URLRequest, operation: String?, writesRecords: Bool) async throws -> Data {
        // Even a lost write response can mean the server committed. Never reuse a pre-write page afterwards.
        defer { if writesRecords { invalidateReads() } }
        do {
            return try await perform(request, operation: operation)
        } catch let error as APIError where [401, 403].contains(error.status) {
            invalidateReads()
            throw error
        } catch let error as URLError where error.code == .cancelled {
            // URLSession can cancel a request even when the awaiting Swift task is still active.
            throw CancellationError()
        }
    }

    private func perform(_ request: URLRequest, operation: String?) async throws -> Data {
        for attempt in 0...1 {
            try Task.checkCancellation()
            try await validateSession()
            let tokens = try await authorize(attempt > 0)
            let observation = try await MainActor.run {
                try validateSession()
                return telemetry.begin(operation)
            }
            var attemptRequest = request
            attemptRequest.setValue("Bearer " + tokens.idToken, forHTTPHeaderField: "Authorization")
            attemptRequest.setValue(tokens.appCheckToken, forHTTPHeaderField: "X-Firebase-AppCheck")
            if let trace = observation?.trace {
                attemptRequest.setValue(trace.traceparent, forHTTPHeaderField: "traceparent")
                attemptRequest.setValue(trace.tracestate, forHTTPHeaderField: "tracestate")
            }
            let (data, response) = try await session.data(for: attemptRequest)
            try Task.checkCancellation()
            guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            if (200..<300).contains(http.statusCode) {
                try await MainActor.run {
                    try validateSession()
                    telemetry.finish(observation, status: http.statusCode, attempt: attempt + 1)
                }
                return data
            }
            let failure = try? JSONDecoder().decode(ErrorEnvelope.self, from: data).error
            let error = APIError(status: http.statusCode, code: failure?.code ?? "HTTP_ERROR",
                                 message: failure?.message ?? "The SalesDrone service is unavailable. Please try again.")
            // Authentication middleware rejects these before executing the route. A network
            // or application error on a write must return to the caller with its original key.
            let retry = attempt == 0 && ((error.status == 401 && error.code == "UNAUTHENTICATED") ||
                                         (error.status == 403 && error.code == "APP_CHECK"))
            try await MainActor.run {
                try validateSession()
                if !retry {
                    telemetry.finish(observation, status: http.statusCode, attempt: attempt + 1, errorCode: error.code)
                }
            }
            if retry { continue }
            throw error
        }
        throw URLError(.userAuthenticationRequired)
    }
}
