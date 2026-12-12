import XCTest
@testable import SalesDrone

final class LeadPhoneTests: XCTestCase {
    func testDialURLPreservesInternationalPrefixAndLocalLeadingZero() {
        XCTAssertEqual(LeadPhone.dialURL(for: " +1 (202) 555-0117 ")?.absoluteString, "tel:+12025550117")
        XCTAssertEqual(LeadPhone.dialURL(for: "020 7946 0958")?.absoluteString, "tel:02079460958")
        XCTAssertEqual(LeadPhone.dialURL(for: "+91\u{00a0}55500.12345")?.absoluteString, "tel:+915550012345")
    }

    func testAmbiguousValuesAndDialCommandsAreNotCallable() {
        for value in ["", "55501", "+1234567890123456", "202+5550117", "02079460958 ext 123",
                      "2025550117;2", "2025550117,2", "*21*2025550117#", "tel:+12025550117",
                      "02079460958/02079460959", "2025550\n1202555"] {
            XCTAssertNil(LeadPhone.dialURL(for: value), value)
        }
    }
}
