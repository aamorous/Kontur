package builder

import "std:os"
import "std:process"
import "std:strings"
import "std:crypto"
import "std:fmt"

fun xdg_cache() -> string {
    if host_os() == "windows" {
        return env("LOCALAPPDATA", env("TEMP", cwd()))
    }
    base := env("HOME", cwd())
    return env("XDG_CACHE_HOME", "{base}/.cache")
}

fun cache_home() -> string {
    return env("KONTUR_CACHE", "{xdg_cache()}/kontur")
}

fun latest(folder, name: &string) -> string or string {
    if kind(folder) != 2 {
        return fail "{name} not found under {folder}"
    }
    names := list_dir(folder)?
    out: string
    for child in &names {
        path := "{folder}/{child}/{name}"
        if kind(&path) == 1 {
            out = path
        }
    }
    if out == "" {
        return fail "{name} not found under {folder}"
    }
    return ok out
}

fun bundle_library(target, arch, vendor, out: &string) -> string or string {
    archive: string
    if target == "linux" && arch == "x64" {
        archive = "linux"
    }
    if target == "android" {
        archive = arch == "arm64" ? "android" : "android-x64"
    }
    if archive == "" {
        return ok ""
    }
    folder := "{out}/.unpack-{vendor}-{pid()}"
    mkdir(&folder)?
    defer {
        _ = remove_tree(&folder)
    }
    packed := engine_file("vendor/{vendor}/prebuilt/{archive}.tar.xz")
    library := vendor == "cad" ? "libkonturcad.so" : "lib{vendor}.so"
    member := vendor == "cad" ? library : "lib/{library}"
    args: list[string] = {"tar", "-xf", packed, "-C", (folder).clone(), (member).clone(), vendor == "cad" ? "licenses" : "LICENSE"}
    run(*args)?
    destination := "{out}/{library}"
    copy("{folder}/{member}", &destination)?
    if vendor == "pdfium" || vendor == "mupdf" {
        copy("{folder}/LICENSE", "{out}/{vendor}-LICENSE.txt")?
    }
    else {
        files: list[string]
        walk("{folder}/licenses", *files)?
        for file in &files {
            relative := file[folder.len + 10..file.len]
            copy(file, "{out}/cad-licenses/{relative}")?
        }
    }
    return ok destination
}

// Keep the link-only CAD archive outside the web output: publishing that
// directory must ship the linked WASM and license notices, not C++ build inputs.
// A content-addressed cache also prevents a changed prebuilt from reusing an
// older kernel and lets independent builds link immutable inputs concurrently.
fun bundle_web_cad(out: &string) -> string or string {
    base := engine_file("vendor/cad/prebuilt/web")
    metadata := read("{base}.txt")?
    fields: map[string, string]
    for token in &strings.split(strings.replace(&metadata, "\n", " "), " ") {
        at := strings.index(token, "=") or -1
        if at > 0 {
            fields[token[0..at]] = token[at + 1..token.len].clone()
        }
    }
    for name in &list[string] {
        "CAD_REV", "TARGET", "ARCH", "SHA256"
    } {
        if !fields.has(name) {
            return fail "CAD web prebuilt: missing {name} in its record"
        }
    }
    if fields["CAD_REV"] != "8" || fields["TARGET"] != "web" || fields["ARCH"] != "wasm32" || fields["SHA256"].len != 64 {
        return fail "CAD web prebuilt: expected ABI 8, web/wasm32 and a SHA256 record"
    }
    packed := "{base}.tar.xz"
    key := digest(&packed)?
    cache := "{cache_home()}/cad-web"
    mkdir(&cache)?
    folder := "{cache}/{key}"
    library := "{folder}/libkonturcad.a"
    if kind(&library) != 1 {
        pending := "{cache}/.unpack-{pid()}"
        mkdir(&pending)?
        defer {
            _ = remove_tree(&pending)
        }
        args: list[string] = {"tar", "-xf", packed, "-C", (pending).clone(), "libkonturcad.a", "licenses"}
        run(*args)?
        actual := digest("{pending}/libkonturcad.a")?
        if actual != fields["SHA256"] {
            return fail "CAD web prebuilt: archive does not match its SHA256 record"
        }
        // Another process may have populated this exact immutable cache key.
        if kind(&library) != 1 {
            switch reason in rename(&pending, &folder) {
            case ok:
                {}
            case fail:
                if kind(&library) != 1 {
                    return fail reason
                }
            }
        }
    }
    actual := digest(&library)?
    if actual != fields["SHA256"] {
        return fail "CAD web cache is damaged: remove {folder} and build again"
    }
    files: list[string]
    walk("{folder}/licenses", *files)?
    for file in &files {
        relative := file[folder.len + 10..file.len]
        copy(file, "{out}/cad-licenses/{relative}")?
    }
    return ok library
}

fun fnv64(data: &string) -> u64 {
    value: u64 = 0xcbf29ce484222325
    for i in 0..data.len {
        // Wrapping multiplication is the definition of FNV, in every build mode.
        low := (value ^ u64(data[i])) & 0xffffffff
        high := (value ^ u64(data[i])) >> 32
        product := low * 0x1b3
        carry := product >> 32
        next_high := (high * 0x1b3 + low * 0x100 + carry) & 0xffffffff
        value = (next_high << 32) | (product & 0xffffffff)
    }
    return value
}

fun pack_library(path, arch: &string, compact: bool = false) -> string or string {
    data := read(path)?
    if data.len == 0 || data.len > 256 * 1024 * 1024 || (arch != "arm64" && arch != "x64") {
        return fail "library: expected 1..256 MiB and arm64/x64"
    }
    pieces := compact && data.len <= 64 * 1024 * 1024 ? 1 : 4
    key := crypto.hex(crypto.sha256("KXZ1:{pieces}:9e:bcj:crc32:v1:{arch}{data}"))
    cache := "{xdg_cache()}/kontur/android-libs"
    mkdir(&cache)?
    target := "{cache}/{key}.kxz"
    if kind(&target) != 1 {
        piece := ((data.len + pieces - 1) / pieces + 4095) & ~4095
        folder := "{cache}/.pack-{pid()}"
        mkdir(&folder)?
        defer {
            _ = remove_tree(&folder)
        }
        inputs, outputs: list[string]
        children: list[process.Handle]
        // Keep the same streams, BCJ filters, dictionary and extreme preset.
        // stdin/stdout are files through xz's ordinary file interface.
        offset := 0
        for offset < data.len {
            i := inputs.len
            input := "{folder}/{i}"
            output := "{input}.xz"
            end := min(offset + piece, data.len)
            unsafe {
                write(&input, data[offset..end])?
            }
            inputs.push(input)
            outputs.push(output)
            offset = end
        }
        budget := jobs(env("KONTUR_JOBS", "auto"))?
        for i in 0..inputs.len {
            if children.len >= budget {
                status := wait(children[0])
                forget(children[0])
                children.remove(0)
                if status != 0 {
                    return fail "xz failed: exit {status}"
                }
            }
            xz := xz_binary()?
            args: list[string] = {xz, "--keep", "--force", "--threads=1", "--check=crc32", arch == "arm64" ? "--arm64" : "--x86", "--lzma2=preset=9e,dict={max(64, piece / 1024)}KiB", (inputs[i]).clone()}
            child := start(*args)?
            children.push(child)
        }
        for child in &children {
            status := wait(child)
            forget(child)
            if status != 0 {
                return fail "xz failed: exit {status}"
            }
        }
        streams: list[string]
        for output in &outputs {
            streams.push(read(output)?)
        }
        packed := ("KXZ1").clone()
        put_le(*packed, u64(streams.len), 4)
        put_le(*packed, u64(data.len), 8)
        put_le(*packed, fnv64(&data), 8)
        put_le(*packed, u64(piece), 4)
        put_le(*packed, 0, 4)
        for stream in &streams {
            put_le(*packed, u64(stream.len), 4)
        }
        for stream in &streams {
            packed.push(stream)
        }
        atomic_write(&target, &packed)?
    }
    fmt.println("XZ {os.path_base(path)}: {data.len} → {file_size(&target)} bytes")
    return ok target
}
