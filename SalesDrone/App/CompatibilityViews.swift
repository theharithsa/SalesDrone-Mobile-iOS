import SwiftUI

extension View {
    @ViewBuilder
    func onValueChange<Value: Equatable>(of value: Value, perform action: @escaping (Value) -> Void) -> some View {
        if #available(iOS 17, *) {
            onChange(of: value) { _, newValue in action(newValue) }
        } else {
            onChange(of: value, perform: action)
        }
    }
}

struct UnavailableStateView<Heading: View, Message: View, Actions: View>: View {
    private let heading: Heading
    private let message: Message
    private let actions: Actions

    init(@ViewBuilder _ heading: () -> Heading, @ViewBuilder description: () -> Message, @ViewBuilder actions: () -> Actions) {
        self.heading = heading()
        self.message = description()
        self.actions = actions()
    }

    init(_ title: LocalizedStringKey, systemImage: String, description: Text? = nil)
        where Heading == Label<Text, Image>, Message == Text?, Actions == EmptyView {
        self.init {
            Label(title, systemImage: systemImage)
        } description: {
            description
        } actions: {
            EmptyView()
        }
    }

    var body: some View {
        if #available(iOS 17, *) {
            ContentUnavailableView { heading } description: { message } actions: { actions }
        } else {
            VStack(spacing: 10) {
                heading.font(.headline)
                message.font(.subheadline).foregroundStyle(.secondary)
                actions.buttonStyle(.bordered)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding()
        }
    }
}
