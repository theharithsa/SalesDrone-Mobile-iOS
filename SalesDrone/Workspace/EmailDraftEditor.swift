import Dynatrace
import SwiftUI

@MainActor final class EmailDraft: NSObject, ObservableObject, UITextViewDelegate {
    @Published private(set) var body = ""
    @Published private(set) var html: String?
    let editor = UITextView()
    private var linkRange: NSRange?

    override init() {
        super.init()
        editor.delegate = self
        editor.font = .preferredFont(forTextStyle: .body)
        editor.backgroundColor = .clear
        editor.adjustsFontForContentSizeCategory = true
        editor.accessibilityLabel = "Message"
        editor.accessibilityIdentifier = "mail.message"
        editor.allowsEditingTextAttributes = false
        editor.alwaysBounceVertical = true
    }

    var canSend: Bool {
        !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && body.utf16.count <= 16_000
            && (html?.utf16.count ?? 0) <= 48_000
    }

    func payload(lead: String, subject: String, reply: CRMValue?) -> CRMValue {
        var data: [String: CRMValue] = ["body": .text(body)]
        if let html { data["html"] = .text(html) }
        if let reply {
            data["expectedVersion"] = reply["version"]
        } else {
            data["leadId"] = .text(lead)
            data["subject"] = .text(subject)
        }
        return .object(data)
    }

    func textViewDidBeginEditing(_ textView: UITextView) { MobileTelemetry.action("Focus email message") }
    func textViewDidChange(_ textView: UITextView) {
        body = textView.text
        html = MailFormat.html(textView.attributedText)
    }
    func apply(_ format: MailFormat) {
        editor.becomeFirstResponder()
        format.apply(to: editor)
        textViewDidChange(editor)
    }

    func editLink() -> String {
        let selection = editor.selectedRange
        linkRange = selection
        guard selection.location < editor.textStorage.length else { return "" }
        var range = NSRange()
        guard let value = editor.textStorage.attribute(.link, at: selection.location, effectiveRange: &range) else { return "" }
        linkRange = range
        return String(describing: value)
    }

    func setLink(_ link: URL?) {
        guard let range = linkRange, NSMaxRange(range) <= editor.textStorage.length else { return }
        if let link {
            if range.length == 0 {
                let item = NSAttributedString(
                    string: link.absoluteString, attributes: [.link: link, .font: UIFont.preferredFont(forTextStyle: .body)])
                editor.textStorage.insert(item, at: range.location)
                editor.selectedRange = NSRange(location: range.location + item.length, length: 0)
            } else {
                editor.textStorage.addAttribute(.link, value: link, range: range)
            }
        } else {
            editor.textStorage.removeAttribute(.link, range: range)
        }
        linkRange = nil
        textViewDidChange(editor)
    }
}

/// TextKit retains the selection while SwiftUI displays a link editor on iOS 16 and later.
private struct MessageInput: UIViewRepresentable {
    let draft: EmailDraft
    func makeUIView(context: Context) -> UITextView { draft.editor }
    func updateUIView(_ uiView: UITextView, context: Context) {}
}

struct EmailDraftEditor: View {
    @ObservedObject var draft: EmailDraft
    @State private var link = ""
    @State private var editingLink = false
    @State private var hadLink = false

    var body: some View {
        Section("Message") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(MailFormat.allCases, id: \.self) { format in
                        Button {
                            MobileTelemetry.action("Format email text")
                            draft.apply(format)
                        } label: {
                            Image(systemName: format.symbol).frame(width: 44, height: 44)
                        }.accessibilityLabel(format.rawValue)
                            .withCustomInstrumentationConfig(.useControlName("Format email text"), .doNotReportStateVariable)
                    }
                    Button {
                        MobileTelemetry.action("Edit email link")
                        link = draft.editLink()
                        hadLink = !link.isEmpty
                        editingLink = true
                    } label: {
                        Image(systemName: "link").frame(width: 44, height: 44)
                    }.accessibilityLabel("Insert or edit link")
                        .withCustomInstrumentationConfig(.useControlName("Edit email link"), .doNotReportStateVariable)
                }.buttonStyle(.borderless)
            }
            MessageInput(draft: draft).frame(height: 176)
            if let html = draft.html, let content = FormattedMessage.render(html) {
                TrackedDisclosure("Preview formatted email", title: Text("Preview message")) {
                    Text(content)
                }
            }
            if draft.body.utf16.count > 16_000 || (draft.html?.utf16.count ?? 0) > 48_000 {
                Text("Shorten the message or remove some formatting before sending.").foregroundStyle(.red)
            }
        }
        .alert("Link address", isPresented: $editingLink) {
            TextField("https://", text: $link).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                .trackInputFocus("Focus email link")
            Button("Apply link") {
                MobileTelemetry.action("Apply email link")
                if let url = MailFormat.link(link) { draft.setLink(url) }
            }.disabled(MailFormat.link(link) == nil)
                .withCustomInstrumentationConfig(.useControlName("Apply email link"), .doNotReportStateVariable)
            if hadLink {
                Button("Remove link", role: .destructive) {
                    MobileTelemetry.action("Remove email link")
                    draft.setLink(nil)
                }.withCustomInstrumentationConfig(.useControlName("Remove email link"), .doNotReportStateVariable)
            }
            Button("Cancel", role: .cancel) {
                MobileTelemetry.action("Cancel email link")
            }.withCustomInstrumentationConfig(.useControlName("Cancel email link"), .doNotReportStateVariable)
        } message: {
            Text("Enter an https://, http:// or mailto: address.")
        }
    }
}
