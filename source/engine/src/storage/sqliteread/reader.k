// Reader for offline imports from a closed SQLite snapshot.
// One owner and one thread must keep the cursor until close.
package sqliteread

import "std:temp"
import "std:strings"
import native "./reader.h"

pub struct Reader {
    handle: ptr[void]
}

@drop
file fun release(r: *Reader) {
    close(*r)
}

pub fun close(r: *Reader) {
    unsafe {
        if r.handle != {} {
            native.ks_reader_close(r.handle)
            r.handle = {}
        }
    }
}

pub fun open_snapshot(path: &string) -> Reader or string {
    for c in &path {
        if c == 0 {
            return fail "Недопустимое имя файла"
        }
    }
    unsafe {
        h := native.ks_reader_open(temp.cstr(path))
        if h == {} {
            return fail "Не удалось прочесть копию старой базы. Проверьте файл и доступность SQLite"
        }
        return ok {handle: h}
    }
}

// Only fixed statements from the importing application are supported.
pub fun query(r: *Reader, sql: &string) -> void or string {
    if !strings.starts(sql, "select ") {
        return fail "Ожидается запрос чтения"
    }
    for c in &sql {
        if c < 32 || c > 126 || c == ';' {
            return fail "Нужен один запрос чтения в ASCII"
        }
    }
    unsafe {
        if native.ks_reader_select(r.handle, temp.cstr(sql)) == 0 {
            return fail "Структура базы прежней версии не совпадает с ожидаемой"
        }
    }
    return ok
}

pub fun next(r: *Reader) -> bool or string {
    unsafe {
        n := native.ks_reader_next(r.handle)
        if n < 0 {
            return fail "Ошибка чтения старой базы"
        }
        return ok n != 0
    }
}

pub fun number(r: &Reader, index: int) -> int or string {
    unsafe {
        n: i64
        if index < 0 || index > 32767 || native.ks_reader_integer(r.handle, i32(index), addr(n)) == 0 {
            return fail "В старой базе ожидалось целое число в столбце {index}"
        }
        return ok int(n)
    }
}

pub fun text(r: &Reader, index: int) -> string or string {
    if index < 0 || index > 32767 {
        return fail "Недопустимый номер столбца"
    }
    unsafe {
        n: i32
        bytes := native.ks_reader_text(r.handle, i32(index), addr(n))
        if bytes == {} || n < 0 || n > 16777216 {
            return fail "В старой базе ожидался текст в столбце {index}"
        }
        out: string
        out.reserve(int(n))
        for i in 0..int(n) {
            out.push(bytes[i])
        }
        return ok out
    }
}
