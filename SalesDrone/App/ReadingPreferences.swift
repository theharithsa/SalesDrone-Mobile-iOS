import Dynatrace
import SwiftUI

enum ReadingFont: String, CaseIterable, Codable {
    case standard, inter
    case sourceSans = "source-sans"
    case lora
    case openSans = "open-sans"
    case sourceSerif = "source-serif"
    case patrickHand = "patrick-hand"
    case caveat

    var label: String {
        switch self {
        case .standard: "Standard"
        case .inter: "Inter"
        case .sourceSans: "Source Sans 3"
        case .lora: "Lora"
        case .openSans: "Open Sans"
        case .sourceSerif: "Source Serif 4"
        case .patrickHand: "Patrick Hand"
        case .caveat: "Caveat"
        }
    }

    var design: Font.Design {
        switch self {
        case .sourceSerif, .lora: .serif
        case .patrickHand, .caveat: .rounded
        default: .default
        }
    }
}

struct ReadingPreferences: ViewModifier {
    let preferences: AccountPreferences
    @Environment(\.dynamicTypeSize) private var size

    // Use the nearest native text step. Never shrink an accessibility category.
    static func adjusted(_ size: DynamicTypeSize, scale: Int) -> DynamicTypeSize {
        let steps: [DynamicTypeSize] = [.xSmall, .small, .medium, .large, .xLarge, .xxLarge, .xxxLarge]
        guard let i = steps.firstIndex(of: size) else { return size }
        let delta = [85: -2, 90: -1, 110: 1, 125: 2][scale] ?? 0
        return steps[min(steps.count - 1, max(0, i + delta))]
    }

    func body(content: Content) -> some View {
        let design = (preferences.fontStyle ?? .standard).design
        let resized = content.dynamicTypeSize(Self.adjusted(size, scale: preferences.displayScale ?? 100))
        if #available(iOS 16.1, *) { resized.fontDesign(design) } else { resized.font(.system(.body, design: design)) }
    }
}

struct ReadingSettings: View {
    @Binding var draft: AccountPreferences
    var body: some View {
        Section {
            Picker(
                "Interface font",
                selection: Binding(
                    get: { draft.fontStyle ?? .standard }, set: { draft.fontStyle = $0 }
                ).trackingSelection("Change interface font")
            ) {
                ForEach(ReadingFont.allCases, id: \.self) { font in
                    Text(font.label).font(.system(.body, design: font.design)).tag(font)
                }
            }.withCustomInstrumentationConfig(.useControlName("Change interface font"), .doNotReportStateVariable)
            Picker(
                "Display scale",
                selection: Binding(
                    get: { draft.displayScale ?? 100 }, set: { draft.displayScale = $0 }
                ).trackingSelection("Change display scale")
            ) {
                ForEach([85, 90, 100, 110, 125], id: \.self) { Text("\($0)%").tag($0) }
            }.withCustomInstrumentationConfig(.useControlName("Change display scale"), .doNotReportStateVariable)
        } header: {
            Text("Reading")
        } footer: {
            Text(
                "These choices sync to the web. iPhone uses the corresponding system font style and Dynamic Type steps. Accessibility sizes take priority."
            )
        }
    }
}
