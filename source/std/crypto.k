// std:crypto — хэши (sha256, sha1, md5), HMAC, PBKDF2, base64, hex и случайные байты
// системы. Байты — в string (не обязательно текст): crypto.hex(x) — показать.
//   key := crypto.random(32)
//   sig := crypto.hmac_sha256(key, message)
//   fmt.println("{crypto.hex(crypto.sha256("abc"))}")
package crypto

import "std:os"

// SHA-256: 32 байта. Потоковое состояние Sha256 ниже остаётся на Kontur.
pub fun sha256(data: &string) -> string {
    return k_crypto_sha256(data)
}

pub fun sha1(data: &string) -> string { // 20 байт (не для секретного)
    return k_crypto_sha1(data)
}

pub fun md5(data: &string) -> string { // 16 байт (не для секретного)
    return k_crypto_md5(data)
}

pub fun hmac_sha256(key: &string, data: &string) -> string {
    return k_crypto_hmac_sha256(key, data)
}

// Для кодов аутентификации фиксированной длины. Длина считается открытой.
pub fun equal_tags(a, b: &string) -> bool = k_crypto_equal(a, b)

@safe extern fun k_crypto_equal(a, b: &string) -> bool

// Ключ из пароля: соль, сколько раз (чем больше — тем дольше подбирать), сколько байт.
pub fun pbkdf2_sha256(password: &string, salt: &string, iterations: int, size: int) -> string {
    return k_crypto_pbkdf2_sha256(password, salt, iterations, size)
}

// Байты — шестнадцатеричным текстом: "\x01\xff" — "01ff".
const HEX_DIGITS = "0123456789abcdef"

pub fun hex(data: &string) -> string {
    out: string
    out.reserve(data.len * 2)
    for i in 0..data.len {
        out.push(HEX_DIGITS[int(data[i] >> 4)])
        out.push(HEX_DIGITS[int(data[i] & 15)])
    }
    return out
}

fun hex_nibble(byte: u8) -> int {
    if byte >= '0' && byte <= '9' {
        return int(byte - '0')
    }
    if byte >= 'a' && byte <= 'f' {
        return int(byte - 'a') + 10
    }
    if byte >= 'A' && byte <= 'F' {
        return int(byte - 'A') + 10
    }
    return -1
}

// Строго по две hex-цифры на байт; пробелы и префикс 0x не принимаются.
pub fun unhex(text: &string) -> string or string {
    if text.len % 2 != 0 {
        return fail "это не hex: нечётное число цифр"
    }
    out: string
    out.reserve(text.len / 2)
    for i in 0..text.len / 2 {
        high := hex_nibble(text[i * 2])
        low := hex_nibble(text[i * 2 + 1])
        if high < 0 || low < 0 {
            return fail "это не hex: нужна шестнадцатеричная цифра"
        }
        out.push(u8(high * 16 + low))
    }
    return ok out
}

pub fun base64(data: &string) -> string {
    return k_crypto_base64(data)
}

pub fun unbase64(text: &string) -> string or string {
    s: string
    if !k_crypto_unbase64(text, *s) {
        return fail "это не base64"
    }
    return ok s
}

// RFC 4648 URL-safe Base64 без завершающих '=': пригоден для URL и токенов.
pub fun base64url(data: &string) -> string {
    encoded := base64(data)
    out: string
    out.reserve(encoded.len)
    for i in 0..encoded.len {
        byte := encoded[i]
        if byte == '=' {
            break
        }
        out.push(byte == '+' ? u8('-') : (byte == '/' ? u8('_') : byte))
    }
    return out
}

fun base64url_digit(byte: u8) -> int {
    if byte >= 'A' && byte <= 'Z' {
        return int(byte - 'A')
    }
    if byte >= 'a' && byte <= 'z' {
        return int(byte - 'a') + 26
    }
    if byte >= '0' && byte <= '9' {
        return int(byte - '0') + 52
    }
    if byte == '-' {
        return 62
    }
    if byte == '_' {
        return 63
    }
    return -1
}

// Принимает каноническую URL-safe запись с нужным padding или без него.
// Чужой алфавит, пробелы, лишние '=' и ненулевые биты padding отвергаются.
pub fun unbase64url(text: &string) -> string or string {
    length := text.len
    for length > 0 && text[length - 1] == '=' {
        length -= 1
    }
    padding := text.len - length
    remainder := length % 4
    if remainder == 1 || padding > 2 || (padding > 0 && (text.len % 4 != 0 || padding != 4 - remainder)) {
        return fail "это не base64url"
    }
    canonical: string
    canonical.reserve(length + 3)
    for i in 0..length {
        byte := text[i]
        digit := base64url_digit(byte)
        if digit < 0 {
            return fail "это не base64url"
        }
        if i + 1 == length && ((remainder == 2 && (digit & 15) != 0) || (remainder == 3 && (digit & 3) != 0)) {
            return fail "это не base64url: ненулевые биты padding"
        }
        canonical.push(byte == '-' ? u8('+') : (byte == '_' ? u8('/') : byte))
    }
    if remainder > 0 {
        for i in 0..4 - remainder {
            canonical.push('=')
        }
    }
    return unbase64(&canonical)
}

// Потоковый SHA-256. Создаётся через sha256_new(), готов к update.
// Состояние содержит только значения и может копироваться для ветвления хеша.
pub struct Sha256 {
    words: u32[8]
    block: u8[64]
    used: int
    bytes: u64
    initialized: bool
}

const SHA256_ROUNDS: u32[64] = {
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
}

pub fun sha256_new() -> Sha256 {
    return Sha256{
        words: {0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19}, initialized: true
    }
}

fun rotate_right(value: u32, count: int) -> u32 {
    return (value >> count) | (value << (32 - count))
}

fun sha256_block(state: *Sha256) {
    schedule: u32[64]
    for i in 0..16 {
        schedule[i] = (u32(state.block[i * 4]) << 24) | (u32(state.block[i * 4 + 1]) << 16) | (u32(state.block[i * 4 + 2]) << 8) | u32(state.block[i * 4 + 3])
    }
    for i in 16..64 {
        low := rotate_right(schedule[i - 15], 7) ^ rotate_right(schedule[i - 15], 18) ^ (schedule[i - 15] >> 3)
        high := rotate_right(schedule[i - 2], 17) ^ rotate_right(schedule[i - 2], 19) ^ (schedule[i - 2] >> 10)
        schedule[i] = schedule[i - 16] +% low +% schedule[i - 7] +% high
    }
    a := state.words[0]
    b := state.words[1]
    c := state.words[2]
    d := state.words[3]
    e := state.words[4]
    f := state.words[5]
    g := state.words[6]
    h := state.words[7]
    for i in 0..64 {
        first := h +% (rotate_right(e, 6) ^ rotate_right(e, 11) ^ rotate_right(e, 25)) +% ((e & f) ^ (~e & g)) +% SHA256_ROUNDS[i] +% schedule[i]
        second := (rotate_right(a, 2) ^ rotate_right(a, 13) ^ rotate_right(a, 22)) +% ((a & b) ^ (a & c) ^ (b & c))
        h = g
        g = f
        f = e
        e = d +% first
        d = c
        c = b
        b = a
        a = first +% second
    }
    state.words[0] +%= a
    state.words[1] +%= b
    state.words[2] +%= c
    state.words[3] +%= d
    state.words[4] +%= e
    state.words[5] +%= f
    state.words[6] +%= g
    state.words[7] +%= h
}

// Добавить очередной кусок; ничего не сохраняется за пределами состояния.
pub fun sha256_update(state: *Sha256, data: &string) {
    if !state.initialized {
        state = sha256_new()
    }
    state.bytes +%= u64(data.len)
    for i in 0..data.len {
        state.block[state.used] = data[i]
        state.used += 1
        if state.used == 64 {
            sha256_block(*state)
            state.used = 0
        }
    }
}

// Получить текущие 32 байта, не меняя состояние: после sum можно продолжать update.
pub fun sha256_sum(state: &Sha256) -> string {
    work := state.clone()
    if !work.initialized {
        work = sha256_new()
    }
    bits := work.bytes *% 8
    work.block[work.used] = 128
    work.used += 1
    if work.used > 56 {
        for i in work.used..64 {
            work.block[i] = 0
        }
        sha256_block(*work)
        work.used = 0
    }
    for i in work.used..56 {
        work.block[i] = 0
    }
    for i in 0..8 {
        work.block[56 + i] = (bits >> (56 - i * 8)) as u8
    }
    sha256_block(*work)
    out: string
    out.reserve(32)
    for i in 0..8 {
        for j in 0..4 {
            out.push((work.words[i] >> (24 - j * 8)) as u8)
        }
    }
    return out
}

// Хеш файла с ограниченной памятью: читается по 64 КиБ, результат — 32 байта.
pub fun sha256_file(path: &string) -> string or string {
    file := os.open(path)?
    state := sha256_new()
    for {
        chunk := os.read(*file, 65536)?
        if chunk.len == 0 {
            break
        }
        sha256_update(*state, &chunk)
    }
    os.close(*file)?
    return ok sha256_sum(state)
}

// n случайных байт системы (ключи, соль).
pub fun random(n: int) -> string {
    return k_crypto_random(n)
}

@safe extern fun k_crypto_sha1(data: &string) -> string

@safe extern fun k_crypto_md5(data: &string) -> string

@safe extern fun k_crypto_sha256(data: &string) -> string

@safe extern fun k_crypto_hmac_sha256(key: &string, data: &string) -> string

@safe extern fun k_crypto_pbkdf2_sha256(password: &string, salt: &string, iterations: int, size: int) -> string

@safe extern fun k_crypto_base64(data: &string) -> string

@safe extern fun k_crypto_unbase64(text: &string, out: *string) -> bool

@safe extern fun k_crypto_random(n: int) -> string
