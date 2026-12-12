import Foundation

struct RepPhoneContact: Identifiable, Equatable {
    let id: String
    let label: String
    let value: String
    let dialValue: String?
}

extension RepLead {
    func phoneContacts(fields: RepFields?) -> [RepPhoneContact] {
        let hidden = Set(fields?.hiddenFields ?? [])
        let headers = Set(fields?.headerFields ?? [])
        let mayDial = canContact && !archived && archivedAt == nil
        var contacts: [RepPhoneContact] = []

        if !hidden.contains("phone") {
            let primary = phone.trimmingCharacters(in: .whitespacesAndNewlines)
            contacts.append(RepPhoneContact(id: "phone", label: fields?.labels?["phone"] ?? "Phone number",
                                            value: primary.isEmpty ? originalPhone ?? "" : primary,
                                            dialValue: mayDial ? primaryDialValue(primary) : nil))
        }

        for field in fields?.customFields ?? [] where !field.deleted && !hidden.contains(field.id) {
            guard let value = customFields[field.id]?.phoneText, !value.isEmpty else { continue }
            let validDial = LeadPhone.dialURL(for: value) != nil
            if field.type != "phone" {
                guard headers.contains(field.id), ["text", "textarea", "number", "select"].contains(field.type) else { continue }
                let phoneLabel = field.label.range(of: #"\b(?:phone|mobile|telephone|tel|whatsapp)\b"#,
                                                   options: [.regularExpression, .caseInsensitive]) != nil
                guard phoneLabel || (value.hasPrefix("+") && validDial) else { continue }
            }
            contacts.append(RepPhoneContact(id: field.id, label: field.label, value: value,
                                            dialValue: mayDial && validDial ? value : nil))
        }
        return contacts
    }

    private func primaryDialValue(_ primary: String) -> String? {
        guard LeadPhone.dialURL(for: primary) != nil else { return nil }
        guard !primary.hasPrefix("+"), let countryCode, let phoneNormalized else { return primary }
        let digits = primary.filter(\.isNumber)
        let nationalNumber = digits.hasPrefix("0") ? String(digits.dropFirst()) : digits
        guard phoneNormalized == countryCode + nationalNumber,
              LeadPhone.dialURL(for: phoneNormalized) != nil else { return primary }
        return phoneNormalized
    }
}

private extension RepFieldValue {
    var phoneText: String? {
        switch self {
        case .text(let value):
            return value.trimmingCharacters(in: .whitespacesAndNewlines)
        case .number(let value):
            guard (0..<1e15).contains(value), let integer = Int64(exactly: value) else { return nil }
            return String(integer)
        case .flag, .selections, .empty:
            return nil
        }
    }
}
