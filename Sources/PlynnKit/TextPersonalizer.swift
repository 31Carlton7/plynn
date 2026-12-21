import Foundation

/// Replaces spoken snippet triggers ("my email") with their expansions.
/// Whole-phrase, case-insensitive, word-boundary safe.
public enum SnippetExpander {
    public static func expand(_ text: String, snippets: [PersonalStore.Snippet]) -> String {
        var result = text
        for snippet in snippets where !snippet.trigger.isEmpty {
            let pattern = "\\b" + NSRegularExpression.escapedPattern(for: snippet.trigger) + "\\b"
            result = result.replacingOccurrences(
                of: pattern,
                with: NSRegularExpression.escapedTemplate(for: snippet.expansion),
                options: [.regularExpression, .caseInsensitive])
        }
        return result
    }
}

/// Rewrites ASR near-misses of dictionary terms ("plin" → "Plynn") and
/// enforces canonical casing. Whole-word, case-insensitive.
public enum DictionaryCorrector {
    /// Real English words are never valid ASR-miss aliases: an alias like
    /// "plan" (seen in Wispr imports) would rewrite every genuine use of the
    /// word. Case-only variants of the canonical text are exempt.
    private static let systemWords: Set<String> = {
        guard let content = try? String(contentsOfFile: "/usr/share/dict/words", encoding: .utf8)
        else { return [] }
        return Set(content.components(separatedBy: .newlines).map { $0.lowercased() })
    }()

    public static func correct(
        _ text: String, terms: [PersonalStore.Term], commonWords: Set<String>? = nil
    ) -> String {
        let dictionary = commonWords ?? systemWords
        var result = text
        for term in terms where !term.text.isEmpty {
            // Aliases plus the canonical spelling itself (fixes casing).
            for variant in term.aliases + [term.text]
            where result.range(of: variant, options: .caseInsensitive) != nil {
                let isCaseVariantOfTerm =
                    variant.caseInsensitiveCompare(term.text) == .orderedSame
                if !isCaseVariantOfTerm, dictionary.contains(variant.lowercased()) { continue }
                if isCaseVariantOfTerm, isSharedWithOrdinaryWord(term) {
                    result = capitalizeNames(term.text, in: result)
                    continue
                }
                let pattern = "\\b" + NSRegularExpression.escapedPattern(for: variant) + "\\b"
                result = result.replacingOccurrences(
                    of: pattern,
                    with: NSRegularExpression.escapedTemplate(for: term.text),
                    options: [.regularExpression, .caseInsensitive])
            }
        }
        return result
    }

    /// "Will" or "Compass". A term entered in lowercase has no capital to decide.
    private static func isSharedWithOrdinaryWord(_ term: PersonalStore.Term) -> Bool {
        term.text != term.text.lowercased() && NameUsage.isOrdinaryWord(term.text)
    }

    /// Canonical casing for a term that is also an ordinary word ("Will"):
    /// lowercase uses that read as the word are left alone. One that already
    /// has a capital was heard as a name or starts a sentence.
    private static func capitalizeNames(_ name: String, in text: String) -> String {
        var result = text
        for range in occurrences(of: name, in: text).reversed()
        where text[range] != name.lowercased() || NameUsage.isName(range, in: text) {
            result.replaceSubrange(range, with: name)
        }
        return result
    }

    private static func occurrences(of word: String, in text: String) -> [Range<String.Index>] {
        let pattern = "\\b" + NSRegularExpression.escapedPattern(for: word) + "\\b"
        var found: [Range<String.Index>] = []
        while let range = text.range(
            of: pattern, options: [.regularExpression, .caseInsensitive],
            range: (found.last?.upperBound ?? text.startIndex)..<text.endIndex)
        {
            found.append(range)
        }
        return found
    }

    /// The ASR near-miss band, scaled to term length. Two edits on a short term
    /// matches most short English words — "SWE" is two edits from "the", "npm"
    /// from "app", "Neo" from "get" — so a flat distance of 2 marked nearly the
    /// whole dictionary relevant to every transcript. Short terms must match at
    /// distance 1; only terms long enough for two edits to stay distinctive get 2.
    static func matchDistance(_ variant: String) -> Int {
        variant.count <= 5 ? 1 : 2
    }

    /// The subset of terms worth telling the LLM about for THIS transcript —
    /// with a large imported dictionary, sending all of it would bloat every
    /// prompt and invites the model to echo the list back as output.
    /// A term is relevant when some transcript word is within the near-miss
    /// band of the term or one of its aliases. A real English word is never a
    /// near-miss: "way" is one edit from "Jay" in most transcripts, but the
    /// speaker said "way". Same rule `correct` applies to aliases. A term that
    /// is itself an ordinary word counts only where it reads as the name, or
    /// "I will go" would have the prompt ask for "Will".
    public static func relevantTerms(
        for text: String, terms: [PersonalStore.Term], limit: Int = 12,
        commonWords: Set<String>? = nil
    ) -> [String] {
        let dictionary = commonWords ?? systemWords
        let words = text.lowercased()
            .split(whereSeparator: \.isWhitespace)
            .map { $0.trimmingCharacters(in: .punctuationCharacters) }
            .filter { $0.count >= 3 }
        guard !words.isEmpty else { return [] }
        return terms.filter { term in
            let variants = ([term.text] + term.aliases)
                .map { $0.lowercased() }.filter { $0.count >= 3 }
            return variants.contains { variant in
                let allowed = matchDistance(variant)
                return words.contains { word in
                    if word == variant {
                        return !isSharedWithOrdinaryWord(term) || occurrences(of: variant, in: text)
                            .contains { NameUsage.isName($0, in: text) }
                    }
                    if dictionary.contains(word) { return false }
                    return abs(word.count - variant.count) <= allowed
                        && CorrectionLearner.editDistance(word, variant) <= allowed
                }
            }
        }.prefix(limit).map(\.text)
    }
}
