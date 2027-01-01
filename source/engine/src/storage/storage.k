// Player saves have their own writable namespace, independently of assets.
package storage

import "std:temp"
import native "./native.h"

pub const WEB_WRITE_CONFLICT = "storage: данные этой записи изменены в другой вкладке"

pub struct Store {
    handle: ptr[void]
}

pub fun empty_store() -> Store {
    return {}
}

@drop
file fun release(s: *Store) {
    close(*s)
}

file fun identifier(name: &string) -> bool {
    if name.len < 1 || name.len > 128 || name == "." || name == ".." {
        return false
    }
    for ch in &name {
        if !((ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') || (ch >= '0' && ch <= '9') || ch == '_' || ch == '-' || ch == '.') {
            return false
        }
    }
    return true
}

file fun failure(code: int) -> string {
    switch code {
    case -2:
        return "storage: хранилище ещё не готово; дождитесь ready()"
    case -3:
        return "storage: хранилище закрыто"
    case -4:
        return "storage: недоступна память"
    case -5:
        return "storage: превышен лимит размера или числа записей"
    case -6:
        return "storage: сохранение не подтверждено; проверьте доступ, место и квоту"
    case -7:
        return WEB_WRITE_CONFLICT.clone()
    default:
        return "storage: не удалось открыть или прочитать хранилище"
    }
}

// Desktop/Android are ready immediately. IndexedDB opens asynchronously without
// page scripts or an Emscripten filesystem mount; poll ready before reading.
pub fun open(name: &string, max_bytes: int = 16777216, budget_bytes: int = 67108864, entries: int = 256, guard_web_writes: bool = false) -> Store or string {
    if !identifier(name) || max_bytes < 1 || max_bytes > 1073741824 || budget_bytes < max_bytes || budget_bytes > 1073741824 || entries < 1 || entries > 4096 {
        return fail "storage.open: неверное имя или лимиты"
    }
    unsafe {
        handle := native.ks_store_open_options(temp.cstr(name), u64(max_bytes), u64(budget_bytes), i32(entries), guard_web_writes ? 1 : 0)
        if handle == {} {
            return fail "storage.open: хранилище недоступно или превышены лимиты"
        }
        return ok {handle: handle}
    }
}

pub fun ready(s: &Store) -> bool or string {
    code := 0
    unsafe {
        code = int(native.ks_store_ready(s.handle))
    }
    if code < 0 {
        return fail failure(code)
    }
    return ok code == 1
}

pub fun read(s: &Store, key: &string) -> string ? or string {
    if !identifier(key) {
        return fail "storage.read: неверный ключ"
    }
    unsafe {
        bytes: ptr[u8]
        length: u64
        code := int(native.ks_store_read(s.handle, temp.cstr(key), addr(bytes), addr(length)))
        if code < 0 {
            return fail failure(code)
        }
        if code == 0 {
            return ok none
        }
        defer native.ks_store_free(bytes)
        out: string
        out.reserve(int(length))
        for i in 0..int(length) {
            out.push(bytes[i])
        }
        return ok out
    }
}

// Success acknowledges accepting the bytes. flush() confirms persistence; this
// distinction matters in a browser where IndexedDB commits asynchronously.
pub fun write(s: *Store, key, bytes: &string) -> void or string {
    if !identifier(key) {
        return fail "storage.write: неверный ключ"
    }
    code := 0
    unsafe {
        code = int(native.ks_store_write(s.handle, temp.cstr(key), ptr[void](bytes), u64(bytes.len)))
    }
    if code < 0 {
        return fail failure(code)
    }
    return ok
}

pub fun remove(s: *Store, key: &string) -> void or string {
    if !identifier(key) {
        return fail "storage.remove: неверный ключ"
    }
    code := 0
    unsafe {
        code = int(native.ks_store_remove(s.handle, temp.cstr(key)))
    }
    if code < 0 {
        return fail failure(code)
    }
    return ok
}

// Nonblocking on every platform: false means that a browser commit is pending.
// An error is retained after a failed browser commit; reopen to reload storage.
pub fun flush(s: &Store) -> bool or string {
    code := 0
    unsafe {
        code = int(native.ks_store_flush(s.handle))
    }
    if code < 0 {
        return fail failure(code)
    }
    return ok code == 1
}

pub fun close(s: *Store) {
    unsafe {
        native.ks_store_close(s.handle)
    }
    s.handle = {}
}
