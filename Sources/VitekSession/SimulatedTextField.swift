/// A text field that follows `HostCommand`s the way a real host would. Used by tests and the
/// `vitek` command-line tool, and the reference for what a host has to do.
public struct SimulatedTextField: Sendable {
    /// The Backspace key in `type(_:)` scripts.
    public static let backspace: Character = "⌫"

    public var session: InputSession
    /// Committed text before the caret.
    public private(set) var committed = ""
    /// Committed text after the caret (non-empty when `{{cursor}}` backtracked the caret).
    public private(set) var trailing = ""
    public private(set) var marked = ""

    public init(session: InputSession = InputSession()) {
        self.session = session
    }

    /// What the field shows: committed prefix, marked text, and any committed suffix after the caret.
    public var text: String { committed + marked + trailing }

    /// Character offset of the insertion point (after `committed + marked`).
    public var caretCharacterOffset: Int { committed.count + marked.count }

    /// Types a script of keys. `⌫` is Backspace; every other character is typed as is, and keys
    /// the session lets through land in the field the way the app would insert them.
    public mutating func type(_ script: String) {
        for key in script {
            if key == Self.backspace {
                let output = session.handle(.backspace)
                apply(output.commands)
                if output.passThrough, !committed.isEmpty { committed.removeLast() }
            } else {
                let output = session.handle(.character(key))
                apply(output.commands)
                if output.passThrough { committed.append(key) }
            }
        }
    }

    /// Commits the word in progress, as when the field loses focus.
    public mutating func flush() {
        apply(session.flush())
    }

    private mutating func apply(_ commands: [HostCommand]) {
        for command in commands {
            switch command {
            case .insert(let text):
                marked = ""
                committed += text
            case .mark(let text):
                marked = text
            case .moveCaretLeft(_, let characters):
                let shift = min(max(0, characters), committed.count)
                if shift > 0 {
                    let split = committed.index(committed.endIndex, offsetBy: -shift)
                    trailing = String(committed[split...]) + trailing
                    committed.removeSubrange(split...)
                }
            }
        }
    }

    /// The text a script produces once the last word is committed.
    public static func result(of script: String, session: InputSession = InputSession()) -> String {
        var field = SimulatedTextField(session: session)
        field.type(script)
        field.flush()
        return field.text
    }
}
