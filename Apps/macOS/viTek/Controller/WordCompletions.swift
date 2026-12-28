import VitekSession

/// Serializes local suggestion lookups off the main thread.
/// Completely skips `NSSpellChecker` to avoid 10–50 ms spell-server stalls and noisy single-word dumps.
actor WordCompletions {
    static let shared = WordCompletions()

    func words(
        context: String,
        prefix: String,
        lexicon: PredictionLexicon = .standard,
        personal: PersonalFrequency? = nil,
        shortcuts: Shortcuts = Shortcuts(),
        rawPrefix: String? = nil
    ) -> [WordCandidate] {
        guard !Task.isCancelled,
              Terminology.prefixLength(context: context, prefix: prefix) != nil else { return [] }
        let detectedDomain = NeuralContextScorer.shared.inferredDomain(for: context)
        return WordPrediction.suggest(
            context: context,
            prefix: prefix,
            domain: detectedDomain,
            lexicon: lexicon,
            personal: personal,
            shortcuts: shortcuts,
            rawPrefix: rawPrefix,
            completePhrases: true
        )
    }
}
