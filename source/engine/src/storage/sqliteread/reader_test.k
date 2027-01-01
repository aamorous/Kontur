package sqliteread

import "std:os"
import "std:time"

@test fun rejects_a_missing_or_invalid_snapshot_without_creating_a_new_database() -> void or string {
    path := os.path_join(os.env("TMPDIR") or "/tmp", "snapshot-{time.now()}.old")
    switch open_snapshot(&path) {
    case ok:
        return fail "missing snapshot was opened"
    case fail:
    }
    assert(!os.exists(&path))
    os.write_file(&path, "this is not a SQLite file")?
    defer {
        _ = os.remove(&path)
    }
    switch reader in open_snapshot(&path) {
    case fail:
    case ok:
        switch query(*reader, "select name from sqlite_master") {
        case ok:
            switch next(*reader) {
            case ok:
                return fail "incorrect SQLite data was read"
            case fail:
            }
        case fail:
        }
        close(*reader)
    }
    assert(os.read_file(&path)? == "this is not a SQLite file")
    return ok
}

@test fun one_read_only_cursor_preserves_large_numbers_utf8_and_empty_strings() -> void or string {
    path := os.path_join(os.env("TMPDIR") or "/tmp", "columns-{time.now()}.old")
    os.write_file(&path, "")?
    defer {
        _ = os.remove(&path)
    }
    reader := open_snapshot(&path)?
    for bad in &{
        "delete from lake", "select 1; select 2", "select 1\0", "select 1\n"
    } {
        switch query(*reader, bad) {
        case ok:
            return fail "invalid query accepted"
        case fail:
        }
    }
    query(*reader, "select 9007199254740993,cast(x'd0a0d18bd0b1d0b0f09f908b' as text),'',null union all select -9,'two','',null")?
    assert(next(*reader)?)
    assert(number(&reader, 0)? == 9007199254740993)
    assert(text(&reader, 1)? == "Рыба🐋")
    assert(text(&reader, 2)? == "")
    for col in &{
        1, 3, 4, -1
    } {
        switch number(&reader, col) {
        case ok:
            return fail "invalid integer column accepted"
        case fail:
        }
    }
    assert(next(*reader)?)
    assert(number(&reader, 0)? == -9)
    assert(!next(*reader)?)
    query(*reader, "select 11")?
    assert(next(*reader)? && number(&reader, 0)? == 11)
    close(*reader)
    close(*reader)
    assert(os.read_file(&path)? == "")
    return ok
}
