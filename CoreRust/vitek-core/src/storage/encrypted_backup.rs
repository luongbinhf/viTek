//! Pure-Rust, zero-dependency `.viteksync` v1 end-to-end encrypted envelope
//! mirroring `Sources/VitekSession/Storage/VitekEncryptedBackup.swift` byte-for-byte.
//!
//! - KDF: `pbkdf2-hmac-sha256` (RFC 8018 / FIPS 180-4 / RFC 2104), 16-byte CSPRNG salt, default 210,000 iterations.
//! - AEAD: `chacha20-poly1305` (RFC 8439), 12-byte CSPRNG nonce, 16-byte Poly1305 tag verified in constant time.
//! - AAD: `vitek-e2ee-v1|pbkdf2-hmac-sha256|<iterations>|chacha20-poly1305|<salt_b64>|<nonce_b64>`

use std::collections::HashMap;

use crate::backup::{BackupError, VitekBackupBundle};

pub const CURRENT_FORMAT_VERSION: i32 = 1;
pub const KDF_NAME: &str = "pbkdf2-hmac-sha256";
pub const CIPHER_NAME: &str = "chacha20-poly1305";
pub const DEFAULT_ITERATIONS: u32 = 210_000;
pub const MIN_ITERATIONS: u32 = 10_000;
pub const MAX_ITERATIONS: u32 = 2_000_000;
pub const SALT_BYTE_COUNT: usize = 16;
pub const NONCE_BYTE_COUNT: usize = 12;
pub const TAG_BYTE_COUNT: usize = 16;
pub const MAX_ENVELOPE_UTF8_BYTES: usize = 3 * 1024 * 1024;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum EncryptedBackupError {
    EmptyPassphrase,
    InvalidIterations(i64),
    InvalidSaltLength(usize),
    InvalidNonceLength(usize),
    RngFailed,
    OversizedInput(usize),
    MalformedJson(&'static str),
    UnsupportedVersion(i64),
    UnsupportedAlgorithm(&'static str),
    InvalidBase64,
    AuthenticationFailed,
    InvalidUtf8Payload,
    Backup(BackupError),
}

pub fn seal(
    bundle: &VitekBackupBundle,
    passphrase: &str,
    iterations: u32,
) -> Result<String, EncryptedBackupError> {
    let mut salt = [0u8; SALT_BYTE_COUNT];
    let mut nonce = [0u8; NONCE_BYTE_COUNT];
    fill_random(&mut salt)?;
    fill_random(&mut nonce)?;
    seal_deterministic(bundle, passphrase, &salt, &nonce, iterations)
}

pub fn seal_deterministic(
    bundle: &VitekBackupBundle,
    passphrase: &str,
    salt: &[u8],
    nonce: &[u8],
    iterations: u32,
) -> Result<String, EncryptedBackupError> {
    if passphrase.is_empty() {
        return Err(EncryptedBackupError::EmptyPassphrase);
    }
    if !(MIN_ITERATIONS..=MAX_ITERATIONS).contains(&iterations) {
        return Err(EncryptedBackupError::InvalidIterations(iterations as i64));
    }
    if salt.len() != SALT_BYTE_COUNT {
        return Err(EncryptedBackupError::InvalidSaltLength(salt.len()));
    }
    if nonce.len() != NONCE_BYTE_COUNT {
        return Err(EncryptedBackupError::InvalidNonceLength(nonce.len()));
    }

    let plaintext = bundle.encode();
    let key = pbkdf2_hmac_sha256(passphrase.as_bytes(), salt, iterations, 32);
    let salt_b64 = base64_encode(salt);
    let nonce_b64 = base64_encode(nonce);
    let aad = make_aad(iterations, &salt_b64, &nonce_b64);

    let sealed = chacha20_poly1305_seal(&key, nonce, aad.as_bytes(), plaintext.as_bytes());
    let ct_b64 = base64_encode(&sealed);

    Ok(format!(
        "{{\n  \"formatVersion\": {CURRENT_FORMAT_VERSION},\n  \"kdf\": \"{KDF_NAME}\",\n  \"iterations\": {iterations},\n  \"cipher\": \"{CIPHER_NAME}\",\n  \"salt\": \"{salt_b64}\",\n  \"nonce\": \"{nonce_b64}\",\n  \"ciphertext\": \"{ct_b64}\"\n}}\n"
    ))
}

pub fn open(envelope_json: &str, passphrase: &str) -> Result<VitekBackupBundle, EncryptedBackupError> {
    if passphrase.is_empty() {
        return Err(EncryptedBackupError::EmptyPassphrase);
    }
    if envelope_json.len() > MAX_ENVELOPE_UTF8_BYTES {
        return Err(EncryptedBackupError::OversizedInput(envelope_json.len()));
    }

    let mut reader = EnvelopeReader::new(envelope_json.as_bytes());
    let map = reader.parse_object()?;
    reader.skip_ws();
    if !reader.is_at_end() {
        return Err(EncryptedBackupError::MalformedJson("trailing characters"));
    }

    let version = match map.get("formatVersion") {
        Some(EnvVal::Int(v)) => *v,
        _ => return Err(EncryptedBackupError::MalformedJson("missing or invalid formatVersion")),
    };
    if version != CURRENT_FORMAT_VERSION as i64 {
        return Err(EncryptedBackupError::UnsupportedVersion(version));
    }

    match map.get("kdf") {
        Some(EnvVal::Str(s)) if s == KDF_NAME => {}
        _ => return Err(EncryptedBackupError::UnsupportedAlgorithm("kdf")),
    }
    match map.get("cipher") {
        Some(EnvVal::Str(s)) if s == CIPHER_NAME => {}
        _ => return Err(EncryptedBackupError::UnsupportedAlgorithm("cipher")),
    }

    let iterations_i64 = match map.get("iterations") {
        Some(EnvVal::Int(v)) => *v,
        _ => return Err(EncryptedBackupError::MalformedJson("missing or invalid iterations")),
    };
    if iterations_i64 < MIN_ITERATIONS as i64 || iterations_i64 > MAX_ITERATIONS as i64 {
        return Err(EncryptedBackupError::InvalidIterations(iterations_i64));
    }
    let iterations = iterations_i64 as u32;

    let (salt_b64, nonce_b64, ct_b64) = match (map.get("salt"), map.get("nonce"), map.get("ciphertext")) {
        (Some(EnvVal::Str(s)), Some(EnvVal::Str(n)), Some(EnvVal::Str(c))) => (s, n, c),
        _ => return Err(EncryptedBackupError::MalformedJson("missing envelope binary fields")),
    };

    let salt = base64_decode(salt_b64)?;
    if salt.len() != SALT_BYTE_COUNT {
        return Err(EncryptedBackupError::InvalidSaltLength(salt.len()));
    }
    let nonce = base64_decode(nonce_b64)?;
    if nonce.len() != NONCE_BYTE_COUNT {
        return Err(EncryptedBackupError::InvalidNonceLength(nonce.len()));
    }
    let sealed = base64_decode(ct_b64)?;
    if sealed.len() < TAG_BYTE_COUNT {
        return Err(EncryptedBackupError::AuthenticationFailed);
    }

    let key = pbkdf2_hmac_sha256(passphrase.as_bytes(), &salt, iterations, 32);
    let aad = make_aad(iterations, salt_b64, nonce_b64);
    let plaintext = chacha20_poly1305_open(&key, &nonce, aad.as_bytes(), &sealed)
        .ok_or(EncryptedBackupError::AuthenticationFailed)?;
    let json = String::from_utf8(plaintext).map_err(|_| EncryptedBackupError::InvalidUtf8Payload)?;
    VitekBackupBundle::decode(&json).map_err(EncryptedBackupError::Backup)
}

fn make_aad(iterations: u32, salt_b64: &str, nonce_b64: &str) -> String {
    format!("vitek-e2ee-v1|{KDF_NAME}|{iterations}|{CIPHER_NAME}|{salt_b64}|{nonce_b64}")
}

// MARK: - OS CSPRNG

#[cfg(unix)]
fn fill_random(dest: &mut [u8]) -> Result<(), EncryptedBackupError> {
    use std::fs::File;
    use std::io::Read;
    let mut f = File::open("/dev/urandom").map_err(|_| EncryptedBackupError::RngFailed)?;
    f.read_exact(dest).map_err(|_| EncryptedBackupError::RngFailed)
}

#[cfg(windows)]
fn fill_random(dest: &mut [u8]) -> Result<(), EncryptedBackupError> {
    #[link(name = "bcrypt")]
    extern "system" {
        fn BCryptGenRandom(
            h_algorithm: *mut std::ffi::c_void,
            pb_buffer: *mut u8,
            cb_buffer: u32,
            dw_flags: u32,
        ) -> i32;
    }
    const BCRYPT_USE_SYSTEM_PREFERRED_RNG: u32 = 0x0000_0002;
    let status = unsafe {
        BCryptGenRandom(
            std::ptr::null_mut(),
            dest.as_mut_ptr(),
            dest.len() as u32,
            BCRYPT_USE_SYSTEM_PREFERRED_RNG,
        )
    };
    if status == 0 {
        Ok(())
    } else {
        Err(EncryptedBackupError::RngFailed)
    }
}

#[cfg(not(any(unix, windows)))]
fn fill_random(_dest: &mut [u8]) -> Result<(), EncryptedBackupError> {
    Err(EncryptedBackupError::RngFailed)
}

// MARK: - SHA-256 (FIPS 180-4)

const SHA256_K: [u32; 64] = [
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
];

#[derive(Clone, Copy)]
struct Sha256State {
    h: [u32; 8],
    buf: [u8; 64],
    buf_len: usize,
    total_bytes: u64,
}

impl Sha256State {
    fn new() -> Self {
        Self {
            h: [
                0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
                0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
            ],
            buf: [0u8; 64],
            buf_len: 0,
            total_bytes: 0,
        }
    }

    fn update(&mut self, data: &[u8]) {
        self.total_bytes = self.total_bytes.wrapping_add(data.len() as u64);
        let mut idx = 0usize;
        while idx < data.len() {
            let take = (64 - self.buf_len).min(data.len() - idx);
            self.buf[self.buf_len..self.buf_len + take].copy_from_slice(&data[idx..idx + take]);
            self.buf_len += take;
            idx += take;
            if self.buf_len == 64 {
                let block = self.buf;
                self.compress(&block);
                self.buf_len = 0;
            }
        }
    }

    fn compress(&mut self, block: &[u8; 64]) {
        let mut w = [0u32; 64];
        for i in 0..16 {
            let j = i * 4;
            w[i] = u32::from_be_bytes([block[j], block[j + 1], block[j + 2], block[j + 3]]);
        }
        for i in 16..64 {
            let w15 = w[i - 15];
            let w2 = w[i - 2];
            let s0 = w15.rotate_right(7) ^ w15.rotate_right(18) ^ (w15 >> 3);
            let s1 = w2.rotate_right(17) ^ w2.rotate_right(19) ^ (w2 >> 10);
            w[i] = w[i - 16].wrapping_add(s0).wrapping_add(w[i - 7]).wrapping_add(s1);
        }
        let [mut a, mut b, mut c, mut d, mut e, mut f, mut g, mut h] = self.h;
        for i in 0..64 {
            let s1 = e.rotate_right(6) ^ e.rotate_right(11) ^ e.rotate_right(25);
            let ch = (e & f) ^ ((!e) & g);
            let temp1 = h
                .wrapping_add(s1)
                .wrapping_add(ch)
                .wrapping_add(SHA256_K[i])
                .wrapping_add(w[i]);
            let s0 = a.rotate_right(2) ^ a.rotate_right(13) ^ a.rotate_right(22);
            let maj = (a & b) ^ (a & c) ^ (b & c);
            let temp2 = s0.wrapping_add(maj);

            h = g;
            g = f;
            f = e;
            e = d.wrapping_add(temp1);
            d = c;
            c = b;
            b = a;
            a = temp1.wrapping_add(temp2);
        }
        self.h[0] = self.h[0].wrapping_add(a);
        self.h[1] = self.h[1].wrapping_add(b);
        self.h[2] = self.h[2].wrapping_add(c);
        self.h[3] = self.h[3].wrapping_add(d);
        self.h[4] = self.h[4].wrapping_add(e);
        self.h[5] = self.h[5].wrapping_add(f);
        self.h[6] = self.h[6].wrapping_add(g);
        self.h[7] = self.h[7].wrapping_add(h);
    }

    fn finalize(mut self) -> [u8; 32] {
        let bit_len = self.total_bytes.wrapping_mul(8);
        self.buf[self.buf_len] = 0x80;
        self.buf_len += 1;
        if self.buf_len > 56 {
            self.buf[self.buf_len..64].fill(0);
            let block = self.buf;
            self.compress(&block);
            self.buf_len = 0;
        }
        self.buf[self.buf_len..56].fill(0);
        self.buf[56..64].copy_from_slice(&bit_len.to_be_bytes());
        let block = self.buf;
        self.compress(&block);
        let mut out = [0u8; 32];
        for i in 0..8 {
            out[i * 4..i * 4 + 4].copy_from_slice(&self.h[i].to_be_bytes());
        }
        out
    }

    #[inline]
    fn finalize_with_32byte_msg(&self, msg: &[u8; 32], out: &mut [u8; 32]) {
        let mut block = [0u8; 64];
        block[..32].copy_from_slice(msg);
        block[32] = 0x80;
        block[62] = 0x03;
        block[63] = 0x00;
        let mut copy = *self;
        copy.compress(&block);
        for i in 0..8 {
            out[i * 4..i * 4 + 4].copy_from_slice(&copy.h[i].to_be_bytes());
        }
    }
}

pub fn sha256(data: &[u8]) -> [u8; 32] {
    let mut s = Sha256State::new();
    s.update(data);
    s.finalize()
}

fn hmac_midstates(key: &[u8]) -> (Sha256State, Sha256State) {
    let hashed;
    let k = if key.len() > 64 {
        hashed = sha256(key);
        &hashed[..]
    } else {
        key
    };
    let mut ipad = [0x36u8; 64];
    let mut opad = [0x5cu8; 64];
    for (i, &b) in k.iter().enumerate() {
        ipad[i] ^= b;
        opad[i] ^= b;
    }
    let mut inner = Sha256State::new();
    inner.update(&ipad);
    let mut outer = Sha256State::new();
    outer.update(&opad);
    (inner, outer)
}

pub fn hmac_sha256(key: &[u8], msg: &[u8]) -> [u8; 32] {
    let (mut inner, mut outer) = hmac_midstates(key);
    inner.update(msg);
    let digest = inner.finalize();
    outer.update(&digest);
    outer.finalize()
}

pub fn pbkdf2_hmac_sha256(password: &[u8], salt: &[u8], iterations: u32, key_len: usize) -> Vec<u8> {
    let (inner_base, outer_base) = hmac_midstates(password);
    let blocks = key_len.div_ceil(32);
    let mut dk = Vec::with_capacity(blocks * 32);
    let mut u = [0u8; 32];
    let mut tmp = [0u8; 32];

    for block_index in 1..=(blocks as u32) {
        let mut inner = inner_base;
        inner.update(salt);
        inner.update(&block_index.to_be_bytes());
        let d1 = inner.finalize();
        outer_base.finalize_with_32byte_msg(&d1, &mut u);
        let mut t = u;
        for _ in 1..iterations {
            inner_base.finalize_with_32byte_msg(&u, &mut tmp);
            outer_base.finalize_with_32byte_msg(&tmp, &mut u);
            for j in 0..32 {
                t[j] ^= u[j];
            }
        }
        dk.extend_from_slice(&t);
    }
    dk.truncate(key_len);
    dk
}

// MARK: - ChaCha20-Poly1305 AEAD (RFC 8439)

#[inline]
fn quarter_round(s: &mut [u32; 16], a: usize, b: usize, c: usize, d: usize) {
    s[a] = s[a].wrapping_add(s[b]); s[d] ^= s[a]; s[d] = s[d].rotate_left(16);
    s[c] = s[c].wrapping_add(s[d]); s[b] ^= s[c]; s[b] = s[b].rotate_left(12);
    s[a] = s[a].wrapping_add(s[b]); s[d] ^= s[a]; s[d] = s[d].rotate_left(8);
    s[c] = s[c].wrapping_add(s[d]); s[b] ^= s[c]; s[b] = s[b].rotate_left(7);
}

#[inline]
fn load_le32(b: &[u8], o: usize) -> u32 {
    u32::from_le_bytes([b[o], b[o + 1], b[o + 2], b[o + 3]])
}

fn chacha20_block(key: &[u8], counter: u32, nonce: &[u8]) -> [u8; 64] {
    let mut init = [
        0x61707865, 0x3320646e, 0x79622d32, 0x6b206574,
        load_le32(key, 0), load_le32(key, 4), load_le32(key, 8), load_le32(key, 12),
        load_le32(key, 16), load_le32(key, 20), load_le32(key, 24), load_le32(key, 28),
        counter, load_le32(nonce, 0), load_le32(nonce, 4), load_le32(nonce, 8),
    ];
    let mut x = init;
    for _ in 0..10 {
        quarter_round(&mut x, 0, 4, 8, 12);
        quarter_round(&mut x, 1, 5, 9, 13);
        quarter_round(&mut x, 2, 6, 10, 14);
        quarter_round(&mut x, 3, 7, 11, 15);
        quarter_round(&mut x, 0, 5, 10, 15);
        quarter_round(&mut x, 1, 6, 11, 12);
        quarter_round(&mut x, 2, 7, 8, 13);
        quarter_round(&mut x, 3, 4, 9, 14);
    }
    let mut out = [0u8; 64];
    for i in 0..16 {
        init[i] = init[i].wrapping_add(x[i]);
        out[i * 4..i * 4 + 4].copy_from_slice(&init[i].to_le_bytes());
    }
    out
}

fn chacha20_xor(key: &[u8], nonce: &[u8], initial_counter: u32, input: &[u8]) -> Vec<u8> {
    let mut out = vec![0u8; input.len()];
    let mut counter = initial_counter;
    let mut offset = 0usize;
    while offset < input.len() {
        let block = chacha20_block(key, counter, nonce);
        let take = 64.min(input.len() - offset);
        for i in 0..take {
            out[offset + i] = input[offset + i] ^ block[i];
        }
        offset += take;
        counter = counter.wrapping_add(1);
    }
    out
}

fn poly1305_tag(key: &[u8], message: &[u8]) -> [u8; 16] {
    let t0 = load_le32(key, 0) as u64;
    let t1 = load_le32(key, 4) as u64;
    let t2 = load_le32(key, 8) as u64;
    let t3 = load_le32(key, 12) as u64;

    let r0 = t0 & 0x3ffffff;
    let r1 = ((t0 >> 26) | (t1 << 6)) & 0x3ffff03;
    let r2 = ((t1 >> 20) | (t2 << 12)) & 0x3ffc0ff;
    let r3 = ((t2 >> 14) | (t3 << 18)) & 0x3f03fff;
    let r4 = (t3 >> 8) & 0x00fffff;

    let s1 = r1 * 5;
    let s2 = r2 * 5;
    let s3 = r3 * 5;
    let s4 = r4 * 5;

    let (mut h0, mut h1, mut h2, mut h3, mut h4) = (0u64, 0u64, 0u64, 0u64, 0u64);
    let mut offset = 0usize;
    while offset < message.len() {
        let mut block = [0u8; 16];
        let take = 16.min(message.len() - offset);
        let hibit = if take == 16 {
            block.copy_from_slice(&message[offset..offset + 16]);
            1u64 << 24
        } else {
            block[..take].copy_from_slice(&message[offset..offset + take]);
            block[take] = 1;
            0u64
        };
        offset += take;

        let m0 = load_le32(&block, 0) as u64;
        let m1 = load_le32(&block, 4) as u64;
        let m2 = load_le32(&block, 8) as u64;
        let m3 = load_le32(&block, 12) as u64;

        h0 = h0.wrapping_add(m0 & 0x3ffffff);
        h1 = h1.wrapping_add(((m0 >> 26) | (m1 << 6)) & 0x3ffffff);
        h2 = h2.wrapping_add(((m1 >> 20) | (m2 << 12)) & 0x3ffffff);
        h3 = h3.wrapping_add(((m2 >> 14) | (m3 << 18)) & 0x3ffffff);
        h4 = h4.wrapping_add((m3 >> 8) | hibit);

        let d0 = h0.wrapping_mul(r0)
            .wrapping_add(h1.wrapping_mul(s4))
            .wrapping_add(h2.wrapping_mul(s3))
            .wrapping_add(h3.wrapping_mul(s2))
            .wrapping_add(h4.wrapping_mul(s1));
        let d1 = h0.wrapping_mul(r1)
            .wrapping_add(h1.wrapping_mul(r0))
            .wrapping_add(h2.wrapping_mul(s4))
            .wrapping_add(h3.wrapping_mul(s3))
            .wrapping_add(h4.wrapping_mul(s2));
        let d2 = h0.wrapping_mul(r2)
            .wrapping_add(h1.wrapping_mul(r1))
            .wrapping_add(h2.wrapping_mul(r0))
            .wrapping_add(h3.wrapping_mul(s4))
            .wrapping_add(h4.wrapping_mul(s3));
        let d3 = h0.wrapping_mul(r3)
            .wrapping_add(h1.wrapping_mul(r2))
            .wrapping_add(h2.wrapping_mul(r1))
            .wrapping_add(h3.wrapping_mul(r0))
            .wrapping_add(h4.wrapping_mul(s4));
        let d4 = h0.wrapping_mul(r4)
            .wrapping_add(h1.wrapping_mul(r3))
            .wrapping_add(h2.wrapping_mul(r2))
            .wrapping_add(h3.wrapping_mul(r1))
            .wrapping_add(h4.wrapping_mul(r0));

        let mut c = d0 >> 26; h0 = d0 & 0x3ffffff;
        let d1c = d1.wrapping_add(c); c = d1c >> 26; h1 = d1c & 0x3ffffff;
        let d2c = d2.wrapping_add(c); c = d2c >> 26; h2 = d2c & 0x3ffffff;
        let d3c = d3.wrapping_add(c); c = d3c >> 26; h3 = d3c & 0x3ffffff;
        let d4c = d4.wrapping_add(c); c = d4c >> 26; h4 = d4c & 0x3ffffff;
        h0 = h0.wrapping_add(c.wrapping_mul(5)); c = h0 >> 26; h0 &= 0x3ffffff;
        h1 = h1.wrapping_add(c);
    }

    let mut c = h1 >> 26; h1 &= 0x3ffffff;
    h2 = h2.wrapping_add(c); c = h2 >> 26; h2 &= 0x3ffffff;
    h3 = h3.wrapping_add(c); c = h3 >> 26; h3 &= 0x3ffffff;
    h4 = h4.wrapping_add(c); c = h4 >> 26; h4 &= 0x3ffffff;
    h0 = h0.wrapping_add(c.wrapping_mul(5)); c = h0 >> 26; h0 &= 0x3ffffff;
    h1 = h1.wrapping_add(c);

    let mut g0 = h0.wrapping_add(5); c = g0 >> 26; g0 &= 0x3ffffff;
    let mut g1 = h1.wrapping_add(c); c = g1 >> 26; g1 &= 0x3ffffff;
    let mut g2 = h2.wrapping_add(c); c = g2 >> 26; g2 &= 0x3ffffff;
    let mut g3 = h3.wrapping_add(c); c = g3 >> 26; g3 &= 0x3ffffff;
    let g4 = h4.wrapping_add(c).wrapping_sub(1 << 26);

    let mut mask = (g4 >> 63).wrapping_sub(1);
    g0 &= mask; g1 &= mask; g2 &= mask; g3 &= mask;
    let g4m = g4 & mask;
    mask = !mask;
    h0 = (h0 & mask) | g0;
    h1 = (h1 & mask) | g1;
    h2 = (h2 & mask) | g2;
    h3 = (h3 & mask) | g3;
    h4 = (h4 & mask) | g4m;

    let mut f0 = (h0 | (h1 << 26)) & 0xffffffff;
    let mut f1 = ((h1 >> 6) | (h2 << 20)) & 0xffffffff;
    let mut f2 = ((h2 >> 12) | (h3 << 14)) & 0xffffffff;
    let mut f3 = ((h3 >> 18) | (h4 << 8)) & 0xffffffff;

    let mut acc = f0.wrapping_add(load_le32(key, 16) as u64); f0 = acc & 0xffffffff; acc >>= 32;
    acc = acc.wrapping_add(f1).wrapping_add(load_le32(key, 20) as u64); f1 = acc & 0xffffffff; acc >>= 32;
    acc = acc.wrapping_add(f2).wrapping_add(load_le32(key, 24) as u64); f2 = acc & 0xffffffff; acc >>= 32;
    acc = acc.wrapping_add(f3).wrapping_add(load_le32(key, 28) as u64); f3 = acc & 0xffffffff;

    let mut tag = [0u8; 16];
    tag[0..4].copy_from_slice(&(f0 as u32).to_le_bytes());
    tag[4..8].copy_from_slice(&(f1 as u32).to_le_bytes());
    tag[8..12].copy_from_slice(&(f2 as u32).to_le_bytes());
    tag[12..16].copy_from_slice(&(f3 as u32).to_le_bytes());
    tag
}

fn poly1305_aead_input(aad: &[u8], ciphertext: &[u8]) -> Vec<u8> {
    let aad_pad = (16 - (aad.len() % 16)) % 16;
    let ct_pad = (16 - (ciphertext.len() % 16)) % 16;
    let mut out = Vec::with_capacity(aad.len() + aad_pad + ciphertext.len() + ct_pad + 16);
    out.extend_from_slice(aad);
    out.resize(out.len() + aad_pad, 0);
    out.extend_from_slice(ciphertext);
    out.resize(out.len() + ct_pad, 0);
    out.extend_from_slice(&(aad.len() as u64).to_le_bytes());
    out.extend_from_slice(&(ciphertext.len() as u64).to_le_bytes());
    out
}

pub fn chacha20_poly1305_seal(key: &[u8], nonce: &[u8], aad: &[u8], plaintext: &[u8]) -> Vec<u8> {
    let poly_key = chacha20_block(key, 0, nonce);
    let ct = chacha20_xor(key, nonce, 1, plaintext);
    let tag = poly1305_tag(&poly_key[..32], &poly1305_aead_input(aad, &ct));
    let mut out = Vec::with_capacity(ct.len() + 16);
    out.extend_from_slice(&ct);
    out.extend_from_slice(&tag);
    out
}

pub fn chacha20_poly1305_open(key: &[u8], nonce: &[u8], aad: &[u8], sealed: &[u8]) -> Option<Vec<u8>> {
    if sealed.len() < TAG_BYTE_COUNT {
        return None;
    }
    let ct_len = sealed.len() - TAG_BYTE_COUNT;
    let ct = &sealed[..ct_len];
    let provided = &sealed[ct_len..];
    let poly_key = chacha20_block(key, 0, nonce);
    let expected = poly1305_tag(&poly_key[..32], &poly1305_aead_input(aad, ct));
    let mut diff = 0u8;
    for i in 0..16 {
        diff |= expected[i] ^ provided[i];
    }
    if diff != 0 {
        return None;
    }
    Some(chacha20_xor(key, nonce, 1, ct))
}

// MARK: - Strict RFC 4648 Base64

const B64_ALPHA: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

pub fn base64_encode(bytes: &[u8]) -> String {
    if bytes.is_empty() {
        return String::new();
    }
    let mut out = Vec::with_capacity(bytes.len().div_ceil(3) * 4);
    let mut i = 0usize;
    while i < bytes.len() {
        let b0 = bytes[i] as u32;
        let has1 = i + 1 < bytes.len();
        let has2 = i + 2 < bytes.len();
        let b1 = if has1 { bytes[i + 1] as u32 } else { 0 };
        let b2 = if has2 { bytes[i + 2] as u32 } else { 0 };
        let triple = (b0 << 16) | (b1 << 8) | b2;
        out.push(B64_ALPHA[((triple >> 18) & 0x3f) as usize]);
        out.push(B64_ALPHA[((triple >> 12) & 0x3f) as usize]);
        out.push(if has1 { B64_ALPHA[((triple >> 6) & 0x3f) as usize] } else { b'=' });
        out.push(if has2 { B64_ALPHA[(triple & 0x3f) as usize] } else { b'=' });
        i += 3;
    }
    String::from_utf8(out).expect("base64 alphabet is ASCII")
}

pub fn base64_decode(text: &str) -> Result<Vec<u8>, EncryptedBackupError> {
    let bytes = text.as_bytes();
    if bytes.is_empty() {
        return Ok(Vec::new());
    }
    if bytes.len() % 4 != 0 {
        return Err(EncryptedBackupError::InvalidBase64);
    }
    fn val(b: u8) -> Option<u32> {
        match b {
            b'A'..=b'Z' => Some((b - b'A') as u32),
            b'a'..=b'z' => Some((b - b'a' + 26) as u32),
            b'0'..=b'9' => Some((b - b'0' + 52) as u32),
            b'+' => Some(62),
            b'/' => Some(63),
            _ => None,
        }
    }
    let mut out = Vec::with_capacity((bytes.len() / 4) * 3);
    let mut i = 0usize;
    while i < bytes.len() {
        let (c0, c1, c2, c3) = (bytes[i], bytes[i + 1], bytes[i + 2], bytes[i + 3]);
        let v0 = val(c0).ok_or(EncryptedBackupError::InvalidBase64)?;
        let v1 = val(c1).ok_or(EncryptedBackupError::InvalidBase64)?;
        let pad2 = c2 == b'=';
        let pad3 = c3 == b'=';
        if pad2 && !pad3 {
            return Err(EncryptedBackupError::InvalidBase64);
        }
        if (pad2 || pad3) && i + 4 != bytes.len() {
            return Err(EncryptedBackupError::InvalidBase64);
        }
        let v2 = if pad2 { 0 } else { val(c2).ok_or(EncryptedBackupError::InvalidBase64)? };
        let v3 = if pad3 { 0 } else { val(c3).ok_or(EncryptedBackupError::InvalidBase64)? };
        let triple = (v0 << 18) | (v1 << 12) | (v2 << 6) | v3;
        out.push(((triple >> 16) & 0xff) as u8);
        if !pad2 {
            out.push(((triple >> 8) & 0xff) as u8);
        }
        if !pad3 {
            out.push((triple & 0xff) as u8);
        }
        i += 4;
    }
    Ok(out)
}

// MARK: - Minimal Envelope JSON Reader

enum EnvVal {
    Int(i64),
    Str(String),
}

struct EnvelopeReader<'a> {
    bytes: &'a [u8],
    pos: usize,
}

impl<'a> EnvelopeReader<'a> {
    fn new(bytes: &'a [u8]) -> Self {
        Self { bytes, pos: 0 }
    }
    fn is_at_end(&self) -> bool {
        self.pos >= self.bytes.len()
    }
    fn skip_ws(&mut self) {
        while self.pos < self.bytes.len() && matches!(self.bytes[self.pos], b' ' | b'\t' | b'\n' | b'\r') {
            self.pos += 1;
        }
    }
    fn parse_object(&mut self) -> Result<HashMap<String, EnvVal>, EncryptedBackupError> {
        self.skip_ws();
        if self.pos >= self.bytes.len() || self.bytes[self.pos] != b'{' {
            return Err(EncryptedBackupError::MalformedJson("expected '{'"));
        }
        self.pos += 1;
        let mut map = HashMap::new();
        self.skip_ws();
        if self.pos < self.bytes.len() && self.bytes[self.pos] == b'}' {
            self.pos += 1;
            return Ok(map);
        }
        loop {
            self.skip_ws();
            let key = self.parse_ascii_string()?;
            self.skip_ws();
            if self.pos >= self.bytes.len() || self.bytes[self.pos] != b':' {
                return Err(EncryptedBackupError::MalformedJson("expected ':'"));
            }
            self.pos += 1;
            self.skip_ws();
            if self.pos >= self.bytes.len() {
                return Err(EncryptedBackupError::MalformedJson("unexpected end"));
            }
            let val = match self.bytes[self.pos] {
                b'"' => EnvVal::Str(self.parse_ascii_string()?),
                b'-' | b'0'..=b'9' => EnvVal::Int(self.parse_int()?),
                _ => return Err(EncryptedBackupError::MalformedJson("unexpected envelope value type")),
            };
            map.insert(key, val);
            self.skip_ws();
            if self.pos >= self.bytes.len() {
                return Err(EncryptedBackupError::MalformedJson("unterminated object"));
            }
            match self.bytes[self.pos] {
                b',' => self.pos += 1,
                b'}' => {
                    self.pos += 1;
                    return Ok(map);
                }
                _ => return Err(EncryptedBackupError::MalformedJson("expected ',' or '}'")),
            }
        }
    }
    fn parse_ascii_string(&mut self) -> Result<String, EncryptedBackupError> {
        if self.pos >= self.bytes.len() || self.bytes[self.pos] != b'"' {
            return Err(EncryptedBackupError::MalformedJson("expected '\"'"));
        }
        self.pos += 1;
        let start = self.pos;
        while self.pos < self.bytes.len() {
            let b = self.bytes[self.pos];
            if b == b'"' {
                let s = std::str::from_utf8(&self.bytes[start..self.pos])
                    .map_err(|_| EncryptedBackupError::MalformedJson("invalid utf8"))?;
                self.pos += 1;
                return Ok(s.to_string());
            }
            if b == b'\\' || b < 0x20 {
                return Err(EncryptedBackupError::MalformedJson("unexpected escape or control char"));
            }
            self.pos += 1;
        }
        Err(EncryptedBackupError::MalformedJson("unterminated string"))
    }
    fn parse_int(&mut self) -> Result<i64, EncryptedBackupError> {
        let start = self.pos;
        if self.pos < self.bytes.len() && self.bytes[self.pos] == b'-' {
            self.pos += 1;
        }
        let d_start = self.pos;
        while self.pos < self.bytes.len() && self.bytes[self.pos].is_ascii_digit() {
            self.pos += 1;
        }
        if self.pos == d_start {
            return Err(EncryptedBackupError::MalformedJson("invalid integer"));
        }
        let s = std::str::from_utf8(&self.bytes[start..self.pos])
            .map_err(|_| EncryptedBackupError::MalformedJson("invalid integer"))?;
        s.parse::<i64>()
            .map_err(|_| EncryptedBackupError::MalformedJson("integer overflow"))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::backup::ClipboardSnippet;
    use std::collections::BTreeMap;

    fn hex_decode(s: &str) -> Vec<u8> {
        let cleaned: String = s.chars().filter(|c| !c.is_whitespace() && *c != ':').collect();
        (0..cleaned.len())
            .step_by(2)
            .map(|i| u8::from_str_radix(&cleaned[i..i + 2], 16).unwrap())
            .collect()
    }

    #[test]
    fn rfc4231_hmac_sha256_tc2() {
        let mac = hmac_sha256(b"Jefe", b"what do ya want for nothing?");
        assert_eq!(
            mac.as_slice(),
            hex_decode("5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843").as_slice()
        );
    }

    #[test]
    fn rfc6070_style_pbkdf2_sha256() {
        // Known PBKDF2-HMAC-SHA256("password", "salt", 1, 32)
        let dk = pbkdf2_hmac_sha256(b"password", b"salt", 1, 32);
        assert_eq!(
            dk,
            hex_decode("120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b")
        );
        // PBKDF2-HMAC-SHA256("password", "salt", 4096, 32)
        let dk2 = pbkdf2_hmac_sha256(b"password", b"salt", 4096, 32);
        assert_eq!(
            dk2,
            hex_decode("c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a")
        );
    }

    #[test]
    fn rfc8439_sunscreen_aead_vector() {
        let key = hex_decode("808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9f");
        let nonce = hex_decode("070000004041424344454647");
        let aad = hex_decode("50515253c0c1c2c3c4c5c6c7");
        let pt = b"Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, sunscreen would be it.";
        let expected_ct = hex_decode(
            "d31a8d34648e60db7b86afbc53ef7ec2a4aded51296e08fea9e2b5a736ee62d6\
             3dbea45e8ca9671282fafb69da92728b1a71de0a9e060b2905d6a5b67ecd3b36\
             92ddbd7f2d778b8c9803aee328091b58fab324e4fad675945585808b4831d7bc\
             3ff4def08e4b7a9de576d26586cec64b6116"
        );
        let expected_tag = hex_decode("1ae10b594f09e26a7e902ecbd0600691");
        let sealed = chacha20_poly1305_seal(&key, &nonce, &aad, pt);
        assert_eq!(&sealed[..pt.len()], expected_ct.as_slice());
        assert_eq!(&sealed[pt.len()..], expected_tag.as_slice());
        let opened = chacha20_poly1305_open(&key, &nonce, &aad, &sealed).unwrap();
        assert_eq!(opened, pt);
    }

    #[test]
    fn seal_open_rejects_wrong_passphrase_and_header_tamper() {
        let mut settings = BTreeMap::new();
        settings.insert("toneStyle".to_string(), "modern".to_string());
        let bundle = VitekBackupBundle::new(
            1,
            1000,
            settings,
            BTreeMap::new(),
            vec!["vitek".to_string()],
            vec![
                ClipboardSnippet {
                    text: "ghp_1234567890abcdefghijklmnopqrstuvwx".to_string(),
                    alias: "secret".to_string(),
                    timestamp: 1,
                },
                ClipboardSnippet {
                    text: "Xin chào Việt Nam".to_string(),
                    alias: "Chào".to_string(),
                    timestamp: 2,
                },
            ],
        );
        let e1 = seal(&bundle, "strong-passphrase", MIN_ITERATIONS).unwrap();
        let e2 = seal(&bundle, "strong-passphrase", MIN_ITERATIONS).unwrap();
        assert_ne!(e1, e2, "fresh CSPRNG salt/nonce must produce distinct envelopes");

        let opened = open(&e1, "strong-passphrase").unwrap();
        assert_eq!(opened.pinned_clipboard.len(), 1);
        assert_eq!(opened.pinned_clipboard[0].text, "Xin chào Việt Nam");

        assert_eq!(open(&e1, "wrong-passphrase"), Err(EncryptedBackupError::AuthenticationFailed));
        let tampered_iter = e1.replace(&MIN_ITERATIONS.to_string(), &(MIN_ITERATIONS + 1).to_string());
        assert_eq!(
            open(&tampered_iter, "strong-passphrase"),
            Err(EncryptedBackupError::AuthenticationFailed)
        );
    }
}
