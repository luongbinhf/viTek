package io.github.luongbinhf.vitek.ime

import android.inputmethodservice.InputMethodService
import android.view.KeyEvent
import android.view.View
import android.view.inputmethod.EditorInfo
import android.widget.LinearLayout
import io.github.luongbinhf.vitek.core.InputConnectionAdapter
import io.github.luongbinhf.vitek.core.VitekCoreBridge

/**
 * 100% offline Android InputMethodService backed by CoreRust/vitek-core via JNI.
 * Zero INTERNET permission, strict password/incognito protection, 120Hz Canvas key plane,
 * and Bluetooth/DeX hardware keyboard support (Tab accept, Alt+1..5, Esc raw-key restore).
 */
class VitekInputMethodService : InputMethodService(), KeyPlaneView.KeyListener {
    private var bridge: VitekCoreBridge? = null
    private val directState = InputConnectionAdapter.DirectCommittedState()
    private lateinit var stripView: SuggestionStripView
    private lateinit var keyPlane: KeyPlaneView
    private var currentCandidates: List<VitekCoreBridge.Candidate> = emptyList()
    private var vietnameseEnabled = true
    private var showSuggestions = false
    private var incognitoOrSensitive = false

    override fun onCreate() {
        super.onCreate()
        bridge = VitekCoreBridge()
    }

    override fun onDestroy() {
        bridge?.close()
        bridge = null
        super.onDestroy()
    }

    override fun onCreateInputView(): View {
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
        }
        stripView = SuggestionStripView(this) { _, cand -> acceptCandidate(cand) }
        stripView.visibility = if (showSuggestions) View.VISIBLE else View.GONE
        keyPlane = KeyPlaneView(this, this)
        root.addView(stripView)
        root.addView(keyPlane)
        return root
    }

    override fun onStartInputView(info: EditorInfo?, restarting: Boolean) {
        super.onStartInputView(info, restarting)
        directState.reset()
        val b = bridge ?: return
        val prefs = getSharedPreferences("vitek_backup_v1", MODE_PRIVATE)
        b.setVocabularyPacks(prefs.getString("vocabulary_packs", "") ?: "")
        incognitoOrSensitive = InputConnectionAdapter.isIncognitoOrSensitive(info)
        val forceEnglish = InputConnectionAdapter.shouldForceEnglish(info)
        val effective = !forceEnglish && vietnameseEnabled
        b.setVietnamese(effective)
        if (::keyPlane.isInitialized) {
            keyPlane.setVietnamese(effective)
        }
        updateSuggestions()
    }

    override fun onFinishInputView(finishingInput: Boolean) {
        val b = bridge
        if (b != null) {
            InputConnectionAdapter.applyDirectCommands(currentInputConnection, directState, b.flush())
        }
        directState.reset()
        clearSuggestions()
        super.onFinishInputView(finishingInput)
    }

    override fun onCharacter(ch: Char) {
        val b = bridge ?: return
        val ic = currentInputConnection ?: return
        val res = b.handleKey(ch.code, VitekCoreBridge.EVENT_CHARACTER)
        InputConnectionAdapter.applyDirectCommands(ic, directState, res.commands)
        if (res.passThrough) {
            directState.reset()
            ic.commitText(ch.toString(), 1)
        }
        updateSuggestions()
    }

    override fun onBackspace() {
        val b = bridge ?: return
        val ic = currentInputConnection ?: return
        val res = b.handleKey(0, VitekCoreBridge.EVENT_BACKSPACE)
        InputConnectionAdapter.applyDirectCommands(ic, directState, res.commands)
        if (res.passThrough) {
            directState.reset()
            ic.deleteSurroundingText(1, 0)
        }
        updateSuggestions()
    }

    override fun onEnter() {
        val b = bridge ?: return
        val ic = currentInputConnection ?: return
        val res = b.handleKey(0, VitekCoreBridge.EVENT_BOUNDARY)
        InputConnectionAdapter.applyDirectCommands(ic, directState, res.commands)
        directState.reset()
        ic.commitText("\n", 1)
        clearSuggestions()
    }

    override fun onToggleLanguage() {
        val b = bridge ?: return
        vietnameseEnabled = !vietnameseEnabled
        InputConnectionAdapter.applyDirectCommands(currentInputConnection, directState, b.setVietnamese(vietnameseEnabled))
        directState.reset()
        keyPlane.setVietnamese(vietnameseEnabled)
        clearSuggestions()
    }

    override fun onMoveCursor(delta: Int) {
        val keyCode = if (delta > 0) KeyEvent.KEYCODE_DPAD_RIGHT else KeyEvent.KEYCODE_DPAD_LEFT
        repeat(kotlin.math.abs(delta)) {
            sendDownUpKeyEvents(keyCode)
        }
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent?): Boolean {
        val b = bridge ?: return super.onKeyDown(keyCode, event)
        if (event == null) return super.onKeyDown(keyCode, event)

        // Hardware/DeX shortcuts: Tab accepts #1, Alt+1..5 picks directly, Esc restores raw keys.
        if (currentCandidates.isNotEmpty()) {
            if (keyCode == KeyEvent.KEYCODE_TAB && !event.isShiftPressed && !event.isAltPressed && !event.isCtrlPressed) {
                acceptCandidate(currentCandidates[0])
                return true
            }
            if (event.isAltPressed && keyCode in KeyEvent.KEYCODE_1..KeyEvent.KEYCODE_5) {
                val idx = keyCode - KeyEvent.KEYCODE_1
                if (idx < currentCandidates.size) {
                    acceptCandidate(currentCandidates[idx])
                    return true
                }
            }
        }
        if (keyCode == KeyEvent.KEYCODE_ESCAPE && b.isComposing) {
            InputConnectionAdapter.applyDirectCommands(currentInputConnection, directState, b.restoreRawKeys())
            directState.reset()
            clearSuggestions()
            return true
        }
        return super.onKeyDown(keyCode, event)
    }

    private fun acceptCandidate(cand: VitekCoreBridge.Candidate) {
        val b = bridge ?: return
        val ic = currentInputConnection ?: return
        val insertion = if (cand.appendsSpace) "${cand.text} " else cand.text
        if (cand.expectedSuffix.isNotEmpty() && cand.replacementUtf16Len >= 0) {
            if (InputConnectionAdapter.replaceVerifiedSuffix(ic, directState, cand.expectedSuffix, insertion)) {
                b.discard()
            }
        } else {
            val prevLen = directState.displayed.length
            b.discard()
            directState.reset()
            ic.beginBatchEdit()
            try {
                if (prevLen > 0) {
                    ic.deleteSurroundingText(prevLen, 0)
                }
                ic.commitText(insertion, 1)
            } finally {
                ic.endBatchEdit()
            }
        }
        clearSuggestions()
    }

    private fun updateSuggestions() {
        val b = bridge ?: return
        if (!showSuggestions || incognitoOrSensitive || !b.isVietnamese) {
            clearSuggestions()
            if (::stripView.isInitialized) {
                stripView.visibility = View.GONE
            }
            return
        }
        val before = InputConnectionAdapter.textBeforeCaret(currentInputConnection, 512)
        val prefix = b.composition()
        val context = if (prefix.isEmpty() || before.endsWith(prefix)) before else before + prefix
        currentCandidates = b.suggest(context, prefix, 5, true)
        if (::stripView.isInitialized) {
            stripView.visibility = if (currentCandidates.isEmpty()) View.GONE else View.VISIBLE
            stripView.render(currentCandidates)
        }
    }

    private fun clearSuggestions() {
        currentCandidates = emptyList()
        if (::stripView.isInitialized) {
            stripView.render(emptyList())
        }
    }
}
