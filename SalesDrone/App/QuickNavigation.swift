import Dynatrace
import SwiftUI

struct QuickNavigationButton: View {
    @EnvironmentObject private var navigation: AppNavigation
    var body: some View {
        Button {
            MobileTelemetry.action("Open quick navigation")
            navigation.showingNavigation = true
        } label: {
            Label("Quick navigation", systemImage: "command")
        }.withCustomInstrumentationConfig(.useControlName("Open quick navigation"), .doNotReportStateVariable)
    }
}

struct QuickNavigation: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var navigation: AppNavigation
    @State private var query = ""

    struct Destination: Identifiable {
        let title: String
        let symbol: String
        var tab: AppTab = .workspace
        var route: AppRoute?
        var id: String { title }
    }

    @MainActor static func destinations(for session: AppSession) -> [Destination] {
        guard session.mode != .signedOut else { return [] }
        var destinations = AppTab.allCases.map { Destination(title: $0.item.title, symbol: $0.item.symbol, tab: $0) }
        if session.can("leads:read") {
            destinations.append(.init(title: "Companies", symbol: "building.2", tab: .leads, route: .companies))
        }
        let workspace: [Destination] = [
            .init(title: "Workspace insights", symbol: "chart.bar", route: .insights),
            .init(title: "Lead Assistant", symbol: "text.bubble", route: .assistant),
            .init(title: "Lead hygiene", symbol: "checkmark.seal", route: .hygiene),
            .init(title: "Team activity", symbol: "person.2", route: .team),
            .init(title: "Email Beta", symbol: "envelope", route: .email),
            .init(title: "Imports", symbol: "tray.and.arrow.down", route: .imports),
            .init(title: "Lead reports", symbol: "doc.text", route: .report),
            .init(title: "Archives", symbol: "archivebox", route: .archives),
            .init(title: "People and permissions", symbol: "person.badge.key", route: .people),
            .init(title: "Workspace settings", symbol: "gearshape", route: .admin),
        ]
        destinations += workspace.filter { item in
            guard let route = item.route else { return false }
            return workspaceAccess(route, session)
        }
        destinations.append(.init(title: "Account settings", symbol: "person.crop.circle", route: .settings))
        return destinations
    }

    var body: some View {
        NavigationStack {
            List(Self.destinations(for: session).filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) }) {
                item in
                Button {
                    MobileTelemetry.action("Choose quick destination")
                    if let route = item.route {
                        MobileTelemetry.action(route.selectionAction)
                    } else {
                        MobileTelemetry.action(item.tab.selectionAction)
                    }
                    navigation.showingNavigation = false
                    navigation.paths[item.tab] = item.route.map { [$0] } ?? []
                    navigation.select(item.tab)
                } label: {
                    Label(item.title, systemImage: item.symbol).foregroundStyle(.primary)
                }.withCustomInstrumentationConfig(.useControlName("Choose quick destination"), .doNotReportStateVariable)
            }.navigationTitle("Quick navigation").navigationBarTitleDisplayMode(.inline)
                .trackSearchActivation("Find quick destination")
                .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Find a screen")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") {
                            MobileTelemetry.action("Close quick navigation")
                            navigation.showingNavigation = false
                        }.withCustomInstrumentationConfig(.useControlName("Close quick navigation"), .doNotReportStateVariable)
                    }
                }
        }
    }
}
