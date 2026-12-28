package io.github.luongbinhf.vitek.core;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

/**
 * Pure JVM / Android bridge wrapping CoreRust/vitek-core via C11 JNI (`libvitek_jni` -> `libvitek_core`).
 * Usable verbatim on Android ART and in desktop JDK unit tests (`scripts/verify_android_jni.sh`).
 */
public final class VitekCoreBridge implements AutoCloseable {
    public static final int INPUT_TELEX = 0;
    public static final int INPUT_VNI = 1;
    public static final int TONE_MODERN = 0;
    public static final int TONE_TRADITIONAL = 1;

    public static final int EVENT_CHARACTER = 0;
    public static final int EVENT_BACKSPACE = 1;
    public static final int EVENT_BOUNDARY = 2;

    public static final int CONVERT_PROOFREAD_SPELLING = 17;
    public static final int CONVERT_POLISH_VIETNAMESE = 18;

    static {
        System.loadLibrary("vitek_jni");
    }

    public static final class Command {
        public enum Kind { NONE, MARK, INSERT, MOVE_CARET_LEFT }
        public final Kind kind;
        public final String text;
        public final int backUtf16;
        public final int backChars;

        public Command(Kind kind, String text, int backUtf16, int backChars) {
            this.kind = kind;
            this.text = text;
            this.backUtf16 = backUtf16;
            this.backChars = backChars;
        }
    }

    public static final class KeyResult {
        public final List<Command> commands;
        public final boolean passThrough;

        public KeyResult(List<Command> commands, boolean passThrough) {
            this.commands = commands;
            this.passThrough = passThrough;
        }
    }

    public static final class Candidate {
        public final String text;
        public final String expectedSuffix;
        public final int source;
        public final int score;
        public final int replacementUtf16Len;
        public final boolean appendsSpace;

        public Candidate(String text, String expectedSuffix, int source, int score,
                         int replacementUtf16Len, boolean appendsSpace) {
            this.text = text;
            this.expectedSuffix = expectedSuffix;
            this.source = source;
            this.score = score;
            this.replacementUtf16Len = replacementUtf16Len;
            this.appendsSpace = appendsSpace;
        }
    }

    private long handle;

    public VitekCoreBridge() {
        this(INPUT_TELEX, TONE_MODERN, true, true, true, true, true, true, false, false);
    }

    public VitekCoreBridge(int inputMethod, int toneStyle, boolean autoDetect, boolean spellCheck,
                           boolean restoreInvalid, boolean quickTelexW, boolean smartTypo,
                           boolean keepEnglish, boolean shortcutsInEn, boolean autoTeencode) {
        this.handle = nativeCreateSession(inputMethod, toneStyle, autoDetect, spellCheck,
            restoreInvalid, quickTelexW, smartTypo, keepEnglish, shortcutsInEn, autoTeencode);
    }

    public static int abiVersion() {
        return nativeAbiVersion();
    }

    public static String coreVersion() {
        return nativeCoreVersion();
    }

    public List<Command> setVietnamese(boolean enabled) {
        return unpackCommands(nativeSetVietnamese(handle, enabled));
    }

    public boolean isVietnamese() {
        return nativeIsVietnamese(handle);
    }

    public boolean isComposing() {
        return nativeIsComposing(handle);
    }

    public int setShortcuts(String[] abbrs, String[] expansions) {
        return nativeSetShortcuts(handle, abbrs, expansions);
    }

    public int setCustomEnglishWords(String[] words) {
        return nativeSetCustomEnglishWords(handle, words);
    }

    public int setVocabularyPacks(String csv) {
        return nativeSetVocabularyPacks(handle, csv != null ? csv : "");
    }

    public KeyResult handleKey(int unicodeScalar, int eventKind) {
        boolean[] passOut = new boolean[1];
        String[] packed = nativeHandleKey(handle, unicodeScalar, eventKind, passOut);
        return new KeyResult(unpackCommands(packed), passOut[0]);
    }

    public List<Command> restoreRawKeys() {
        return unpackCommands(nativeRestoreRawKeys(handle));
    }

    public List<Command> flush() {
        return unpackCommands(nativeFlush(handle));
    }

    public void discard() {
        nativeDiscard(handle);
    }

    public boolean resume(String word) {
        return nativeResume(handle, word);
    }

    public String composition() {
        return nativeComposition(handle);
    }

    public List<Candidate> suggest(String context, String prefix, int limit) {
        return suggest(context, prefix, limit, false);
    }

    public List<Candidate> suggest(String context, String prefix, int limit, boolean completePhrases) {
        String[] raw = completePhrases
            ? nativeSuggestEx(handle, context, prefix, limit, true)
            : nativeSuggest(handle, context, prefix, limit);
        List<Candidate> out = new ArrayList<>(raw.length);
        for (String line : raw) {
            String[] parts = line.split("\t", -1);
            if (parts.length >= 6) {
                out.add(new Candidate(
                    parts[0],
                    parts[1],
                    Integer.parseInt(parts[2]),
                    Integer.parseInt(parts[3]),
                    Integer.parseInt(parts[4]),
                    "1".equals(parts[5])
                ));
            }
        }
        return out;
    }

    public static String convertText(String text, int mode) {
        return nativeConvertText(text, mode);
    }

    public static boolean smartShouldCapitalize(String before) {
        return nativeSmartShouldCapitalize(before);
    }

    public static String smartDoubleSpace(String clause) {
        return nativeSmartDoubleSpace(clause);
    }

    public static boolean smartShouldSnapLeft(int scalar, String before) {
        return nativeSmartShouldSnapLeft(scalar, before);
    }

    public static String inlineCalculate(String expr) {
        return nativeInlineCalculate(expr);
    }

    public static String validateBackup(String json) {
        return nativeValidateBackup(json);
    }

    public static String mergeBackup(String localJson, String incomingJson) {
        return nativeMergeBackup(localJson, incomingJson);
    }

    public static String encryptBackup(String json, String passphrase, int iterations) {
        return nativeEncryptBackup(json, passphrase, iterations);
    }

    public static String decryptBackup(String envelopeJson, String passphrase) {
        return nativeDecryptBackup(envelopeJson, passphrase);
    }

    @Override
    public void close() {
        if (handle != 0L) {
            nativeDestroySession(handle);
            handle = 0L;
        }
    }

    private static List<Command> unpackCommands(String[] packed) {
        if (packed == null || packed.length == 0) {
            return Collections.emptyList();
        }
        List<Command> out = new ArrayList<>(packed.length);
        for (String item : packed) {
            if (item == null || item.length() < 2) continue;
            char tag = item.charAt(0);
            String payload = item.substring(2);
            if (tag == 'M') {
                out.add(new Command(Command.Kind.MARK, payload, 0, 0));
            } else if (tag == 'I') {
                out.add(new Command(Command.Kind.INSERT, payload, 0, 0));
            } else if (tag == 'L') {
                String[] nums = payload.split(":");
                int u16 = nums.length > 0 ? Integer.parseInt(nums[0]) : 0;
                int ch = nums.length > 1 ? Integer.parseInt(nums[1]) : 0;
                out.add(new Command(Command.Kind.MOVE_CARET_LEFT, "", u16, ch));
            } else {
                out.add(new Command(Command.Kind.NONE, "", 0, 0));
            }
        }
        return out;
    }

    private static native int nativeAbiVersion();
    private static native String nativeCoreVersion();
    private static native long nativeCreateSession(
        int inputMethod, int toneStyle, boolean autoDetect, boolean spellCheck,
        boolean restoreInvalid, boolean quickTelexW, boolean smartTypo,
        boolean keepEnglish, boolean shortcutsInEn, boolean autoTeencode
    );
    private static native void nativeDestroySession(long handle);
    private static native String[] nativeSetVietnamese(long handle, boolean enabled);
    private static native boolean nativeIsVietnamese(long handle);
    private static native boolean nativeIsComposing(long handle);
    private static native int nativeSetShortcuts(long handle, String[] abbrs, String[] exps);
    private static native int nativeSetCustomEnglishWords(long handle, String[] words);
    private static native int nativeSetVocabularyPacks(long handle, String csv);
    private static native String[] nativeHandleKey(long handle, int unicodeScalar, int eventKind, boolean[] outPassThrough);
    private static native String[] nativeRestoreRawKeys(long handle);
    private static native String[] nativeFlush(long handle);
    private static native void nativeDiscard(long handle);
    private static native boolean nativeResume(long handle, String word);
    private static native String nativeComposition(long handle);
    private static native String[] nativeSuggest(long handle, String context, String prefix, int limit);
    private static native String[] nativeSuggestEx(long handle, String context, String prefix, int limit, boolean completePhrases);
    private static native String nativeConvertText(String text, int mode);
    private static native boolean nativeSmartShouldCapitalize(String before);
    private static native String nativeSmartDoubleSpace(String clause);
    private static native boolean nativeSmartShouldSnapLeft(int scalar, String before);
    private static native String nativeInlineCalculate(String expr);
    private static native String nativeValidateBackup(String json);
    private static native String nativeMergeBackup(String localJson, String incomingJson);
    private static native String nativeEncryptBackup(String json, String passphrase, int iterations);
    private static native String nativeDecryptBackup(String envelopeJson, String passphrase);
}
