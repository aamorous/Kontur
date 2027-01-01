package assets

import "std:temp"
import native "./native.h"

pub fun read(path: &string, limit: int = 67108864) -> string or string {
    if path == "" || limit < 0 {
        return fail "assets.read: нужен путь и неотрицательный лимит"
    }
    for byte in &path {
        if byte == 0 {
            return fail "assets.read: нулевой байт в пути"
        }
    }
    unsafe {
        n: u64
        p := native.ka_asset_read(temp.cstr(path), u64(limit), addr(n))
        if p == {} {
            p = native.ka_asset_read(temp.cstr("assets/{path}"), u64(limit), addr(n))
        }
        if p == {} {
            return fail "assets.read: не найден ресурс {path} или превышен лимит {limit} байт"
        }
        defer native.ka_asset_free(p)
        out: string
        out.reserve(int(n))
        for i in 0..int(n) {
            out.push(p[i])
        }
        return ok out
    }
}

pub fun read_file(path: &string) -> string or string {
    return read(path)
}

// Asset authoring, matching the old engine's desktop-only asset_write. Mobile
// bundles/APKs and browser resources stay read-only; use save/store for saves.
pub fun write(name, data: &string, directory: &string = "assets", limit: int = 67108864) -> void or string {
    if !safe_name(name) || directory == "" || directory.len > 8192 || limit < 0 || data.len > limit {
        return fail "assets.write: invalid name, directory or byte limit"
    }
    for byte in &directory {
        if byte == 0 {
            return fail "assets.write: NUL in directory"
        }
    }
    when build.os == "web" || build.os == "android" || build.os == "ios" {
        return fail "assets.write: packaged resources are read-only on this platform"
    }
    else {
        unsafe {
            if native.ka_asset_write(temp.cstr(directory), temp.cstr(name), ptr[void](data), u64(data.len)) != 0 {
                return fail "assets.write: cannot atomically write {directory}/{name}"
            }
        }
    }
    return ok
}
