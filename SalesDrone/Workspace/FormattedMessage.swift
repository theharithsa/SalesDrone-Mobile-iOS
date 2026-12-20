import Dynatrace
import SwiftUI

/// Translate the service's sanitized subset into native text. No browser, image loading or HTML importer.
final class FormattedMessage: NSObject, XMLParserDelegate {
    private var text = AttributedString()
    private var stack: [String] = []
    private var link: URL?
    private var numbers: [Int] = []
    private var lineBreak = false

    static func render(_ html: String) -> AttributedString? {
        guard !html.isEmpty, html.utf16.count <= 48_000, !html.contains("<!"), !html.contains("<?") else { return nil }
        let markup = html.replacingOccurrences(of: "<br>", with: "<br/>")
            .replacingOccurrences(of: "<hr>", with: "<hr/>")
            .replacingOccurrences(of: "&nbsp;", with: "&#160;")
        let parser = XMLParser(data: Data("<content>\(markup)</content>".utf8))
        parser.shouldResolveExternalEntities = false
        let renderer = FormattedMessage()
        parser.delegate = renderer
        guard parser.parse(), !renderer.text.characters.isEmpty else { return nil }
        return renderer.text
    }

    private static let blocks: Set<String> = ["p", "div", "li", "blockquote", "pre", "tr", "h1", "h2", "h3", "h4", "h5", "h6"]

    func parser(
        _ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
        attributes: [String: String] = [:]
    ) {
        guard stack.count < 32 else {
            parser.abortParsing()
            return
        }
        stack.append(name)
        if Self.blocks.contains(name) { lineBreak = true }
        switch name {
        case "br", "hr": append("\n")
        case "blockquote": append("│ ")
        case "ol": numbers.append(1)
        case "ul": numbers.append(0)
        case "li":
            if let next = numbers.last, next > 0 {
                append("\(next). ")
                numbers[numbers.count - 1] += 1
            } else {
                append("• ")
            }
        case "a": link = MailFormat.link(attributes["href"] ?? "")
        default: break
        }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        if Self.blocks.contains(name) { lineBreak = true }
        if name == "a" { link = nil }
        if name == "ol" || name == "ul" { _ = numbers.popLast() }
        if name == "td" || name == "th" { append("  ") }
        _ = stack.popLast()
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { append(string) }

    private func append(_ string: String) {
        if lineBreak && !text.characters.isEmpty { text += AttributedString("\n") }
        lineBreak = false
        var run = AttributedString(string)
        var font: Font = stack.contains(where: { ["h1", "h2", "h3", "h4", "h5", "h6"].contains($0) }) ? .title3.bold() : .body
        if stack.contains("strong") || stack.contains("b") { font = font.bold() }
        if stack.contains("em") || stack.contains("i") { font = font.italic() }
        if stack.contains("u") { run.underlineStyle = .single }
        if stack.contains("s") || stack.contains("del") || stack.contains("strike") { run.strikethroughStyle = .single }
        if stack.contains("code") || stack.contains("pre") { font = font.monospaced() }
        if stack.contains("blockquote") { run.foregroundColor = .secondary }
        run.font = font
        run.link = link
        text += run
    }

    static func splitReply(_ body: String) -> (String, String?) {
        let lines = body.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        let stripped = lines.map { $0.trimmingCharacters(in: .whitespaces) }
        let lastPlain = stripped.lastIndex(where: { !$0.isEmpty && !$0.hasPrefix(">") }) ?? 0
        for index in lines.indices.dropFirst() {
            let line = stripped[index]
            if line.range(of: #"(?i)^-{2,}\s*original message\s*-{2,}$"#, options: .regularExpression) != nil
                || (line.hasPrefix(">") && index > lastPlain)
                || (line.hasPrefix("On ") && stripped[index...].prefix(3).contains(where: { $0.hasSuffix("wrote:") })
                    && stripped[index...].prefix(6).contains(where: { $0.hasPrefix(">") }))
            {
                return (lines[..<index].joined(separator: "\n"), lines[index...].joined(separator: "\n"))
            }
        }
        return (body, nil)
    }
}

struct MailMessageRow: View {
    let message: CRMValue
    @State private var plain = false
    @State private var formatted: AttributedString?

    var body: some View {
        let inbound = message["direction"].string == "inbound"
        let body = message["body"].string
        let parts = inbound ? FormattedMessage.splitReply(body) : (body, nil)
        VStack(alignment: .leading, spacing: 8) {
            Text(inbound ? "Received" : "Sent").font(.caption)
            if let date = workspaceDate(message["createdAt"].string) { Text(date.formatted()).font(.caption) }
            if let formatted, !plain {
                Text(formatted).textSelection(.enabled)
            } else {
                Text(verbatim: parts.0).textSelection(.enabled)
                if let quote = parts.1 {
                    TrackedDisclosure("Expand quoted email", title: Text("Quoted text")) {
                        Text(verbatim: quote).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                }
            }
            if formatted != nil {
                Button(plain ? "Show formatted message" : "Show plain text") {
                    MobileTelemetry.action("Switch email presentation")
                    plain.toggle()
                }.buttonStyle(.borderless).withCustomInstrumentationConfig(
                    .useControlName("Switch email presentation"), .doNotReportStateVariable)
            }
            if message["attachments"].enabled { Label("Attachments present", systemImage: "paperclip") }
            if message["truncated"].enabled { Text("Message shortened") }
            Text(message["state"].string).foregroundStyle(.secondary)
        }.task(id: message["html"]) { formatted = FormattedMessage.render(message["html"].string) }
    }
}
