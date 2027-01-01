package builder

import "std:os"
import "std:strings"
import "std:zip"

fun android_native_relative(source, arch: &string) -> string or string {
    if arch != "arm64" && arch != "x64" {
        return fail "android.native_files: unsupported architecture"
    }
    abi := arch == "arm64" ? "arm64-v8a" : "x86_64"
    path := strings.replace(strings.replace(source, "{{arch}}", arch), "{{abi}}", abi)
    if path == "" || strings.starts(&path, "/") || strings.contains(&path, "\\") || strings.contains(&path, ":") {
        return fail "android.native_files: expected project-relative native file paths"
    }
    for c in &path {
        if c < 32 || c == '{' || c == '}' || c == '*' || c == '?' {
            return fail "android.native_files: unsafe path or unknown placeholder"
        }
    }
    for part in &strings.split(&path, "/") {
        if part == "" || part == "." || part == ".." {
            return fail "android.native_files: unsafe path component"
        }
    }
    name := os.path_base(&path)
    if !strings.starts(name, "lib") || !strings.ends(name, ".so") || name.len < 7 || name == "libmain.so" || name == "libkontur_tls.so" {
        return fail "android.native_files: expected lib<name>.so, excluding reserved main/TLS libraries"
    }
    for c in &name {
        if !(c >= 'a' && c <= 'z') && !(c >= 'A' && c <= 'Z') && !(c >= '0' && c <= '9') && c != '_' && c != '-' && c != '+' && c != '.' {
            return fail "android.native_files: unsafe Android native filename"
        }
    }
    return ok path
}

// The filename is an Android installer convention. Supplementary tools can
// also be static executables, such as the fixed-address PRoot loader.
fun android_validate_native_elf(data, arch: &string) -> void or string {
    if data.len < 64 || data[0] != 127 || data[1] != 'E' || data[2] != 'L' || data[3] != 'F' || data[4] != 2 || data[5] != 1 || data[6] != 1 {
        return fail "android.native_files: expected ELF64 little-endian binary"
    }
    machine := arch == "arm64" ? u64(183) : u64(62)
    elf_type := get_le(data, 16, 2)
    if (arch != "arm64" && arch != "x64") || (elf_type != 2 && elf_type != 3) || get_le(data, 18, 2) != machine || get_le(data, 20, 4) != 1 || get_le(data, 52, 2) != 64 {
        return fail "android.native_files: expected a shared object or executable for the requested Android ABI"
    }
    static_executable := elf_type == 2
    entry := get_le(data, 24, 8)
    offset := get_le(data, 32, 8)
    count := get_le(data, 56, 2)
    bytes := u64(data.len)
    if get_le(data, 54, 2) != 56 || count == 0 || count == 65535 || offset < 64 || offset > bytes || count > (bytes - offset) / 56 {
        return fail "android.native_files: invalid ELF program-header table"
    }
    loads := 0
    executable_entry := false
    for index in 0..int(count) {
        at := int(offset) + index * 56
        kind := get_le(data, at, 4)
        position := get_le(data, at + 8, 8)
        virtual := get_le(data, at + 16, 8)
        length := get_le(data, at + 32, 8)
        memory := get_le(data, at + 40, 8)
        if position > bytes || length > bytes - position {
            return fail "android.native_files: ELF segment outside the file"
        }
        if kind == 1 {
            alignment := get_le(data, at + 48, 8)
            if length > memory || alignment < 16384 || (alignment & (alignment - 1)) != 0 || position % alignment != virtual % alignment {
                return fail "android.native_files: PT_LOAD must have valid 16 KB or larger alignment"
            }
            flags := get_le(data, at + 4, 4)
            if static_executable && (flags & 1) != 0 && entry >= virtual && entry - virtual < length {
                executable_entry = true
            }
            loads += 1
        } else if static_executable && (kind == 2 || kind == 3) {
            return fail "android.native_files: fixed-address executables must be static"
        } else if kind == 3 {
            if length != 21 || data[int(position)..int(position + length)] != "/system/bin/linker64\0" {
                return fail "android.native_files: PIE interpreter must be Android /system/bin/linker64"
            }
        }
    }
    if loads == 0 {
        return fail "android.native_files: ELF has no PT_LOAD segment"
    }
    if static_executable && (entry == 0 || !executable_entry) {
        return fail "android.native_files: static executable has no file-backed executable entry point"
    }
    return ok
}

fun android_load_native_files(data: *Android, arch: &string) -> list[zip.File] or string {
    result: list[zip.File]
    names: map[string, bool]
    abi := arch == "arm64" ? "arm64-v8a" : "x86_64"
    for source in &data.native_files {
        relative := android_native_relative(source, arch)?
        source_root := root.clone()
        if prepared != "" && kind("{prepared}/{relative}") == 1 {
            source_root = prepared.clone()
        }
        path := "{source_root}/{relative}"
        if kind(&path) != 1 || file_size(&path) < 64 || file_size(&path) > 512 * 1024 * 1024 {
            return fail "android.native_files: missing or invalid native file: {relative}"
        }
        project := strings.replace(real(&source_root), "\\", "/")
        resolved := strings.replace(real(&path), "\\", "/")
        if host_os() == "windows" {
            project = strings.to_lower(&project)
            resolved = strings.to_lower(&resolved)
        }
        if project == "" || resolved == "" || !strings.starts(&resolved, "{strings.trim_suffix(&project, "/")}/") {
            return fail "android.native_files: source resolves outside the project: {relative}"
        }
        name := "lib/{abi}/{os.path_base(&relative)}"
        if names.has(name) {
            return fail "android.native_files: duplicate packaged native filename: {name}"
        }
        names[name.clone()] = true
        bytes := read(&path)?
        android_validate_native_elf(&bytes, arch)?
        result.push({name: name, data: bytes})
    }
    return ok result
}

fun android_append_native_files(files, extras: *list[zip.File]) -> void or string {
    names: map[string, bool]
    for file in &files {
        names[file.name.clone()] = true
    }
    for file in &extras {
        if names.has(file.name) {
            return fail "android.native_files: conflicts with packaged library: {file.name}"
        }
        names[file.name.clone()] = true
    }
    for file in &extras {
        files.push(file.clone())
    }
    return ok
}
