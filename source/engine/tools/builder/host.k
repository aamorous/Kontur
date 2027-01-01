package builder

import "std:os"
import "std:fmt"
import "std:strings"
import "std:temp"
import "std:time"
import "std:crypto"
import "std:sort"
import "std:process"
import native "./host/native.h"

root: string
executable: string
process_directory: string
exit_status: int = 1

fun min(a, b: int) -> int {
    return a < b ? a : b
}

fun max(a, b: int) -> int {
    return a > b ? a : b
}

fun sort_strings(values: *list[string]) {
    sort.asc(*values)
}

fun host_init() {
    unsafe {
        native.kb_init()
    }
}

fun warn(text: &string) {
    unsafe {
        native.kb_warn(temp.cstr(text))
    }
}

fun windows_args() -> list[string] {
    args: list[string]
    unsafe {
        count := native.kb_arg_count()
        for i in 0..count {
            args.push(string(native.kb_arg(i)).clone())
        }
    }
    return args
}

fun list_dir(path: &string) -> list[string] or string {
    names: list[string]
    unsafe {
        count := native.kb_list_count(temp.cstr(path))
        if count < 0 {
            return fail native_error(path)
        }
        for i in 0..count {
            names.push(string(native.kb_list_name(i)).clone())
        }
    }
    sort_strings(*names)
    return ok names
}

fun native_error(what: &string) -> string {
    unsafe {
        return "{what}: {string(native.kb_error())}"
    }
}

fun env(key: &string, fallback: &string = "") -> string {
    unsafe {
        value := native.kb_getenv(temp.cstr(key))
        if value != {} {
            return string(value).clone()
        }
    }
    return (fallback).clone()
}

fun set_env(key, value: &string) -> void or string {
    unsafe {
        if native.kb_env(temp.cstr(key), temp.cstr(value)) != 0 {
            return fail native_error(key)
        }
    }
    return ok
}

fun cwd() -> string {
    unsafe {
        return string(native.kb_cwd()).clone()
    }
}

fun normalize(path: &string) -> string {
    p := strings.replace(path, "\\", "/")
    prefix := strings.starts(&p, "/") ? "/" : ""
    parts: list[string]
    for item in &strings.split(&p, "/") {
        if item == "" || item == "." {
            continue
        }
        if item == ".." && parts.len > 0 && parts[parts.len - 1] != ".." {
            parts.remove(parts.len - 1)
        }
        else if item != ".." || prefix == "" {
            parts.push((item).clone())
        }
    }
    return "{prefix}{strings.join(&parts, "/")}"
}

fun absolute(path: &string) -> string {
    p := strings.replace(path, "\\", "/")
    if strings.starts(&p, "/") || (p.len > 1 && p[1] == ':') {
        return normalize(&p)
    }
    return normalize("{cwd()}/{p}")
}

fun real(path: &string) -> string {
    unsafe {
        return string(native.kb_real(temp.cstr(path))).clone()
    }
}

fun which(name: &string) -> string {
    unsafe {
        return string(native.kb_find(temp.cstr(name))).clone()
    }
}

fun kind(path: &string) -> int {
    unsafe {
        return native.kb_kind(temp.cstr(path))
    }
}

fun stamp(path: &string) -> i64 {
    unsafe {
        return native.kb_stamp(temp.cstr(path))
    }
}

fun file_size(path: &string) -> int {
    unsafe {
        return native.kb_size(temp.cstr(path))
    }
}

fun is_link(path: &string) -> bool {
    unsafe {
        return native.kb_is_link(temp.cstr(path)) != 0
    }
}

fun pid() -> int {
    unsafe {
        return native.kb_pid()
    }
}

fun jobs(value: &string = "auto") -> int or string {
    if value != "auto" {
        n := strings.parse_int(value)?
        if n < 1 || n > 1024 {
            return fail "jobs: expected 1..1024 or auto"
        }
        return ok n
    }
    unsafe {
        return ok min(1024, max(1, int(native.kb_jobs())))
    }
}

fun read(path: &string) -> string or string {
    return os.read_file(path, limit: 512 * 1024 * 1024)
}

fun write(path, data: &string) -> void or string {
    return os.write_file(path, data)
}

fun mkdir(path: &string) -> void or string {
    if path == "" || path == "." || kind(path) == 2 {
        return ok
    }
    parent := os.path_dir(path)
    if parent != path {
        mkdir(parent)?
    }
    unsafe {
        if native.kb_mkdir(temp.cstr(path)) != 0 {
            return fail native_error(path)
        }
    }
    return ok
}

fun remove(path: &string) -> void or string {
    unsafe {
        if native.kb_unlink(temp.cstr(path)) != 0 {
            return fail native_error(path)
        }
    }
    return ok
}

fun rename(from, to: &string) -> void or string {
    return os.rename(from, to)
}

fun atomic_write(path, data: &string) -> void or string {
    return os.write_atomic(path, data)
}

fun copy(from, to: &string) -> void or string {
    mkdir(os.path_dir(to))?
    return os.copy_file(from, to, limit: 512 * 1024 * 1024)
}

fun chmod(path: &string) -> void or string {
    unsafe {
        if native.kb_chmod(temp.cstr(path)) != 0 {
            return fail native_error(path)
        }
    }
    return ok
}

fun remove_tree(path: &string) -> void or string {
    if kind(path) == 2 && !is_link(path) {
        names := list_dir(path)?
        for name in &names {
            remove_tree("{path}/{name}")?
        }
    }
    return remove(path)
}

fun walk(path: &string, files: *list[string], depth: int = 0) -> void or string {
    if depth > 64 {
        return fail "directory tree too deep: {path}"
    }
    if kind(path) != 2 {
        if kind(path) == 1 {
            files.push((path).clone())
        }
        return ok
    }
    names := list_dir(path)?
    for name in &names {
        full := "{path}/{name}"
        if kind(&full) == 2 && is_link(&full) {
            continue
        }
        walk(&full, *files, depth + 1)?
    }
    return ok
}

fun shell_words(text: &string) -> list[string] or string {
    out: list[string]
    word: string
    quote: u8
    active := false
    i := 0
    for i < text.len {
        c := text[i]
        i += 1
        if c == '\\' && quote != u8(39) {
            if i < text.len && ((text[i] == '\\' && quote == '"') || text[i] == '"' || (quote == 0 && (text[i] == u8(39) || text[i] == ' ' || text[i] == '\t' || text[i] == '\n'))) {
                word.push(text[i])
                i += 1
            }
            else {
                word.push(c)
            }
            active = true
        } else if quote != 0 {
            if c == quote {
                quote = 0
            } else {
                word.push(c)
            }
        } else if c == '"' || c == u8(39) {
            quote = c
            active = true
        }
        else if c == ' ' || c == '\t' || c == '\n' {
            if active {
                out.push(word.take())
                active = false
            }
        } else {
            word.push(c)
            active = true
        }
    }
    if quote != 0 {
        return fail "unclosed quote in command"
    }
    if active {
        out.push(word.take())
    }
    return ok out
}

fun command_text(args: *list[string]) -> string {
    out: string
    for arg in &args {
        if out != "" {
            out.push(" ")
        }
        out.push("'{strings.replace(arg, "'", "'\\''")}'")
    }
    return out
}

fun start(args: *list[string], log: &string = "", output_limit: int = 0) -> process.Handle or string {
    if args.len == 0 {
        return fail "empty command"
    }
    return process.start(args, cwd: process_directory, log: log, output_limit: output_limit)
}

fun poll(child: &process.Handle) -> int {
    return process.poll(child)
}

fun signal(child: &process.Handle, checkpoint: bool = false, force: bool = false) -> void or string {
    return process.signal(child, checkpoint: checkpoint, force: force)
}

fun forget(child: &process.Handle) {
    process.close(child)
}

fun wait(child: &process.Handle, timeout: f64 = 0) -> int {
    return process.wait(child, timeout: timeout)
}

fun run(args: *list[string], echo: bool = true) -> void or string {
    if echo {
        fmt.println("+ {command_text(*args)}")
    }
    child := start(*args)?
    defer forget(child)
    for poll(child) == -1 {
        if os.stopping() {
            signal(child)?
            _ = wait(child)
            exit_status = 130
            return fail "interrupted"
        }
        time.sleep(0.01)
    }
    code := poll(child)
    if code != 0 {
        exit_status = code
        return fail "{args[0]}: exit {code}"
    }
    return ok
}

fun capture(args: *list[string], log: &string) -> string or string {
    child := start(*args, log)?
    defer forget(child)
    code := wait(child)
    text := read(log)?
    if code != 0 {
        exit_status = code
        return fail "{args[0]}: exit {code}\n{text}"
    }
    return ok text
}

fun digest(path: &string) -> string or string {
    value := crypto.sha256_file(path)?
    return ok crypto.hex(&value)
}

fun discover_root() -> void or string {
    unsafe {
        executable = string(native.kb_executable()).clone()
    }
    sdk := env("KONTUR_ENGINE")
    if sdk != "" && engine_source_exists(&sdk) {
        root = real(&sdk)
        process_directory = root.clone()
        project_language = distribution_dir()
        return ok
    }
    for first in &list[string] {
        (os.path_dir(executable)).clone(), cwd()
    } {
        path := first.clone()
        for {
            if engine_source_exists("{path}/engine") && kind("{path}/kontur.c") == 1 {
                root = "{path}/engine"
                process_directory = root.clone()
                return ok
            }
            if engine_source_exists("{path}/lang/engine") && kind("{path}/lang/kontur.c") == 1 {
                root = "{path}/lang/engine"
                process_directory = root.clone()
                return ok
            }
            if engine_source_exists("{path}/engine") && kind("{path}/lang/kontur.c") == 1 {
                root = "{path}/engine"
                process_directory = root.clone()
                return ok
            }
            if (kind("{path}/project.manifest") == 1 || kind("{path}/game.manifest") == 1) && (kind("{path}/lang/kontur.c") == 1 || (engine_source_exists(&path) && kind("{language_at_engine(&path)}/kontur.c") == 1)) {
                root = path
                process_directory = (root).clone()
                return ok
            }
            parent := os.path_dir(&path)
            if parent == path || parent == "." {
                break
            }
            path = parent.clone()
        }
    }
    return fail "run build inside a Kontur checkout, or put it in the repository root"
}

struct EnvironmentValue {
    name, value: string
    existed: bool
}

fun restore_environment(values: &list[EnvironmentValue]) -> void or string {
    for item in &values {
        unsafe {
            if native.kb_env_restore(temp.cstr(item.name), temp.cstr(item.value), item.existed ? 1 : 0) != 0 {
                return fail native_error("restore toolchain environment")
            }
        }
    }
    return ok
}

fun clean_environment(names: &list[string]) -> list[EnvironmentValue] or string {
    values: list[EnvironmentValue]
    for name in &names {
        existed := false
        unsafe {
            existed = native.kb_env_exists(temp.cstr(name)) != 0
        }
        values.push({name: (name).clone(), value: env(name), existed: existed})
        unsafe {
            if native.kb_env_restore(temp.cstr(name), temp.cstr(""), 0) != 0 {
                _ = restore_environment(&values)
                return fail native_error("clean toolchain environment")
            }
        }
    }
    return ok values
}

fun emit_delta(path: &string, offset: *int) {
    unsafe {
        offset = native.kb_emit_delta(temp.cstr(path), offset)
    }
}

fun project_executable() -> string {
    unsafe {
        return string(native.kb_executable()).clone()
    }
}
