import Foundation
import QvpKit

enum QuranPageSourceError: LocalizedError {
    case missingResource(String)
    case incompleteBundle(Int)

    var errorDescription: String? {
        switch self {
        case .missingResource(let name): "The bundled Quran resource \(name) is missing."
        case .incompleteBundle(let count): "The offline Quran bundle contains \(count) of 604 pages."
        }
    }
}

struct QuranPageSource: Sendable {
    private let bundleURL: URL

    init(bundle: Bundle = .main) throws {
        guard let resourceURL = bundle.resourceURL else { throw QuranPageSourceError.missingResource("bundle") }
        bundleURL = resourceURL
    }

    func pageData(_ page: Int) throws -> Data {
        try Data(contentsOf: try resourceURL(baseName: String(format: "%03d", page), extension: "qvp"), options: .mappedIfSafe)
    }

    func wordsData(_ page: Int) throws -> Data {
        try Data(contentsOf: try resourceURL(baseName: String(format: "%03d.words", page), extension: "json"), options: .mappedIfSafe)
    }

    func atlasData() throws -> Data {
        try Data(contentsOf: try resourceURL(baseName: "atlas", extension: "qva"), options: .mappedIfSafe)
    }

    func creditsText() -> String {
        guard let url = try? resourceURL(baseName: "CREDITS", extension: "md") else { return "" }
        return (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    }

    func validateBundle() throws {
        var valid = 0
        for page in 1...604 {
            if (try? resourceURL(baseName: String(format: "%03d", page), extension: "qvp")) != nil,
               (try? resourceURL(baseName: String(format: "%03d.words", page), extension: "json")) != nil {
                valid += 1
            }
        }
        guard valid == 604 else { throw QuranPageSourceError.incompleteBundle(valid) }
        _ = try atlasData()
    }

    private func resourceURL(baseName: String, extension fileExtension: String) throws -> URL {
        let roots = [bundleURL.appendingPathComponent("QuranData", isDirectory: true), bundleURL]
        for root in roots {
            let value = root.appendingPathComponent(baseName).appendingPathExtension(fileExtension)
            if FileManager.default.fileExists(atPath: value.path) { return value }
        }
        throw QuranPageSourceError.missingResource("\(baseName).\(fileExtension)")
    }
}

actor QuranSearchIndex {
    private struct WordForms: Decodable {
        let rasmUthmani: String
        let rasmImlai: String
        let search: String

        enum CodingKeys: String, CodingKey {
            case rasmUthmani = "rasm_uthmani"
            case rasmImlai = "rasm_imlai"
            case search
        }
    }

    private struct IndexedAyah {
        let page: Int
        let reference: AyahReference
        let keys: [QuranWordKey]
        let displayText: String
        let searchText: String
    }

    private let source: QuranPageSource
    private var ayahs: [IndexedAyah]?

    init(source: QuranPageSource) { self.source = source }

    func search(_ rawQuery: String, limit: Int = 100) async throws -> [QuranSearchResult] {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        let values = try loadIfNeeded()

        if let reference = parseReference(query) {
            return values.filter { $0.reference == reference }.prefix(limit).map(result(from:))
        }

        let folded = Self.fold(query)
        return values.lazy
            .filter { $0.searchText.contains(folded) }
            .prefix(limit)
            .map(result(from:))
    }

    func ayahs(in range: QuranTextRange) throws -> [QuranRangeAyah] {
        try loadIfNeeded().compactMap { row in
            guard let first = row.keys.first, let last = row.keys.last,
                  first <= range.end, last >= range.start else { return nil }
            return QuranRangeAyah(reference: row.reference, page: row.page)
        }
    }

    private func loadIfNeeded() throws -> [IndexedAyah] {
        if let ayahs { return ayahs }
        var loaded: [IndexedAyah] = []
        let decoder = JSONDecoder()
        for page in 1...604 {
            let words = try decoder.decode([String: WordForms].self, from: source.wordsData(page))
            let ordered = words.compactMap { pair -> (QuranWordKey, WordForms)? in
                QuranWordKey(pair.key).map { ($0, pair.value) }
            }.sorted { $0.0 < $1.0 }
            let grouped = Dictionary(grouping: ordered, by: { $0.0.ayahReference })
            for reference in grouped.keys.sorted() {
                let row = grouped[reference, default: []]
                loaded.append(IndexedAyah(
                    page: page,
                    reference: reference,
                    keys: row.map(\.0),
                    displayText: row.map(\.1.rasmUthmani).joined(separator: " "),
                    searchText: Self.fold(row.map { "\($0.1.search) \($0.1.rasmImlai)" }.joined(separator: " "))
                ))
            }
        }
        loaded.sort {
            $0.reference == $1.reference ? $0.page < $1.page : $0.reference < $1.reference
        }
        ayahs = loaded
        return loaded
    }

    private func result(from row: IndexedAyah) -> QuranSearchResult {
        QuranSearchResult(
            page: row.page,
            ayah: row.reference,
            title: row.reference.description,
            excerpt: row.displayText,
            matchingWordKeys: row.keys
        )
    }

    private func parseReference(_ query: String) -> AyahReference? {
        let normalized = query.replacingOccurrences(of: "：", with: ":")
        let values = normalized.split(separator: ":").compactMap { Int($0) }
        guard values.count == 2, (1...114).contains(values[0]), values[1] > 0 else { return nil }
        return AyahReference(surah: values[0], ayah: values[1])
    }

    private static func fold(_ value: String) -> String {
        let marks = CharacterSet.nonBaseCharacters
        return value
            .decomposedStringWithCanonicalMapping
            .unicodeScalars
            .filter { !marks.contains($0) && $0.value != 0x0640 }
            .map(String.init)
            .joined()
            .replacingOccurrences(of: "ٱ", with: "ا")
            .replacingOccurrences(of: "أ", with: "ا")
            .replacingOccurrences(of: "إ", with: "ا")
            .replacingOccurrences(of: "آ", with: "ا")
            .replacingOccurrences(of: "ى", with: "ي")
            .lowercased()
    }
}
