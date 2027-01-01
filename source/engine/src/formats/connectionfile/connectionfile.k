package connectionfile

@c("include", "engine:vendor")
import "std:crypto"
import "std:json"
import "std:strings"
import native "./native.h"
import mc "engine:vendor/monocypher/monocypher.h"

pub const MAX_DOCUMENT = 131072
const HEADER = "workspace-connections/1\n"

pub struct Entry {
    pub name: string
    pub data: string
    pub connection: list[string]
}

pub struct Owner {
    pub format: string
    pub master: string
    pub seed: string
}

file fun buffer(size: int) -> string = strings.repeat("x", size)

file fun key_bytes(text: &string) -> string or string {
    bytes := crypto.unhex(text)?
    if bytes.len != 32 {
        return fail "Неверная длина ключа"
    }
    return ok bytes
}

pub fun owner_key(text: &string) -> Owner or string {
    key: Owner
    json.decode(text, *key)?
    if key.format != "workspace-owner-1" {
        return fail "Выберите файл owner.json"
    }
    _ = key_bytes(key.master)?
    _ = key_bytes(key.seed)?
    return ok key
}

pub fun public_key(owner: &Owner) -> string or string {
    seed := key_bytes(owner.seed)?
    dest := buffer(32)
    unsafe {
        native.kc_public_key(ptr[u8](dest), ptr[u8](seed))
    }
    return ok crypto.hex(&dest)
}

pub fun project_key(owner: &Owner, name: &string) -> string or string {
    master := key_bytes(owner.master)?
    return ok crypto.hex(crypto.hmac_sha256(&master, "project/{name}"))
}

file fun identifier(key: &string) -> string = crypto.hex(crypto.sha256(key))[0..32].clone()

pub fun validate(entry: &Entry) -> void or string {
    if entry.name.len == 0 || entry.name.len > 64 || entry.data.len > 8192 || entry.connection.len > 16 {
        return fail "Допустимо до 16 адресов и 8192 байт данных на проект"
    }
    for c in &entry.name {
        if !((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '-') {
            return fail "Имя проекта содержит недопустимый символ"
        }
    }
    for address in &entry.connection {
        if address.len == 0 || address.len > 512 {
            return fail "Проверьте длину адреса"
        }
        for c in &address {
            if c <= 32 || c >= 127 {
                return fail "Адрес должен быть без пробелов и управляющих символов"
            }
        }
    }
    return ok
}

// Sign an edited body, preserving all records belonging to other clients.
pub fun replace_entry(owner: &Owner, text: &string, entry: &Entry) -> string or string {
    validate(entry)?
    seed := key_bytes(owner.seed)?
    body := verified_body(text, public_key(owner)?)?
    key := crypto.unhex(project_key(owner, entry.name)?)?
    prefix := "{identifier(&key)} "
    plain := json.encode(entry)
    nonce := crypto.random(24)
    if nonce.len != 24 {
        return fail "Генератор случайных чисел недоступен"
    }
    packed := nonce.clone()
    packed.push(buffer(plain.len + 16))
    unsafe {
        out := ptr[u8](packed)
        mc.crypto_aead_lock(addr(out[24]), addr(out[24 + plain.len]), ptr[u8](key), ptr[u8](nonce), {}, 0, ptr[u8](plain), u64(plain.len))
    }
    row := "{prefix}{crypto.base64(&packed)}\n"
    edited: string
    replaced := false
    for line in &strings.lines(&body) {
        if line.len == 0 {
            continue
        }
        if line.starts(&prefix) {
            if replaced {
                return fail "Имя проекта повторяется"
            }
            edited.push(row)
            replaced = true
        } else {
            edited.push(line)
            edited.push('\n')
        }
    }
    if !replaced {
        edited.push(row)
    }
    if edited.len + HEADER.len + 129 > MAX_DOCUMENT {
        return fail "Документ слишком большой"
    }
    signed := "{HEADER}{edited}"
    signature := buffer(64)
    unsafe {
        native.kc_document_sign(ptr[u8](signature), ptr[u8](seed), ptr[u8](signed), i32(signed.len))
    }
    return ok "{HEADER}{crypto.hex(&signature)}\n{edited}"
}

pub fun verified_body(text, public_hex: &string) -> string or string {
    if text.len > MAX_DOCUMENT || !text.starts(HEADER) || text.len < HEADER.len + 130 || text[HEADER.len + 128] != '\n' {
        return fail "Неверный формат connections.txt"
    }
    pubkey := key_bytes(public_hex)?
    sig := crypto.unhex(text[HEADER.len..HEADER.len + 128])?
    body := text[HEADER.len + 129..]
    signed := "{HEADER}{body}"
    unsafe {
        if native.kc_document_check(ptr[u8](sig), ptr[u8](pubkey), ptr[u8](signed), i32(signed.len)) != 0 {
            return fail "Подпись документа не подтверждена"
        }
    }
    return ok body.clone()
}

pub fun read_entry(body, name, key_hex: &string) -> Entry or string {
    key := key_bytes(key_hex)?
    prefix := "{identifier(&key)} "
    for line in &strings.lines(body) {
        if !line.starts(&prefix) {
            continue
        }
        packed := crypto.unbase64(line[prefix.len..])?
        if packed.len <= 40 || packed.len > MAX_DOCUMENT {
            return fail "Повреждённая запись"
        }
        plain := buffer(packed.len - 40)
        unsafe {
            src := ptr[u8](packed)
            if mc.crypto_aead_unlock(ptr[u8](plain), addr(src[packed.len - 16]), ptr[u8](key), src, {}, 0, addr(src[24]), u64(plain.len)) != 0 {
                return fail "Не удалось расшифровать запись"
            }
        }
        entry: Entry
        json.decode(plain, *entry)?
        if entry.name != name {
            return fail "Документ содержит запись другого проекта"
        }
        validate(&entry)?
        return ok entry
    }
    return fail "Проект отсутствует в документе"
}
