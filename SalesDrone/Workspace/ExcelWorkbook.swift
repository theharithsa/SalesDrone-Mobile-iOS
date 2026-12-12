import Foundation
import UniformTypeIdentifiers
import ZIPFoundation

extension UTType {
    static let salesDroneWorkbook = UTType(filenameExtension: "xlsx") ?? UTType(importedAs: "org.openxmlformats.spreadsheetml.sheet")
}

enum WorkbookError: LocalizedError {
    case invalid, oversized, cellLimit
    var errorDescription: String? {
        switch self {
        case .invalid: return "This workbook could not be read. Choose a valid .xlsx file."
        case .oversized: return "Choose a worksheet with up to 5,000 data rows and 250 columns."
        case .cellLimit: return "A report value exceeds Excel’s limit of 32,767 characters per cell."
        }
    }
}

struct ImportedSheet: Identifiable {
    let name, path: String
    var id: String { path }
}

struct ExcelWorkbook {
    private let archive: Archive
    let sheets: [ImportedSheet]
    let date1904: Bool

    init(data: Data) throws {
        let archive = try Archive(data: data, accessMode: .read)
        let workbook = try Self.xml(archive, "xl/workbook.xml", limit: 1_000_000)
        let relations = try Self.xml(archive, "xl/_rels/workbook.xml.rels", limit: 1_000_000)
        var names: [(String, String)] = [], locations: [String: String] = [:], alternateEpoch = false
        try XMLStream.read(relations) { name, attributes in
            guard name == "Relationship", attributes["TargetMode"] != "External",
                  attributes["Type"]?.hasSuffix("/worksheet") == true,
                  let id = attributes["Id"], let target = attributes["Target"] else { return }
            let path = target.hasPrefix("/") ? String(target.dropFirst()) : "xl/" + target
            guard !path.split(separator: "/").contains(".."), !path.contains("\\") else { throw WorkbookError.invalid }
            locations[id] = path
        }
        try XMLStream.read(workbook) { name, attributes in
            if name == "workbookPr" { alternateEpoch = ["true", "1"].contains(attributes["date1904"] ?? "") }
            if name == "sheet", let title = attributes["name"], let id = attributes["r:id"] ?? attributes.first(where: { $0.key.hasSuffix(":id") })?.value {
                names.append((title, id))
            }
        }
        let sheets = names.compactMap { name, id in locations[id].map { ImportedSheet(name: name, path: $0) } }
        guard !sheets.isEmpty else { throw WorkbookError.invalid }
        self.archive = archive; self.sheets = sheets; self.date1904 = alternateEpoch
    }

    private static func xml(_ archive: Archive, _ path: String, limit: Int) throws -> Data {
        guard let entry = archive[path], entry.type == .file else { throw WorkbookError.invalid }
        guard entry.uncompressedSize <= UInt64(limit) else { throw WorkbookError.oversized }
        var data = Data()
        let checksum = try archive.extract(entry) { chunk in
            guard data.count + chunk.count <= limit else { throw WorkbookError.oversized }
            data.append(chunk)
        }
        guard checksum == entry.checksum else { throw WorkbookError.invalid }
        return data
    }

    func read(_ sheet: ImportedSheet) throws -> [[String]] {
        guard sheets.contains(where: { $0.id == sheet.id }) else { throw WorkbookError.invalid }
        var shared: [String] = []
        if archive["xl/sharedStrings.xml"] != nil {
            var text = "", inText = false, phonetic = false
            try XMLStream.read(Self.xml(archive, "xl/sharedStrings.xml", limit: 12_000_000)) { name, _ in
                if name == "si" { text = "" }
                if name == "rPh" { phonetic = true }
                if name == "t" { inText = !phonetic }
            } end: { name in
                if name == "si" { shared.append(text) }
                if name == "rPh" { phonetic = false }
                if name == "t" { inText = false }
            } text: { if inText { text += $0 } }
        }
        var table: [[String]] = [], row: [String] = [], cell = "", cellType = "", column = 0
        var collecting = false, insideCell = false, phonetic = false, sheetData = false
        try XMLStream.read(Self.xml(archive, sheet.path, limit: 24_000_000)) { name, attributes in
            if name == "sheetData" { sheetData = true }
            guard sheetData else { return }
            switch name {
            case "row":
                if let number = attributes["r"].flatMap(Int.init) {
                    guard number >= table.count + 1, number <= 5001 else { throw WorkbookError.oversized }
                    while table.count < number - 1 { table.append([]) }
                }
                guard table.count < 5001 else { throw WorkbookError.oversized }
                row = []
            case "c":
                insideCell = true; cell = ""; cellType = attributes["t"] ?? ""
                if let reference = attributes["r"] {
                    let letters = reference.utf8.prefix { (65...90).contains($0) }
                    guard !letters.isEmpty, letters.count <= 3 else { throw WorkbookError.invalid }
                    column = letters.reduce(0) { $0 * 26 + Int($1) - 64 } - 1
                } else { column = row.count }
                guard (0..<250).contains(column) else { throw WorkbookError.oversized }
            case "rPh": phonetic = true
            case "t", "v": collecting = insideCell && !phonetic
            default: break
            }
        } end: { name in
            guard sheetData else { return }
            switch name {
            case "sheetData": sheetData = false
            case "rPh": phonetic = false
            case "v", "t": collecting = false
            case "c":
                if cellType == "s" {
                    guard let id = Int(cell), shared.indices.contains(id) else { throw WorkbookError.invalid }
                    cell = shared[id]
                }
                if row.count <= column { row += Array(repeating: "", count: column + 1 - row.count) }
                row[column] = cell; insideCell = false
            case "row": table.append(row)
            default: break
            }
        } text: { if collecting { cell += $0 } }
        return table
    }

    func fieldKeys(for sheet: ImportedSheet) throws -> [Int: String] {
        let folder = (sheet.path as NSString).deletingLastPathComponent
        let name = (sheet.path as NSString).lastPathComponent
        let rel = folder + "/_rels/" + name + ".rels"
        guard archive[rel] != nil else { return [:] }
        var notes: String?
        try XMLStream.read(Self.xml(archive, rel, limit: 1_000_000)) { node, attr in
            guard node == "Relationship", attr["TargetMode"] != "External", attr["Type"]?.hasSuffix("/comments") == true,
                let target = attr["Target"], !target.contains(":")
            else { return }
            let normalized = ((target.hasPrefix("/") ? target : "/" + folder + "/" + target) as NSString).standardizingPath
            if normalized.hasPrefix("/xl/") { notes = String(normalized.dropFirst()) }
        }
        guard let notes, archive[notes] != nil else { return [:] }
        var keys: [Int: String] = [:], index: Int?, content = ""
        try XMLStream.read(Self.xml(archive, notes, limit: 4_000_000)) { node, attr in
            if node == "comment" {
                content = ""
                let ref = attr["ref"] ?? ""
                let letters = ref.prefix { $0.isLetter }
                guard letters.count <= 3, letters.utf8.allSatisfy({ (65...90).contains($0) }) else { index = nil; return }
                let pos = letters.utf8.reduce(0) { $0 * 26 + Int($1) - 64 }
                index = letters.count <= 3 && ref.dropFirst(letters.count) == "1" && (1...250).contains(pos) ? pos - 1 : nil
            }
        } end: { node in
            if node == "comment", let col = index {
                let prefix = "SalesDrone field: "
                if content.hasPrefix(prefix) { keys[col] = String(content.dropFirst(prefix.count)) }
                index = nil
            }
        } text: {
            if index != nil { content += $0 }
        }
        return keys
    }

    static func write(_ records: [[String]], name: String = "Leads", fieldKeys: [String] = []) throws -> Data {
        guard !records.isEmpty, records.count <= 1_048_576, records.allSatisfy({ $0.count <= 16_384 }) else { throw WorkbookError.oversized }
        let archive = try Archive(data: Data(), accessMode: .create)
        func entry(_ path: String, _ xml: String) throws {
            let bytes = Data(xml.utf8)
            try archive.addEntry(with: path, type: .file, uncompressedSize: Int64(bytes.count), compressionMethod: .deflate) { position, count in
                bytes.subdata(in: Int(position)..<Int(position) + count)
            }
        }
        let ns = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
        let rel = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
        let pkg = "http://schemas.openxmlformats.org/package/2006/relationships"
        var commentsType = ""
        if !fieldKeys.isEmpty {
            guard fieldKeys.count == records[0].count else { throw WorkbookError.invalid }
            let notes = fieldKeys.enumerated().map { i, key in
                "<comment ref=\"\(columnName(i))1\" authorId=\"0\"><text><t>SalesDrone field: \(escape(key))</t></text></comment>"
            }.joined()
            try entry(
                "xl/comments1.xml",
                "<comments xmlns=\"\(ns)\"><authors><author>SalesDrone</author></authors><commentList>\(notes)</commentList></comments>"
            )
            try entry(
                "xl/worksheets/_rels/sheet1.xml.rels",
                "<Relationships xmlns=\"\(pkg)\"><Relationship Id=\"rComments\" Type=\"\(rel)/comments\" Target=\"../comments1.xml\"/></Relationships>"
            )
            commentsType =
                "<Override PartName=\"/xl/comments1.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.comments+xml\"/>"
        }
        try entry("[Content_Types].xml", """
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>\(commentsType)</Types>
        """)
        try entry("_rels/.rels", """
        <Relationships xmlns="\(pkg)"><Relationship Id="rId1" Type="\(rel)/officeDocument" Target="xl/workbook.xml"/></Relationships>
        """)
        try entry("xl/workbook.xml", """
        <workbook xmlns="\(ns)" xmlns:r="\(rel)"><sheets><sheet name="\(escape(name))" sheetId="1" r:id="rId1"/></sheets></workbook>
        """)
        try entry("xl/_rels/workbook.xml.rels", """
        <Relationships xmlns="\(pkg)"><Relationship Id="rId1" Type="\(rel)/worksheet" Target="worksheets/sheet1.xml"/></Relationships>
        """)
        var xml = "<worksheet xmlns=\"\(ns)\"><sheetViews><sheetView workbookViewId=\"0\"><pane ySplit=\"1\" topLeftCell=\"A2\" activePane=\"bottomLeft\" state=\"frozen\"/></sheetView></sheetViews><cols>"
        for column in (records.first ?? []).indices {
            let width = min(48, max(14, records.prefix(100).map { $0.indices.contains(column) ? $0[column].count + 2 : 0 }.max() ?? 14))
            xml += "<col min=\"\(column + 1)\" max=\"\(column + 1)\" width=\"\(width)\" customWidth=\"1\"/>"
        }
        xml += "</cols><sheetData>"
        for (row, values) in records.enumerated() {
            xml += "<row r=\"\(row + 1)\">"
            for (index, value) in values.enumerated() {
                guard value.utf16.count <= 32767 else { throw WorkbookError.cellLimit }
                // Explicit text cells keep phone numbers and formula-looking CRM values literal.
                xml += "<c r=\"\(columnName(index))\(row + 1)\" t=\"inlineStr\"><is><t xml:space=\"preserve\">\(escape(value))</t></is></c>"
            }
            xml += "</row>"
        }
        xml += "</sheetData>"
        if let n = records.first?.count, n > 0 { xml += "<autoFilter ref=\"A1:\(columnName(n - 1))\(records.count)\"/>" }
        try entry("xl/worksheets/sheet1.xml", xml + "</worksheet>")
        guard let data = archive.data else { throw WorkbookError.invalid }
        return data
    }

    private static func columnName(_ index: Int) -> String {
        var value = index + 1, result = ""
        while value > 0 {
            value -= 1
            result.insert(Character(UnicodeScalar(65 + value % 26)!), at: result.startIndex)
            value /= 26
        }
        return result
    }

    private static func escape(_ text: String) -> String {
        let plain = String(text.unicodeScalars.filter {
            $0.value == 9 || $0.value == 10 || $0.value == 13 || (0x20...0xD7FF).contains($0.value) || (0xE000...0xFFFD).contains($0.value) || $0.value >= 0x10000
        })
        return plain.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }
}

private final class XMLStream: NSObject, XMLParserDelegate {
    typealias Start = (String, [String: String]) throws -> Void
    typealias End = (String) throws -> Void
    let start: Start, end: End, text: End
    var error: Error?
    init(start: @escaping Start, end: @escaping End, text: @escaping End) {
        self.start = start; self.end = end; self.text = text
    }
    static func read(_ data: Data, start: @escaping Start, end: @escaping End = { _ in }, text: @escaping End = { _ in }) throws {
        guard data.range(of: Data("<!DOCTYPE".utf8)) == nil else { throw WorkbookError.invalid }
        let parser = XMLParser(data: data)
        let handler = XMLStream(start: start, end: end, text: text)
        parser.delegate = handler
        parser.shouldResolveExternalEntities = false
        guard parser.parse(), handler.error == nil else { throw handler.error ?? WorkbookError.invalid }
    }
    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        do { try start(name.split(separator: ":").last.map(String.init) ?? name, attributes) } catch { self.error = error; parser.abortParsing() }
    }
    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        do { try end(name.split(separator: ":").last.map(String.init) ?? name) } catch { self.error = error; parser.abortParsing() }
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) {
        do { try text(string) } catch { self.error = error; parser.abortParsing() }
    }
}
