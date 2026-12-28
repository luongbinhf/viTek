#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

public enum VitekEncryptedBackupError: Error, Equatable, Sendable {
    case emptyPassphrase
    case invalidIterations(Int)
    case invalidSaltLength(Int)
    case invalidNonceLength(Int)
    case rngFailed
    case oversizedInput(Int)
    case malformedJSON(String)
    case unsupportedVersion(Int)
    case unsupportedAlgorithm(String)
    case invalidBase64
    case authenticationFailed
    case invalidUTF8Payload
    case underlyingBackup(VitekBackupError)
}

/// Pure-Swift, zero-Foundation end-to-end encrypted `.viteksync` v1 envelope.
///
/// Cryptographic suite (RFC-standardized, zero external dependencies):
/// - KDF: `pbkdf2-hmac-sha256` (RFC 8018 / FIPS 180-4 / RFC 2104), 16-byte OS CSPRNG salt, default 210,000 iterations.
/// - AEAD: `chacha20-poly1305` (RFC 8439), 12-byte OS CSPRNG nonce, 16-byte Poly1305 tag verified in constant time.
/// - AAD: `vitek-e2ee-v1|pbkdf2-hmac-sha256|<iterations>|chacha20-poly1305|<salt_b64>|<nonce_b64>`
///   binds every envelope header field to the authentication tag so header tampering fails cleanly.
public enum VitekEncryptedBackup {
    public static let currentFormatVersion = 1
    public static let kdfName = "pbkdf2-hmac-sha256"
    public static let cipherName = "chacha20-poly1305"
    public static let defaultIterations = 210_000
    public static let minIterations = 10_000
    public static let maxIterations = 2_000_000
    public static let saltByteCount = 16
    public static let nonceByteCount = 12
    public static let tagByteCount = 16
    public static let maxEnvelopeUTF8Bytes = 3 * 1_024 * 1_024

    public static func seal(
        _ bundle: VitekBackupBundle,
        passphrase: String,
        iterations: Int = defaultIterations
    ) throws -> String {
        let salt = try randomBytes(count: saltByteCount)
        let nonce = try randomBytes(count: nonceByteCount)
        return try sealDeterministic(
            bundle,
            passphrase: passphrase,
            salt: salt,
            nonce: nonce,
            iterations: iterations
        )
    }

    public static func sealDeterministic(
        _ bundle: VitekBackupBundle,
        passphrase: String,
        salt: [UInt8],
        nonce: [UInt8],
        iterations: Int = defaultIterations
    ) throws -> String {
        guard !passphrase.isEmpty else { throw VitekEncryptedBackupError.emptyPassphrase }
        guard iterations >= minIterations && iterations <= maxIterations else {
            throw VitekEncryptedBackupError.invalidIterations(iterations)
        }
        guard salt.count == saltByteCount else {
            throw VitekEncryptedBackupError.invalidSaltLength(salt.count)
        }
        guard nonce.count == nonceByteCount else {
            throw VitekEncryptedBackupError.invalidNonceLength(nonce.count)
        }

        // Canonical `.vitekbackup` encoding guarantees secrets & OTPs are stripped before encryption.
        let plaintext = Array(bundle.encode().utf8)
        let key = pbkdf2HMACSHA256(
            password: Array(passphrase.utf8),
            salt: salt,
            iterations: iterations,
            keyLength: 32
        )

        let saltB64 = base64Encode(salt)
        let nonceB64 = base64Encode(nonce)
        let aad = Array(makeAAD(iterations: iterations, saltB64: saltB64, nonceB64: nonceB64).utf8)

        let sealed = chacha20Poly1305Seal(key: key, nonce: nonce, aad: aad, plaintext: plaintext)
        let ciphertextB64 = base64Encode(sealed)

        return "{\n"
            + "  \"formatVersion\": \(currentFormatVersion),\n"
            + "  \"kdf\": \"\(kdfName)\",\n"
            + "  \"iterations\": \(iterations),\n"
            + "  \"cipher\": \"\(cipherName)\",\n"
            + "  \"salt\": \"\(saltB64)\",\n"
            + "  \"nonce\": \"\(nonceB64)\",\n"
            + "  \"ciphertext\": \"\(ciphertextB64)\"\n"
            + "}\n"
    }

    public static func open(
        _ envelopeJSON: String,
        passphrase: String
    ) throws -> VitekBackupBundle {
        guard !passphrase.isEmpty else { throw VitekEncryptedBackupError.emptyPassphrase }
        let byteCount = envelopeJSON.utf8.count
        guard byteCount <= maxEnvelopeUTF8Bytes else {
            throw VitekEncryptedBackupError.oversizedInput(byteCount)
        }

        var reader = EnvelopeJSONReader(envelopeJSON)
        let root = try reader.parseObject()
        reader.skipWhitespace()
        guard reader.isAtEnd else {
            throw VitekEncryptedBackupError.malformedJSON("trailing characters")
        }

        guard case .int(let version) = root["formatVersion"] else {
            throw VitekEncryptedBackupError.malformedJSON("missing or invalid formatVersion")
        }
        guard version == currentFormatVersion else {
            throw VitekEncryptedBackupError.unsupportedVersion(version)
        }

        guard case .string(let kdf) = root["kdf"], kdf == kdfName else {
            throw VitekEncryptedBackupError.unsupportedAlgorithm("kdf")
        }
        guard case .string(let cipher) = root["cipher"], cipher == cipherName else {
            throw VitekEncryptedBackupError.unsupportedAlgorithm("cipher")
        }
        guard case .int(let iterations) = root["iterations"] else {
            throw VitekEncryptedBackupError.malformedJSON("missing or invalid iterations")
        }
        guard iterations >= minIterations && iterations <= maxIterations else {
            throw VitekEncryptedBackupError.invalidIterations(iterations)
        }

        guard case .string(let saltB64) = root["salt"],
              case .string(let nonceB64) = root["nonce"],
              case .string(let ciphertextB64) = root["ciphertext"] else {
            throw VitekEncryptedBackupError.malformedJSON("missing envelope binary fields")
        }

        let salt = try base64Decode(saltB64)
        guard salt.count == saltByteCount else {
            throw VitekEncryptedBackupError.invalidSaltLength(salt.count)
        }
        let nonce = try base64Decode(nonceB64)
        guard nonce.count == nonceByteCount else {
            throw VitekEncryptedBackupError.invalidNonceLength(nonce.count)
        }
        let sealed = try base64Decode(ciphertextB64)
        guard sealed.count >= tagByteCount else {
            throw VitekEncryptedBackupError.authenticationFailed
        }

        let key = pbkdf2HMACSHA256(
            password: Array(passphrase.utf8),
            salt: salt,
            iterations: iterations,
            keyLength: 32
        )
        let aad = Array(makeAAD(iterations: iterations, saltB64: saltB64, nonceB64: nonceB64).utf8)
        guard let plaintext = chacha20Poly1305Open(key: key, nonce: nonce, aad: aad, sealed: sealed) else {
            throw VitekEncryptedBackupError.authenticationFailed
        }
        guard let jsonString = decodeStrictUTF8(plaintext) else {
            throw VitekEncryptedBackupError.invalidUTF8Payload
        }
        do {
            return try VitekBackupBundle.decode(jsonString)
        } catch let err as VitekBackupError {
            throw VitekEncryptedBackupError.underlyingBackup(err)
        }
    }

    static func makeAAD(iterations: Int, saltB64: String, nonceB64: String) -> String {
        "vitek-e2ee-v1|\(kdfName)|\(iterations)|\(cipherName)|\(saltB64)|\(nonceB64)"
    }

    private static func decodeStrictUTF8(_ bytes: [UInt8]) -> String? {
        var decoder = UTF8()
        var iter = bytes.makeIterator()
        var scalars: [Unicode.Scalar] = []
        scalars.reserveCapacity(bytes.count)
        while true {
            switch decoder.decode(&iter) {
            case .scalarValue(let scalar):
                scalars.append(scalar)
            case .emptyInput:
                var s = String()
                s.unicodeScalars.append(contentsOf: scalars)
                return s
            case .error:
                return nil
            }
        }
    }

    // MARK: - OS CSPRNG

    static func randomBytes(count: Int) throws -> [UInt8] {
        guard count > 0 else { return [] }
        var bytes = [UInt8](repeating: 0, count: count)
        #if canImport(Darwin)
        bytes.withUnsafeMutableBytes { buf in
            if let base = buf.baseAddress {
                arc4random_buf(base, buf.count)
            }
        }
        return bytes
        #elseif canImport(Glibc)
        let fd = Glibc.open("/dev/urandom", O_RDONLY)
        guard fd >= 0 else { throw VitekEncryptedBackupError.rngFailed }
        defer { _ = Glibc.close(fd) }
        var offset = 0
        while offset < count {
            let n = bytes.withUnsafeMutableBytes { buf -> Int in
                guard let base = buf.baseAddress else { return -1 }
                return Glibc.read(fd, base.advanced(by: offset), count - offset)
            }
            if n < 0 {
                if errno == EINTR { continue }
                throw VitekEncryptedBackupError.rngFailed
            }
            if n == 0 {
                throw VitekEncryptedBackupError.rngFailed
            }
            offset += n
        }
        return bytes
        #else
        throw VitekEncryptedBackupError.rngFailed
        #endif
    }

    // MARK: - SHA-256 (FIPS 180-4)

    private static let sha256K: [UInt32] = [
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
        0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
        0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
        0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
        0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
        0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
        0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
    ]

    struct SHA256State {
        var h0: UInt32 = 0x6a09e667
        var h1: UInt32 = 0xbb67ae85
        var h2: UInt32 = 0x3c6ef372
        var h3: UInt32 = 0xa54ff53a
        var h4: UInt32 = 0x510e527f
        var h5: UInt32 = 0x9b05688c
        var h6: UInt32 = 0x1f83d9ab
        var h7: UInt32 = 0x5be0cd19
        var buf = [UInt8](repeating: 0, count: 64)
        var bufLen: Int = 0
        var totalBytes: UInt64 = 0

        mutating func update(_ data: [UInt8]) {
            updateSlice(data, offset: 0, count: data.count)
        }

        mutating func updateSlice(_ data: [UInt8], offset: Int, count: Int) {
            var idx = offset
            let end = offset + count
            totalBytes &+= UInt64(count)
            while idx < end {
                let take = min(64 - bufLen, end - idx)
                for i in 0..<take {
                    buf[bufLen + i] = data[idx + i]
                }
                bufLen += take
                idx += take
                if bufLen == 64 {
                    compress(buf)
                    bufLen = 0
                }
            }
        }

        mutating func compress(_ block: [UInt8]) {
            var w = [UInt32](repeating: 0, count: 64)
            for i in 0..<16 {
                let j = i * 4
                w[i] = (UInt32(block[j]) << 24)
                    | (UInt32(block[j + 1]) << 16)
                    | (UInt32(block[j + 2]) << 8)
                    | UInt32(block[j + 3])
            }
            for i in 16..<64 {
                let w15 = w[i - 15]
                let w2 = w[i - 2]
                let s0 = rotr32(w15, 7) ^ rotr32(w15, 18) ^ (w15 >> 3)
                let s1 = rotr32(w2, 17) ^ rotr32(w2, 19) ^ (w2 >> 10)
                w[i] = w[i - 16] &+ s0 &+ w[i - 7] &+ s1
            }

            var a = h0, b = h1, c = h2, d = h3
            var e = h4, f = h5, g = h6, h = h7

            for i in 0..<64 {
                let s1 = rotr32(e, 6) ^ rotr32(e, 11) ^ rotr32(e, 25)
                let ch = (e & f) ^ ((~e) & g)
                let temp1 = h &+ s1 &+ ch &+ sha256K[i] &+ w[i]
                let s0 = rotr32(a, 2) ^ rotr32(a, 13) ^ rotr32(a, 22)
                let maj = (a & b) ^ (a & c) ^ (b & c)
                let temp2 = s0 &+ maj

                h = g
                g = f
                f = e
                e = d &+ temp1
                d = c
                c = b
                b = a
                a = temp1 &+ temp2
            }

            h0 &+= a; h1 &+= b; h2 &+= c; h3 &+= d
            h4 &+= e; h5 &+= f; h6 &+= g; h7 &+= h
        }

        mutating func finalize() -> [UInt8] {
            let bitLen = totalBytes &* 8
            buf[bufLen] = 0x80
            bufLen += 1
            if bufLen > 56 {
                for i in bufLen..<64 { buf[i] = 0 }
                compress(buf)
                bufLen = 0
            }
            for i in bufLen..<56 { buf[i] = 0 }
            for i in 0..<8 {
                buf[56 + i] = UInt8(truncatingIfNeeded: bitLen >> UInt64(56 - i * 8))
            }
            compress(buf)
            var out = [UInt8](repeating: 0, count: 32)
            writeBE32(h0, to: &out, at: 0)
            writeBE32(h1, to: &out, at: 4)
            writeBE32(h2, to: &out, at: 8)
            writeBE32(h3, to: &out, at: 12)
            writeBE32(h4, to: &out, at: 16)
            writeBE32(h5, to: &out, at: 20)
            writeBE32(h6, to: &out, at: 24)
            writeBE32(h7, to: &out, at: 28)
            return out
        }

        /// Fast specialization for a 32-byte message appended right after a single 64-byte midstate block.
        func finalizeWith32ByteMessage(_ msg: [UInt8], out: inout [UInt8]) {
            var block = [UInt8](repeating: 0, count: 64)
            for i in 0..<32 { block[i] = msg[i] }
            block[32] = 0x80
            // Total length = (64 + 32) bytes = 768 bits = 0x0300.
            block[62] = 0x03
            block[63] = 0x00
            var copy = self
            copy.compress(block)
            writeBE32(copy.h0, to: &out, at: 0)
            writeBE32(copy.h1, to: &out, at: 4)
            writeBE32(copy.h2, to: &out, at: 8)
            writeBE32(copy.h3, to: &out, at: 12)
            writeBE32(copy.h4, to: &out, at: 16)
            writeBE32(copy.h5, to: &out, at: 20)
            writeBE32(copy.h6, to: &out, at: 24)
            writeBE32(copy.h7, to: &out, at: 28)
        }
    }

    static func sha256(_ data: [UInt8]) -> [UInt8] {
        var state = SHA256State()
        state.update(data)
        return state.finalize()
    }

    // MARK: - HMAC-SHA256 (RFC 2104)

    private static func hmacMidstates(key: [UInt8]) -> (inner: SHA256State, outer: SHA256State) {
        let k = key.count > 64 ? sha256(key) : key
        var ipad = [UInt8](repeating: 0x36, count: 64)
        var opad = [UInt8](repeating: 0x5c, count: 64)
        for i in 0..<k.count {
            ipad[i] ^= k[i]
            opad[i] ^= k[i]
        }
        var inner = SHA256State()
        inner.update(ipad)
        var outer = SHA256State()
        outer.update(opad)
        return (inner, outer)
    }

    static func hmacSHA256(key: [UInt8], message: [UInt8]) -> [UInt8] {
        var (inner, outer) = hmacMidstates(key: key)
        inner.update(message)
        let innerDigest = inner.finalize()
        outer.update(innerDigest)
        return outer.finalize()
    }

    // MARK: - PBKDF2-HMAC-SHA256 (RFC 8018)

    static func pbkdf2HMACSHA256(
        password: [UInt8],
        salt: [UInt8],
        iterations: Int,
        keyLength: Int
    ) -> [UInt8] {
        let (innerBase, outerBase) = hmacMidstates(key: password)
        let blocks = (keyLength + 31) / 32
        var dk = [UInt8]()
        dk.reserveCapacity(blocks * 32)

        var u = [UInt8](repeating: 0, count: 32)
        var t = [UInt8](repeating: 0, count: 32)
        var tmp = [UInt8](repeating: 0, count: 32)

        for blockIndex in 1...blocks {
            var inner = innerBase
            inner.update(salt)
            let be = [
                UInt8(truncatingIfNeeded: blockIndex >> 24),
                UInt8(truncatingIfNeeded: blockIndex >> 16),
                UInt8(truncatingIfNeeded: blockIndex >> 8),
                UInt8(truncatingIfNeeded: blockIndex),
            ]
            inner.update(be)
            let digest1 = inner.finalize()
            outerBase.finalizeWith32ByteMessage(digest1, out: &u)
            for j in 0..<32 { t[j] = u[j] }

            if iterations > 1 {
                for _ in 1..<iterations {
                    innerBase.finalizeWith32ByteMessage(u, out: &tmp)
                    outerBase.finalizeWith32ByteMessage(tmp, out: &u)
                    for j in 0..<32 { t[j] ^= u[j] }
                }
            }
            dk.append(contentsOf: t)
        }
        if dk.count > keyLength {
            dk.removeSubrange(keyLength..<dk.count)
        }
        return dk
    }

    // MARK: - ChaCha20-Poly1305 AEAD (RFC 8439)

    private static func chacha20QuarterRound(_ s: inout [UInt32], _ a: Int, _ b: Int, _ c: Int, _ d: Int) {
        s[a] &+= s[b]; s[d] ^= s[a]; s[d] = rotl32(s[d], 16)
        s[c] &+= s[d]; s[b] ^= s[c]; s[b] = rotl32(s[b], 12)
        s[a] &+= s[b]; s[d] ^= s[a]; s[d] = rotl32(s[d], 8)
        s[c] &+= s[d]; s[b] ^= s[c]; s[b] = rotl32(s[b], 7)
    }

    private static func chacha20Block(key: [UInt8], counter: UInt32, nonce: [UInt8]) -> [UInt8] {
        var initState: [UInt32] = [
            0x61707865, 0x3320646e, 0x79622d32, 0x6b206574,
            loadLE32(key, 0), loadLE32(key, 4), loadLE32(key, 8), loadLE32(key, 12),
            loadLE32(key, 16), loadLE32(key, 20), loadLE32(key, 24), loadLE32(key, 28),
            counter, loadLE32(nonce, 0), loadLE32(nonce, 4), loadLE32(nonce, 8),
        ]
        var x = initState
        for _ in 0..<10 {
            chacha20QuarterRound(&x, 0, 4, 8, 12)
            chacha20QuarterRound(&x, 1, 5, 9, 13)
            chacha20QuarterRound(&x, 2, 6, 10, 14)
            chacha20QuarterRound(&x, 3, 7, 11, 15)
            chacha20QuarterRound(&x, 0, 5, 10, 15)
            chacha20QuarterRound(&x, 1, 6, 11, 12)
            chacha20QuarterRound(&x, 2, 7, 8, 13)
            chacha20QuarterRound(&x, 3, 4, 9, 14)
        }
        var out = [UInt8](repeating: 0, count: 64)
        for i in 0..<16 {
            initState[i] &+= x[i]
            writeLE32(initState[i], to: &out, at: i * 4)
        }
        return out
    }

    private static func chacha20XOR(key: [UInt8], nonce: [UInt8], initialCounter: UInt32, input: [UInt8]) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: input.count)
        var counter = initialCounter
        var offset = 0
        while offset < input.count {
            let block = chacha20Block(key: key, counter: counter, nonce: nonce)
            let take = min(64, input.count - offset)
            for i in 0..<take {
                out[offset + i] = input[offset + i] ^ block[i]
            }
            offset += take
            counter &+= 1
        }
        return out
    }

    /// Poly1305 using 5×26-bit limbs in `UInt64` (overflow-free, no `UInt128` required).
    private static func poly1305Tag(key: [UInt8], message: [UInt8]) -> [UInt8] {
        let t0 = UInt64(loadLE32(key, 0))
        let t1 = UInt64(loadLE32(key, 4))
        let t2 = UInt64(loadLE32(key, 8))
        let t3 = UInt64(loadLE32(key, 12))

        // Clamp r according to RFC 8439 §2.5.1.
        let r0 = t0 & 0x3ffffff
        let r1 = ((t0 >> 26) | (t1 << 6)) & 0x3ffff03
        let r2 = ((t1 >> 20) | (t2 << 12)) & 0x3ffc0ff
        let r3 = ((t2 >> 14) | (t3 << 18)) & 0x3f03fff
        let r4 = (t3 >> 8) & 0x00fffff

        let s1 = r1 * 5
        let s2 = r2 * 5
        let s3 = r3 * 5
        let s4 = r4 * 5

        var h0: UInt64 = 0
        var h1: UInt64 = 0
        var h2: UInt64 = 0
        var h3: UInt64 = 0
        var h4: UInt64 = 0

        var offset = 0
        var block = [UInt8](repeating: 0, count: 16)
        while offset < message.count {
            let take = min(16, message.count - offset)
            let hibit: UInt64
            if take == 16 {
                for i in 0..<16 { block[i] = message[offset + i] }
                hibit = 1 << 24
            } else {
                for i in 0..<16 { block[i] = 0 }
                for i in 0..<take { block[i] = message[offset + i] }
                block[take] = 1
                hibit = 0
            }
            offset += take

            let m0 = UInt64(loadLE32(block, 0))
            let m1 = UInt64(loadLE32(block, 4))
            let m2 = UInt64(loadLE32(block, 8))
            let m3 = UInt64(loadLE32(block, 12))

            h0 &+= m0 & 0x3ffffff
            h1 &+= ((m0 >> 26) | (m1 << 6)) & 0x3ffffff
            h2 &+= ((m1 >> 20) | (m2 << 12)) & 0x3ffffff
            h3 &+= ((m2 >> 14) | (m3 << 18)) & 0x3ffffff
            h4 &+= (m3 >> 8) | hibit

            let d0 = h0 &* r0 &+ h1 &* s4 &+ h2 &* s3 &+ h3 &* s2 &+ h4 &* s1
            let d1 = h0 &* r1 &+ h1 &* r0 &+ h2 &* s4 &+ h3 &* s3 &+ h4 &* s2
            let d2 = h0 &* r2 &+ h1 &* r1 &+ h2 &* r0 &+ h3 &* s4 &+ h4 &* s3
            let d3 = h0 &* r3 &+ h1 &* r2 &+ h2 &* r1 &+ h3 &* r0 &+ h4 &* s4
            let d4 = h0 &* r4 &+ h1 &* r3 &+ h2 &* r2 &+ h3 &* r1 &+ h4 &* r0

            var c: UInt64
            c = d0 >> 26; h0 = d0 & 0x3ffffff
            let d1c = d1 &+ c; c = d1c >> 26; h1 = d1c & 0x3ffffff
            let d2c = d2 &+ c; c = d2c >> 26; h2 = d2c & 0x3ffffff
            let d3c = d3 &+ c; c = d3c >> 26; h3 = d3c & 0x3ffffff
            let d4c = d4 &+ c; c = d4c >> 26; h4 = d4c & 0x3ffffff
            h0 &+= c &* 5; c = h0 >> 26; h0 &= 0x3ffffff
            h1 &+= c
        }

        // Fully carry h.
        var c: UInt64
        c = h1 >> 26; h1 &= 0x3ffffff
        h2 &+= c; c = h2 >> 26; h2 &= 0x3ffffff
        h3 &+= c; c = h3 >> 26; h3 &= 0x3ffffff
        h4 &+= c; c = h4 >> 26; h4 &= 0x3ffffff
        h0 &+= c &* 5; c = h0 >> 26; h0 &= 0x3ffffff
        h1 &+= c

        // Compute g = h - p = h + 5 - 2^130.
        var g0 = h0 &+ 5; c = g0 >> 26; g0 &= 0x3ffffff
        var g1 = h1 &+ c; c = g1 >> 26; g1 &= 0x3ffffff
        var g2 = h2 &+ c; c = g2 >> 26; g2 &= 0x3ffffff
        var g3 = h3 &+ c; c = g3 >> 26; g3 &= 0x3ffffff
        let g4 = h4 &+ c &- (1 << 26)

        // Constant-time select h if g < 0 else g.
        var mask = (g4 >> 63) &- 1
        g0 &= mask; g1 &= mask; g2 &= mask; g3 &= mask
        let g4m = g4 & mask
        mask = ~mask
        h0 = (h0 & mask) | g0
        h1 = (h1 & mask) | g1
        h2 = (h2 & mask) | g2
        h3 = (h3 & mask) | g3
        h4 = (h4 & mask) | g4m

        // Pack h into 4×32-bit words.
        var f0 = (h0 | (h1 << 26)) & 0xffffffff
        var f1 = ((h1 >> 6) | (h2 << 20)) & 0xffffffff
        var f2 = ((h2 >> 12) | (h3 << 14)) & 0xffffffff
        var f3 = ((h3 >> 18) | (h4 << 8)) & 0xffffffff

        // Add s = key[16..32] mod 2^128.
        var acc: UInt64 = f0 &+ UInt64(loadLE32(key, 16)); f0 = acc & 0xffffffff; acc >>= 32
        acc &+= f1 &+ UInt64(loadLE32(key, 20)); f1 = acc & 0xffffffff; acc >>= 32
        acc &+= f2 &+ UInt64(loadLE32(key, 24)); f2 = acc & 0xffffffff; acc >>= 32
        acc &+= f3 &+ UInt64(loadLE32(key, 28)); f3 = acc & 0xffffffff

        var tag = [UInt8](repeating: 0, count: 16)
        writeLE32(UInt32(truncatingIfNeeded: f0), to: &tag, at: 0)
        writeLE32(UInt32(truncatingIfNeeded: f1), to: &tag, at: 4)
        writeLE32(UInt32(truncatingIfNeeded: f2), to: &tag, at: 8)
        writeLE32(UInt32(truncatingIfNeeded: f3), to: &tag, at: 12)
        return tag
    }

    private static func poly1305AEADInput(aad: [UInt8], ciphertext: [UInt8]) -> [UInt8] {
        var macData = [UInt8]()
        let aadPad = (16 - (aad.count % 16)) % 16
        let ctPad = (16 - (ciphertext.count % 16)) % 16
        macData.reserveCapacity(aad.count + aadPad + ciphertext.count + ctPad + 16)
        macData.append(contentsOf: aad)
        if aadPad > 0 { macData.append(contentsOf: repeatElement(0, count: aadPad)) }
        macData.append(contentsOf: ciphertext)
        if ctPad > 0 { macData.append(contentsOf: repeatElement(0, count: ctPad)) }
        var lens = [UInt8](repeating: 0, count: 16)
        writeLE64(UInt64(aad.count), to: &lens, at: 0)
        writeLE64(UInt64(ciphertext.count), to: &lens, at: 8)
        macData.append(contentsOf: lens)
        return macData
    }

    static func chacha20Poly1305Seal(
        key: [UInt8],
        nonce: [UInt8],
        aad: [UInt8],
        plaintext: [UInt8]
    ) -> [UInt8] {
        let polyKey = Array(chacha20Block(key: key, counter: 0, nonce: nonce).prefix(32))
        let ciphertext = chacha20XOR(key: key, nonce: nonce, initialCounter: 1, input: plaintext)
        let tag = poly1305Tag(key: polyKey, message: poly1305AEADInput(aad: aad, ciphertext: ciphertext))
        var out = [UInt8]()
        out.reserveCapacity(ciphertext.count + 16)
        out.append(contentsOf: ciphertext)
        out.append(contentsOf: tag)
        return out
    }

    static func chacha20Poly1305Open(
        key: [UInt8],
        nonce: [UInt8],
        aad: [UInt8],
        sealed: [UInt8]
    ) -> [UInt8]? {
        guard sealed.count >= tagByteCount else { return nil }
        let ctLen = sealed.count - tagByteCount
        let ciphertext = Array(sealed[0..<ctLen])
        let providedTag = sealed[ctLen..<sealed.count]
        let polyKey = Array(chacha20Block(key: key, counter: 0, nonce: nonce).prefix(32))
        let expectedTag = poly1305Tag(key: polyKey, message: poly1305AEADInput(aad: aad, ciphertext: ciphertext))
        var diff: UInt8 = 0
        for i in 0..<16 {
            diff |= expectedTag[i] ^ providedTag[ctLen + i]
        }
        guard diff == 0 else { return nil }
        return chacha20XOR(key: key, nonce: nonce, initialCounter: 1, input: ciphertext)
    }

    // MARK: - Strict RFC 4648 Base64

    private static let b64Alphabet: [UInt8] = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/".utf8)

    static func base64Encode(_ bytes: [UInt8]) -> String {
        if bytes.isEmpty { return "" }
        var out = [UInt8]()
        out.reserveCapacity(((bytes.count + 2) / 3) * 4)
        var i = 0
        while i < bytes.count {
            let b0 = UInt32(bytes[i])
            let has1 = (i + 1) < bytes.count
            let has2 = (i + 2) < bytes.count
            let b1 = has1 ? UInt32(bytes[i + 1]) : 0
            let b2 = has2 ? UInt32(bytes[i + 2]) : 0
            let triple = (b0 << 16) | (b1 << 8) | b2
            out.append(b64Alphabet[Int((triple >> 18) & 0x3f)])
            out.append(b64Alphabet[Int((triple >> 12) & 0x3f)])
            out.append(has1 ? b64Alphabet[Int((triple >> 6) & 0x3f)] : 0x3d)
            out.append(has2 ? b64Alphabet[Int(triple & 0x3f)] : 0x3d)
            i += 3
        }
        return String(decoding: out, as: UTF8.self)
    }

    static func base64Decode(_ text: String) throws -> [UInt8] {
        let bytes = Array(text.utf8)
        if bytes.isEmpty { return [] }
        guard bytes.count % 4 == 0 else { throw VitekEncryptedBackupError.invalidBase64 }
        func val(_ b: UInt8) -> Int {
            switch b {
            case 65...90: Int(b - 65)
            case 97...122: Int(b - 97 + 26)
            case 48...57: Int(b - 48 + 52)
            case 43: 62
            case 47: 63
            default: -1
            }
        }
        var out = [UInt8]()
        out.reserveCapacity((bytes.count / 4) * 3)
        var i = 0
        while i < bytes.count {
            let c0 = bytes[i], c1 = bytes[i + 1], c2 = bytes[i + 2], c3 = bytes[i + 3]
            let v0 = val(c0), v1 = val(c1)
            guard v0 >= 0, v1 >= 0 else { throw VitekEncryptedBackupError.invalidBase64 }
            let pad2 = (c2 == 0x3d)
            let pad3 = (c3 == 0x3d)
            if pad2 && !pad3 { throw VitekEncryptedBackupError.invalidBase64 }
            if (pad2 || pad3) && (i + 4 != bytes.count) {
                throw VitekEncryptedBackupError.invalidBase64
            }
            let v2 = pad2 ? 0 : val(c2)
            let v3 = pad3 ? 0 : val(c3)
            guard v2 >= 0, v3 >= 0 else { throw VitekEncryptedBackupError.invalidBase64 }
            let triple = (v0 << 18) | (v1 << 12) | (v2 << 6) | v3
            out.append(UInt8((triple >> 16) & 0xff))
            if !pad2 { out.append(UInt8((triple >> 8) & 0xff)) }
            if !pad3 { out.append(UInt8(triple & 0xff)) }
            i += 4
        }
        return out
    }

    // MARK: - Bit Helpers

    @inline(__always) private static func rotl32(_ x: UInt32, _ n: UInt32) -> UInt32 { (x << n) | (x >> (32 - n)) }
    @inline(__always) private static func rotr32(_ x: UInt32, _ n: UInt32) -> UInt32 { (x >> n) | (x << (32 - n)) }

    @inline(__always) private static func loadLE32(_ b: [UInt8], _ o: Int) -> UInt32 {
        UInt32(b[o]) | (UInt32(b[o + 1]) << 8) | (UInt32(b[o + 2]) << 16) | (UInt32(b[o + 3]) << 24)
    }

    @inline(__always) private static func writeLE32(_ v: UInt32, to b: inout [UInt8], at o: Int) {
        b[o] = UInt8(truncatingIfNeeded: v)
        b[o + 1] = UInt8(truncatingIfNeeded: v >> 8)
        b[o + 2] = UInt8(truncatingIfNeeded: v >> 16)
        b[o + 3] = UInt8(truncatingIfNeeded: v >> 24)
    }

    @inline(__always) private static func writeLE64(_ v: UInt64, to b: inout [UInt8], at o: Int) {
        for i in 0..<8 { b[o + i] = UInt8(truncatingIfNeeded: v >> UInt64(i * 8)) }
    }

    @inline(__always) private static func writeBE32(_ v: UInt32, to b: inout [UInt8], at o: Int) {
        b[o] = UInt8(truncatingIfNeeded: v >> 24)
        b[o + 1] = UInt8(truncatingIfNeeded: v >> 16)
        b[o + 2] = UInt8(truncatingIfNeeded: v >> 8)
        b[o + 3] = UInt8(truncatingIfNeeded: v)
    }

    // MARK: - Minimal Zero-Foundation Envelope JSON Reader

    private enum JSONVal {
        case int(Int)
        case string(String)
    }

    private struct EnvelopeJSONReader {
        let bytes: [UInt8]
        var pos: Int = 0

        init(_ text: String) { self.bytes = Array(text.utf8) }
        var isAtEnd: Bool { pos >= bytes.count }

        mutating func skipWhitespace() {
            while pos < bytes.count {
                switch bytes[pos] {
                case 0x20, 0x09, 0x0A, 0x0D: pos += 1
                default: return
                }
            }
        }

        mutating func parseObject() throws -> [String: JSONVal] {
            skipWhitespace()
            guard pos < bytes.count, bytes[pos] == 0x7B else {
                throw VitekEncryptedBackupError.malformedJSON("expected '{'")
            }
            pos += 1
            var map: [String: JSONVal] = [:]
            skipWhitespace()
            if pos < bytes.count, bytes[pos] == 0x7D {
                pos += 1
                return map
            }
            while true {
                skipWhitespace()
                let key = try parseASCIIString()
                skipWhitespace()
                guard pos < bytes.count, bytes[pos] == 0x3A else {
                    throw VitekEncryptedBackupError.malformedJSON("expected ':'")
                }
                pos += 1
                skipWhitespace()
                guard pos < bytes.count else {
                    throw VitekEncryptedBackupError.malformedJSON("unexpected end")
                }
                if bytes[pos] == 0x22 {
                    map[key] = .string(try parseASCIIString())
                } else if bytes[pos] == 0x2D || (0x30...0x39).contains(bytes[pos]) {
                    map[key] = .int(try parseInt())
                } else {
                    throw VitekEncryptedBackupError.malformedJSON("unexpected envelope value type")
                }
                skipWhitespace()
                guard pos < bytes.count else {
                    throw VitekEncryptedBackupError.malformedJSON("unterminated object")
                }
                if bytes[pos] == 0x2C {
                    pos += 1
                } else if bytes[pos] == 0x7D {
                    pos += 1
                    return map
                } else {
                    throw VitekEncryptedBackupError.malformedJSON("expected ',' or '}'")
                }
            }
        }

        private mutating func parseASCIIString() throws -> String {
            guard pos < bytes.count, bytes[pos] == 0x22 else {
                throw VitekEncryptedBackupError.malformedJSON("expected '\"'")
            }
            pos += 1
            let start = pos
            while pos < bytes.count {
                let b = bytes[pos]
                if b == 0x22 {
                    let s = String(decoding: bytes[start..<pos], as: UTF8.self)
                    pos += 1
                    return s
                }
                if b == 0x5C || b < 0x20 {
                    throw VitekEncryptedBackupError.malformedJSON("unexpected escape or control char")
                }
                pos += 1
            }
            throw VitekEncryptedBackupError.malformedJSON("unterminated string")
        }

        private mutating func parseInt() throws -> Int {
            let start = pos
            if pos < bytes.count && bytes[pos] == 0x2D { pos += 1 }
            let digitsStart = pos
            while pos < bytes.count && (0x30...0x39).contains(bytes[pos]) { pos += 1 }
            guard pos > digitsStart else {
                throw VitekEncryptedBackupError.malformedJSON("invalid integer")
            }
            let s = String(decoding: bytes[start..<pos], as: UTF8.self)
            guard let v = Int(s) else {
                throw VitekEncryptedBackupError.malformedJSON("integer overflow")
            }
            return v
        }
    }
}
