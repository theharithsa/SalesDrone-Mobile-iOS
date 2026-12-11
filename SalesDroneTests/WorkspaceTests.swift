import XCTest
@testable import SalesDrone

final class WorkspaceTests: XCTestCase {
    func testExcelRoundTripPreservesPhoneUnicodeLiteralFormulaAndEmptyCells() throws {
        let table = [
            ["Name", "Phone", "Notes"],
            ["Renée & Co.", "+1 202 555 0100", "=SUM(1,2)"],
            ["築地", "001000", "Line one\nLine two"],
            ["", "", "<check>"]
        ]
        let book = try ExcelWorkbook(data: ExcelWorkbook.write(table))
        XCTAssertEqual(book.sheets.map(\.name), ["Leads"])
        XCTAssertEqual(try book.read(XCTUnwrap(book.sheets.first)), table)
    }

    func testIndependentSharedStringWorkbookUsesSelectedSheetAndMappedHeader() throws {
        // XlsxWriter fixture contains shared strings, rich text, sparse cells, and a numeric Excel date.
        let bundle = Bundle(for: Self.self)
        let url = try XCTUnwrap(bundle.url(forResource: "Shared-string enquiries", withExtension: "xlsx")
            ?? bundle.url(forResource: "Shared-string enquiries", withExtension: "xlsx", subdirectory: "Fixtures"))
        let book = try ExcelWorkbook(data: Data(contentsOf: url))
        XCTAssertEqual(book.sheets.map(\.name), ["Read me", "Enquiries"])
        let table = try book.read(book.sheets[1])
        var mapping = CSVInput.defaultMapping(table[1])
        mapping[1] = "phone"
        let leads = try CSVInput.map(table, header: 1, mapping: mapping, date1904: book.date1904)
        XCTAssertEqual(leads.count, 2)
        XCTAssertEqual(leads[0]["name"], "Riley Example")
        XCTAssertEqual(leads[0]["phone"], "001234567890")
        XCTAssertEqual(leads[0]["enquiryDate"], "2026-02-10")
        XCTAssertEqual(leads[0]["company"], "Paper & Pen")
        XCTAssertEqual(leads[1]["company"], "Studio North")
        XCTAssertEqual(leads[0]["sourceRow"], "3")
    }

    func testCSVSupportsQuotesNewlinesAndMappingValidation() throws {
        let csv = "Name,Company,Contact\r\nRiley,\"Paper, \"\"Ink\"\"\nStudio\",0070000\r\n"
        let table = try CSVInput.table(csv)
        let mapped = try CSVInput.map(table, header: 0, mapping: [0: "name", 1: "company", 2: "phone"], date1904: false)
        XCTAssertEqual(mapped[0]["company"], "Paper, \"Ink\"\nStudio")
        XCTAssertEqual(mapped[0]["phone"], "0070000")
        XCTAssertThrowsError(try CSVInput.map(table, header: 0, mapping: [0: "phone", 2: "phone"], date1904: false))
        XCTAssertThrowsError(try CSVInput.table("Name,Phone\n\"Missing quote"))
        XCTAssertThrowsError(try ExcelWorkbook(data: Data("Invalid workbook".utf8)))
    }

    func testImportReviewDefaultsAndVersionedDecisionPayload() throws {
        let json = """
        {"index":3,"classification":"Update","mapped":["name","stage","company","phone"],"changes":[
          {"key":"company","current":"A","incoming":"B","conflict":true},
          {"key":"phone","current":"","incoming":"0012000","conflict":false}],
          "commentChanges":[{"key":"discussion","sourceColumn":"Discussion","current":null,"incoming":"Call Friday","conflict":false}]}
        """
        let row = try JSONDecoder().decode(ImportRecord.self, from: Data(json.utf8))
        XCTAssertEqual(Set(row.optionalFields), ["company","phone"])
        XCTAssertTrue(row.canAccept)
        var draft = ImportSelection(row)
        XCTAssertEqual(draft.incoming, ["phone","comment:discussion"])
        draft.clear = ["phone"]
        draft.incoming.insert("company")
        let patch = draft.decision(action: "accept", version: 9)
        XCTAssertEqual(patch.expectedVersion, 9)
        XCTAssertEqual(patch.incomingFields, ["comment:discussion","company"])
        XCTAssertEqual(patch.clearFields, ["phone"])
        draft.target = "  candidate-1  "
        XCTAssertEqual(draft.decision(action: "match", version: 10), RowDecision(expectedVersion: 10, action: "match", leadId: "candidate-1"))
        XCTAssertEqual(draft.decision(action: "skip", version: 10), RowDecision(expectedVersion: 10, action: "skip"))
    }

    func testImportConflictCreateAndRestrictedRows() throws {
        func record(_ json: String) throws -> ImportRecord {
            try JSONDecoder().decode(ImportRecord.self, from: Data(json.utf8))
        }
        XCTAssertTrue(try record(#"{"index":0,"classification":"Conflict"}"#).canCreate)
        XCTAssertFalse(try record(#"{"index":0,"classification":"Conflict","suppliedLeadId":"lead-A"}"#).canCreate)
        let restricted = try record(#"{"index":0,"classification":"Restricted","reason":"Access changed"}"#)
        XCTAssertFalse(restricted.canCreate)
        XCTAssertFalse(restricted.canAccept)
    }
}
