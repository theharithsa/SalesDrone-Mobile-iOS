import XCTest
@testable import SalesDrone

final class LeadPhoneContactTests: XCTestCase {
    func testListAndDetailContactsUseWorkspaceConfiguration() throws {
        let payload = """
        {"id":"lead","name":"Taylor","stage":"New","version":1,
         "phone":"020 7946 0958","countryCode":"+44","phoneNormalized":"+442079460958",
         "customFields":{"cf_work":"+1 (202) 555-0100","cf_mobile":2025550101,
         "cf_other":"+61 2 5550 0102","cf_order":12345678,"cf_unconfigured":"+12025550103",
         "cf_hidden":"+12025550104","cf_deleted":"+12025550105","cf_flags":["a","b"],
         "cf_date":"2026-12-12","cf_bool":true,"cf_blank":null}}
        """
        let decoder = JSONDecoder()
        let detail = try decoder.decode(RepLead.self, from: Data(payload.utf8))
        let page = try decoder.decode(RepPage<RepLead>.self, from: Data("{\"items\":[\(payload)]}".utf8))
        let lead = try XCTUnwrap(page.items.first)
        XCTAssertEqual(lead, detail)
        XCTAssertEqual(try decoder.decode(RepLead.self, from: JSONEncoder().encode(lead)), detail)

        func field(_ id: String, _ label: String, _ type: String, deleted: Bool = false) -> RepCustomField {
            .init(id: id, label: label, type: type, options: [], required: false, deleted: deleted)
        }
        let fields = RepFields(values: [:], labels: ["phone": "Main line"], hiddenFields: ["cf_hidden"],
                               customFields: [
                                   field("cf_work", "Office", "phone"), field("cf_mobile", "Mobile (work)", "number"),
                                   field("cf_other", "Alternate", "text"), field("cf_order", "Order number", "number"),
                                   field("cf_hidden", "Hidden", "phone"), field("cf_deleted", "Former", "phone", deleted: true),
                                   field("cf_flags", "Mobile", "multiSelect"), field("cf_date", "Mobile since", "date")
                               ],
                               headerFields: ["cf_mobile", "cf_other", "cf_order", "cf_flags", "cf_date"])
        let contacts = lead.phoneContacts(fields: fields)
        XCTAssertEqual(contacts.map(\.id), ["phone", "cf_work", "cf_mobile", "cf_other"])
        XCTAssertEqual(contacts.map(\.label), ["Main line", "Office", "Mobile (work)", "Alternate"])
        XCTAssertEqual(contacts.map(\.value), ["020 7946 0958", "+1 (202) 555-0100", "2025550101", "+61 2 5550 0102"])
        XCTAssertEqual(contacts.map(\.dialValue), ["+442079460958", "+1 (202) 555-0100", "2025550101", "+61 2 5550 0102"])
        XCTAssertEqual(lead.phoneContacts(fields: nil).map(\.id), ["phone"])
        let hidden = try decoder.decode(RepFields.self, from: Data(#"{"values":{},"hiddenFields":["phone"]}"#.utf8))
        XCTAssertTrue(lead.phoneContacts(fields: hidden).isEmpty)
    }

    func testContactRestrictionsAndUnverifiedImport() throws {
        var lead = RepLead(id: "lead", name: "Taylor", phone: "+1 (202) 555-0100")
        for restriction in [\RepLead.doNotContact, \.needsReview, \.archived] {
            var restricted = lead
            restricted[keyPath: restriction] = true
            let contact = try XCTUnwrap(restricted.phoneContacts(fields: nil).first)
            XCTAssertEqual(contact.value, lead.phone)
            XCTAssertNil(contact.dialValue)
        }
        lead.phone = ""
        lead.originalPhone = "+1 202 555 0199"
        let imported = try XCTUnwrap(lead.phoneContacts(fields: nil).first)
        XCTAssertEqual(imported.value, lead.originalPhone)
        XCTAssertNil(imported.dialValue)
        lead.originalPhone = nil
        let blank = try XCTUnwrap(lead.phoneContacts(fields: nil).first)
        XCTAssertEqual(blank.value, "")
        XCTAssertNil(blank.dialValue)
    }

    func testStaleNormalizedNumberCannotRedirectACall() throws {
        var lead = RepLead(id: "lead", name: "Taylor", phone: "020 7946 0958",
                           phoneNormalized: "+442079460111", countryCode: "+44")
        XCTAssertEqual(lead.phoneContacts(fields: nil).first?.dialValue, lead.phone)
        lead.phone = "confirm with office"
        XCTAssertNil(lead.phoneContacts(fields: nil).first?.dialValue)
        var edited = lead
        edited.phone = "020 7946 0222"
        let saved = RepLeadPatch(original: lead, edited: edited).applying(to: lead)
        XCTAssertNil(saved.phoneNormalized)
        XCTAssertEqual(saved.phoneContacts(fields: nil).first?.dialValue, edited.phone)
    }
}
