import Foundation

enum LeadPhone {
    private static let formatting = CharacterSet.whitespaces.union(CharacterSet(charactersIn: "().-"))

    static func dialURL(for value: String) -> URL? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let international = trimmed.hasPrefix("+")
        let number = international ? String(trimmed.dropFirst()) : trimmed
        let digits = number.components(separatedBy: formatting).joined()
        guard (7...15).contains(digits.utf8.count),
              digits.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        return URL(string: "tel:" + (international ? "+" : "") + digits)
    }
}
