import SwiftUI

enum AppTab: CaseIterable, Hashable {
    case today, leads, tasks, workspace, search

    var label: Label<Text, Image> {
        switch self {
        case .today: Label("Today", systemImage: "calendar")
        case .leads: Label("Leads", systemImage: "person.2")
        case .tasks: Label("Tasks", systemImage: "checklist")
        case .workspace: Label("Workspace", systemImage: "square.grid.2x2")
        case .search: Label("Search", systemImage: "magnifyingglass")
        }
    }
}

enum AppRoute: Hashable {
    case lead(String), book, files(String), journey(String), unavailable
    case settings, appearance, followUpPreferences, about
    case insights, assistant, hygiene, team, imports, report, archives, admin
}

enum AppSheet: Identifiable, Hashable {
    case inbox, logCall(String), reminder(String?), newEnquiry
    var id: Self { self }
}

@MainActor final class AppNavigation: ObservableObject {
    @Published var tab: AppTab = .today
    @Published var paths: [AppTab: [AppRoute]] = [:]
    @Published var sheet: AppSheet?
    @Published var query = ""

    func select(_ destination: AppTab) { tab = destination }
    func push(_ route: AppRoute) { paths[tab, default: []].append(route) }
    func present(_ item: AppSheet) { sheet = item }
    func popToRoot() { paths[tab] = [] }

    func path(for tab: AppTab) -> Binding<[AppRoute]> {
        Binding(get: { self.paths[tab] ?? [] }, set: { self.paths[tab] = $0 })
    }
}
