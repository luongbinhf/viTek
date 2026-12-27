package io.github.luongbinhf.vitek.core

import android.text.InputType
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputConnection

/**
 * Verified zero-underline InputConnection adapter:
 * - Guards password, incognito (`IME_FLAG_NO_PERSONALIZED_LEARNING`), and structured ASCII fields.
 * - Uses minimal UTF-16 diff (`deleteSurroundingText` + `commitText`) instead of `setComposingText`,
 *   avoiding Android's composing underline and Chrome/WebView duplication glitches.
 */
object InputConnectionAdapter {
    class DirectCommittedState {
        var displayed: String = ""
            internal set

        fun reset() {
            displayed = ""
        }
    }

    fun shouldForceEnglish(info: EditorInfo?): Boolean {
        if (info == null) return false
        val klass = info.inputType and InputType.TYPE_MASK_CLASS
        val variation = info.inputType and InputType.TYPE_MASK_VARIATION
        if (klass == InputType.TYPE_CLASS_NUMBER || klass == InputType.TYPE_CLASS_PHONE) {
            return true
        }
        if (klass == InputType.TYPE_CLASS_TEXT) {
            if (variation == InputType.TYPE_TEXT_VARIATION_PASSWORD ||
                variation == InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD ||
                variation == InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD ||
                variation == InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS ||
                variation == InputType.TYPE_TEXT_VARIATION_WEB_EMAIL_ADDRESS ||
                variation == InputType.TYPE_TEXT_VARIATION_URI
            ) {
                return true
            }
        }
        return false
    }

    fun isIncognitoOrSensitive(info: EditorInfo?): Boolean {
        if (info == null) return false
        if ((info.imeOptions and EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING) != 0) {
            return true
        }
        return shouldForceEnglish(info)
    }

    fun textBeforeCaret(ic: InputConnection?, maxChars: Int = 512): String {
        return ic?.getTextBeforeCursor(maxChars, 0)?.toString() ?: ""
    }

    /**
     * Applies engine commands directly as committed text using minimal UTF-16 prefix diff.
     * Never calls `setComposingText`, guaranteeing zero composing underline on Android.
     */
    fun applyDirectCommands(
        ic: InputConnection?,
        state: DirectCommittedState,
        commands: List<VitekCoreBridge.Command>
    ) {
        if (ic == null || commands.isEmpty()) return
        if (state.displayed.isNotEmpty()) {
            val before = textBeforeCaret(ic, maxChars = state.displayed.length + 4)
            if (before.isNotEmpty() && !before.endsWith(state.displayed)) {
                state.reset()
            }
        }
        ic.beginBatchEdit()
        try {
            for (cmd in commands) {
                when (cmd.kind) {
                    VitekCoreBridge.Command.Kind.MARK -> {
                        applyMinimalDiff(ic, state.displayed, cmd.text)
                        state.displayed = cmd.text
                    }
                    VitekCoreBridge.Command.Kind.INSERT -> {
                        applyMinimalDiff(ic, state.displayed, cmd.text)
                        state.displayed = ""
                    }
                    VitekCoreBridge.Command.Kind.MOVE_CARET_LEFT -> {
                        if (cmd.backUtf16 > 0) {
                            val extracted = ic.getExtractedText(android.view.inputmethod.ExtractedTextRequest(), 0)
                            if (extracted != null) {
                                val caret = extracted.selectionStart - cmd.backUtf16
                                if (caret >= 0) {
                                    ic.setSelection(caret, caret)
                                }
                            }
                        }
                    }
                    VitekCoreBridge.Command.Kind.NONE -> Unit
                }
            }
        } finally {
            ic.endBatchEdit()
        }
    }

    private fun applyMinimalDiff(ic: InputConnection, current: String, target: String) {
        val maxCommon = minOf(current.length, target.length)
        var common = 0
        while (common < maxCommon && current[common] == target[common]) {
            common += 1
        }
        // Keep UTF-16 surrogate pairs intact.
        if (common > 0 && Character.isHighSurrogate(current[common - 1])) {
            common -= 1
        }
        val deleteLen = current.length - common
        if (deleteLen > 0) {
            ic.deleteSurroundingText(deleteLen, 0)
        }
        if (common < target.length) {
            ic.commitText(target.substring(common), 1)
        }
    }

    fun replaceVerifiedSuffix(
        ic: InputConnection?,
        state: DirectCommittedState,
        expectedSuffix: String,
        replacement: String
    ): Boolean {
        if (ic == null) return false
        val before = textBeforeCaret(ic, maxChars = expectedSuffix.length + state.displayed.length + 16)
        if (!before.endsWith(expectedSuffix)) {
            return false
        }
        ic.beginBatchEdit()
        try {
            ic.deleteSurroundingText(expectedSuffix.length, 0)
            ic.commitText(replacement, 1)
            state.reset()
        } finally {
            ic.endBatchEdit()
        }
        return true
    }
}
