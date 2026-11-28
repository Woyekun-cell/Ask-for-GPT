import Foundation

public struct PaperEvidence: Codable, Equatable, Sendable {
    public let marker: String
    public let page: Int
    public let quote: String

    init(marker: String, page: Int, quote: String) {
        self.marker = marker
        self.page = page
        self.quote = quote
    }

    public var label: String { "PDF p. \(page)" }
}

/// Stable IDs bind the model's inline references to the exact text sent for this turn.
public struct PaperEvidenceCatalog: Sendable {
    public let pages: [PaperContext.Page]
    private let sources: [String: PaperEvidence]
    private static let markers = #/\[\[(p[0-9]{1,4}\.[0-9]{1,4})\]\]/#
    private static let citationRuns = #/\[\[p[0-9]{1,4}\.[0-9]{1,4}\]\](?:[ \t,，、]*\[\[p[0-9]{1,4}\.[0-9]{1,4}\]\])*/#
    private static let partialMarker = #/\[\[p?[0-9]{0,4}(?:\.[0-9]{0,4})?\]?\z/#
    private static let numberedPoint = #/^([1-9][0-9]{0,2})([.)][ \t]+|[、．）][ \t]*)(\S.*)$/#
    private static let codeFence = #/^[ \t]*(`{3,}|~{3,})(.*)$/#

    public init(pages: [PaperContext.Page]) {
        var sources: [String: PaperEvidence] = [:]
        self.pages = pages.map { page in
            var index = 0
            let text = page.text.components(separatedBy: "\n\n").flatMap(Self.excerpts).map { quote in
                index += 1
                let marker = "p\(page.number).\(index)"
                if (8...4_500).contains(quote.utf8.count) {
                    sources[marker] = PaperEvidence(marker: marker, page: page.number, quote: quote)
                    return "[[\(marker)]] \(quote)"
                }
                return quote
            }.joined(separator: "\n\n")
            return PaperContext.Page(number: page.number, text: text)
        }
        self.sources = sources
    }

    private static func excerpts(_ paragraph: String) -> [String] {
        var remaining = paragraph[...]
        var chunks: [String] = []
        while !remaining.isEmpty {
            let prefix = remaining.prefix(450)
            let end = prefix.endIndex == remaining.endIndex ? prefix.endIndex
                : prefix.dropFirst(260).lastIndex(where: { $0.isWhitespace || ".!?。！？；".contains($0) })
                    .map { remaining.index(after: $0) } ?? prefix.endIndex
            let chunk = remaining[..<end].trimmingCharacters(in: .whitespacesAndNewlines)
            if !chunk.isEmpty { chunks.append(chunk) }
            remaining = remaining[end...]
        }
        return chunks
    }

    public func citations(in text: String) -> [PaperEvidence] {
        var seen = Set<String>()
        return text.matches(of: Self.markers).compactMap { match in
            let id = String(match.1)
            return seen.insert(id).inserted ? sources[id] : nil
        }
    }

    /// Keep the visible point number and only evidence explicitly contained in its list item.
    public static func numberedPointMarkers(in text: String, verified: Set<String>) -> [(number: Int, markers: [String])] {
        guard !verified.isEmpty, text.contains("[[p") else { return [] }
        var order: [Int] = []
        var byNumber: [Int: [String]] = [:]
        var repeated: Set<Int> = []
        var current: (number: Int, continuationIndent: Int)?
        var openFence: Substring?

        for line in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            if let fence = line.wholeMatch(of: codeFence) {
                if let open = openFence {
                    if fence.1.first == open.first, fence.1.count >= open.count,
                       fence.2.allSatisfy(\.isWhitespace) { openFence = nil }
                } else {
                    openFence = fence.1
                }
                current = nil
                continue
            }
            if openFence != nil { continue }

            let body: Substring
            if let point = line.wholeMatch(of: numberedPoint), let number = Int(point.1) {
                if byNumber[number] != nil { repeated.insert(number) }
                else { order.append(number); byNumber[number] = [] }
                current = (number, point.1.count + point.2.count)
                body = point.3
            } else if let active = current {
                let indent = line.prefix(while: { $0 == " " }).count
                let continuation = line.dropFirst(indent)
                guard indent >= active.continuationIndent, !continuation.isEmpty,
                      continuation.wholeMatch(of: numberedPoint) == nil else {
                    current = nil
                    continue
                }
                body = continuation
            } else {
                continue
            }

            guard let number = current?.number, !repeated.contains(number) else { continue }
            for match in body.matches(of: markers) {
                let marker = String(match.1)
                if verified.contains(marker), byNumber[number]?.contains(marker) == false {
                    byNumber[number]?.append(marker)
                }
            }
        }
        return order.compactMap { number in
            guard !repeated.contains(number), let ids = byNumber[number], !ids.isEmpty else { return nil }
            return (number, ids)
        }
    }

    public static func render(_ text: String, sources: [PaperEvidence], link: ((PaperEvidence) -> String?)? = nil) -> String {
        renderGroups(text, sources: sources) { group in
            group.first.flatMap { link?($0) }
        }
    }

    public static func renderGroups(_ text: String, sources: [PaperEvidence],
                                    link: ([PaperEvidence]) -> String?) -> String {
        let verified = Dictionary(sources.map { ($0.marker, $0) }, uniquingKeysWith: { first, _ in first })
        var shown = Set<String>()
        return text.replacing(Self.partialMarker, with: "").replacing(Self.citationRuns) { run in
            let entries = run.output.matches(of: Self.markers).compactMap { marker -> PaperEvidence? in
                let id = String(marker.1)
                guard let source = verified[id], shown.insert(id).inserted else { return nil }
                return source
            }
            var pages = Set<Int>()
            return entries.compactMap { entry -> String? in
                guard pages.insert(entry.page).inserted else { return nil }
                let group = entries.filter { $0.page == entry.page }
                let label = group.count == 1 ? entry.label : entry.label + " · \(group.count) passages"
                return link(group).map { " [\(label)](\($0))" } ?? " [\(label)]"
            }.joined()
        }
    }

    public static func withoutMarkers(_ text: String) -> String {
        text.replacing(Self.partialMarker, with: "").replacing(Self.citationRuns, with: "")
    }
}
