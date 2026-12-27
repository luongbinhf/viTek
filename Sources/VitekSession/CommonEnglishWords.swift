import VitekEngine

/// Shared pure-Swift common English vocabulary guard used by offline converters
/// (`DiacriticRestorer`, `TextConverter.retroConvertToVietnamese`, `TeencodeNormalizer`)
/// so standard English prose and mixed Vietnamese/English sentences stay intact.
public enum CommonEnglishWords {
    public static func contains(_ lowercasedWord: String) -> Bool {
        if EnglishWords.contains(lowercasedWord) || words.contains(lowercasedWord) {
            return true
        }
        // Recognize regular English inflections (`pairs`, `taxes`, `mixed`, `mixing`, `references`)
        guard lowercasedWord.count >= 4 else { return false }
        if lowercasedWord.hasSuffix("s") {
            let stem = String(lowercasedWord.dropLast())
            if EnglishWords.contains(stem) || words.contains(stem) { return true }
        }
        if lowercasedWord.hasSuffix("es"), lowercasedWord.count >= 5 {
            let stem = String(lowercasedWord.dropLast(2))
            if EnglishWords.contains(stem) || words.contains(stem) { return true }
        }
        if lowercasedWord.hasSuffix("ed"), lowercasedWord.count >= 5 {
            let stem1 = String(lowercasedWord.dropLast(2))
            let stem2 = String(lowercasedWord.dropLast(1))
            if words.contains(stem1) || words.contains(stem2) || EnglishWords.contains(stem1) || EnglishWords.contains(stem2) {
                return true
            }
        }
        if lowercasedWord.hasSuffix("ing"), lowercasedWord.count >= 6 {
            let stem1 = String(lowercasedWord.dropLast(3))
            let stem2 = stem1 + "e"
            if words.contains(stem1) || words.contains(stem2) || EnglishWords.contains(stem1) || EnglishWords.contains(stem2) {
                return true
            }
        }
        return false
    }

    /// High-frequency everyday English words (including words whose unaccented ASCII form
    /// overlaps Vietnamese folded syllables such as `an`, `can`, `may`, `me`, `on`, `so`,
    /// `do`, `go`, `was`, `off`, `six`, `air`, `bus`, `cow`, `dad`, `gas`, `hair`, `hero`,
    /// `if`, `major`, `mix`, `pair`, `reference`, `seem`, `sense`, `tax`, `tree`, `ban`).
    public static let words: Set<String> = [
        // Articles, pronouns, prepositions, conjunctions, auxiliaries
        "a", "an", "the", "i", "you", "he", "she", "it", "we", "they", "me", "him", "her", "us", "them",
        "my", "your", "his", "its", "our", "their", "mine", "yours", "ours", "theirs",
        "this", "that", "these", "those", "who", "whom", "whose", "which", "what", "where", "when", "why", "how",
        "is", "am", "are", "was", "were", "be", "been", "being",
        "have", "has", "had", "do", "does", "did", "done",
        "can", "could", "will", "would", "shall", "should", "may", "might", "must",
        "in", "on", "at", "to", "for", "of", "with", "by", "from", "up", "down", "out", "off", "over", "under",
        "into", "onto", "about", "above", "below", "between", "through", "during", "before", "after", "without",
        "and", "or", "but", "so", "if", "then", "else", "than", "as", "because", "while", "until", "unless", "nor", "yet",
        "not", "no", "yes", "ok", "okay", "all", "any", "both", "each", "few", "more", "most", "other", "some", "such",
        "only", "own", "same", "too", "very", "just", "also", "even", "still", "already", "always", "never", "often",
        "here", "there", "now", "today", "tomorrow", "yesterday", "again", "once", "twice", "well", "much", "many",
        // Common verbs
        "go", "goes", "went", "gone", "going", "get", "got", "make", "made", "take", "took", "taken",
        "come", "came", "see", "saw", "seen", "know", "knew", "known", "think", "thought", "look", "want",
        "give", "gave", "given", "use", "used", "find", "found", "tell", "told", "ask", "work", "seem", "seems",
        "feel", "felt", "try", "tried", "leave", "left", "call", "keep", "kept", "let", "begin", "began",
        "help", "talk", "turn", "start", "show", "hear", "heard", "play", "run", "ran", "move", "live",
        "believe", "hold", "bring", "happen", "write", "wrote", "written", "provide", "sit", "stand", "lose", "lost",
        "pay", "paid", "meet", "met", "include", "continue", "set", "learn", "change", "lead", "understand",
        "watch", "follow", "stop", "create", "speak", "read", "allow", "add", "spend", "grow", "open", "walk",
        "win", "offer", "remember", "love", "consider", "appear", "buy", "wait", "serve", "die", "send", "sent",
        "expect", "build", "built", "stay", "fall", "cut", "reach", "kill", "remain", "suggest", "raise", "pass",
        "sell", "require", "report", "decide", "pull", "push", "check", "save", "load", "copy", "paste", "print",
        "share", "join", "click", "tap", "type", "edit", "delete", "remove", "close", "clean", "fix", "mix", "ban",
        "note", "plan", "post", "chat", "like", "need", "wish", "hope", "care", "miss", "pick", "put", "say", "said",
        // Common nouns & adjectives
        "time", "year", "people", "way", "day", "man", "men", "woman", "women", "child", "children", "world",
        "life", "hand", "part", "place", "case", "week", "company", "system", "program", "question", "government",
        "number", "night", "point", "home", "water", "room", "mother", "area", "money", "story", "fact", "month",
        "lot", "right", "study", "book", "eye", "job", "word", "business", "issue", "side", "kind", "head", "house",
        "service", "friend", "father", "dad", "mom", "power", "hour", "game", "line", "end", "member", "law", "car",
        "city", "community", "name", "president", "team", "minute", "idea", "kid", "body", "information", "back",
        "parent", "face", "others", "level", "office", "door", "health", "person", "art", "war", "history", "party",
        "result", "morning", "reason", "research", "girl", "guy", "moment", "air", "teacher", "force", "education",
        "apple", "table", "chair", "desk", "window", "phone", "screen", "paper", "page", "file", "folder", "link",
        "bus", "cow", "gas", "hair", "hero", "major", "minor", "pair", "reference", "sense", "tax", "tree", "dog",
        "cat", "bird", "fish", "food", "coffee", "tea", "milk", "bread", "cake", "sun", "moon", "star", "sky",
        "rain", "snow", "wind", "fire", "ice", "road", "street", "park", "shop", "store", "school", "class",
        "bank", "price", "cost", "card", "cash", "bill", "order", "item", "product", "brand", "market", "sale",
        "good", "new", "first", "last", "long", "great", "little", "big", "small", "large", "old", "young", "high",
        "low", "different", "next", "early", "important", "public", "bad", "able", "free", "full", "easy", "hard",
        "fast", "slow", "hot", "cold", "warm", "cool", "dark", "light", "bright", "clear", "clean", "safe", "sure",
        "true", "false", "real", "best", "better", "worse", "worst", "nice", "fine", "happy", "sad", "sorry",
        "please", "thanks", "thank", "hello", "hi", "hey", "bye", "welcome", "ready", "done", "busy", "late",
        "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "hundred", "thousand",
        // Software / dev / tech terms
        "code", "app", "api", "web", "site", "url", "http", "https", "json", "xml", "html", "css", "sql",
        "git", "branch", "commit", "merge", "rebase", "pull", "push", "clone", "diff", "log", "tag", "main",
        "dev", "prod", "stage", "test", "unit", "spec", "mock", "bug", "error", "warn", "info", "debug", "trace",
        "build", "run", "deploy", "release", "version", "update", "install", "config", "setup", "script", "tool",
        "user", "admin", "login", "logout", "token", "key", "secret", "auth", "role", "data", "model", "view",
        "state", "store", "cache", "queue", "event", "task", "job", "thread", "async", "await", "sync", "lock",
        "list", "array", "map", "set", "dict", "node", "graph", "stack", "heap", "index", "query", "search",
        "input", "output", "value", "type", "class", "struct", "enum", "func", "function", "method", "return",
        "import", "export", "module", "package", "target", "client", "server", "host", "port", "path", "route",
        "swift", "macos", "ios", "ipad", "iphone", "apple", "xcode", "linux", "windows", "docker", "cloud",
        "mail", "email", "inbox", "draft", "reply", "forward", "meeting", "call", "zoom", "slack", "docs",
    ]
}
