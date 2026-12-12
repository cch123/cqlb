import Foundation

/// The generated TSV is sorted by UTF-8 headword, with ASCII credits first.
/// A mapped file keeps the optional glossary cheap even when it's disabled.
/// Only the handful of glosses displayed on a page become Swift strings.
public struct CandidateGlossary: Sendable {
    private let data: Data

    public init(contentsOf url: URL) throws {
        data = try Data(contentsOf: url, options: .mappedIfSafe)
    }

    package init(tsv: String) {
        data = Data(tsv.utf8)
    }

    public subscript(word: String) -> String? {
        guard !word.isEmpty else { return nil }
        return data.withUnsafeBytes { raw in
            let bytes = raw.bindMemory(to: UInt8.self)
            let newline = UInt8(ascii: "\n")
            var lo = 0, hi = bytes.count
            while lo < hi {
                // Both bounds are line boundaries. Search by byte position
                // so even a cold lookup needs no separate index or full scan.
                var start = lo + (hi - lo) / 2
                while start > lo && bytes[start - 1] != newline { start -= 1 }
                let end = bytes[start..<hi].firstIndex(of: newline) ?? hi
                let tab = bytes[start..<end].firstIndex(of: UInt8(ascii: "\t")) ?? end
                let key = bytes[start..<tab]
                if key.elementsEqual(word.utf8) {
                    guard tab + 1 < end else { return nil }
                    return String(bytes: bytes[(tab + 1)..<end], encoding: .utf8)
                }
                if key.lexicographicallyPrecedes(word.utf8) {
                    lo = end + 1
                } else {
                    hi = start
                }
            }
            return nil
        }
    }
}
