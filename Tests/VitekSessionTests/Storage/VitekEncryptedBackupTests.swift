import Foundation
import Testing
@testable import VitekSession

@Suite struct VitekEncryptedBackupTests {
    private func hex(_ string: String) -> [UInt8] {
        let clean = string.filter { !$0.isWhitespace && $0 != ":" }
        var out: [UInt8] = []
        var idx = clean.startIndex
        while idx < clean.endIndex {
            let next = clean.index(idx, offsetBy: 2)
            out.append(UInt8(clean[idx..<next], radix: 16)!)
            idx = next
        }
        return out
    }

    @Test func rfc4231HMACSHA256MatchesTC2() {
        let mac = VitekEncryptedBackup.hmacSHA256(
            key: Array("Jefe".utf8),
            message: Array("what do ya want for nothing?".utf8)
        )
        #expect(mac == hex("5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843"))
    }

    @Test func pbkdf2HMACSHA256MatchesKnownVectors() {
        let dk1 = VitekEncryptedBackup.pbkdf2HMACSHA256(
            password: Array("password".utf8),
            salt: Array("salt".utf8),
            iterations: 1,
            keyLength: 32
        )
        #expect(dk1 == hex("120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b"))

        let dk4096 = VitekEncryptedBackup.pbkdf2HMACSHA256(
            password: Array("password".utf8),
            salt: Array("salt".utf8),
            iterations: 4096,
            keyLength: 32
        )
        #expect(dk4096 == hex("c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a"))
    }

    @Test func rfc8439SunscreenVectorMatches() {
        let key = hex("808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9f")
        let nonce = hex("070000004041424344454647")
        let aad = hex("50515253c0c1c2c3c4c5c6c7")
        let pt = Array("Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, sunscreen would be it.".utf8)
        let expectedCT = hex(
            "d31a8d34648e60db7b86afbc53ef7ec2a4aded51296e08fea9e2b5a736ee62d6"
            + "3dbea45e8ca9671282fafb69da92728b1a71de0a9e060b2905d6a5b67ecd3b36"
            + "92ddbd7f2d778b8c9803aee328091b58fab324e4fad675945585808b4831d7bc"
            + "3ff4def08e4b7a9de576d26586cec64b6116"
        )
        let expectedTag = hex("1ae10b594f09e26a7e902ecbd0600691")

        let sealed = VitekEncryptedBackup.chacha20Poly1305Seal(key: key, nonce: nonce, aad: aad, plaintext: pt)
        #expect(Array(sealed[0..<pt.count]) == expectedCT)
        #expect(Array(sealed[pt.count..<sealed.count]) == expectedTag)

        let opened = VitekEncryptedBackup.chacha20Poly1305Open(key: key, nonce: nonce, aad: aad, sealed: sealed)
        #expect(opened == pt)

        var bad = sealed
        bad[0] ^= 0x01
        #expect(VitekEncryptedBackup.chacha20Poly1305Open(key: key, nonce: nonce, aad: aad, sealed: bad) == nil)
    }

    @Test func sealAndOpenStripsSecretsAndRejectsTampering() throws {
        let bundle = VitekBackupBundle(
            exportedAt: 1_735_000_000,
            settings: ["toneStyle": "modern", "vocabularyPacks": "tech,finance"],
            shortcuts: ["ko": "không"],
            customEnglishWords: ["viTek", "Rust"],
            pinnedClipboard: [
                ClipboardItem(text: "sk_" + "live_" + String(repeating: "a", count: 24), alias: "bad", isPinned: true, timestamp: 1),
                ClipboardItem(text: "482910", alias: "otp", isPinned: true, timestamp: 2),
                ClipboardItem(text: "Xin chào Việt Nam 😀", alias: "Chào", isPinned: true, timestamp: 3),
            ]
        )

        let env1 = try VitekEncryptedBackup.seal(bundle, passphrase: "mat-khau-manh-2026", iterations: VitekEncryptedBackup.minIterations)
        let env2 = try VitekEncryptedBackup.seal(bundle, passphrase: "mat-khau-manh-2026", iterations: VitekEncryptedBackup.minIterations)
        #expect(env1 != env2)
        #expect(!env1.contains("Xin chào"))
        #expect(!env1.contains("sk_live_"))

        let opened = try VitekEncryptedBackup.open(env1, passphrase: "mat-khau-manh-2026")
        #expect(opened == bundle)
        #expect(opened.pinnedClipboard.count == 1)
        #expect(opened.pinnedClipboard[0].text == "Xin chào Việt Nam 😀")

        #expect(throws: VitekEncryptedBackupError.authenticationFailed) {
            _ = try VitekEncryptedBackup.open(env1, passphrase: "sai-mat-khau")
        }
        let tamperedIter = env1.replacingOccurrences(
            of: "\"iterations\": \(VitekEncryptedBackup.minIterations)",
            with: "\"iterations\": \(VitekEncryptedBackup.minIterations + 1)"
        )
        #expect(throws: VitekEncryptedBackupError.authenticationFailed) {
            _ = try VitekEncryptedBackup.open(tamperedIter, passphrase: "mat-khau-manh-2026")
        }
    }

    @Test func defaultIterationsRoundTrip() throws {
        let bundle = VitekBackupBundle(exportedAt: 42, settings: ["toneStyle": "traditional"])
        let envelope = try VitekEncryptedBackup.seal(bundle, passphrase: "default-iter-passphrase")
        #expect(envelope.contains("\"iterations\": \(VitekEncryptedBackup.defaultIterations)"))
        let opened = try VitekEncryptedBackup.open(envelope, passphrase: "default-iter-passphrase")
        #expect(opened == bundle)
    }

    @Test func deterministicEnvelopeMatchesBase64Contract() throws {
        let bundle = VitekBackupBundle(exportedAt: 100, shortcuts: ["brb": "be right back"])
        let salt = Array<UInt8>(0..<16)
        let nonce = Array<UInt8>(100..<112)
        let e1 = try VitekEncryptedBackup.sealDeterministic(bundle, passphrase: "pw", salt: salt, nonce: nonce, iterations: 10_000)
        let e2 = try VitekEncryptedBackup.sealDeterministic(bundle, passphrase: "pw", salt: salt, nonce: nonce, iterations: 10_000)
        #expect(e1 == e2)
        let opened = try VitekEncryptedBackup.open(e1, passphrase: "pw")
        #expect(opened == bundle)
    }
}
