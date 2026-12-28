import io.github.luongbinhf.vitek.core.VitekCoreBridge;
import io.github.luongbinhf.vitek.core.VitekCoreBridge.Candidate;
import io.github.luongbinhf.vitek.core.VitekCoreBridge.Command;
import io.github.luongbinhf.vitek.core.VitekCoreBridge.KeyResult;
import java.util.List;

public final class VitekJniSmokeTest {
    private static void check(boolean cond, String msg) {
        if (!cond) throw new AssertionError("FAIL: " + msg);
    }

    private static String typeAscii(VitekCoreBridge bridge, String keys) {
        StringBuilder out = new StringBuilder();
        for (int i = 0; i < keys.length(); i++) {
            char ch = keys.charAt(i);
            KeyResult res = bridge.handleKey(ch, VitekCoreBridge.EVENT_CHARACTER);
            for (Command cmd : res.commands) {
                if (cmd.kind == Command.Kind.INSERT) out.append(cmd.text);
            }
            if (res.passThrough) out.append(ch);
        }
        for (Command cmd : bridge.flush()) {
            if (cmd.kind == Command.Kind.INSERT) out.append(cmd.text);
        }
        return out.toString();
    }

    public static void main(String[] args) {
        // 1. ABI & version
        check(VitekCoreBridge.abiVersion() == 1, "ABI version == 1");
        check(!VitekCoreBridge.coreVersion().isEmpty(), "core version non-empty");

        try (VitekCoreBridge bridge = new VitekCoreBridge()) {
            // 2. Telex typing
            check(typeAscii(bridge, "Tooi yeeu tieengs Vieetj Nam ").equals("Tôi yêu tiếng Việt Nam "), "Telex sentence");
            // 3. VNI auto-detect
            check(typeAscii(bridge, "Tie6ng1 Vie65t ").equals("Tiếng Việt "), "VNI auto-detect");

            // 4. Shortcuts + {{cursor}} backtrack
            check(bridge.setShortcuts(new String[]{"md"}, new String[]{"[{{cursor}}](url)"}) == 1, "setShortcuts");
            bridge.handleKey('m', VitekCoreBridge.EVENT_CHARACTER);
            bridge.handleKey('d', VitekCoreBridge.EVENT_CHARACTER);
            KeyResult trig = bridge.handleKey(' ', VitekCoreBridge.EVENT_CHARACTER);
            check(trig.commands.size() == 2, "shortcut command count");
            check(trig.commands.get(0).text.equals("[](url) "), "shortcut insert");
            check(trig.commands.get(1).backUtf16 == 7 && trig.commands.get(1).backChars == 7, "cursor backtrack");

            // 5. Restore raw keys
            bridge.handleKey('v', VitekCoreBridge.EVENT_CHARACTER);
            bridge.handleKey('i', VitekCoreBridge.EVENT_CHARACTER);
            bridge.handleKey('e', VitekCoreBridge.EVENT_CHARACTER);
            bridge.handleKey('e', VitekCoreBridge.EVENT_CHARACTER);
            bridge.handleKey('t', VitekCoreBridge.EVENT_CHARACTER);
            bridge.handleKey('j', VitekCoreBridge.EVENT_CHARACTER);
            check(bridge.composition().equals("việt"), "composition việt");
            List<Command> restored = bridge.restoreRawKeys();
            check(restored.size() == 1 && restored.get(0).text.equals("vieetj"), "restore raw keys");

            // 6. Resume previous word
            check(bridge.resume("viêt"), "resume viêt");
            bridge.handleKey('j', VitekCoreBridge.EVENT_CHARACTER);
            check(bridge.composition().equals("việt"), "resumed composition việt");
            bridge.discard();

            // 7. Inline calculator dual-output
            check("540.000".equals(VitekCoreBridge.inlineCalculate("=45k*12")), "inlineCalculate");
            List<Candidate> calcCands = bridge.suggest("=45k*12", "", 2);
            check(calcCands.size() == 2, "calc dual output size");
            check("540.000".equals(calcCands.get(0).text), "calc #1");
            check("Năm trăm bốn mươi nghìn".equals(calcCands.get(1).text), "calc #2");

            // 8. Emoji shortcode (4-byte UTF-8 / UTF-16 surrogate pair!)
            List<Candidate> emojiCands = bridge.suggest(":cuoi", "", 3);
            check(!emojiCands.isEmpty() && emojiCands.get(0).text.equals("😂"), "emoji shortcode 😂");

            // 9. Homophone correction
            List<Candidate> homoCands = bridge.suggest("chỉnh chu ", "", 2);
            check(!homoCands.isEmpty() && homoCands.get(0).text.equals("chỉn chu"), "homophone fix");

            // 10. Converters & Smart Punctuation
            check("Toi yeu tieng Viet".equals(VitekCoreBridge.convertText("Tôi yêu tiếng Việt", 2)), "strip accents");
            check("cơ sở dữ liệu".equals(VitekCoreBridge.convertText("co so du lieu", 10)), "restore diacritics");
            check("bo-go-tieng-viet".equals(VitekCoreBridge.convertText("Bộ gõ tiếng Việt", 15)), "url slug");
            check("chỉn chu và chia sẻ".equals(VitekCoreBridge.convertText("chỉnh chu và chia sẽ", VitekCoreBridge.CONVERT_PROOFREAD_SPELLING)), "proofread spelling");
            check("Mọi người ơi không chỉn chu.".equals(VitekCoreBridge.convertText("mng ơi ko chỉnh chu", VitekCoreBridge.CONVERT_POLISH_VIETNAMESE)), "polish Vietnamese");
            check("? ".equals(VitekCoreBridge.smartDoubleSpace("bạn khỏe không")), "smart double space question");
            check(VitekCoreBridge.smartShouldSnapLeft(',', "chào bạn "), "smart snap left");
            check(VitekCoreBridge.smartShouldCapitalize("Xin chào. "), "smart capitalize");

            // 11. Complete-phrase suggestions & calm suppression
            List<Candidate> completeCands = bridge.suggest("cơ sở ", "", 5, true);
            boolean hasDuLieu = completeCands.stream().anyMatch(c -> "dữ liệu".equals(c.text));
            check(hasDuLieu, "complete phrase dữ liệu");
            List<Candidate> quietCands = bridge.suggest("tiếng", "tiếng", 5, true);
            check(quietCands.isEmpty(), "calm suppression on exact word");

            // 12. Cross-platform .vitekbackup v1 validate, secret/OTP stripping & merge
            String dirty = "{\"formatVersion\":1,\"exportedAt\":100,\"settings\":{\"toneStyle\":\"traditional\"},\"customEnglishWords\":[\"Vitek\",\"TypeScript\"],\"pinnedClipboard\":[{\"text\":\"ghp_1234567890abcdefghijklmnopqrstuvwx\",\"alias\":\"tok\",\"ts\":1},{\"text\":\"482910\",\"alias\":\"otp\",\"ts\":2},{\"text\":\"Lời chào\",\"alias\":\"A\",\"ts\":3}]}";
            String normalized = VitekCoreBridge.validateBackup(dirty);
            check(normalized != null && !normalized.contains("ghp_") && !normalized.contains("482910") && normalized.contains("Lời chào"), "backup strips secret and otp");
            check(VitekCoreBridge.validateBackup("{\"formatVersion\":99}") == null, "backup rejects future version");
            String incoming = "{\"formatVersion\":1,\"exportedAt\":200,\"settings\":{\"toneStyle\":\"modern\"},\"shortcuts\":{\"brb\":\"be right back\"}}";
            String merged = VitekCoreBridge.mergeBackup(normalized, incoming);
            check(merged != null && merged.contains("\"toneStyle\": \"modern\"") && merged.contains("\"brb\": \"be right back\""), "backup deterministic merge");

            // 13. Opt-in domain vocabulary packs (tech=1, medical=8 -> bitmask 9)
            check(bridge.setVocabularyPacks("") == 0, "packs off mask == 0");
            check(bridge.suggest("chụp cộng ", "", 5, true).stream().noneMatch(c -> "hưởng từ".equals(c.text)), "medical phrase off");
            check(typeAscii(bridge, "arrhythmia ").equals("arhythmia "), "medical term mangled without pack");
            check(bridge.setVocabularyPacks("tech,medical") == 9, "tech,medical mask == 9");
            check(bridge.suggest("chụp cộng ", "", 5, true).stream().anyMatch(c -> "hưởng từ".equals(c.text)), "medical phrase on");
            check(typeAscii(bridge, "terraform arrhythmia ").equals("terraform arrhythmia "), "pack terms protected");
            check(bridge.setVocabularyPacks("") == 0, "packs cleared");

            // 14. E2EE `.viteksync` v1 round-trip & CSPRNG non-determinism
            String env1 = VitekCoreBridge.encryptBackup(merged, "android-e2ee-pass", 10000);
            String env2 = VitekCoreBridge.encryptBackup(merged, "android-e2ee-pass", 10000);
            check(env1 != null && env2 != null && !env1.equals(env2), "E2EE fresh CSPRNG salt/nonce");
            String decrypted = VitekCoreBridge.decryptBackup(env1, "android-e2ee-pass");
            check(merged.equals(decrypted), "E2EE round-trip exact match");

            // 15. E2EE rejects wrong passphrase & tampered envelope
            check(VitekCoreBridge.decryptBackup(env1, "wrong-pass") == null, "E2EE rejects wrong passphrase");
            String tampered = env1.replace("\"iterations\": 10000", "\"iterations\": 10001");
            check(VitekCoreBridge.decryptBackup(tampered, "android-e2ee-pass") == null, "E2EE rejects tampered header");
        }

        System.out.println("PASS VitekJniSmokeTest (15/15 JNI scenarios)");
    }
}
