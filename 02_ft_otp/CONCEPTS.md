# ft_otp: the concepts behind it

This document explains the ideas `ft_otp` is built on: what a one-time password is, how HOTP and TOTP compute one, and how the secret key is kept safe on disk. For installation and usage, see [README.md](README.md).

## Contents

1. [One-time passwords and two-factor authentication](#1-one-time-passwords-and-two-factor-authentication)
2. [HOTP and TOTP in short](#2-hotp-and-totp-in-short)
3. [The building blocks: hash and HMAC](#3-the-building-blocks-hash-and-hmac)
4. [HOTP: RFC 4226 §5.3](#4-hotp-rfc-4226-53)
5. [TOTP: RFC 6238 §4](#5-totp-rfc-6238-4)
6. [Encodings: hex, Base32, Base64](#6-encodings-hex-base32-base64)
7. [Protecting the key: encryption at rest](#7-protecting-the-key-encryption-at-rest)
8. [Passphrases, key derivation and salt](#8-passphrases-key-derivation-and-salt)
9. [Security limits of OTPs](#9-security-limits-of-otps)
10. [Unix concepts used by the project](#10-unix-concepts-used-by-the-project)
11. [Concepts to learn (reading list)](#11-concepts-to-learn-reading-list)

---

## 1. One-time passwords and two-factor authentication

A normal password is **static**: if someone sees it once, they can reuse it forever. A **one-time password (OTP)** is valid for a single login or a short time, so a stolen code is soon worthless.

OTPs are mostly used as a **second factor** in two-factor authentication (2FA). Authentication factors fall into three families:

| Factor | Example |
| --- | --- |
| Something you **know** | Password, PIN |
| Something you **have** | Phone with an authenticator app, hardware token |
| Something you **are** | Fingerprint, face |

The authenticator app proves "something you have": only the device holding the secret key can produce the right code at the right moment.

**Where you meet them:** the 6-digit codes of Google Authenticator, Microsoft Authenticator, Aegis or Authy when you log into GitHub, a bank or a cloud console.

**How it works, in one sentence:** the server and your device share a **secret key** once (usually by scanning a QR code), and afterwards both compute the same code independently from that key plus a **moving factor**, without ever sending the key again.

---

## 2. HOTP and TOTP in short

| | HOTP | TOTP |
| --- | --- | --- |
| Standard | RFC 4226 (2005) | RFC 6238 (2011) |
| Name | HMAC-based One-Time Password | Time-based One-Time Password |
| Moving factor | A **counter** incremented on every use | The **current time**, in steps of 30 seconds |
| A code stays valid | Until it is used | About 30 seconds |
| Typical device | Hardware token with a button | Authenticator app |
| Main weakness | Counter can drift out of sync if the button is pressed without logging in | Clocks must agree (servers usually accept ±1 step) |

**TOTP is HOTP with the counter replaced by time.** That is why the subject asks for HOTP but the example compares with `oathtool --totp`: `ft_otp` implements HOTP, then feeds it the time step as its counter.

```mermaid
flowchart LR
    K[Secret key K] --> H[HMAC-SHA1]
    T["Time step<br/>floor(unix time / 30)"] -->|8 bytes, big-endian| H
    H -->|20 bytes| D[Dynamic truncation]
    D -->|31-bit integer| M["mod 10^6"]
    M --> O[6-digit code]
```

---

## 3. The building blocks: hash and HMAC

### Hash function (SHA-1)

A cryptographic hash turns any input into a fixed-size **digest** (20 bytes for SHA-1). The same input always gives the same digest, a tiny change in the input changes the digest completely, and the input cannot be recovered from it.

### HMAC (RFC 2104)

A plain hash has no secret: anyone can compute `SHA1(data)`. An **HMAC** (Hash-based Message Authentication Code) mixes in a secret key, so only someone holding the key can produce the right value:

$$
\mathrm{HMAC}(K, m) = H\big((K' \oplus \mathrm{opad}) \parallel H((K' \oplus \mathrm{ipad}) \parallel m)\big)
$$

- `H` = SHA-1, with a block size of 64 bytes
- `K'` = the key, hashed first if longer than 64 bytes, then padded with zeros to 64 bytes
- `ipad` = the byte `0x36` repeated, `opad` = `0x5C` repeated
- `⊕` = XOR, `‖` = concatenation

**Why not simply `SHA1(key ‖ message)`?** SHA-1 is vulnerable to *length extension*: knowing `SHA1(key ‖ m)`, an attacker can compute the hash of `key ‖ m ‖ extra` without knowing the key. The two nested hashes of HMAC prevent this.

**Is SHA-1 still safe here?** SHA-1 is broken for *collisions* (two inputs with the same digest), which matters for signatures and certificates. HMAC-SHA1 does not rely on collision resistance, and is still considered secure as a MAC. RFC 6238 also allows SHA-256 and SHA-512.

In `ft_otp`, HMAC is written by hand (function `hmac_sha1`), using only `hashlib.sha1`.

---

## 4. HOTP: RFC 4226 §5.3

$$
\mathrm{HOTP}(K, C) = \mathrm{Truncate}\big(\mathrm{HMAC\text{-}SHA1}(K, C)\big) \bmod 10^{d}
$$

- `K` = the shared secret key (bytes)
- `C` = the counter, as an **8-byte big-endian** integer (most significant byte first)
- `d` = number of digits, 6 here

### Dynamic truncation, step by step

The HMAC is 20 bytes; a human needs 6 digits. Dynamic truncation picks 4 of the 20 bytes, at a position that depends on the HMAC itself:

1. **Offset:** take the last byte and keep its low 4 bits (`byte & 0x0F`), a number from 0 to 15.
2. **Extract:** read the 4 bytes starting at that offset as one 32-bit integer.
3. **Mask:** clear the top bit (`& 0x7FFFFFFF`), so the number is always positive (31 bits) whatever the processor's sign conventions.
4. **Reduce:** keep the last `d` decimal digits (`mod 10^6`), padding with leading zeros if needed.

### Worked example (from RFC 4226 §5.4)

```
HMAC-SHA1 result: 1f 86 98 69 0e 02 ca 16 61 85 50 ef 7f 19 da 8e 94 5b 55 5a
                                                                          ^^ last byte 0x5a
1. offset   = 0x5a & 0x0F = 0xa = 10
2. bytes 10-13 = 50 ef 7f 19  ->  0x50ef7f19
3. & 0x7FFFFFFF = 0x50ef7f19 = 1357872921
4. 1357872921 mod 10^6 = 872921
```

The code is **872921**.

---

## 5. TOTP: RFC 6238 §4

$$
T = \left\lfloor \frac{\text{current Unix time} - T_0}{X} \right\rfloor
\qquad
\mathrm{TOTP}(K) = \mathrm{HOTP}(K, T)
$$

- **Unix time:** seconds since 1 January 1970, 00:00 UTC (`time.time()` in Python)
- `T0` = start time, 0 (the Unix epoch)
- `X` = time step, 30 seconds
- `⌊ ⌋` = round down (integer division)

Every 30 seconds `T` increases by 1, so the code changes. Anyone with the same key and a correct clock computes the same `T`, and therefore the same code.

**Example:** at Unix time 1234567890, `T = 1234567890 // 30 = 41152263`, and with the RFC's test key the code is `005924` (note the leading zeros).

**Clock drift.** If the phone's clock is a few seconds off, it may still be on the previous step. Servers therefore usually accept the codes for `T-1`, `T` and `T+1`. This is also why you should compare `ft_otp` and `oathtool` within the same 30-second window.

---

## 6. Encodings: hex, Base32, Base64

An encoding writes bytes as text. It is **not encryption**: anyone can decode it.

| Encoding | Characters | Text per byte | Where it appears in ft_otp |
| --- | --- | --- | --- |
| Hexadecimal | `0-9 a-f` | 2 characters | The key file given to `-g`, and to `oathtool` |
| Base32 | `A-Z 2-7` (+ `=` padding) | 1.6 characters | Authenticator apps, `otpauth://` links, QR codes |
| Base64url | `A-Z a-z 0-9 - _` | ~1.33 characters | Fernet keys and tokens |

The subject's minimum of **64 hex characters** is **32 bytes** (256 bits) of key.

The same 32-byte key written three ways is still the same key: `ft_otp` and `oathtool` read it as hex, an authenticator app reads it as Base32, and all produce the same codes.

---

## 7. Protecting the key: encryption at rest

The OTP is only as safe as the key. If someone copies the key, they can generate your codes forever, so the subject requires `ft_otp.key` to be **encrypted**.

### Symmetric, authenticated encryption

- **Symmetric:** the same key encrypts and decrypts.
- **Authenticated:** besides hiding the data, it detects any modification. Without authentication, someone could alter the file and you would decrypt garbage, or worse, a key of their choosing.

### Fernet

`ft_otp` uses **Fernet** from the `cryptography` library, a ready-made recipe that combines:

- **AES-128 in CBC mode** for secrecy, with a random 16-byte IV (initialization vector) for every encryption, so encrypting the same key twice gives different files
- **HMAC-SHA256** for integrity, checked **before** decrypting ("encrypt-then-MAC")

A Fernet token contains:

```
version (1 byte) | timestamp (8) | IV (16) | ciphertext (n × 16) | HMAC (32)
```

all encoded in Base64url. The Fernet key is 32 bytes: 16 for the HMAC, 16 for AES.

### The real question: where is the key that decrypts the key?

Encryption only moves the problem: now the *Fernet key* must be protected. Storing it in another file next to `ft_otp.key` protects nothing, because whoever can read one can read the other. `ft_otp` solves this by **never storing it**: it is recomputed from a passphrase each time (next section).

---

## 8. Passphrases, key derivation and salt

### Key derivation function (KDF)

A passphrase is not a valid encryption key: it has the wrong length and too little randomness. A **key derivation function** turns it into one. `ft_otp` uses **PBKDF2-HMAC-SHA256**, which applies HMAC-SHA256 hundreds of thousands of times:

$$
\text{key} = \mathrm{PBKDF2}(\text{passphrase},\ \text{salt},\ 600\,000 \text{ iterations},\ 32 \text{ bytes})
$$

The repetition is deliberate. One derivation takes a fraction of a second for you, but an attacker trying millions of passphrases pays that cost millions of times.

### Salt

A **salt** is a random value mixed into the derivation. In `ft_otp`, it is 16 bytes, created fresh on every `-g`, and stored **in clear** at the start of `ft_otp.key`:

```
ft_otp.key = salt (16 bytes) ‖ Fernet token
```

**Why a salt is needed:**

- **Without a salt**, the same passphrase always gives the same key. An attacker can precompute keys for millions of common passphrases once (a *rainbow table*) and test any stolen file instantly.
- **With a salt**, every file needs its own computation: the precomputed table is useless, and two files protected with the same passphrase look unrelated.

**Why it can be public:** the salt is not a secret, only a way to make each file unique. Its job is to force the attacker to start from zero, not to hide anything. `-k` needs to read it back to derive the same key, so it must be stored somewhere.

**Salt vs IV vs key:**

| | Secret? | Random? | Stored? | Purpose |
| --- | --- | --- | --- | --- |
| Passphrase | Yes | Chosen by you | Never | Proves you are the owner |
| Salt | No | Yes, per file | In clear, in `ft_otp.key` | Makes each derivation unique |
| Fernet key | Yes | Derived | Never, recomputed | Encrypts and authenticates |
| IV | No | Yes, per encryption | Inside the token | Makes each encryption unique |

### Secure randomness

Salts, IVs and keys must be unpredictable. Python's `random` module is designed for simulations, and its output can be predicted. `secrets` (and `os.urandom`) use the operating system's cryptographic random source.

---

## 9. Security limits of OTPs

- **Brute force:** 6 digits means 1,000,000 possible codes. Safety comes from the server: limiting attempts, plus the code changing every 30 seconds.
- **Replay:** a code intercepted and reused within its 30 seconds may still work, unless the server remembers used codes.
- **Phishing:** a fake login page can ask for your code and use it immediately. OTPs do not stop this; hardware keys based on FIDO2/WebAuthn do.
- **Secret theft:** whoever has the key generates valid codes. Hence the encrypted storage, the file mode `600`, and never committing `*.key` or `*.hex` to Git.
- **The phone itself:** a stolen, unlocked phone holds the keys of every account in its authenticator app.

---

## 10. Unix concepts used by the project

| Concept | Where it appears |
| --- | --- |
| **stdout vs stderr** | The code goes to stdout; errors go to stderr, so `./ft_otp -k ft_otp.key > code.txt` captures only the digits |
| **Exit codes** | 0 for success, 1 for any error, so scripts can test the result |
| **File permissions** | `ft_otp.key` is created with mode `600` (read/write by its owner only) |
| **Environment variables** | `FT_OTP_PASS` belongs to the shell; every program it launches gets a copy, but a program can never change its parent's variables |
| **`source` vs `./script`** | `./script` runs in a child process, whose changes disappear when it ends; `source script` runs in your current shell, so `export` and venv activation persist |
| **Virtual environments** | `venv/` holds the project's own Python packages, rebuilt from `requirements.txt`, without needing administrator rights |

---

## 11. Concepts to learn (reading list)

| # | Concept | Why ft_otp needs it | Read |
| --- | --- | --- | --- |
| 1 | One-time passwords and 2FA | The big picture: shared secret + moving factor | [HOTP (Wikipedia)](https://en.wikipedia.org/wiki/HMAC-based_one-time_password) · [TOTP (Wikipedia)](https://en.wikipedia.org/wiki/Time-based_one-time_password) |
| 2 | HOTP, RFC 4226 | The core algorithm: §5.3 (truncation), §5.4 (worked example), Appendix D (test values) | [RFC 4226](https://datatracker.ietf.org/doc/html/rfc4226) |
| 3 | TOTP, RFC 6238 | Turns time into the HOTP counter: §4, Appendix B (test vectors) | [RFC 6238](https://datatracker.ietf.org/doc/html/rfc6238) |
| 4 | HMAC, RFC 2104 | HOTP = truncate(HMAC-SHA1(K, C)); the formula is one line | [RFC 2104](https://datatracker.ietf.org/doc/html/rfc2104) · [Python hmac](https://docs.python.org/3/library/hmac.html) |
| 5 | SHA-1 | The hash inside the HMAC | [FIPS 180-4 (NIST)](https://csrc.nist.gov/pubs/fips/180-4/upd1/final) · [Python hashlib](https://docs.python.org/3/library/hashlib.html) |
| 6 | Bytes, hex, big-endian | The counter is an 8-byte big-endian integer; the key is hex → bytes | [Python int.to_bytes](https://docs.python.org/3/library/stdtypes.html#int.to_bytes) · [bytes.fromhex](https://docs.python.org/3/library/stdtypes.html#bytes.fromhex) |
| 7 | Unix time | T = floor(now / 30) | [Python time.time](https://docs.python.org/3/library/time.html#time.time) |
| 8 | Hex, Base32, Base64 | Hex for oathtool, Base32 for apps, Base64url inside Fernet | [RFC 4648](https://datatracker.ietf.org/doc/html/rfc4648) · [Python base64](https://docs.python.org/3/library/base64.html) |
| 9 | Authenticated symmetric encryption | Encrypting `ft_otp.key` so it is secret and tamper-evident | [cryptography: Fernet](https://cryptography.io/en/latest/fernet/) · [Fernet spec](https://github.com/fernet/spec/blob/master/Spec.md) |
| 10 | Key derivation and salt | Turning a passphrase into a key; why each file gets its own salt | [RFC 8018 (PBKDF2)](https://datatracker.ietf.org/doc/html/rfc8018) · [Python hashlib.pbkdf2_hmac](https://docs.python.org/3/library/hashlib.html#hashlib.pbkdf2_hmac) |
| 11 | Secure randomness | Salts, IVs and random keys | [Python secrets](https://docs.python.org/3/library/secrets.html) |
| 12 | CLI and safe password input | `-g` / `-k` parsing, errors, hidden passphrase prompt | [Python argparse](https://docs.python.org/3/library/argparse.html) · [Python getpass](https://docs.python.org/3/library/getpass.html) |
| 13 | otpauth:// links (bonus) | How authenticator apps receive a key from a QR code | [Key URI Format](https://github.com/google/google-authenticator/wiki/Key-Uri-Format) |
| 14 | oathtool | The reference the evaluator compares against | [oathtool manual](https://www.mankier.com/1/oathtool) |
