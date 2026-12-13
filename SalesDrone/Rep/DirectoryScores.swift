import SwiftUI

struct DirectoryScore: Decodable {
    let leadId, status: String
    let score, sourceVersion, knownFactors, totalFactors: Int?
    let hasRisk: Bool?
    let band: String?

    func summary(version: Int) -> String? {
        guard status != "Disabled" else { return nil }
        guard status == "Ready", sourceVersion == version, let score else { return "Unscored" }
        var pieces = ["Score \(score)/100"]
        if let band { pieces.append(band) }
        if let knownFactors, let totalFactors { pieces.append("\(knownFactors)/\(totalFactors) factors") }
        if hasRisk == true { pieces.append("Reported risk") }
        return pieces.joined(separator: " · ")
    }

    struct Request: Equatable {
        let uid: String
        let leads: [Lead]
        struct Lead: Equatable {
            let id: String
            let version: Int
        }
        var batches: [[String]] {
            stride(from: 0, to: leads.count, by: 100).map { start in
                leads[start...].prefix(100).map(\.id)
            }
        }
    }
}

extension View {
    // Keep this optional lookup off the directory's first render and never gate a call on scoring.
    func directoryScores(_ request: DirectoryScore.Request?, scores: Binding<[String: DirectoryScore]>) -> some View {
        modifier(DirectoryScoreLoader(request: request, scores: scores))
    }
}

private struct DirectoryScoreLoader: ViewModifier {
    let request: DirectoryScore.Request?
    @Binding var scores: [String: DirectoryScore]
    @EnvironmentObject private var session: AppSession
    @Environment(\.scenePhase) private var phase

    func body(content: Content) -> some View {
        content.task(id: phase == .active ? request : nil) {
            scores = [:]
            guard phase == .active, let request, !request.leads.isEmpty, let api = session.api else { return }
            do {
                while !Task.isCancelled && session.uid == request.uid {
                    var updated: [String: DirectoryScore] = [:]
                    for batch in request.batches {
                        let page: RepPage<DirectoryScore> = try await api.request(
                            "/lead-scores", query: [.init(name: "ids", value: batch.joined(separator: ","))])
                        try Task.checkCancellation()
                        guard session.uid == request.uid else { return }
                        for score in page.items where batch.contains(score.leadId) { updated[score.leadId] = score }
                        scores = updated
                    }
                    try await Task.sleep(nanoseconds: 60_000_000_000)
                }
            } catch {
                if !Task.isCancelled { scores = [:] }
            }
        }
    }
}
