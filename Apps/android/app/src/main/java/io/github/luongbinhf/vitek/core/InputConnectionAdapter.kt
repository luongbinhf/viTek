package io.github.luongbinhf.vitek.core

import android.text.InputType
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputConnection

/**
 * Verified InputConnection adapter guarding password/incognito/structured ASCII fields
 * and checking surrounding text before deleting any suffix.
 */
object InputConnectionAdapter {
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

    fun applyCommands(ic: InputConnection?, commands: List<VitekCoreBridge.Command>) {
        if (ic == null) return
        ic.beginBatchEdit()
        try {
            for (cmd in commands) {
                when (cmd.kind) {
                    VitekCoreBridge.Command.Kind.MARK -> {
                        if (cmd.text.isEmpty()) {
                            ic.finishComposingText()
                        } else {
                            ic.setComposingText(cmd.text, 1)
                        }
                    }
                    VitekCoreBridge.Command.Kind.INSERT -> {
                        ic.commitText(cmd.text, 1)
                    }
                    VitekCoreBridge.Command.Kind.MOVE_CARET_LEFT -> {
                        val before = textBeforeCaret(ic, maxChars = cmd.backUtf16 + 16)
                        if (before.length >= cmd.backUtf16) {
                            val target = before.length - cmd.backUtf16
                            val extracted = ic.getExtractedText(android.view.inputmethod.ExtractedTextRequest(), 0)
                            if (extracted != null) {
                                val caret = extracted.selectionStart - cmd.backUtf16
                                if (caret >= 0) {
                                    ic.setSelection(caret, caret)
                                }
                            } else {
                                @Suppress("UNUSED_VARIABLE")
                                val unused = target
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

    fun replaceVerifiedSuffix(
        ic: InputConnection?,
        expectedSuffix: String,
        replacement: String,
        composingText: String
    ): Boolean {
        if (ic == null) return false
        val before = textBeforeCaret(ic, maxChars = expectedSuffix.length + composingText.length + 16)
        val combined = if (composingText.isEmpty()) before else before + composingText
        if (!combined.endsWith(expectedSuffix)) {
            return false
        }
        ic.beginBatchEdit()
        try {
            if (composingText.isNotEmpty()) {
                ic.setComposingText("", 1)
                val extraDelete = expectedSuffix.length - composingText.length
                if (extraDelete > 0) {
                    ic.deleteSurroundingText(extraDelete, 0)
                }
            } else {
                ic.deleteSurroundingText(expectedSuffix.length, 0)
            }
            ic.commitText(replacement, 1)
        } finally {
            ic.endBatchEdit()
        }
        return true
    }
}
