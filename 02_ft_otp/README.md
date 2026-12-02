# ft_otp

*A password that works once, then never again.*

`ft_otp` is a TOTP (time-based one-time password) generator written in Python for the 42 Barcelona Cybersecurity Piscine. It stores a secret hexadecimal key **encrypted** on disk and uses it to print a new 6-digit password every 30 seconds, the same codes that `oathtool` or an authenticator app such as Google Authenticator would show.

## Table of contents

- [Features](#features)
- [Requirements](#requirements)
- [Setup](#setup)
- [Usage](#usage)
- [Example](#example)
- [How the key is protected](#how-the-key-is-protected)
- [Checking the codes](#checking-the-codes)
- [Errors](#errors)
- [Cleaning up](#cleaning-up)
- [Project files](#project-files)
- [References](#references)

## Features

- **Key validation:** accepts a file or a direct string of at least 64 hexadecimal characters (even length, `0-9 a-f A-F`).
- **Encrypted storage:** the key is saved in `ft_otp.key` with Fernet (AES-128-CBC + HMAC-SHA256), using a key derived from a passphrase. The file is created readable by its owner only (mode `600`).
- **No OTP library:** HMAC-SHA1 (RFC 2104), HOTP (RFC 4226) and TOTP (RFC 6238) are implemented in the program itself, on top of `hashlib.sha1`.
- **Compatible output:** 6 digits, SHA-1, 30-second steps, the defaults of `oathtool --totp` and of authenticator apps.
- **Clean failures:** invalid input, a wrong passphrase or a modified key file end with an error message on stderr and exit code 1, never a traceback or a wrong code.

## Requirements

- Linux, bash or zsh
- Python 3 with the `venv` module
- `cryptography` (installed by `setup.sh` from `requirements.txt`)
- Optional, to compare codes: `oathtool`

## Setup

Run the setup script **with `source`**, so the virtual environment stays active in your terminal:

```bash
source setup.sh
```

It rebuilds `venv/` from `requirements.txt`, activates it, and prints a reminder of the commands below. Running it as `./setup.sh` is refused, because a child process cannot activate anything in your terminal.

## Usage

```
./ft_otp -g HEX_KEY_FILE     save a hex key (>= 64 chars) encrypted in ft_otp.key
./ft_otp -k KEY_FILE         print a 6-digit one-time password from ft_otp.key
./ft_otp -h                  show help
```

`-g` and `-k` cannot be used together.

**1. Create a hex key.** Any text of at least 32 characters gives at least 64 hexadecimal characters:

```bash
printf '%s' "A sentence of at least thirty-two characters" | xxd -p | tr -d '\n' > key.hex
```

For a random key instead:

```bash
python3 -c "import secrets; print(secrets.token_hex(32), end='')" > key.hex
```

**2. Save it encrypted.** `ft_otp` asks for a passphrase twice:

```bash
./ft_otp -g key.hex
```

**3. Generate a password.** `ft_otp` asks for the same passphrase:

```bash
./ft_otp -k ft_otp.key
```

**Skipping the prompt.** If the environment variable `FT_OTP_PASS` is set, `ft_otp` uses it instead of asking. Set it without echo and without leaving it in your shell history:

```bash
read -s FT_OTP_PASS; export FT_OTP_PASS
```

It lasts until you close the terminal or run `unset FT_OTP_PASS`.

## Example

```
$ printf '%s' "Hola a todas, estoy muy contento de veros por estos barrios. No debo enrrollarme tanto cada dia" | xxd -p | tr -d '\n' > clave.hex
$ wc -c clave.hex
190 clave.hex
$ ./ft_otp -g clave.hex
Enter passphrase:
Confirm passphrase:
Key was successfully saved in ft_otp.key.
$ ./ft_otp -k ft_otp.key
Enter passphrase:
437377
$ oathtool --totp $(cat clave.hex)
437377
```

The passphrase prompt is written to the terminal, not to stdout, so `./ft_otp -k ft_otp.key > code.txt` saves only the 6 digits.

## How the key is protected

Encrypting a file only helps if the key that decrypts it is not stored next to it. `ft_otp` therefore never writes the passphrase anywhere:

1. `-g` creates a random 16-byte **salt** and turns *passphrase + salt* into a 32-byte encryption key with PBKDF2-HMAC-SHA256 (600,000 rounds, so each guess is slow).
2. Fernet encrypts the secret and adds an authentication tag.
3. `ft_otp.key` stores `salt ‖ Fernet token`. The salt is not secret; it only makes each file's key unique.
4. `-k` reads the salt back, derives the same key from the passphrase, and decrypts. A wrong passphrase or a single changed byte is detected before anything is decrypted.

The passphrase lives only in your head, or in your terminal's memory while `FT_OTP_PASS` is set.

## Checking the codes

Run the comparison within one 30-second window. If the codes differ, try again: one of them may have been generated just before the change.

**With oathtool** (it reads the key as hexadecimal by default):

```bash
./ft_otp -k ft_otp.key ; oathtool --totp $(cat key.hex)
```

**With an authenticator app or an online TOTP generator.** These expect the key in Base32, without `=` padding:

```bash
python3 -c "import base64,sys; print(base64.b32encode(bytes.fromhex(sys.argv[1])).decode().rstrip('='))" "$(cat key.hex)"
```
Revert from file:
Where clave.hex is the name of the file
```bash
xxd -r -p clave.hex | base32 -w 0 | tr -d '='
```
Revert from direct string:
(the long serie of characters is an example value entered as argument)
```bash
echo 594f55522054455854204f46204154204c454153542033322043484152414354455253 | xxd -r -p | base32 -w 0 | tr -d '=' 
```

Runing the program with option -g and debug set to True provides the required string to validate it.

Enter the result as a time-based key (SHA-1, 6 digits, 30 seconds). Only paste **test keys** into websites.

## Errors

| Situation | Result |
| --- | --- |
| Key shorter than 64 characters, odd length or not hexadecimal | Error, nothing saved |
| Key file larger than 4096 bytes | Error, file not read |
| Path is a directory, device or pipe | Error |
| Passphrase empty, or confirmation does not match | Error, nothing saved |
| Wrong passphrase, or `ft_otp.key` modified | Error, no code printed |
| `ft_otp.key` missing or unreadable | Error with the system's reason |
| Ctrl+C or Ctrl+D at the prompt | Error, clean exit |

All errors go to stderr and exit with code 1.

## Cleaning up

```bash
source clean.sh
```

It deactivates and deletes `venv/`, and removes `FT_OTP_PASS` from your terminal. `ft_otp.key` and your key files are left in place: delete them yourself when you no longer need them.

## Project files

| File | Purpose |
| --- | --- |
| `ft_otp` | The program |
| `requirements.txt` | Python dependencies (`cryptography`) |
| `setup.sh` | Builds and activates `venv/` (use with `source`) |
| `clean.sh` | Removes `venv/` and `FT_OTP_PASS` (use with `source`) |

`venv/`, `*.key` and `*.hex` are ignored by Git, so no key ever reaches the repository.

## References

- [RFC 4226: HOTP](https://datatracker.ietf.org/doc/html/rfc4226)
- [RFC 6238: TOTP](https://datatracker.ietf.org/doc/html/rfc6238)
- [RFC 2104: HMAC](https://datatracker.ietf.org/doc/html/rfc2104)
- [cryptography: Fernet](https://cryptography.io/en/latest/fernet/)
- [oathtool manual](https://www.mankier.com/1/oathtool)
- [TOTP tester (authgear)](https://www.authgear.com/tools/totp-authenticator/)
