// Development modules: call only on the host thread, between script callbacks.
package hotreload

import "std:temp"
import native "./native.h"

when build.os == "linux" || build.os == "macos" {
    import "pthread.h"
    import "dlfcn.h"
}

pub struct Module {
    handle: u64
}

// Called by system between frames in compiler-generated --hot builds.
pub fun engine_frame() -> bool {
    unsafe {
        status := native.kh_auto_poll()
        if status < 0 {
            native.kh_auto_log(native.kh_error())
        }
        if status > 0 {
            native.kh_auto_log(temp.cstr("hotreload: code replaced; state and graphics preserved"))
        }
        return status > 0
    }
}

pub fun generation() -> u64 {
    unsafe {
        return native.kh_auto_generation()
    }
}

fun path_ok(path: &string) -> bool {
    if path == "" {
        return false
    }
    for byte in &path {
        if byte == 0 {
            return false
        }
    }
    return true
}

pub fun open(path: &string, bytes: int, layout: u64) -> Module or string {
    if !path_ok(path) || bytes <= 0 {
        return fail "hotreload: invalid path or state size"
    }
    unsafe {
        h := native.kh_open(temp.cstr(path), u64(bytes), layout)
        if h == 0 {
            return fail "{string(native.kh_error())}"
        }
        return ok {handle: h}
    }
}

pub fun reload(module: &Module, path: &string) -> void or string {
    if !path_ok(path) {
        return fail "hotreload: invalid module path"
    }
    unsafe {
        if native.kh_reload(module.handle, temp.cstr(path)) == 0 {
            return fail "{string(native.kh_error())}"
        }
    }
    return ok
}

pub fun step(module: &Module, dt: f32) -> void or string {
    if !(dt >= 0 && dt <= 1) {
        return fail "hotreload: dt must be 0..1"
    }
    unsafe {
        if native.kh_step(module.handle, dt) == 0 {
            return fail "{string(native.kh_error())}"
        }
    }
    return ok
}

// At most 10 filesystem probes/second, no allocations when nothing changes.
pub fun poll(module: &Module, path: &string) -> bool or string {
    if !path_ok(path) {
        return fail "hotreload: invalid module path"
    }
    unsafe {
        result := native.kh_poll(module.handle, temp.cstr(path))
        if result < 0 {
            return fail "{string(native.kh_error())}"
        }
        return ok result > 0
    }
}

// Raw host-owned POD storage: valid until close; do not keep beyond its lifetime.
pub fun data(module: &Module) -> ptr[u8] {
    unsafe {
        return native.kh_data(module.handle)
    }
}

pub fun close(module: *Module) -> void or string {
    unsafe {
        if native.kh_close(module.handle) == 0 {
            return fail "{string(native.kh_error())}"
        }
    }
    module = {}
    return ok
}
