package crash

import native "./native.h"
import "std:temp"

pub fun open(directory: &string) -> void or string {
    if directory.len == 0 || directory.len > 4000 {
        return fail "crash.open: неверный каталог"
    }
    for c in &directory {
        if c == 0 {
            return fail "crash.open: NUL в пути"
        }
    }
    unsafe {
        if native.kc_open(temp.cstr(directory)) == 0 {
            return fail "crash.open: уже открыт или недоступен"
        }
    }
    return ok
}

pub fun close() {
    unsafe {
        native.kc_close()
    }
}

pub fun note(text: &string) {
    unsafe {
        native.kc_note(ptr[u8](text), int(text.len))
    }
}

pub fun report() -> string {
    unsafe {
        return string(native.kc_report()).clone()
    }
}

pub fun clear() -> void or string {
    unsafe {
        if native.kc_clear() == 0 {
            return fail "crash.clear: отчёт не удалён"
        }
    }
    return ok
}

pub fun record(message: &string) {
    unsafe {
        native.kc_record(temp.cstr(message))
    }
}
