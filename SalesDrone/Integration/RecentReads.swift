import Foundation

/// One cache per signed-in API client. Only directory pages and dashboard snapshots opt in.
/// Keys and decoded results live in memory and never enter URLCache or user defaults.
@MainActor
final class RecentReads {
    enum Route: String { case leads = "/leads", companies = "/companies", dashboard = "/dashboard" }

    private struct Key: Hashable {
        let route: Route
        let query: [URLQueryItem]
        let type: ObjectIdentifier
    }

    private struct Entry {
        let key: Key
        let value: Any
        let bytes: Int
        let expires: ContinuousClock.Instant
    }

    private struct Flight {
        let id = UUID()
        let task: Task<Entry, Error>
    }

    private let now: () -> ContinuousClock.Instant
    private var entries: [Entry] = []
    private var flights: [Key: Flight] = [:]
    private var generation = 0

    init(now: @escaping () -> ContinuousClock.Instant = { .now }) {
        self.now = now
    }

    func clear() {
        generation &+= 1
        entries.removeAll()
        for flight in flights.values { flight.task.cancel() }
        flights.removeAll()
    }

    func read<T: Decodable>(
        _ route: Route, query: [URLQueryItem], load: @escaping () async throws -> (T, Int)
    ) async throws -> T {
        try Task.checkCancellation()
        let key = Key(route: route, query: query, type: ObjectIdentifier(T.self))
        let time = now()
        entries.removeAll { $0.expires <= time }
        if let index = entries.firstIndex(where: { $0.key == key }), let value = entries[index].value as? T {
            entries.append(entries.remove(at: index))
            return value
        }

        // A disappearing screen can cancel its own wait without cancelling another screen's read.
        let token = generation
        let flight: Flight
        if let pending = flights[key] {
            flight = pending
        } else {
            flight = Flight(task: Task { [now] in
                let (value, bytes) = try await load()
                return Entry(key: key, value: value, bytes: bytes, expires: now() + .seconds(30))
            })
            flights[key] = flight
        }
        defer { if flights[key]?.id == flight.id { flights[key] = nil } }
        let entry = try await flight.task.value
        guard generation == token, let value = entry.value as? T else { throw CancellationError() }
        // Count the encoded payload as a size estimate, with a separate hard limit on page count.
        let budget = 2 * 1024 * 1024
        if flights[key]?.id == flight.id, entry.bytes <= budget {
            entries.append(entry)
            var size = entries.reduce(0) { $0 + $1.bytes }
            while size > budget || entries.count > 24 { size -= entries.removeFirst().bytes }
        }
        try Task.checkCancellation()
        return value
    }
}
