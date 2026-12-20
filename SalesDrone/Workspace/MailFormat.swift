import UIKit

/// Only these marks are serialized. Pasted attributes, images and arbitrary HTML are never sent.
enum MailFormat: String, CaseIterable {
    case bold = "Bold"
    case italic = "Italic"
    case underline = "Underline"
    case bullet = "Bulleted list"
    case number = "Numbered list"
    case quote = "Quote"
    case heading = "Heading"

    var symbol: String {
        switch self {
        case .bold: "bold"
        case .italic: "italic"
        case .underline: "underline"
        case .bullet: "list.bullet"
        case .number: "list.number"
        case .quote: "text.quote"
        case .heading: "textformat.size.larger"
        }
    }

    static let block = NSAttributedString.Key("SalesDroneMailParagraph")

    static func link(_ input: String) -> URL? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parts = URLComponents(string: value), parts.user == nil, parts.password == nil,
            let scheme = parts.scheme?.lowercased(), let url = parts.url
        else { return nil }
        if scheme == "mailto" { return parts.path.isEmpty ? nil : url }
        return ["http", "https"].contains(scheme) && !(parts.host ?? "").isEmpty ? url : nil
    }

    static func escaped(_ value: String) -> String {
        value.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    static func html(_ draft: NSAttributedString) -> String? {
        let text = draft.string as NSString
        var output = ""
        var activeList = ""
        var formatted = false
        var start = 0
        while start < text.length {
            var end = 0
            var contents = 0
            text.getParagraphStart(nil, end: &end, contentsEnd: &contents, for: NSRange(location: start, length: 0))
            let range = NSRange(location: start, length: contents - start)
            let style = draft.attribute(block, at: start, effectiveRange: nil) as? String
            let list = style == "ul" || style == "ol" ? style! : ""
            if list != activeList {
                if !activeList.isEmpty { output += "</\(activeList)>" }
                if !list.isEmpty { output += "<\(list)>" }
                activeList = list
            }
            let tag = !list.isEmpty ? "li" : style == "h2" ? "h2" : style == "blockquote" ? "blockquote" : "p"
            if tag != "p" { formatted = true }
            output += "<\(tag)>"
            if range.length == 0 { output += "<br>" }
            draft.enumerateAttributes(in: range) { attributes, run, _ in
                var content = escaped(text.substring(with: run))
                let traits = (attributes[.font] as? UIFont)?.fontDescriptor.symbolicTraits ?? []
                if traits.contains(.traitBold) { content = "<strong>\(content)</strong>" }
                if traits.contains(.traitItalic) { content = "<em>\(content)</em>" }
                if (attributes[.underlineStyle] as? Int ?? 0) != 0 { content = "<u>\(content)</u>" }
                if let raw = attributes[.link], let url = link(String(describing: raw)) {
                    content = "<a href=\"\(escaped(url.absoluteString))\">\(content)</a>"
                }
                if content.hasPrefix("<") { formatted = true }
                output += content
            }
            output += "</\(tag)>"
            start = end
        }
        if !activeList.isEmpty { output += "</\(activeList)>" }
        return formatted ? output : nil
    }

    func apply(to text: UITextView) {
        let selection = text.selectedRange
        let storage = text.textStorage
        var range = selection
        let paragraph = self == .bullet || self == .number || self == .quote || self == .heading
        if paragraph { range = (storage.string as NSString).paragraphRange(for: selection) }
        let initial = range.length == 0 ? text.typingAttributes : storage.attributes(at: range.location, effectiveRange: nil)
        func changed(_ source: [NSAttributedString.Key: Any]) -> [NSAttributedString.Key: Any] {
            var values = source
            let base = UIFont.preferredFont(forTextStyle: .body)
            let font = values[.font] as? UIFont ?? base
            var traits = font.fontDescriptor.symbolicTraits
            switch self {
            case .bold, .italic:
                let flag: UIFontDescriptor.SymbolicTraits = self == .bold ? .traitBold : .traitItalic
                if (initial[.font] as? UIFont)?.fontDescriptor.symbolicTraits.contains(flag) == true {
                    traits.remove(flag)
                } else {
                    traits.insert(flag)
                }
                if let descriptor = font.fontDescriptor.withSymbolicTraits(traits) {
                    values[.font] = UIFont(descriptor: descriptor, size: 0)
                }
            case .underline:
                values[.underlineStyle] = (initial[.underlineStyle] as? Int ?? 0) == 0 ? NSUnderlineStyle.single.rawValue : 0
            default:
                let tag = self == .bullet ? "ul" : self == .number ? "ol" : self == .heading ? "h2" : "blockquote"
                let removing = initial[Self.block] as? String == tag
                values[Self.block] = removing ? nil : tag
                let style = NSMutableParagraphStyle()
                if !removing && tag != "h2" {
                    style.headIndent = 18
                    style.firstLineHeadIndent = 18
                }
                values[.paragraphStyle] = style
                if tag == "h2" || initial[Self.block] as? String == "h2" {
                    values[.font] = !removing && tag == "h2" ? UIFont.preferredFont(forTextStyle: .title2) : base
                }
            }
            return values
        }
        if range.length == 0 {
            text.typingAttributes = changed(initial)
        } else {
            storage.beginEditing()
            storage.enumerateAttributes(in: range) { attributes, run, _ in
                storage.setAttributes(changed(attributes), range: run)
            }
            storage.endEditing()
            text.selectedRange = selection
        }
    }
}
