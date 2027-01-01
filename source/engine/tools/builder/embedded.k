package builder

import "std:os"
import "std:crypto"
import "std:temp"
import "std:strings"
import native "./host/native.h"

fun shader_archive_name() -> string {
    unsafe {
        return string(native.kb_shader_archive(temp.cstr(""))).clone()
    }
}

fun engine_archive() -> string {
    unsafe {
        text := string(native.kb_engine_sources())
        end := strings.index(text, "\n//@engine-end\n") or return ""
        return text[..end + 1].clone()
    }
}

// Paths are relative to the engine directory. Publish only complete trees.
fun unpack_engine(source, destination: &string) -> void or string {
    if !strings.starts(source, "//@file engine/") || kind(destination) != 0 || is_link(destination) {
        return fail "expected embedded engine sources and a new directory: {destination}"
    }
    stage := "{destination}.pending-{pid()}"
    if kind(&stage) != 0 || is_link(&stage) {
        return fail "engine staging path already exists: {stage}"
    }
    mkdir(&stage)?
    defer {
        if kind(&stage) == 2 {
            _ = remove_tree(&stage)
        }
    }
    engine_files(source, &stage, true)?
    unsafe {
        folder := "{stage}/tools/shaders/prebuilt"
        if native.kb_shader_archive(temp.cstr(folder)) == {} {
            return fail "cannot extract host shader archive"
        }
    }
    return rename(&stage, destination)
}

// Both paths use exactly the same archive reader. Generated font atlases and
// build outputs are separate from the immutable inputs checked here.
fun engine_files(source, stage: &string, publish: bool) -> void or string {
    prefix := "//@file engine/"
    boundary := "\n//@end\n"
    offset := 0
    for offset < source.len {
        gap := strings.index(source[offset..], prefix) or return fail "invalid embedded engine header"
        offset += gap + prefix.len
        length := strings.index(source[offset..], "\n") or return fail "missing engine source name"
        path := source[offset..offset + length]
        for part in &strings.split(path, "/") {
            if part == "" || part == "." || part == ".." || strings.contains(part, "\\") || strings.contains(part, ":") {
                return fail "invalid engine source path"
            }
        }
        offset += length + 1
        size := strings.index(source[offset..], boundary) or return fail "truncated engine source"
        binary := strings.ends(path, ".base64")
        actual := strings.trim_suffix(path, ".base64")
        file := "{stage}/{actual}"
        data := source[offset..offset + size + 1]
        decoded: string
        if binary {
            decoded = crypto.unbase64(strings.replace(data, "\n", ""))?
        }
        if publish {
            if kind(&file) != 0 {
                return fail "duplicate embedded engine source {path}"
            }
            mkdir(os.path_dir(&file))?
            if binary {
                write(&file, &decoded)?
            } else {
                write(&file, data)?
            }
        } else {
            previous := read(&file)?
            if (binary && previous != decoded) || (!binary && previous != data) {
                return fail "incomplete cached engine source {path}"
            }
        }
        offset += size + boundary.len
    }
    if kind("{stage}/src") != 2 || kind("{stage}/assets/shaders") != 2 || kind("{stage}/project.manifest") != 1 {
        return fail "incomplete engine archive"
    }
    return ok
}

fun cached_engine(source, folder: &string) -> void or string {
    lease := cache_lock("{folder}.lock")?
    if kind(folder) == 2 && !is_link(folder) {
        switch engine_files(source, folder, false) {
        case ok:
            return ok
        case fail:
        }
    }
    // Only repair a private, content-addressed cache. An explicit export
    // always requires a new destination and never invokes this path.
    pending := "{folder}.repair"
    if kind(&pending) != 0 {
        remove_tree(&pending)?
    }
    partial := "{pending}.pending-{pid()}"
    if kind(&partial) != 0 {
        remove_tree(&partial)?
    }
    unpack_engine(source, &pending)?
    if kind(folder) != 0 {
        remove_tree(folder)?
    }
    return rename(&pending, folder)
}

// Reuse the compiler's immutable SDK across projects. An interrupted unpack
// leaves only a staging directory. Concurrent writers publish by rename.
installed_path: string

pub fun installed_engine() -> string or string {
    if installed_path != "" && engine_source_exists(installed_path) {
        return ok installed_path.clone()
    }
    archive := engine_archive()
    if archive == "" {
        return ok ""
    }
    key := crypto.hex(crypto.sha256("{shader_archive_name()}:{archive}"))
    folder := "{cache_home()}/embedded/{key}/engine"
    cached_engine(&archive, &folder)?
    installed_path = real(&folder)
    return ok installed_path.clone()
}

// The seed can launch the hosted compiler from the user's cache. Its
// installation directory continues to own the external native dependencies.
fun distribution_dir() -> string {
    folder := env("KONTUR_ROOT")
    if folder != "" && kind("{folder}/kontur.c") == 1 {
        return real(&folder)
    }
    return os.path_dir(project_executable()).clone()
}

// Resolve explicit resources consistently in check, build, test and the LSP.
// Only source files that request a pre-baked font need the atlas cache.
pub fun source_resource(name: &string) -> string or string {
    if name != "sdk" && name != "vendor" && !strings.starts(name, "vendor/") && !strings.starts(name, "assets/") && !strings.starts(name, "platform/") {
        return fail "unknown engine resource {name}"
    }
    for part in &strings.split(name, "/") {
        if part == "" || part == "." || part == ".." || strings.contains(part, "\\") || strings.contains(part, ":") {
            return fail "invalid engine resource {name}"
        }
    }
    if name == "vendor" || strings.starts(name, "vendor/") {
        external := "{distribution_dir()}/{name}"
        if kind(&external) != 0 {
            return ok external
        }
    }
    folder := env("KONTUR_ENGINE")
    if folder == "" {
        folder = installed_engine()?
    }
    if folder == "" {
        return fail "no engine SDK for {name}"
    }
    if name == "sdk" {
        return ok folder
    }
    path := "{folder}/{name}"
    if strings.starts(name, "assets/font_") && kind(&path) == 0 {
        previous := project_engine.take()
        defer {
            project_engine = previous.take()
        }
        project_engine = folder.clone()
        fonts()?
    }
    return ok path
}
