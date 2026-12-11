import SwiftUI

/// Track activation once when the field gains focus, including keyboard and accessibility focus changes.
private struct InputFocusAction: ViewModifier {
    let name: StaticString
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content.focused($focused)
            .onValueChange(of: focused) { if $0 { MobileTelemetry.action(name) } }
    }
}

private struct SearchActivationAction: ViewModifier {
    let name: StaticString
    @Environment(\.isSearching) private var searching

    func body(content: Content) -> some View {
        content.onValueChange(of: searching) { if $0 { MobileTelemetry.action(name) } }
    }
}

extension View {
    func trackInputFocus(_ name: StaticString) -> some View {
        modifier(InputFocusAction(name: name))
    }

    /// Apply inside the searchable view's environment.
    func trackSearchActivation(_ name: StaticString) -> some View {
        modifier(SearchActivationAction(name: name))
    }
}

/// SwiftUI's DisclosureGroup has no instrumented activation callback. Observe its native binding so
/// touch, keyboard and VoiceOver all follow the same path and the row retains its system behavior.
struct TrackedDisclosure<Content: View, Heading: View>: View {
    let action: StaticString
    @ViewBuilder let content: () -> Content
    @ViewBuilder let label: () -> Heading
    @State private var expanded = false

    init(_ action: StaticString, @ViewBuilder content: @escaping () -> Content, @ViewBuilder label: @escaping () -> Heading) {
        self.action = action
        self.content = content
        self.label = label
    }

    init(_ action: StaticString, title: Text, @ViewBuilder content: @escaping () -> Content) where Heading == Text {
        self.init(action, content: content, label: { title })
    }

    var body: some View {
        DisclosureGroup(isExpanded: $expanded, content: content, label: label)
            .onValueChange(of: expanded) { _ in MobileTelemetry.action(action) }
    }
}

extension Binding where Value: Equatable {
    /// Only a write through the control's binding represents a selection. Loading or resetting a
    /// model updates the original binding independently. Forward the transaction to retain animation.
    @MainActor
    func trackingSelection(_ name: StaticString) -> Binding<Value> {
        Binding(get: { wrappedValue }, set: { newValue, transaction in
            let changed = wrappedValue != newValue
            self.transaction(transaction).wrappedValue = newValue
            if changed { MobileTelemetry.action(name) }
        })
    }
}

private struct DestinationAction: ViewModifier {
    let name: StaticString
    @State private var reported = false

    func body(content: Content) -> some View {
        content.onAppear {
            guard !reported else { return }
            reported = true
            MobileTelemetry.action(name)
        }
    }
}

extension View {
    func trackDestination(_ name: StaticString) -> some View {
        modifier(DestinationAction(name: name))
    }
}
