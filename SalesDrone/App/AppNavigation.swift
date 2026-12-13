import SwiftUI

enum AppTab: CaseIterable, Hashable {
    case today, leads, tasks, workspace, search

    var selectionAction: StaticString {
        switch self {
        case .today: "Select Today tab"
        case .leads: "Select Leads tab"
        case .tasks: "Select Tasks tab"
        case .workspace: "Select Workspace tab"
        case .search: "Select Search tab"
        }
    }

    // A named UIImage preserves the SF Symbol's outline in glass tabs and its spoken title in classic tabs.
    var icon: Image {
        let configuration = UIImage.SymbolConfiguration(weight: .regular)
        let image = UIImage(systemName: item.symbol, withConfiguration: configuration) ?? UIImage()
        image.accessibilityLabel = item.title
        return Image(uiImage: image)
    }

    var item: (title: String, symbol: String) {
        switch self {
        case .today: (String(localized: "Today"), "calendar")
        case .leads: (String(localized: "Leads"), "person.2")
        case .tasks: (String(localized: "Tasks"), "checklist")
        case .workspace: (String(localized: "Workspace"), "square.grid.2x2")
        case .search: (String(localized: "Search"), "magnifyingglass")
        }
    }
}

enum AppRoute: Hashable {
    case task(String), lead(String), book, files(String), journey(String), unavailable
    case companies, filteredLeads(field: String, value: String, title: String)
    case people, email
    case settings, appearance, followUpPreferences, about
    case insights, assistant, hygiene, team, imports, report, archives, admin

    // Value-based NavigationLinks are skipped by the SwiftUI instrumentor. Keep IDs out of names.
    var selectionAction: StaticString {
        switch self {
        case .task: "Open task details"
        case .companies: "Open companies"
        case .filteredLeads: "Open filtered leads"
        case .lead: "Open lead"
        case .book: "Open lead book"
        case .files: "Open lead files"
        case .journey: "Open lead journey"
        case .unavailable: "Open unavailable lead"
        case .people: "Open people and permissions"
        case .email: "Open Email Beta"
        case .settings: "Open account settings"
        case .appearance: "Open appearance settings"
        case .followUpPreferences: "Open follow-up preferences"
        case .about: "Open about SalesDrone"
        case .insights: "Open workspace insights"
        case .assistant: "Open lead assistant"
        case .hygiene: "Open lead hygiene"
        case .team: "Open team activity"
        case .imports: "Open workspace imports"
        case .report: "Open lead export"
        case .archives: "Open archived leads"
        case .admin: "Open workspace administration"
        }
    }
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
    @Published var showingNavigation = false

    func select(_ destination: AppTab) { tab = destination }
    func push(_ route: AppRoute) { paths[tab, default: []].append(route) }
    func present(_ item: AppSheet) { sheet = item }
    func popToRoot() { paths[tab] = [] }

    var tabSelection: Binding<AppTab> {
        Binding(get: { self.tab }, set: { selected in
            if self.tab != selected { MobileTelemetry.action(selected.selectionAction) }
            self.tab = selected
        })
    }

    func path(for tab: AppTab) -> Binding<[AppRoute]> {
        Binding(get: { self.paths[tab] ?? [] }, set: { path in
            let previousDepth = self.paths[tab]?.count ?? 0
            if path.count > previousDepth, let destination = path.last {
                MobileTelemetry.action(destination.selectionAction)
            } else if path.count < previousDepth {
                MobileTelemetry.action("Navigate back")
            }
            self.paths[tab] = path
        })
    }
}
