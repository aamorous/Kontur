package builder

import "std:os"
import "std:process"
import "std:strings"
import "std:json"
import "std:crypto"
import "std:time"
import "std:temp"
import native "./host/native.h"

struct NativeRecord {
    object: string
    deps: map[string, string]
}

struct NativeJob {
    child: process.Handle
    index: int
    source, key, object, dep, log: string
    before: map[string, string]
}

struct DriverProfile {
    native_objects, native_compiled, native_cached, jobs: int
    native_seconds, tcc_seconds, link_seconds, driver_seconds, compile_seconds: f64
}

fun contains_arg(args: *list[string], value: &string) -> bool {
    for arg in &args {
        if arg == value {
            return true
        }
    }
    return false
}

fun make_deps(path: &string) -> list[string] or string {
    source := read(path)?
    source = strings.replace(&source, "\\\n", " ")
    at := 0
    escaped := false
    for at < source.len {
        if source[at] == ':' && !escaped {
            break
        }
        if source[at] == '\\' && !escaped {
            escaped = true
        } else {
            escaped = false
        }
        at += 1
    }
    if at == source.len {
        return fail "invalid compiler dependency file {path}"
    }
    at += 1
    word: string
    out: list[string]
    for at < source.len {
        c := source[at]
        at += 1
        if c == '\\' && at < source.len {
            word.push(source[at])
            at += 1
        }
        else if c == '$' && at < source.len && source[at] == '$' {
            word.push(c)
            at += 1
        }
        else if c == ' ' || c == '\t' || c == '\r' || c == '\n' {
            if word != "" {
                out.push(absolute(&word))
                word = ""
            }
        }
        else {
            word.push(c)
        }
    }
    if word != "" {
        out.push(absolute(&word))
    }
    return ok out
}

fun dependency_hashes(path: &string) -> map[string, string] or string {
    paths := make_deps(path)?
    out: map[string, string]
    for file in &paths {
        out[file] = digest(file)?
    }
    return ok out
}

fun same_hashes(a, b: *map[string, string]) -> bool {
    if a.len != b.len {
        return false
    }
    for key, value in &a {
        if !b.has(key) || b[key] != value {
            return false
        }
    }
    return true
}

fun record_valid(record: *NativeRecord, cache: &string) -> bool {
    if record.object.len != 64 || record.deps.len == 0 {
        return false
    }
    for c in &record.object {
        if !((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f')) {
            return false
        }
    }
    file := "{cache}/{record.object}.o"
    switch result_value in digest(&file) {
    case ok:
        hash := result_value
        if hash != record.object {
            return false
        }
    case fail:
        return false
    }
    for name, sha in &record.deps {
        switch result_value_1 in digest(name) {
        case ok:
            value := result_value_1
            if value != sha {
                return false
            }
        case fail:
            return false
        }
    }
    return true
}

fun finish_native(job: *NativeJob, cache: &string) -> string or string {
    if poll(job.child) != 0 {
        log := read(job.log) or ""
        return fail "native compiler failed: {job.source}\n{log}"
    }
    after := dependency_hashes(job.dep)?
    if !same_hashes(*job.before, *after) {
        return fail "native source/header changed during compilation; rebuild required: {job.source}"
    }
    hash := digest(job.object)?
    destination := "{cache}/{hash}.o"
    rename(job.object, &destination)?
    record: NativeRecord = {object: hash, deps: after}
    atomic_write("{cache}/{job.key}.json", json.encode(record))?
    return ok destination
}

fun runtime_library(tcc: *list[string]) -> string or string {
    candidates: list[string] = {env("KONTUR_TCC_LIBTCC1")}
    for i in 0..tcc.len {
        arg := (tcc[i]).clone()
        if strings.starts(&arg, "-B") {
            base := arg[2..arg.len]
            if base == "" && i + 1 < tcc.len {
                base = tcc[i + 1]
            }
            candidates.push("{base}/libtcc1.a")
        }
    }
    candidates.push("/usr/lib/tcc/libtcc1.a")
    candidates.push("/usr/local/lib/tcc/libtcc1.a")
    if kind("/usr/lib") == 2 {
        names := list_dir("/usr/lib")?
        for name in &names {
            if strings.ends(name, "-linux-gnu") {
                candidates.push("/usr/lib/{name}/tcc/libtcc1.a")
            }
        }
    }
    for path in &candidates {
        if path != "" && kind(path) == 1 {
            return ok (path).clone()
        }
    }
    return fail "libtcc1.a not found: set KONTUR_TCC_LIBTCC1"
}

fun cancel_native(active: *list[NativeJob]) {
    for job in &active {
        if poll(job.child) == -1 {
            _ = signal(job.child)
            _ = wait(job.child)
        }
        forget(job.child)
    }
}

fun tcc_driver(args: *list[string]) -> void or string {
    if host_os() != "linux" {
        return fail "the TinyCC development driver supports native Linux"
    }
    process_directory = cwd()
    started := time.now()
    tcc := shell_words(env("KONTUR_TCC", "tcc"))?
    cc := shell_words(env("KONTUR_TCC_NATIVE_CC", "cc"))?
    if tcc.len == 0 || cc.len == 0 {
        return fail "empty TinyCC/native C compiler command"
    }
    if real(which(tcc[0])) == real(executable) {
        return fail "KONTUR_TCC must point to real TinyCC, not this driver"
    }
    if !contains_arg(*args, "-o") || contains_arg(*args, "-c") {
        append_flags(*tcc, *args)
        return run(*tcc, false)
    }
    output: string
    sources, includes, libraries, flags, link: list[string]
    for path in &strings.split(env("CPATH"), ":") {
        if path != "" {
            includes.push("-I{path}")
        }
    }
    for path in &strings.split(env("LIBRARY_PATH"), ":") {
        if path != "" {
            libraries.push("-L{path}")
        }
    }
    i := 0
    for i < args.len {
        arg := (args[i]).clone()
        i += 1
        if strings.starts(&arg, "-fsanitize=") {
            return fail "use GCC/Clang directly for sanitizer builds"
        }
        if arg == "-o" {
            if i == args.len {
                return fail "missing output after -o"
            }
            output = absolute(args[i])
            i += 1
            continue
        }
        if strings.ends(&arg, ".c") && !strings.starts(&arg, "-") {
            sources.push(arg)
            continue
        }
        link.push((arg).clone())
        if arg == "-I" || arg == "-isystem" || arg == "-include" || arg == "-iquote" || arg == "-D" || arg == "-U" {
            if i == args.len {
                return fail "missing value after {arg}"
            }
            flags.push((arg).clone())
            flags.push((args[i]).clone())
            link.push((args[i]).clone())
            i += 1
            continue
        }
        if !strings.starts(&arg, "-l") && !strings.starts(&arg, "-L") && !strings.starts(&arg, "-Wl,") && !strings.starts(&arg, "-O") && !strings.ends(&arg, ".o") && !strings.ends(&arg, ".a") && !strings.ends(&arg, ".so") && arg != "-shared" && arg != "-static" {
            flags.push(arg)
        }
    }
    if sources.len < 2 && !contains_arg(*args, "-shared") {
        append_flags(*tcc, *args)
        append_flags(*tcc, *includes)
        append_flags(*tcc, *libraries)
        return run(*tcc, false)
    }
    if sources.len == 0 || output == "" {
        return fail "TinyCC driver: missing source/output"
    }
    runtime := runtime_library(*tcc)?
    cache := env("KONTUR_TCC_NATIVE_CACHE", "{cache_home()}/tcc-native-v2")
    mkdir(&cache)?
    folder := "{os.path_dir(&output)}/.tcc-{pid()}"
    mkdir(&folder)?
    defer {
        _ = remove_tree(&folder)
    }
    version_command := cc.clone()
    version_command.push("--version")
    version := capture(*version_command, "{folder}/version.log")?
    common := "KonturTCC:2\0{cwd()}\0{version}\0"
    for arg in &cc {
        common.push(arg)
        common.push(u8(0))
    }
    for flag in &flags {
        common.push(flag)
        common.push(u8(0))
    }
    for key in &list[string] {
        "CPATH", "C_INCLUDE_PATH", "GCC_EXEC_PREFIX", "COMPILER_PATH"
    } {common.push(env(key))
        common.push(u8(0))}
    budget := jobs(env("KONTUR_JOBS", "auto"))?
    profile: DriverProfile = {jobs: budget, native_objects: sources.len - 1}
    objects: list[string]
    active: list[NativeJob]
    for index in 1..sources.len {
        objects.push("")
    }
    defer cancel_native(*active)
    main_object := "{folder}/main.o"
    main_args := tcc.clone()
    append_flags(*main_args, *flags)
    append_flags(*main_args, *includes)
    main_args.push("-c")
    main_args.push((sources[0]).clone())
    main_args.push("-o")
    main_args.push((main_object).clone())
    main_started := time.now()
    main_child := start(*main_args, "{folder}/main.log")?
    defer {
        if poll(main_child) == -1 {
            _ = signal(main_child)
            _ = wait(main_child)
        }
        forget(main_child)
    }
    main_done := false
    for index in 1..sources.len {
        if os.stopping() {
            return fail "interrupted"
        }
        source := (sources[index]).clone()
        key := crypto.hex(crypto.sha256("{common}{absolute(&source)}"))
        record: NativeRecord
        text: string
        if kind("{cache}/{key}.json") == 1 {
            text = read("{cache}/{key}.json") or ""
        }
        switch json.decode(text, *record) {
        case ok:
            if record_valid(*record, &cache) {
                objects[index - 1] = "{cache}/{record.object}.o"
                profile.native_cached += 1
                continue
            }
        case fail:
            {}
        }
        for active.len + (main_done ? 0 : 1) >= budget {
            if !main_done && poll(main_child) != -1 {
                main_done = true
                profile.tcc_seconds = time.since(main_started)
                if poll(main_child) != 0 {
                    return fail ("TinyCC failed:\n{read("{folder}/main.log") or ""}").clone()
                }
            }
            j := 0
            for j < active.len {
                if poll(active[j].child) == -1 {
                    j += 1
                    continue
                }
                object := finish_native(*active[j], &cache)?
                objects[active[j].index] = object
                forget(active[j].child)
                active.remove(j)
            }
            if active.len + (main_done ? 0 : 1) >= budget {
                time.sleep(0.01)
            }
        }
        pending := "{folder}/{index}.o"
        dep := "{folder}/{index}.d"
        log := "{folder}/{index}.log"
        pre := cc.clone()
        append_flags(*pre, *flags)
        append_more(*pre, {"-O2", "-fPIC", "-M", "-MF", (dep).clone(), (source).clone()})
        _ = capture(*pre, &log)?
        before := dependency_hashes(&dep)?
        compile := cc.clone()
        append_flags(*compile, *flags)
        append_more(*compile, {"-O2", "-fPIC", "-MD", "-MF", (dep).clone(), "-c", (source).clone(), "-o", (pending).clone()})
        child := start(*compile, &log)?
        active.push({child: child, index: index - 1, source: source, key: key, object: pending, dep: dep, log: log, before: before})
        profile.native_compiled += 1
    }
    for active.len > 0 {
        j := 0
        for j < active.len {
            if poll(active[j].child) == -1 {
                j += 1
                continue
            }
            object := finish_native(*active[j], &cache)?
            objects[active[j].index] = object
            forget(active[j].child)
            active.remove(j)
        }
        if active.len > 0 {
            if os.stopping() {
                return fail "interrupted"
            }
            time.sleep(0.01)
        }
    }
    if wait(main_child) != 0 {
        return fail ("TinyCC failed:\n{read("{folder}/main.log") or ""}").clone()
    }
    if !main_done {
        profile.tcc_seconds = time.since(main_started)
    }
    profile.native_seconds = time.since(main_started)
    profile.compile_seconds = profile.native_seconds
    // Immutable content-addressed objects retain source order and cannot be
    // replaced by a concurrent builder publishing a different cache index.
    link_args := cc.clone()
    link_args.push(main_object)
    append_flags(*link_args, *objects)
    append_flags(*link_args, *link)
    append_more(*link_args, {runtime, "-Wl,-z,noexecstack", "-o", output})
    link_started := time.now()
    run(*link_args, false)?
    profile.link_seconds = time.since(link_started)
    profile.driver_seconds = time.since(started)
    if env("KONTUR_TCC_PROFILE") != "" {
        write(env("KONTUR_TCC_PROFILE"), json.encode(profile))?
    }
    return ok
}
