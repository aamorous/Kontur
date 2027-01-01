package builder

import "std:os"
import "std:fmt"
import "std:crypto"
import "std:strings"
import "std:temp"
import "std:zip"
import "std:xz"
import native "./host/native.h"

const archive_default_limit = 64 * 1024 * 1024

struct ArchivePath {
    folder: bool
    spelling: string
}

struct ArchiveIndex {
    paths: map[string, ArchivePath]
    explicit: map[string, bool]
    names: int
}

fun plain_input(path: &string) -> bool {
    unsafe {
        return native.kb_plain_file(temp.cstr(path)) != 0
    }
}

fun archive_stage(parent: &string) -> string or string {
    nonce := crypto.hex(crypto.random(12))
    path := "{parent}/.kontur-archive-{nonce}"
    unsafe {
        if native.kb_private_directory(temp.cstr(&path)) != 0 {
            return fail native_error(&path)
        }
    }
    return ok path
}

// Keep a portable hierarchy even when packing on a case-sensitive host.
// No drive paths, Windows device names, alternate streams or dot segments.
fun archive_component(part: &string) -> bool {
    if part.len == 0 || part.len > 255 || part[part.len - 1] == ' ' || part[part.len - 1] == '.' {
        return false
    }
    for i in 0..part.len {
        b := part[i]
        if b <= 31 || b == 127 || b == '\\' || b == ':' || b == '*' || b == '?' || b == 34 || b == '<' || b == '>' || b == '|' {
            return false
        }
    }
    stem := strings.trim(part[..strings.index(part, ".") or part.len])
    if stem == "con" || stem == "prn" || stem == "aux" || stem == "nul" || stem == "conin$" || stem == "conout$" {
        return false
    }
    if strings.starts(stem, "lpt") || strings.starts(stem, "com") {
        number := stem[3..]
        if (number.len == 1 && number[0] >= '0' && number[0] <= '9') || number == "¹" || number == "²" || number == "³" {
            return false
        }
    }
    return true
}

fun archive_index(index: *ArchiveIndex, name: &string) -> void or string {
    if name.len == 0 || name.len > 1024 || index.names > 4194304 - name.len || !strings.valid_utf8(name) || index.explicit.len >= 16384 {
        return fail (builder_english() ? "the archive contains an invalid name or too many entries" : "архив содержит недопустимое имя или слишком много записей")
    }
    index.names += name.len
    dir := strings.ends(name, "/")
    raw := strings.trim_suffix(name, "/")
    key := strings.to_lower(raw)
    if index.explicit.has(&key) {
        return fail (builder_english() ? "duplicate archive path" : "повтор пути в архиве")
    }
    start, depth := 0, 0
    for i in 0..raw.len + 1 {
        if i != raw.len && raw[i] != '/' {
            continue
        }
        depth += 1
        if depth > 48 || !archive_component(strings.to_lower(raw[start..i])) {
            return fail (builder_english() ? "unsafe archive path" : "небезопасный путь в архиве")
        }
        folder := dir || i < raw.len
        prefix := strings.to_lower(raw[..i])
        if previous := &index.paths.get(&prefix) {
            if previous.spelling != raw[..i] {
                return fail (builder_english() ? "archive paths differ only in case" : "в архиве есть пути с разным регистром букв")
            }
            if !folder || !previous.folder {
                return fail (builder_english() ? "archive file and directory share a path" : "файл совпадает с каталогом в архиве")
            }
        } else {
            if index.paths.len >= 32768 {
                return fail (builder_english() ? "too many directories in the archive" : "слишком много каталогов в архиве")
            }
            index.paths[prefix.take()] = ArchivePath{folder: folder, spelling: (raw[..i]).clone()}
        }
        start = i + 1
    }
    index.explicit[key.take()] = true
    return ok
}

struct ArchiveTree {
    files: list[zip.File]
    index: ArchiveIndex
    remaining: int
}

fun archive_collect(tree: *ArchiveTree, path, name: &string) -> void or string {
    if is_link(path) {
        return fail (builder_english() ? "cannot include a link in an archive" : "нельзя включить ссылку в архив")
    }
    if kind(path) == 2 {
        if name != "" {
            archive_index(*tree.index, "{name}/")?
            tree.files.push({name: "{name}/"})
        }
        for child in &list_dir(path)? {
            relative := name == "" ? child.clone() : "{name}/{child}"
            archive_collect(*tree, "{path}/{child}", &relative)?
        }
        return ok
    }
    if !plain_input(path) {
        return fail (builder_english() ? "expected a regular file or directory" : "нужен обычный файл или каталог")
    }
    archive_index(*tree.index, name)?
    data := os.read_file(path, limit: max(tree.remaining, 1))?
    if data.len > tree.remaining {
        return fail (builder_english() ? "archive size limit exceeded" : "превышен предел размера архива")
    }
    tree.remaining -= data.len
    tree.files.push({name: name.clone(), data: data.take()})
    return ok
}

fun archive_extract(bytes, destination, parent: &string, limit: int) -> void or string {
    files := zip.read_tree(bytes, limit)?
    index: ArchiveIndex
    for item in &files {
        archive_index(*index, item.name)?
    }
    stage := archive_stage(parent)?
    errdefer {
        _ = remove_tree(&stage)
    }
    for item in &files {
        path := "{stage}/{item.name}"
        if strings.ends(item.name, "/") {
            mkdir(strings.trim_suffix(&path, "/"))?
        } else {
            mkdir(os.path_dir(&path))?
            os.write_atomic(&path, item.data, replace_existing: false)?
        }
    }
    return os.rename_exclusive(&stage, destination)
}

// XZ decoding is part of std:xz. Use the pinned encoder only for creating
// .xz files, on a staging copy. Never let xz rename the user's input.
fun archive_xz(bytes, destination, parent: &string) -> void or string {
    encoder := xz_binary()?
    stage := archive_stage(parent)?
    defer {
        _ = remove_tree(&stage)
    }
    input := "{stage}/data"
    os.write_file(&input, bytes)?
    clean := clean_environment({"XZ_DEFAULTS", "XZ_OPT"})?
    defer {
        _ = restore_environment(&clean)
    }
    args: list[string] = {encoder, "--compress", "--keep", "--threads=1", "--check=crc32", "-6", "--", input.clone()}
    run(*args, false)?
    return os.rename_exclusive("{input}.xz", destination)
}

fun archive_command(args: &list[string]) -> void or string {
    usage := builder_english() ? "kontur pack SOURCE -o FILE.zip|.gz|.xz\nkontur unpack ARCHIVE -o NEW_PATH [--limit BYTES]" : "kontur pack ИСТОЧНИК -o ФАЙЛ.zip|.gz|.xz\nkontur unpack АРХИВ -o НОВЫЙ_ПУТЬ [--limit БАЙТЫ]"
    if args.len == 3 && (args[2] == "--help" || args[2] == "-h") {
        fmt.println(usage)
        return ok
    }
    if (args.len != 5 && args.len != 7) || args[2] == "" || args[3] != "-o" || args[4] == "" {
        return fail usage.clone()
    }
    limit := archive_default_limit
    if args.len == 7 {
        if args[5] != "--limit" {
            return fail usage.clone()
        }
        limit = strings.parse_int(args[6])?
        if limit < 1 || limit > 512 * 1024 * 1024 {
            return fail (builder_english() ? "choose a limit between 1 and 536870912 bytes" : "укажите предел от 1 до 536870912 байт")
        }
    }
    source := &args[2]
    output := &args[4]
    parent := real(os.path_dir(output))
    if kind(&parent) != 2 || os.path_base(output) == "" || kind(output) != 0 || is_link(output) {
        return fail (builder_english() ? "choose an unused path in an existing directory" : "укажите новый путь в существующей папке")
    }
    pack := args[1] == "pack"
    extension := strings.to_lower(os.path_ext(pack ? output : source))
    if extension != ".zip" && extension != ".gz" && extension != ".xz" {
        return fail (builder_english() ? "supported formats are .zip, .gz and .xz" : "поддерживаются .zip, .gz и .xz")
    }
    if pack && extension == ".zip" {
        tree := ArchiveTree{remaining: limit}
        if kind(source) == 2 {
            archive_collect(*tree, source, "")?
        } else {
            archive_collect(*tree, source, os.path_base(source))?
        }
        return os.write_atomic(output, zip.write(&tree.files), replace_existing: false)
    }
    if !plain_input(source) {
        return fail (builder_english() ? "expected a regular file. Use a .zip archive for directories" : "нужен обычный файл, для каталогов используйте pack в .zip")
    }
    data := os.read_file(source, limit: pack ? limit : max(archive_default_limit, limit) + 16777216)?
    if !pack && extension == ".zip" {
        return archive_extract(&data, output, &parent, limit)
    }
    if pack && extension == ".xz" {
        return archive_xz(&data, output, &parent)
    }
    if pack {
        return os.write_atomic(output, zip.gzip(&data), replace_existing: false)
    }
    plain := extension == ".gz" ? zip.gunzip(&data, limit)? : xz.decode(&data, limit)?
    return os.write_atomic(output, &plain, replace_existing: false)
}
