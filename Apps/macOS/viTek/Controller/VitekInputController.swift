import AppKit
import Carbon
import InputMethodKit
import VitekEngine
import VitekSession

/// IMK guarantees callbacks on the main thread. The box crosses only the synchronous
/// assumeIsolated trampoline; no client or NSEvent is sent to a worker task.
private struct IMKCallback<Value>: @unchecked Sendable { let value: Value }

/// Main-thread IMK adapter. DocumentSession owns verified committed edits and native fallback.
/// No synthetic Backspace, global key tap, or Accessibility permission is needed for typing.
@MainActor @objc(VitekInputController)
final class VitekInputController: IMKInputController {
    private var document = DocumentSession()
    private var commandPress = CommandPressGate()
    private var session: InputSession {
        get { document.session }
        set { document.session = newValue }
    }
    private var loadedRevision = -1
    private weak var activeClient: AnyObject?
    private weak static var lastActiveController: VitekInputController?
    private var isEditing = false
    private var pendingCommit = false
    private var pendingCommitIsHostRequest = false
    private weak var pendingCommitClient: AnyObject?
    private let settings = SettingsStore.shared
    /// Read between words, like the engine options, to keep composition styling consistent.
    private var underlines = false
    private var suggestions: [WordCandidate] = []
    /// The suggestions complete the word being typed, rather than predict the next one.
    private var suggestionsComplete = false
    private var suggestionSelectedIndex = 0
    private var suggestionDidCycle = false
    private var suggestionLastLine: NSRect = .zero
    private var suggestionLastInline = true
    /// What viTek has seen typed into this field since the caret last jumped: the context for
    /// suggestions in clients that cannot read their text back (Chromium, Electron).
    private var typedContext = ""
    /// Chromium suggestion positioning retains the Accessibility path measured for these clients;
    /// that tree catches up after the app's next frame, so suggestions wait for typing to pause.
    private var caretHidden = false
    private var suggestionTask: Task<Void, Never>?
    private var suggestionCaret: Int?
    private var suggestionRequests = SuggestionRequest()
    private var suggestionTicket: SuggestionRequest.Ticket?
    private var soloToggleKeyCode: UInt16?
    private var lastSoloToggleRelease: ContinuousClock.Instant?
    private var lastSpaceTap: ContinuousClock.Instant?
    private var aneRequestGeneration: UInt64 = 0

    nonisolated override func recognizedEvents(_ sender: Any!) -> Int {
        Int(NSEvent.EventTypeMask([.keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown]).rawValue)
    }

    nonisolated override func activateServer(_ sender: Any!) {
        super.activateServer(sender)
        let callback = IMKCallback(value: (self, sender))
        MainActor.assumeIsolated { callback.value.0.activate(callback.value.1) }
    }

    private func activate(_ sender: Any?) {
        CommandModifierMonitor.shared.start()
        commandPress.reset(to: CommandModifierMonitor.shared.snapshot.generation)
        hideSuggestions()
        lastSpaceTap = nil
        lastSoloToggleRelease = nil
        soloToggleKeyCode = nil
        guard !isEditing else {
            pendingCommitClient = activeClient ?? (sender as AnyObject?)
            pendingCommit = true
            pendingCommitIsHostRequest = false
            return
        }
        if let client = sender as? IMKTextInput {
            activeClient = client as AnyObject
            Self.lastActiveController = self
        }
        document.resetForFocusChange()
        loadSettings()
        guard let client = sender as? IMKTextInput else { return Diagnostics.log("activate: no client") }
        let bundleID = resolvedBundleID(for: client)
        applyAppLanguage(for: bundleID, client: client)
        caretHidden = AppCompatibility.isChromium(bundleID)
        typedContext = ""
        Diagnostics.log("activate \(bundleID ?? "?") transactionalInput=true "
                        + "caretHidden=\(caretHidden) caret=\(client.selectedRange())")
    }

    nonisolated override func deactivateServer(_ sender: Any!) {
        let callback = IMKCallback(value: (self, sender))
        MainActor.assumeIsolated {
            Diagnostics.log("deactivate")
            callback.value.0.commit(to: callback.value.1)
            callback.value.0.hideSuggestions()
            ClipboardPanel.hide()
            QuickActionPanel.hide()
            callback.value.0.activeClient = nil
            callback.value.0.typedContext = ""
            callback.value.0.lastSpaceTap = nil
            callback.value.0.lastSoloToggleRelease = nil
            callback.value.0.soloToggleKeyCode = nil
        }
        super.deactivateServer(sender)
    }

    nonisolated override func commitComposition(_ sender: Any!) {
        let callback = IMKCallback(value: (self, sender))
        MainActor.assumeIsolated {
            Diagnostics.log("commitComposition request")
            callback.value.0.commit(to: callback.value.1, hostRequest: true)
            callback.value.0.hideSuggestions()
            callback.value.0.typedContext = ""
        }
    }

    nonisolated override func handle(_ event: NSEvent!, client sender: Any!) -> Bool {
        let callback = IMKCallback(value: (self, event, sender))
        return MainActor.assumeIsolated { callback.value.0.handleEvent(callback.value.1, sender: callback.value.2) }
    }

    private func handleEvent(_ event: NSEvent?, sender: Any?) -> Bool {
        guard let event, let client = sender as? IMKTextInput, !isEditing else { return false }
        isEditing = true
        defer {
            isEditing = false
            if pendingCommit {
                let hostRequest = pendingCommitIsHostRequest
                let target = pendingCommitClient ?? (sender as AnyObject?)
                pendingCommit = false
                pendingCommitIsHostRequest = false
                pendingCommitClient = nil
                commit(to: target, hostRequest: hostRequest, allowInactive: true)
            }
        }
        // Defense-in-depth for password/OTP fields: pass every event through without learning,
        // suggestions, AX queries, or clipboard macro reads.
        if IsSecureEventInputEnabled() {
            hideSuggestions()
            typedContext = ""
            lastSpaceTap = nil
            if session.engine.isComposing {
                document.interrupt(client: adapter(client))
            }
            return false
        }
        if activeClient !== (client as AnyObject) {
            document.resetForFocusChange()
            activeClient = client as AnyObject
            Self.lastActiveController = self
            let bundleID = resolvedBundleID(for: client)
            applyAppLanguage(for: bundleID, client: client)
            caretHidden = AppCompatibility.isChromium(bundleID)
            typedContext = ""
            lastSpaceTap = nil
            hideSuggestions()
        }
        if event.type == .leftMouseDown || event.type == .rightMouseDown {
            commit(to: sender)
            hideSuggestions()
            ClipboardPanel.hide()
            QuickActionPanel.hide()
            typedContext = ""
            lastSpaceTap = nil
            return false
        }
        if event.type == .flagsChanged {
            handleOptionDoubleTap(event, sender: sender, client: client)
            // Commit before Chromium classifies the shortcut keyDown. Consume the
            // actual press once, even when it was released before this callback.
            let press = CommandModifierMonitor.shared.snapshot(at: event.timestamp)
            let isCommandDown = KeyMap.endsCompositionBeforeShortcut(for: event, commandIsCurrentlyDown: true)
            let fresh = press.available ? commandPress.consumeIf(isCommandDown, generation: press.generation)
                : KeyMap.endsCompositionBeforeShortcut(for: event,
                    commandIsCurrentlyDown: CGEventSource.flagsState(.combinedSessionState).contains(.maskCommand))
            if fresh {
                _ = document.handle(.boundary, client: adapter(client))
                hideSuggestions()
                typedContext = ""
                lastSpaceTap = nil
            }
            return false
        }
        guard event.type == .keyDown else { return false }
        soloToggleKeyCode = nil
        lastSoloToggleRelease = nil
        let mods = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if settings.clipboardHotkey.matches(modifiers: mods, keyCode: event.keyCode, targetKeyCode: 0x09) {
            _ = document.handle(.boundary, client: adapter(client))
            hideSuggestions()
            QuickActionPanel.hide()
            typedContext = ""
            ClipboardPanel.toggle(caret: clientCaretRect(client)) { [weak self] text in
                self?.insertClipboardText(text)
            }
            return true
        }
        if settings.quickActionHotkey.matches(modifiers: mods, keyCode: event.keyCode, targetKeyCode: 0x00) {
            _ = document.handle(.boundary, client: adapter(client))
            hideSuggestions()
            ClipboardPanel.hide()
            typedContext = ""
            toggleQuickActions(for: client)
            return true
        }
        if ClipboardPanel.isVisible {
            if ClipboardPanel.handleKeyEvent(event) {
                return true
            }
            ClipboardPanel.hide()
        }
        if QuickActionPanel.isVisible {
            if QuickActionPanel.handleKeyEvent(event) {
                return true
            }
            QuickActionPanel.hide()
        }
        // Ordinary text callbacks can lag behind the tap, even with renewed IMK
        // timestamps. They must not consume the next Command press.
        commandPress.recordKey(command: event.modifierFlags.contains(.command),
                               generation: CommandModifierMonitor.shared.snapshot(at: event.timestamp).generation)
        let intact = document.reconcile(with: adapter(client))
        if !intact { hideSuggestions(); typedContext = "" }
        if acceptSuggestion(for: event, client: client) { return true }
        // Pressing Escape while composing a word with Vietnamese marks immediately restores
        // the raw typed keys in place instead of committing the marked text.
        if event.keyCode == 0x35,
           event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
           session.engine.isComposing,
           session.engine.composition != session.engine.rawKeys {
            let raw = session.engine.rawKeys
            let composed = session.engine.composition
            if document.accept(raw, client: adapter(client)) {
                hideSuggestions()
                typedContext += raw
                lastSpaceTap = nil
                if let learned = settings.recordEscapeUndo(rawKeys: raw, composed: composed) {
                    DynamicIslandPanel.showLearnedEnglishWord(learned)
                }
                return true
            }
        }
        if !session.engine.isComposing {
            loadSettings()
            let bundleID = resolvedBundleID(for: client)
            applyAppLanguage(for: bundleID, client: client)
            session.engine.habits = settings.habits(in: bundleID)
        }
        var hostEvent = KeyMap.hostEvent(for: event)
        if intact, session.isVietnamese, !session.engine.isComposing,
           case .character(let key) = hostEvent {
            if key == " ", handleDoubleSpacePunctuation(in: client) {
                return true
            }
            if settings.smartPunctuationSpacing,
               SmartPunctuation.snappablePunctuation.contains(key),
               handleSnapPunctuationLeft(key, in: client) {
                return true
            }
            if settings.autoCapitalization,
               key.isLetter, key.isLowercase,
               event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
               shouldAutoCapitalize(in: client),
               let upper = String(key).uppercased().first {
                hostEvent = .character(upper)
            }
        }
        Diagnostics.log("before client=\(ObjectIdentifier(client as AnyObject).hashValue) "
                        + "caret=\(client.selectedRange()) marked=\(client.markedRange()) \(document.debugDescription)")
        if intact, case .character(let key) = hostEvent, settings.editPreviousWord,
           !session.engine.isComposing, session.engine.options.isMarkKey(key) {
            resumeWord(before: client)
        }
        let output = document.handle(hostEvent, client: adapter(client))
        if case .character(" ") = hostEvent {
            lastSpaceTap = .now
        } else {
            lastSpaceTap = nil
        }
        recordTypingEvidence(in: client)
        Diagnostics.log("edit \(output.commands.map(Self.describe)) pass=\(output.passThrough) "
                        + "transactionalInput=true caret=\(client.selectedRange()) \(document.debugDescription)")
        if session.isVietnamese {
            let (prev2, prev1) = Self.trailingTwoWords(in: typedContext)
            for case .insert(let word) in output.commands {
                settings.recordPersonalWord(word, after: prev1, beforeThat: prev2)
            }
        }
        remember(hostEvent, output)
        if case .boundary = hostEvent { hideSuggestions() }
        else { scheduleSuggestions() }
        return !output.passThrough
    }

    /// Keeps `typedContext` in step with what reached the field: committed words, and the spaces and
    /// punctuation passed through. A key that moves the caret starts it over.
    private func remember(_ event: HostEvent, _ output: SessionOutput) {
        for case .insert(let text) in output.commands { typedContext += text }
        guard output.passThrough else { return }
        switch event {
        case .character(let key):
            typedContext.append(key)
            if key.isWhitespace, !session.engine.isComposing {
                refreshANEContextHint(for: typedContext)
            }
        case .backspace:
            if !typedContext.isEmpty { typedContext.removeLast() }
        case .boundary:
            typedContext = ""
            session.engine.contextHint = .automatic
        }
        if typedContext.count > WordPrediction.contextLimit {
            typedContext = String(typedContext.suffix(WordPrediction.contextLimit))
        }
    }

    private func refreshANEContextHint(for snapshot: String) {
        guard snapshot.count >= 10 else { return }
        aneRequestGeneration &+= 1
        let gen = aneRequestGeneration
        Task(priority: .utility) { [weak self] in
            let evaluated = await NeuralContextScorer.shared.evaluateLanguageHint(for: snapshot)
            guard let self, self.aneRequestGeneration == gen, !self.session.engine.isComposing else { return }
            self.session.engine.contextHint = evaluated.hint
        }
    }

    /// Resolves the hosting app bundle identifier even when WebKit / XPC / Spotlight clients omit it.
    private func resolvedBundleID(for client: IMKTextInput?) -> String? {
        if let id = client?.bundleIdentifier(), !id.isEmpty,
           !id.hasPrefix("com.apple.WebKit."), !id.contains(".xpc") {
            return id
        }
        return NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    }

    /// Picks up changes from the input menu or the settings window, between words only, so a
    /// setting never changes how the word being typed reads. Routes through `DocumentSession`
    /// so any buffered English-mode shortcut text is committed cleanly.
    private func applyAppLanguage(for bundleID: String?, client: IMKTextInput? = nil) {
        let vietnamese = !settings.isExcluded(app: bundleID)
        let targetClient = client ?? (activeClient as? IMKTextInput)
        document.setVietnamese(vietnamese, client: targetClient.map { adapter($0) })
    }

    private func loadSettings() {
        guard loadedRevision != settings.revision else { return }
        loadedRevision = settings.revision
        settings.reloadFocusFilterFromDefaults()
        session.engine.options = settings.engineOptions
        session.shortcuts = settings.shortcutTable
        session.shortcutsInEnglishMode = settings.shortcutsInEnglishMode
        session.autoNormalizeTeencode = settings.autoNormalizeTeencode
        underlines = settings.underlineComposition
    }

    private func readableContextBeforeCaret(_ client: IMKTextInput, maxUTF16: Int = 96) -> String? {
        let docClient = adapter(client)
        guard let selection = docClient.selection, selection.length == 0 else { return nil }
        if selection.location == 0 { return "" }
        let count = min(selection.location, maxUTF16)
        guard let range = DocumentRange(selection.location - count, count) else { return nil }
        return docClient.text(in: range)
    }

    private func shouldAutoCapitalize(in client: IMKTextInput) -> Bool {
        if let readable = readableContextBeforeCaret(client, maxUTF16: 64) {
            return SmartPunctuation.shouldCapitalizeNext(before: readable)
        }
        guard !typedContext.isEmpty else { return false }
        return SmartPunctuation.shouldCapitalizeNext(before: typedContext)
    }

    private func handleDoubleSpacePunctuation(in client: IMKTextInput) -> Bool {
        guard settings.doubleSpacePeriod,
              let last = lastSpaceTap,
              last.duration(to: .now) <= .milliseconds(420),
              let before = readableContextBeforeCaret(client, maxUTF16: 120),
              before.hasSuffix(" ") else {
            return false
        }
        let beforeSpace = String(before.dropLast())
        guard let prevChar = beforeSpace.last, prevChar.isLetter || prevChar.isNumber else {
            return false
        }
        let punct = SmartPunctuation.doubleSpacePunctuation(for: beforeSpace)
        guard document.replaceVerifiedSuffix(" ", with: punct, client: adapter(client)) else {
            return false
        }
        if typedContext.hasSuffix(" ") { typedContext.removeLast() }
        typedContext += punct
        lastSpaceTap = nil
        scheduleSuggestions()
        return true
    }

    private func handleSnapPunctuationLeft(_ punctuation: Character, in client: IMKTextInput) -> Bool {
        guard let before = readableContextBeforeCaret(client, maxUTF16: 64),
              SmartPunctuation.shouldSnapPunctuationLeft(punctuation, contextBeforeCaret: before) else {
            return false
        }
        let replacement = String(punctuation) + " "
        guard document.replaceVerifiedSuffix(" ", with: replacement, client: adapter(client)) else {
            return false
        }
        if typedContext.hasSuffix(" ") { typedContext.removeLast() }
        typedContext += replacement
        lastSpaceTap = nil
        scheduleSuggestions()
        return true
    }

    private func handleOptionDoubleTap(_ event: NSEvent, sender: Any?, client: IMKTextInput) {
        let hotkey = settings.modeToggleHotkey
        guard hotkey != .disabled, hotkey.matchesKeyCode(event.keyCode) else {
            soloToggleKeyCode = nil
            lastSoloToggleRelease = nil
            return
        }
        let mods = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if mods == hotkey.modifierFlag {
            soloToggleKeyCode = event.keyCode
        } else if mods.isEmpty, soloToggleKeyCode != nil {
            soloToggleKeyCode = nil
            let now = ContinuousClock.now
            if let last = lastSoloToggleRelease, last.duration(to: now) <= .milliseconds(380) {
                lastSoloToggleRelease = nil
                _ = document.handle(.boundary, client: adapter(client))
                hideSuggestions()
                typedContext = ""
                lastSpaceTap = nil
                let bundleID = resolvedBundleID(for: client)
                let next = !settings.effectiveVietnamese(for: bundleID)
                settings.setVietnamese(next, for: bundleID)
                AppModeMonitor.shared.syncManualToggle(bundleID: bundleID, vietnamese: next)
                applyAppLanguage(for: bundleID, client: client)
                if settings.showModeSwitchHUD {
                    ModeIndicatorPanel.show(
                        vietnamese: next,
                        appName: NSWorkspace.shared.frontmostApplication?.localizedName,
                        caret: clientCaretRect(client)
                    )
                }
            } else {
                lastSoloToggleRelease = now
            }
        } else {
            soloToggleKeyCode = nil
            lastSoloToggleRelease = nil
        }
    }

    /// Resumes the verified word right before the caret, so a mark key edits it
    /// (`viêt` then `j` → việt). Does nothing unless the client reports its text consistently: the
    /// caret is a plain insertion point, the word ends at the caret and is not followed by a letter,
    /// and reading the word's own range gives the same word back.
    private func resumeWord(before client: IMKTextInput) {
        let caret = client.selectedRange()
        guard caret.location != NSNotFound, caret.length == 0, caret.location > 0 else { return }
        let lookBack = min(caret.location, 16)
        guard let before = client.attributedSubstring(from: NSRange(location: caret.location - lookBack, length: lookBack))?
                .string, (before as NSString).length == lookBack
        else { return }
        let word = String(before.reversed().prefix(while: \.isLetter).reversed())
        let length = (word as NSString).length
        // A word that fills the whole look-back may start further left; leave it alone.
        guard length > 0, length < lookBack || lookBack == caret.location else { return }
        if let next = client.attributedSubstring(from: NSRange(location: caret.location, length: 1))?.string,
           next.first?.isLetter == true {
            return
        }
        let range = NSRange(location: caret.location - length, length: length)
        guard let verifiedRange = DocumentRange(range.location, range.length) else { return }
        _ = document.resume(word, range: verifiedRange, client: adapter(client))
    }

    /// The caret as a plain insertion point, or nil when the client has a selection or cannot tell.
    private func insertionPoint(of client: IMKTextInput) -> Int? {
        let selection = client.selectedRange()
        guard selection.location >= 0, selection.location != NSNotFound, selection.length == 0 else { return nil }
        return selection.location
    }

    private func recordTypingEvidence(in client: IMKTextInput) {
        if let evidence = session.engine.takeTypingEvidence() {
            settings.observe(evidence, in: resolvedBundleID(for: client))
        }
    }

    private func clientCaretRect(_ client: IMKTextInput) -> NSRect {
        let selection = client.selectedRange()
        let index = selection.location == NSNotFound ? 0 : selection.location
        var actual = NSRange(location: NSNotFound, length: 0)
        let atCaret = client.firstRect(forCharacterRange: NSRange(location: index, length: 0), actualRange: &actual)
        if Self.isOnScreen(atCaret) { return atCaret }
        if index > 0 {
            let before = client.firstRect(forCharacterRange: NSRange(location: index - 1, length: 1), actualRange: &actual)
            if Self.isOnScreen(before) { return NSRect(x: before.maxX, y: before.minY, width: 0, height: before.height) }
        }
        var line = NSRect.zero
        _ = client.attributes(forCharacterIndex: max(index - 1, 0), lineHeightRectangle: &line)
        return Self.isOnScreen(line) ? line : .zero
    }

    /// A believable line box: finite, a sensible height, on one of the screens.
    private static func isOnScreen(_ rect: NSRect) -> Bool {
        guard rect.origin.x.isFinite, rect.origin.y.isFinite, rect.height > 1, rect.height < 400 else { return false }
        return NSScreen.screens.contains { $0.frame.insetBy(dx: -40, dy: -40).contains(rect.origin) }
    }

    private func commit(to sender: Any!, hostRequest: Bool = false, allowInactive: Bool = false) {
        guard let client = sender as? IMKTextInput,
              allowInactive || activeClient === (client as AnyObject) else { return }
        guard !isEditing else {
            pendingCommitClient = client as AnyObject
            pendingCommitIsHostRequest = pendingCommit ? pendingCommitIsHostRequest && hostRequest : hostRequest
            pendingCommit = true
            return
        }
        isEditing = true
        Diagnostics.log("commit hostRequest=\(hostRequest) caret=\(client.selectedRange()) marked=\(client.markedRange()) \(document.debugDescription)")
        if hostRequest { document.commitComposition(client: adapter(client)) }
        else { document.interrupt(client: adapter(client)) }
        isEditing = false
        pendingCommit = false
        pendingCommitIsHostRequest = false
        pendingCommitClient = nil
    }

    @MainActor private func adapter(_ client: any IMKTextInput) -> IMKDocumentClient {
        IMKDocumentClient(client: client, styledText: { self.markedText($0) })
    }

    /// A command without its text, for `Diagnostics`.
    private static func describe(_ command: HostCommand) -> String {
        switch command {
        case .insert(let text): "insert(\(text.utf16.count))"
        case .mark(let text): "mark(\(text.utf16.count))"
        case .moveCaretLeft(let utf16, _): "moveCaretLeft(\(utf16))"
        }
    }

    /// IMK transports the clause highlight separately from the AppKit underline.
    /// Zero underline whenever `underlineComposition` is off — including Chromium/Electron.
    private func markedText(_ text: String) -> NSAttributedString {
        if !underlines {
            return NSAttributedString(string: text, attributes: [
                .markedClauseSegment: kTSMHiliteNoHilite,
                .underlineStyle: 0,
                .underlineColor: NSColor.clear
            ])
        }
        let range = NSRange(location: 0, length: text.utf16.count)
        let style = mark(forStyle: kTSMHiliteConvertedText, at: range) as? [NSAttributedString.Key: Any] ?? [:]
        return NSAttributedString(string: text, attributes: style)
    }

    // MARK: Suggestions

    /// Debounced, flicker-free lookup: cancels only the superseded pending request and keeps any
    /// already-visible bar steady until fresh candidates arrive (or return empty).
    private func scheduleSuggestions() {
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(startSuggestionTask), object: nil)
        suggestionTask?.cancel()
        suggestionTask = nil
        suggestionRequests.invalidate()
        guard settings.effectiveShowSuggestions, session.isVietnamese else {
            hideSuggestions()
            return
        }
        perform(#selector(startSuggestionTask), with: nil, afterDelay: caretHidden ? 0.13 : 0.065)
    }

    // IMK schedules this selector on its main run loop after the key reaches the client.
    @MainActor @objc private func startSuggestionTask() {
        suggestionTask = Task(priority: .userInitiated) { [weak self] in
            guard !Task.isCancelled else { return }
            await self?.updateSuggestions()
        }
    }

    @MainActor private func updateSuggestions() async {
        guard let client = client(), activeClient === (client as AnyObject),
              let snapshot = suggestionSnapshot(client) else { return }
        let caret = snapshot.caret
        let ticket = suggestionRequests.begin(snapshot)
        let prefix = session.engine.isComposing ? session.engine.composition : ""
        // The field's own text when it can be read back and ends with the word being typed;
        // otherwise what viTek typed into it.
        var context = typedContext + prefix
        let readBack = snapshot.context
        if let text = readBack, !text.isEmpty, text.hasSuffix(prefix) {
            context = text
        }
        Diagnostics.log("suggest: prefix=\(prefix.count) readBack=\(readBack.map { "\($0.count)" } ?? "nil") "
                        + "context=\(context.count) endsWithSpace=\(context.last?.isWhitespace == true)")
        let trailingToken = context.split(whereSeparator: \.isWhitespace).last
        let isUtilityToken = context.last?.isWhitespace != true && (trailingToken.map { $0.hasPrefix("=") || $0.hasPrefix(":") } ?? false)
        guard prefix.isEmpty
            ? ((context.last?.isWhitespace == true && context.count > 1) || isUtilityToken)
            : !context.isEmpty
        else { return hideSuggestions() }
        let personal = settings.personalFrequency
        let lexicon = settings.activeLexicon
        let shortcuts = settings.shortcutTableForSuggestions()
        let rawPrefix = session.engine.isComposing ? session.engine.rawKeys : nil
        let words = await WordCompletions.shared.words(
            context: context,
            prefix: prefix,
            lexicon: lexicon,
            personal: personal,
            shortcuts: shortcuts,
            rawPrefix: rawPrefix
        )
        #if DEBUG
        await Diagnostics.delaySuggestionDelivery()
        #endif
        Diagnostics.log("suggest: completed candidates=\(words.count) cancelled=\(Task.isCancelled)")
        guard !Task.isCancelled else { return }
        guard !words.isEmpty else {
            hideSuggestions()
            return
        }
        let line: NSRect
        if caretHidden {
            let bundleID = client.bundleIdentifier()
            var position = await AccessibilityCaret.rect(inAppWith: bundleID)
            if case .waitingForFocus = position, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(120))
                guard !Task.isCancelled else { return }
                position = await AccessibilityCaret.rect(inAppWith: bundleID)
            }
            guard case .found(let rect) = position, Self.isOnScreen(rect) else { return }
            line = rect
        } else {
            line = clientCaretRect(client)
        }
        guard !Task.isCancelled, line != .zero, settings.effectiveShowSuggestions,
              activeClient === (client as AnyObject),
              let current = suggestionSnapshot(client),
              suggestionRequests.isCurrent(ticket, snapshot: current) else { return }
        let next = client.attributedSubstring(from: NSRange(location: caret, length: 1))?.string ?? ""
        suggestions = words
        suggestionsComplete = !prefix.isEmpty
        suggestionSelectedIndex = 0
        suggestionDidCycle = false
        suggestionCaret = caret
        suggestionTicket = ticket
        suggestionLastLine = line
        suggestionLastInline = next.isEmpty || next == "\n" || next == "\r"
        presentSuggestions()
    }

    private func presentSuggestions() {
        guard !suggestions.isEmpty else { return }
        let active = min(max(0, suggestionSelectedIndex), suggestions.count - 1)
        let state = SuggestionShortcutPolicy.State(
            count: suggestions.count,
            selectedIndex: active,
            didCycleSelection: suggestionDidCycle,
            completing: suggestionsComplete,
            activeCandidate: suggestions[active],
            composingWithMarks: session.engine.isComposing && session.engine.composition != session.engine.rawKeys
        )
        let badge = SuggestionShortcutPolicy.primaryKeyBadge(mode: settings.suggestionAcceptKey, state: state)
        SuggestionPanel.show(
            suggestions,
            completing: suggestionsComplete,
            caret: suggestionLastLine,
            inline: suggestionLastInline,
            selectedIndex: active,
            primaryKeyBadge: badge,
            fromAccessibility: caretHidden,
            onSelect: { [weak self] index in
                self?.commitSuggestion(at: index)
            }
        )
    }

    private func hideSuggestions() {
        suggestionRequests.invalidate()
        suggestionTicket = nil
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(startSuggestionTask), object: nil)
        suggestionTask?.cancel()
        suggestionTask = nil
        guard !suggestions.isEmpty else { return }
        suggestions = []
        suggestionSelectedIndex = 0
        suggestionDidCycle = false
        suggestionCaret = nil
        suggestionLastLine = .zero
        SuggestionPanel.hide()
    }

    private func suggestionSnapshot(_ client: IMKTextInput) -> SuggestionRequest.Snapshot? {
        guard let caret = insertionPoint(of: client) else { return nil }
        let count = min(caret, WordPrediction.contextLimit)
        let text = client.attributedSubstring(from: NSRange(location: caret - count, length: count))?.string
        return .init(client: ObjectIdentifier(client as AnyObject), caret: caret,
                     prefix: session.engine.isComposing ? session.engine.composition : "",
                     context: text?.utf16.count == count ? text : nil)
    }

    /// Routes suggestion bar keys through `SuggestionShortcutPolicy` (default 1-key `Tab`,
    /// optional `Tab / Space`, legacy `⌥Space`, cycling `⌥Tab` / `⌃N` / `⌃P`, direct `⌥1–5`,
    /// clean `Esc` dismiss). `Shift+Tab` always belongs to the host application.
    private func acceptSuggestion(for event: NSEvent, client: IMKTextInput) -> Bool {
        guard !suggestions.isEmpty, settings.effectiveShowSuggestions, session.isVietnamese else { return false }
        let rawFlags = event.modifierFlags.intersection([.command, .control, .option, .shift])
        var policyMods: SuggestionShortcutPolicy.Modifiers = []
        if rawFlags.contains(.shift) { policyMods.insert(.shift) }
        if rawFlags.contains(.option) { policyMods.insert(.option) }
        if rawFlags.contains(.control) { policyMods.insert(.control) }
        if rawFlags.contains(.command) { policyMods.insert(.command) }

        let digits: [UInt16] = [0x12, 0x13, 0x14, 0x15, 0x17]
        let policyKey: SuggestionShortcutPolicy.Key
        if event.keyCode == 0x30 {
            policyKey = .tab
        } else if event.keyCode == 0x31 {
            policyKey = .space
        } else if event.keyCode == 0x24 || event.keyCode == 0x4C {
            policyKey = .returnKey
        } else if event.keyCode == 0x35 {
            policyKey = .escape
        } else if event.keyCode == 0x2D {
            policyKey = .charN
        } else if event.keyCode == 0x23 {
            policyKey = .charP
        } else if let digit = digits.firstIndex(of: event.keyCode) {
            policyKey = .digit(digit)
        } else {
            return false
        }

        let active = min(max(0, suggestionSelectedIndex), suggestions.count - 1)
        let state = SuggestionShortcutPolicy.State(
            count: suggestions.count,
            selectedIndex: active,
            didCycleSelection: suggestionDidCycle,
            completing: suggestionsComplete,
            activeCandidate: suggestions[active],
            composingWithMarks: session.engine.isComposing && session.engine.composition != session.engine.rawKeys
        )
        switch SuggestionShortcutPolicy.evaluate(
            key: policyKey,
            modifiers: policyMods,
            mode: settings.suggestionAcceptKey,
            state: state
        ) {
        case .accept(let index):
            return commitSuggestion(at: index, explicitClient: client)
        case .moveSelection(let nextIndex):
            suggestionSelectedIndex = nextIndex
            suggestionDidCycle = true
            presentSuggestions()
            return true
        case .dismiss(let consumeEvent):
            hideSuggestions()
            return consumeEvent
        case .passThrough:
            return false
        }
    }

    @discardableResult
    private func commitSuggestion(at index: Int, explicitClient: IMKTextInput? = nil) -> Bool {
        guard suggestions.indices.contains(index),
              let targetClient = explicitClient ?? (activeClient as? IMKTextInput),
              activeClient === (targetClient as AnyObject),
              let ticket = suggestionTicket, let snapshot = suggestionSnapshot(targetClient),
              suggestionRequests.isCurrent(ticket, snapshot: snapshot) else {
            hideSuggestions()
            return false
        }
        let candidate = suggestions[index]
        let text = candidate.insertion
        if let replaceLen = candidate.replacementUTF16Length, replaceLen > 0 {
            if let expectedSuffix = candidate.expectedReplacedSuffix,
               document.replaceVerifiedSuffix(expectedSuffix, with: text, client: adapter(targetClient)) {
                hideSuggestions()
                if typedContext.hasSuffix(expectedSuffix) {
                    typedContext.removeLast(expectedSuffix.count)
                }
                typedContext += text
                scheduleSuggestions()
                return true
            }
            hideSuggestions()
            return false
        }
        guard document.accept(text, client: adapter(targetClient)) else {
            hideSuggestions()
            return false
        }
        let (prev2, prev1) = Self.trailingTwoWords(in: typedContext)
        settings.recordPersonalWord(candidate.text, after: prev1, beforeThat: prev2)
        typedContext += text
        scheduleSuggestions()
        return true
    }

    static func openIslandClipboardFromHover() {
        ClipboardPanel.show(caret: .zero) { text in
            if let controller = lastActiveController, controller.activeClient != nil {
                controller.insertClipboardText(text)
            } else {
                ClipboardMonitor.copyToPasteboard(text)
            }
        }
    }

    private func insertClipboardText(_ text: String) {
        guard let targetClient = activeClient as? IMKTextInput else {
            ClipboardMonitor.copyToPasteboard(text)
            return
        }
        document.resetForFocusChange()
        targetClient.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    private func toggleQuickActions(for client: IMKTextInput) {
        let selection = client.selectedRange()
        var selectedText: String?
        if selection.location != NSNotFound, (1...4096).contains(selection.length),
           let text = client.attributedSubstring(from: selection)?.string,
           text.utf16.count == selection.length {
            selectedText = text
        }
        let hasSelection = selectedText != nil
        let rawSource = selectedText ?? (NSPasteboard.general.string(forType: .string) ?? "")
        let source = rawSource.utf8.count <= 256 * 1024 ? rawSource : String(rawSource.prefix(65_536))
        let targetRange = selection
        let originalSelectedText = selectedText
        QuickActionPanel.toggle(
            caret: clientCaretRect(client),
            sourceText: source,
            replacesSelection: hasSelection
        ) { [weak self] transformed in
            guard let self else { return }
            if hasSelection, let targetClient = self.activeClient as? IMKTextInput,
               let expected = originalSelectedText,
               targetClient.selectedRange() == targetRange,
               let docRange = DocumentRange(targetRange.location, targetRange.length),
               self.adapter(targetClient).text(in: docRange) == expected {
                self.document.resetForFocusChange()
                targetClient.insertText(transformed, replacementRange: targetRange)
            } else {
                ClipboardMonitor.copyToPasteboard(transformed)
                self.settings.recordClipboard(transformed)
            }
        }
    }

    private static func trailingTwoWords(in text: String) -> (prev2: String?, prev1: String?) {
        let words = text.split(whereSeparator: { !$0.isLetter })
        let prev1 = words.last.map(String.init)
        let prev2 = words.count >= 2 ? String(words[words.count - 2]) : nil
        return (prev2, prev1)
    }

    // MARK: Input menu

    /// Rebuilt every time the menu opens, so the check marks follow the settings.
    nonisolated override func menu() -> NSMenu! {
        let owner = IMKCallback(value: self)
        return MainActor.assumeIsolated { IMKCallback(value: owner.value.makeMenu()) }.value
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        let frontBundle = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let activeVI = settings.effectiveVietnamese(for: frontBundle)
        let toggleHint = settings.modeToggleHotkey.shortLabel
        let modeTitle: String
        if toggleHint.isEmpty {
            modeTitle = activeVI ? "Gõ tiếng Việt" : "Đang tạm chuyển tiếng Anh"
        } else {
            modeTitle = activeVI
                ? "Gõ tiếng Việt (nhấn \(toggleHint) để chuyển EN)"
                : "Đang tạm chuyển tiếng Anh (nhấn \(toggleHint) để bật VI)"
        }
        menu.addItem(item(modeTitle, #selector(toggleVietnameseEnabled(_:)), on: activeVI))
        menu.addItem(.separator())
        menu.addItem(item("Đặt dấu kiểu mới (hoà, thuý)", #selector(toggleToneStyle(_:)),
                          on: settings.toneStyle == .modern))
        menu.addItem(item("Kiểm tra chính tả", #selector(toggleSpellCheck(_:)), on: settings.spellCheck))
        menu.addItem(item("Gõ tắt", #selector(toggleShortcuts(_:)), on: settings.shortcutsEnabled))
        menu.addItem(item("Gợi ý từ", #selector(toggleSuggestions(_:)), on: settings.showSuggestions))
        menu.addItem(.separator())
        let quickActionTitle = settings.quickActionHotkey == .disabled
            ? "Công cụ chữ & AI nhanh"
            : "Công cụ chữ & AI nhanh (\(settings.quickActionHotkey.label(for: "A")))"
        menu.addItem(item(quickActionTitle, #selector(showQuickActionPalette(_:)), on: false))
        menu.addItem(makeClipboardSubmenuItem())
        menu.addItem(.separator())
        if #available(macOS 26, *) {
            menu.addItem(item("Gợi ý viết…", #selector(showWriting(_:)), on: false))
        }
        menu.addItem(item("Làm mới kết nối bộ gõ", #selector(refreshInputMethodHealth(_:)), on: false))
        menu.addItem(item("Hướng dẫn nhanh…", #selector(showGuide(_:)), on: false))
        menu.addItem(item("Cài đặt viTek…", #selector(showPreferences(_:)), on: false))
        return menu
    }

    private func makeClipboardSubmenuItem() -> NSMenuItem {
        let submenu = NSMenu(title: "Công cụ Clipboard")
        func subItem(_ title: String, _ action: Selector) -> NSMenuItem {
            let entry = NSMenuItem(title: title, action: action, keyEquivalent: "")
            entry.target = self
            return entry
        }
        let recent = Array(settings.clipboardHistory.items.prefix(5))
        if !recent.isEmpty {
            for item in recent {
                let prefix = item.isPinned ? "📌 " : ""
                let entry = NSMenuItem(title: prefix + item.preview, action: #selector(copyHistoryClipboardItem(_:)), keyEquivalent: "")
                entry.representedObject = item.text
                entry.target = self
                submenu.addItem(entry)
            }
            submenu.addItem(.separator())
        }
        let clipPopupTitle = settings.clipboardHotkey == .disabled
            ? "Mở dán nhanh Clipboard"
            : "Mở dán nhanh Clipboard (\(settings.clipboardHotkey.label(for: "V")))"
        submenu.addItem(subItem(clipPopupTitle, #selector(showClipboardQuickPopup(_:))))
        submenu.addItem(subItem("Quản lý Clipboard…", #selector(showClipboardManager(_:))))
        submenu.addItem(.separator())
        submenu.addItem(subItem("Hoàn thiện câu tiếng Việt (Ngoại tuyến)", #selector(polishClipboardVietnamese(_:))))
        submenu.addItem(subItem("Sửa lỗi chính tả đồng âm (Ngoại tuyến)", #selector(proofreadClipboardSpelling(_:))))
        submenu.addItem(subItem("Dịch ngược teencode → tiếng Việt", #selector(normalizeClipboardTeencode(_:))))
        submenu.addItem(subItem("Chuyển Telex/VNI gõ nhầm → tiếng Việt", #selector(retroConvertClipboard(_:))))
        submenu.addItem(subItem("Tự thêm dấu câu & viết hoa", #selector(autoPunctuateClipboard(_:))))
        submenu.addItem(subItem("Khôi phục dấu tiếng Việt (Nhanh)", #selector(restoreClipboardDiacriticsOffline(_:))))
        submenu.addItem(subItem("Dọn định dạng PDF / Web", #selector(cleanClipboardFormatting(_:))))
        submenu.addItem(subItem("Đọc số thành chữ tiếng Việt", #selector(numberToWordsClipboard(_:))))
        submenu.addItem(.separator())
        submenu.addItem(subItem("Tự động sửa lỗi font → Unicode", #selector(autoConvertClipboard(_:))))
        submenu.addItem(subItem("Chuẩn hoá Unicode dựng sẵn (NFC)", #selector(normalizeClipboardNFC(_:))))
        submenu.addItem(subItem("Bỏ dấu tiếng Việt", #selector(stripClipboardAccents(_:))))
        if #available(macOS 26, *), WritingSuggestion.readiness().canGenerate {
            submenu.addItem(subItem("Dịch ngược teencode (AI)", #selector(normalizeClipboardTeencodeAI(_:))))
            submenu.addItem(subItem("Tự thêm dấu câu (AI)", #selector(autoPunctuateClipboardAI(_:))))
            submenu.addItem(subItem("Khôi phục dấu chữ không dấu (AI)", #selector(restoreClipboardDiacriticsAI(_:))))
            submenu.addItem(subItem("Sửa chính tả đồng âm (AI)", #selector(proofreadClipboardAI(_:))))
        }
        submenu.addItem(.separator())
        submenu.addItem(subItem("Chuyển mã VNI Windows → Unicode", #selector(convertClipboardVNI(_:))))
        submenu.addItem(subItem("Chuyển mã TCVN3 (ABC) → Unicode", #selector(convertClipboardTCVN3(_:))))
        submenu.addItem(.separator())
        submenu.addItem(subItem("CHỮ HOA TIẾNG VIỆT", #selector(uppercaseClipboard(_:))))
        submenu.addItem(subItem("chữ thường tiếng việt", #selector(lowercaseClipboard(_:))))
        submenu.addItem(subItem("Viết Hoa Đầu Từ", #selector(titleCaseClipboard(_:))))
        let root = NSMenuItem(title: "Công cụ Clipboard", action: nil, keyEquivalent: "")
        root.submenu = submenu
        return root
    }

    @objc private func copyHistoryClipboardItem(_ sender: NSMenuItem) {
        guard let text = sender.representedObject as? String else { return }
        ClipboardMonitor.copyToPasteboard(text)
    }

    @objc private func showClipboardQuickPopup(_ sender: Any?) {
        let rect = (activeClient as? IMKTextInput).map(clientCaretRect) ?? .zero
        ClipboardPanel.show(caret: rect) { [weak self] text in
            self?.insertClipboardText(text)
        }
    }

    @objc private func showQuickActionPalette(_ sender: Any?) {
        if let active = activeClient as? IMKTextInput {
            toggleQuickActions(for: active)
        } else {
            let clip = NSPasteboard.general.string(forType: .string) ?? ""
            QuickActionPanel.show(caret: .zero, sourceText: clip, replacesSelection: false) { [weak self] transformed in
                ClipboardMonitor.copyToPasteboard(transformed)
                self?.settings.recordClipboard(transformed)
            }
        }
    }

    @objc private func showClipboardManager(_ sender: Any?) {
        SettingsWindow.show(page: .clipboard)
    }

    private func transformClipboard(using mode: TextConverter.LegacyEncoding) {
        let pasteboard = NSPasteboard.general
        guard let current = pasteboard.string(forType: .string), !current.isEmpty else { return }
        let converted = TextConverter.convert(current, mode: mode)
        pasteboard.clearContents()
        pasteboard.setString(converted, forType: .string)
    }

    @objc private func polishClipboardVietnamese(_ sender: Any?) { transformClipboard(using: .polishVietnameseSentence) }
    @objc private func proofreadClipboardSpelling(_ sender: Any?) { transformClipboard(using: .proofreadSpelling) }
    @objc private func normalizeClipboardTeencode(_ sender: Any?) { transformClipboard(using: .normalizeTeencode) }
    @objc private func retroConvertClipboard(_ sender: Any?) { transformClipboard(using: .retroConvertTelexVNI) }
    @objc private func autoPunctuateClipboard(_ sender: Any?) { transformClipboard(using: .autoPunctuate) }
    @objc private func restoreClipboardDiacriticsOffline(_ sender: Any?) { transformClipboard(using: .restoreDiacriticsOffline) }
    @objc private func cleanClipboardFormatting(_ sender: Any?) { transformClipboard(using: .cleanFormatting) }
    @objc private func numberToWordsClipboard(_ sender: Any?) { transformClipboard(using: .numberToVietnameseWords) }
    @objc private func autoConvertClipboard(_ sender: Any?) { transformClipboard(using: .autoToUnicode) }
    @objc private func normalizeClipboardNFC(_ sender: Any?) { transformClipboard(using: .nfdToNFC) }
    @objc private func stripClipboardAccents(_ sender: Any?) { transformClipboard(using: .stripAccents) }
    @objc private func convertClipboardVNI(_ sender: Any?) { transformClipboard(using: .vniWindows) }
    @objc private func convertClipboardTCVN3(_ sender: Any?) { transformClipboard(using: .tcvn3) }
    @objc private func uppercaseClipboard(_ sender: Any?) { transformClipboard(using: .uppercase) }
    @objc private func lowercaseClipboard(_ sender: Any?) { transformClipboard(using: .lowercase) }
    @objc private func titleCaseClipboard(_ sender: Any?) { transformClipboard(using: .titleCase) }

    @available(macOS 26, *)
    @objc private func normalizeClipboardTeencodeAI(_ sender: Any?) {
        runAIClipboardTransform(mode: .normalizeTeencode)
    }

    @available(macOS 26, *)
    @objc private func autoPunctuateClipboardAI(_ sender: Any?) {
        runAIClipboardTransform(mode: .autoPunctuate)
    }

    @available(macOS 26, *)
    @objc private func restoreClipboardDiacriticsAI(_ sender: Any?) {
        runAIClipboardTransform(mode: .restoreDiacritics)
    }

    @available(macOS 26, *)
    @objc private func proofreadClipboardAI(_ sender: Any?) {
        runAIClipboardTransform(mode: .proofreadHomophones)
    }

    @available(macOS 26, *)
    private func runAIClipboardTransform(mode: WritingTaskMode) {
        guard let current = NSPasteboard.general.string(forType: .string), !current.isEmpty else { return }
        Task { @MainActor in
            guard let output = try? await WritingSuggestion.runTask(mode: mode, input: current) else { return }
            ClipboardMonitor.copyToPasteboard(output.text)
            SettingsStore.shared.recordClipboard(output.text)
        }
    }

    private func item(_ title: String, _ action: Selector, on: Bool) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.state = on ? .on : .off
        return item
    }

    @objc private func toggleVietnameseEnabled(_ sender: Any?) {
        let frontApp = NSWorkspace.shared.frontmostApplication
        let bundleID = frontApp?.bundleIdentifier
        let next = !settings.effectiveVietnamese(for: bundleID)
        settings.setVietnamese(next, for: bundleID)
        AppModeMonitor.shared.syncManualToggle(bundleID: bundleID, vietnamese: next)
        applyAppLanguage(for: bundleID)
        if !next { hideSuggestions() }
        if settings.showModeSwitchHUD {
            ModeIndicatorPanel.show(vietnamese: next, appName: frontApp?.localizedName, caret: .zero)
        }
    }
    @objc private func toggleToneStyle(_ sender: Any?) {
        settings.toneStyle = settings.toneStyle == .modern ? .traditional : .modern
    }
    @objc private func toggleSpellCheck(_ sender: Any?) { settings.spellCheck.toggle() }
    @objc private func toggleShortcuts(_ sender: Any?) { settings.shortcutsEnabled.toggle() }
    @objc private func toggleSuggestions(_ sender: Any?) {
        settings.showSuggestions.toggle()
        if !settings.showSuggestions { hideSuggestions() }
    }

    @available(macOS 26, *)
    @objc private func showWriting(_ sender: Any?) {
        var draft = ""
        if let client = client() {
            let selection = client.selectedRange()
            if selection.location != NSNotFound, (1...WritingSuggestion.byteLimit).contains(selection.length),
               let selected = client.attributedSubstring(from: selection)?.string, selected.utf16.count == selection.length {
                draft = selected
            }
        }
        WritingWindow.show(draft: draft)
    }

    nonisolated override func showPreferences(_ sender: Any!) {
        MainActor.assumeIsolated { SettingsWindow.show() }
    }

    @objc private func refreshInputMethodHealth(_ sender: Any?) {
        InputMethodHealth.shared.ensureHealthy(reselect: true)
        let front = NSWorkspace.shared.frontmostApplication
        let activeVI = settings.effectiveVietnamese(for: front?.bundleIdentifier)
        ModeIndicatorPanel.show(vietnamese: activeVI, appName: front?.localizedName, caret: .zero)
    }

    @objc private func showGuide(_ sender: Any?) {
        SettingsWindow.show(page: .typing)
    }
}

