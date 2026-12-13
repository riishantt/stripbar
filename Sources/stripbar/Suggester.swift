import AppKit

/// One button in the suggestion area, and the edit a tap makes: erase the
/// last `erase` characters before the caret, then type `insert`.
struct Candidate: Equatable, Sendable {
  let title: String
  let erase: Int
  let insert: String
}

struct Suggestions: Equatable, Sendable {
  /// The text before the caret these were made for. A tap is refused once
  /// it changes, so it never erases text the suggestion was not made for.
  let prefix: String
  let candidates: [Candidate]
  /// They fix a misspelled word just typed, not continue the text.
  let corrective: Bool
}

/// Asks the system spell checker for the same candidates Apple's own Touch
/// Bar shows: completions and corrections for the word at the caret, and
/// next-word predictions after a space.
@MainActor
final class Suggester {
  var onSuggestions: ((Suggestions) -> Void)?

  private let checker = NSSpellChecker.shared
  private let tag = NSSpellChecker.uniqueSpellDocumentTag()
  private var latest = 0

  func request(for prefix: String, limit: Int) {
    if let fix = corrections(for: prefix, limit: limit) {
      latest += 1
      onSuggestions?(fix)
      return
    }
    let caret = NSRange(location: (prefix as NSString).length, length: 0)
    latest = checker.requestCandidates(
      forSelectedRange: caret, in: prefix, types: NSTextCheckingAllSystemTypes,
      options: nil, inSpellDocumentWithTag: tag
    ) { @Sendable [weak self] sequence, results in
      // Called on a background queue; @Sendable keeps it off the main actor.
      let candidates = results.prefix(limit).compactMap { Self.candidate($0, in: prefix) }
      let suggestions = Suggestions(prefix: prefix, candidates: candidates, corrective: false)
      Task { @MainActor in
        guard let self, sequence == self.latest else { return }
        self.onSuggestions?(suggestions)
      }
    }
  }

  private nonisolated static func candidate(_ result: NSTextCheckingResult, in prefix: String) -> Candidate? {
    let text = prefix as NSString
    guard let replacement = result.replacementString, NSMaxRange(result.range) <= text.length else { return nil }
    // The replacement already ends with the space that follows the word.
    let word = replacement.trimmingCharacters(in: .whitespaces)
    let typed = result.range.length > 0 && text.substring(with: result.range) == word
    return Candidate(
      title: typed ? "“\(word)”" : word,
      erase: text.substring(from: result.range.location).count,
      insert: replacement + text.substring(from: NSMaxRange(result.range)))
  }

  /// Guesses for a misspelled word followed only by spaces, as when you
  /// have just pressed space after a typo.
  private func corrections(for prefix: String, limit: Int) -> Suggestions? {
    let spaces = prefix.reversed().prefix { $0 == " " }.count
    guard spaces > 0 else { return nil }
    let text = prefix as NSString
    let end = text.length - spaces
    var start = end
    while start > 0, let scalar = Unicode.Scalar(text.character(at: start - 1)),
      CharacterSet.letters.contains(scalar) || scalar == "'" || scalar == "’"
    {
      start -= 1
    }
    let word = NSRange(location: start, length: end - start)
    guard word.length > 1, checker.checkSpelling(of: prefix, startingAt: start).location == start else { return nil }
    let guesses = checker.guesses(forWordRange: word, in: prefix, language: nil, inSpellDocumentWithTag: tag) ?? []
    guard !guesses.isEmpty else { return nil }
    let tail = String(repeating: " ", count: spaces)
    let erase = text.substring(from: start).count
    return Suggestions(
      prefix: prefix,
      candidates: guesses.prefix(limit).map { Candidate(title: $0, erase: erase, insert: $0 + tail) },
      corrective: true)
  }
}
