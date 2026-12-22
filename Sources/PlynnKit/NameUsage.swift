import Foundation
import NaturalLanguage

/// Tells a name from the ordinary word it is spelled like: "ask Will to go"
/// against "I will go".
///
/// A name stands alone where a noun would. An article in front ("the bill"), a
/// subject in front ("I hope") or an object behind ("mark the date") means the
/// word. Anything the grammar leaves open counts as the name.
enum NameUsage {
    private struct Token {
        let text: String
        let tag: NLTag?
        let lemma: String
        /// Punctuation separates this token from the one before it.
        let startsClause: Bool
    }

    private static let modals: Set<String> = [
        "will", "may", "can", "might", "must", "should", "could", "would", "shall",
    ]
    /// Verbs that take a bare verb after their object: "let Will know".
    private static let causatives: Set<String> = [
        "let", "make", "help", "have", "see", "watch", "hear",
    ]
    private static let questionWords: Set<String> = ["how", "when", "where", "why"]

    // MARK: Is it an ordinary word at all?

    /// In the system word list in lowercase, and common enough to have an
    /// embedding. The word list alone also holds "neo", "kerry" and "anthropic".
    static func isOrdinaryWord(_ word: String) -> Bool {
        let lowercased = word.lowercased()
        guard let embedding, embedding.contains(lowercased), let systemWords else { return false }
        return systemWords.range(of: Data("\n\(lowercased)\n".utf8)) != nil
    }

    /// Only ever read, never changed, once loaded.
    private nonisolated(unsafe) static let embedding = NLEmbedding.wordEmbedding(for: .english)
    private static let systemWords = try? Data(
        contentsOf: URL(fileURLWithPath: "/usr/share/dict/words"), options: .mappedIfSafe)

    // MARK: Which one is it here?

    static func isName(_ range: Range<String.Index>, in text: String) -> Bool {
        let tokens = sentenceTokens(around: range, in: text)
        guard let index = tokens.target else { return true }
        return modals.contains(tokens.all[index].text)
            ? modalIsName(tokens.all, index) : wordIsName(tokens.all, index)
    }

    private static func sentenceTokens(
        around range: Range<String.Index>, in text: String
    ) -> (all: [Token], target: Int?) {
        let tagger = NLTagger(tagSchemes: [.lexicalClass, .lemma])
        tagger.string = text
        let sentence = tagger.tokenRange(at: range.lowerBound, unit: .sentence)
        var tokens: [Token] = []
        var target: Int?
        var startsClause = true
        tagger.enumerateTags(
            in: sentence, unit: .word, scheme: .lexicalClass, options: .omitWhitespace
        ) { tag, tokenRange in
            if !text[tokenRange].contains(where: { $0.isLetter || $0.isNumber }) {
                startsClause = true
                return true
            }
            if tokenRange.lowerBound == range.lowerBound { target = tokens.count }
            let word = text[tokenRange].lowercased()
            let lemma = tagger.tag(at: tokenRange.lowerBound, unit: .word, scheme: .lemma).0
            tokens.append(Token(
                text: word, tag: tag, lemma: lemma?.rawValue.lowercased() ?? word,
                startsClause: startsClause))
            startsClause = false
            return true
        }
        return (tokens, target)
    }

    /// "Will" and "May" against the helper verbs.
    private static func modalIsName(_ tokens: [Token], _ index: Int) -> Bool {
        let previous = wordBefore(index, in: tokens)
        var ahead = index
        repeat { ahead += 1 } while ahead < tokens.count && tokens[ahead].tag == .adverb
        let following = wordAfter(ahead - 1, in: tokens)
        let opensQuestion = following?.tag == .pronoun || following?.tag == .determiner

        // "Ask Will to", "if Will can": neither ever follows a helper verb.
        if let following, following.text == "to" || modals.contains(following.text) { return true }
        if let following, following.tag == .verb {
            // "Will said", "Will is": a helper verb only takes the bare form.
            guard following.text == following.lemma else { return true }
            guard let previous else { return false }
            return previous.lemma == "do" || causatives.contains(previous.lemma)
        }
        guard let previous else { return !opensQuestion }
        switch previous.tag {
        case .verb, .number:
            return true
        case .particle:
            return previous.text != "'s"
        case .conjunction, .preposition, .interjection:
            return !opensQuestion
        default:
            return false
        }
    }

    private static func wordIsName(_ tokens: [Token], _ index: Int) -> Bool {
        let tag = tokens[index].tag
        let following = wordAfter(index, in: tokens)
        let hasObject = following?.tag == .determiner || following?.tag == .pronoun
        let hasVerb = following?.tag == .verb
            || (following?.text == "to" && following?.tag == .particle)
        guard let previous = wordBefore(index, in: tokens) else { return !hasObject }

        if modals.contains(previous.text) { return hasVerb }
        switch previous.tag {
        case .determiner:
            // "The versed app": no verb follows an article, so a word that is
            // only ever a verb is standing in for a name there.
            return tag == .verb || (previous.text == "that" && hasVerb)
        case .pronoun where questionWords.contains(previous.text):
            return hasVerb || tag != .verb
        case .adjective:
            // "I'm sure Bill can" against "the electric bill was".
            let beforeAdjective = wordBefore(index - 1, in: tokens)
            return hasVerb && (beforeAdjective?.lemma == "be" || beforeAdjective?.tag == .adverb)
        case .pronoun, .number:
            return false
        case .noun:
            // "Yesterday Grace called" against "the headphone jack is broken".
            return hasVerb && previous.startsClause
        case .adverb:
            return hasVerb || (!hasObject && tag == .noun)
        case .particle:
            return previous.text != "'s" && !hasObject
        case .interjection:
            // "Please grant access" against "hey Grant".
            return !hasObject && !(tag == .verb && following?.tag == .noun)
        case .conjunction:
            return !hasObject
        case .verb where previous.lemma == "be":
            return tag != .adjective || hasVerb
        default:
            return true
        }
    }

    private static func wordBefore(_ index: Int, in tokens: [Token]) -> Token? {
        index > 0 && !tokens[index].startsClause ? tokens[index - 1] : nil
    }

    private static func wordAfter(_ index: Int, in tokens: [Token]) -> Token? {
        index + 1 < tokens.count && !tokens[index + 1].startsClause ? tokens[index + 1] : nil
    }
}
